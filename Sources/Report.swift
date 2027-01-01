// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// A problem report: what the user typed and, if they allow it, a few facts about this Mac.
/// This file holds the app's only network code, and it runs only when the user presses Send.
struct Report: Equatable {
    static let maxText = 5000, maxContact = 200            // the relay refuses more

    /// The sensors a report can name as unavailable. The raw values are what is sent.
    enum Sensor: String, CaseIterable, Sendable {
        case cpu, cpuTemperature = "cpu_temperature", gpu, gpuTemperature = "gpu_temperature", memory, fan
        case diskSpace = "disk_space", diskActivity = "disk_activity", network, battery
    }
    struct Diagnostics: Equatable {
        var app, model, chip, macOS, language: String
        var unavailable: [Sensor]
    }
    var text = "", contact = ""
    var diagnostics: Diagnostics?

    var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var tidyContact: String { contact.trimmingCharacters(in: .whitespacesAndNewlines) }
    var textLength: Int { trimmed.unicodeScalars.count }
    var fits: Bool { textLength <= Self.maxText && tidyContact.unicodeScalars.count <= Self.maxContact }

    func json(id: UUID) -> Data {
        var d: [String: Any] = ["id": id.uuidString.lowercased(), "text": trimmed]
        if !tidyContact.isEmpty { d["contact"] = tidyContact }
        if let g = diagnostics {
            d["diagnostics"] = ["app": g.app, "model": g.model, "chip": g.chip, "macos": g.macOS, "language": g.language,
                                "unavailable": g.unavailable.map(\.rawValue)] as [String: Any]
        }
        return try! JSONSerialization.data(withJSONObject: d, options: .sortedKeys)
    }
    /// For Copy. Without the contact, which we promise never to post: a copied report may be pasted anywhere.
    var plain: String {
        var t = [trimmed]
        if let g = diagnostics {
            t.append("""
                Mac Pulse: \(g.app)
                Model: \(g.model)
                Chip: \(g.chip)
                macOS: \(g.macOS)
                Language: \(g.language)
                Unavailable sensors: \(g.unavailable.isEmpty ? "none" : g.unavailable.map(\.rawValue).joined(separator: ", "))
                """)
        }
        return t.joined(separator: "\n\n")
    }
}

extension Report.Diagnostics {
    /// No serial number, user or computer name, path or address: only what is listed here.
    static func current(_ s: Sample, _ language: Language) -> Self {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var off: [Report.Sensor] = []
        if s.cpu == nil { off.append(.cpu) }
        if s.cpuTemp == nil { off.append(.cpuTemperature) }
        if s.gpu == nil { off.append(.gpu) }
        if !s.gpus.contains(where: { $0.temperature != nil }) { off.append(.gpuTemperature) }
        if s.memory == nil { off.append(.memory) }
        if !s.fans.isAbsent, s.fans.value == nil { off.append(.fan) }
        if s.space == nil { off.append(.diskSpace) }
        if s.diskIO == nil { off.append(.diskActivity) }
        if s.net == nil { off.append(.network) }
        if !s.battery.isAbsent, s.battery.value == nil { off.append(.battery) }
        return .init(app: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?", model: Machine.string("hw.model") ?? "?", chip: Machine.current.chip,
                     macOS: "\(os.majorVersion).\(os.minorVersion)" + (os.patchVersion > 0 ? ".\(os.patchVersion)" : ""), language: language.rawValue, unavailable: off)
    }
}

// MARK: Delivery

enum Delivery {
    enum Failure: Error, Equatable { case offline, timedOut, tooMany, refused, server }

    /// Set by build.sh from REPORT_URL. Nil, and so no Send button, unless it is a proper https address.
    #if SIMULATE
    static let address = usable(UserDefaults.standard.string(forKey: "reportURL") ?? Bundle.main.infoDictionary?["MPReportURL"] as? String)
    #else
    static let address = usable(Bundle.main.infoDictionary?["MPReportURL"] as? String)
    #endif
    static func usable(_ s: String?) -> URL? {
        guard let s, let u = URL(string: s), let host = u.host, !host.isEmpty, u.user == nil, u.password == nil else { return nil }
        #if SIMULATE
        if u.scheme == "http", host == "127.0.0.1" { return u }
        #endif
        return u.scheme == "https" ? u : nil
    }

    /// Returns only if the relay confirmed this very report. Anything else, a login page that answers 200 included, throws.
    static func send(_ body: Data, id: UUID, to url: URL, timeout: TimeInterval = 20) async throws {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil; c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never; c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = timeout; c.timeoutIntervalForResource = timeout; c.waitsForConnectivity = false
        let session = URLSession(configuration: c, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"; r.httpBody = body
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // The defaults would reveal the system version and the user's languages even with diagnostics left out.
        r.setValue("MacPulse", forHTTPHeaderField: "User-Agent")
        r.setValue("*", forHTTPHeaderField: "Accept-Language")
        let data: Data, answer: URLResponse
        do { (data, answer) = try await session.data(for: r) } catch let e as URLError {
            switch e.code {
            case .timedOut: throw Failure.timedOut
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff: throw Failure.offline
            default: throw Failure.server
            }
        }
        switch (answer as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200:
            let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            guard j?["received"] as? Bool == true, (j?["id"] as? String).flatMap(UUID.init(uuidString:)) == id else { throw Failure.server }
        case 429: throw Failure.tooMany
        case 400..<500: throw Failure.refused
        default: throw Failure.server
        }
    }
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}

/// The open report. Lives as long as the app, so closing the window loses nothing.
@MainActor final class ReportDraft: ObservableObject {
    enum Phase: Equatable { case writing, sending, sent, failed(Delivery.Failure) }
    @Published var text = "" { didSet { if text != oldValue { edited() } } }
    @Published var contact = "" { didSet { if contact != oldValue { edited() } } }
    @Published var includeDiagnostics = true { didSet { if includeDiagnostics != oldValue { edited() } } }
    @Published private(set) var diagnostics: Report.Diagnostics
    @Published private(set) var phase = Phase.writing
    let address: URL?, timeout: TimeInterval
    private var last: (report: Report, id: UUID)?

    init(address: URL? = Delivery.address, timeout: TimeInterval = 20, diagnostics: Report.Diagnostics) {
        self.address = address; self.timeout = timeout; self.diagnostics = diagnostics
    }
    var report: Report { .init(text: text, contact: contact, diagnostics: includeDiagnostics ? diagnostics : nil) }
    var ready: Bool { !report.trimmed.isEmpty && report.fits && phase != .sending }

    private func edited() { if phase != .sending, phase != .writing { phase = .writing } }
    /// Takes fresh facts when the window opens. Left alone while sending and after a failure, so that a retry is the same report.
    func refresh(_ d: Report.Diagnostics, opening: Bool) {
        switch phase {
        case .writing: if d != diagnostics { diagnostics = d }
        case .sent where opening: startOver(); diagnostics = d
        default: break
        }
    }
    func startOver() { text = ""; contact = ""; includeDiagnostics = true; last = nil; phase = .writing }

    func send() {
        guard ready, phase != .sent, let address else { return }
        let r = report
        // The same report keeps its id, so a retry after a lost answer cannot arrive twice.
        let id = last.flatMap { $0.report == r ? $0.id : nil } ?? UUID()
        last = (r, id); phase = .sending
        Task {
            do { try await Delivery.send(r.json(id: id), id: id, to: address, timeout: timeout); phase = .sent }
            catch { phase = .failed(error as? Delivery.Failure ?? .server) }
        }
    }
}
