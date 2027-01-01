// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

// Checks the app's side of a problem report: what leaves the Mac, and that it never looks sent when it was not.
// Usage: report <fault_server.py address> [address of a real local relay]
import Foundation

@main @MainActor struct Checks {
    static var bad = 0
    static func check(_ n: String, _ ok: Bool, _ more: String = "") { print(ok ? "ok  " : "FAIL", n, ok ? "" : more); if !ok { bad += 1 } }
    static func draft(_ url: String?, _ text: String = "It broke") -> ReportDraft {
        let d = ReportDraft(address: url.flatMap { URL(string: $0) }, timeout: 2, diagnostics: .current(Sample(), .th)); d.text = text; return d
    }
    static func settle(_ d: ReportDraft) async { while d.phase == .sending { try? await Task.sleep(nanoseconds: 20_000_000) } }
    static func seen(_ base: String) async -> [[String: Any]] {
        let (data, _) = try! await URLSession.shared.data(from: URL(string: base + "/seen")!)
        return try! JSONSerialization.jsonObject(with: data) as! [[String: Any]]
    }
    static func main() async {
        let base = CommandLine.arguments[1]
        for (path, want) in [("limited", Delivery.Failure.tooMany), ("error", .server), ("refuse", .refused), ("slow", .timedOut), ("portal", .server), ("otherid", .server), ("notreceived", .server), ("redirect", .server), ("garbage", .server)] {
            let d = draft(base + "/" + path); d.send(); await settle(d)
            check("\(path): shown as not sent, text kept", d.phase == .failed(want) && d.text == "It broke", "\(d.phase)")
        }
        let off = draft("http://127.0.0.1:9/v1/reports"); off.send(); await settle(off)
        check("offline: shown as not sent, text kept", off.phase == .failed(.offline) && off.text == "It broke", "\(off.phase)")
        let none = draft(nil); none.send(); check("no address: Send does nothing", none.phase == .writing)
        check("only https addresses count", ["", "http://a.example/v1/reports", "ftp://a", "https://", "https://u:p@a.example/", "nonsense"].allSatisfy { Delivery.usable($0) == nil } && Delivery.usable("https://a.example/v1/reports") != nil && Delivery.usable(nil) == nil)

        let d = draft(base + "/ok"); d.contact = " me@example.com "; d.send(); d.send(); d.send(); await settle(d); d.send()
        check("success", d.phase == .sent)
        var got = await seen(base).filter { $0["path"] as? String == "/ok" }
        check("pressing Send again and again sends once", got.count == 1, "\(got.count)")
        let body = got[0]["body"] as! [String: Any], headers = got[0]["headers"] as! [String: String], sent = body["diagnostics"] as! [String: Any]
        check("only the listed fields leave", Set(body.keys) == ["id", "text", "contact", "diagnostics"] && Set(sent.keys) == ["app", "model", "chip", "macos", "language", "unavailable"], "\(body)")
        check("sent values are the ones shown", sent["model"] as? String == d.diagnostics.model && sent["chip"] as? String == d.diagnostics.chip && sent["macos"] as? String == d.diagnostics.macOS && sent["unavailable"] as? [String] == d.diagnostics.unavailable.map(\.rawValue))
        let all = "\(body) \(headers)", mine = [NSUserName(), NSFullUserName(), Host.current().localizedName ?? "-", ProcessInfo.processInfo.hostName, NSHomeDirectory()]
        check("no user name, computer name or path", !mine.contains { !$0.isEmpty && all.localizedCaseInsensitiveContains($0) })
        check("headers say nothing about the system", headers["User-Agent"] == "MacPulse" && headers["Accept-Language"] == "*" && headers["Cookie"] == nil && !all.contains("Darwin"), "\(headers)")

        let q = draft(base + "/private"); q.includeDiagnostics = false; q.send(); await settle(q)
        got = await seen(base).filter { $0["path"] as? String == "/private" }
        let qb = got[0]["body"] as! [String: Any], raw = "\(qb)"
        check("switch off: no diagnostics at all", qb["diagnostics"] == nil && !raw.contains(d.diagnostics.model) && qb.count == 2)
        check("switch off: Copy leaves them out too", q.report.plain == "It broke" && d.report.plain.contains(d.diagnostics.model))
        check("Copy never includes the contact", !d.report.plain.contains("example"))

        let r = draft(base + "/flaky", "once"); r.send(); await settle(r); let first = r.phase; r.send(); await settle(r)
        r.text += "!"; check("editing after sending starts a new report", r.phase == .writing); r.send(); await settle(r)
        let ids = await seen(base).filter { $0["path"] as? String == "/flaky" }.map { ($0["body"] as! [String: Any])["id"] as! String }
        check("retry keeps the id, an edited report gets a new one", first == .failed(.server) && ids.count == 3 && ids[0] == ids[1] && ids[1] != ids[2], "\(first) \(ids)")

        check("limits match the relay's", draft(nil, String(repeating: "ก", count: 5000)).ready && !draft(nil, String(repeating: "ก", count: 5001)).ready && !draft(nil, " \n ").ready)
        if CommandLine.arguments.count > 2 {
            let e = draft(CommandLine.arguments[2], "From the app\nถึง relay จริง 你好 @octocat"); e.contact = "me@example.com"; e.send(); await settle(e)
            check("accepted by the real relay", e.phase == .sent, "\(e.phase)")
        }
        exit(bad == 0 ? 0 : 1)
    }
}
