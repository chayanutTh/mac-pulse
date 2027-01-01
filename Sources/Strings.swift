// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

/// To add a language (Traditional Chinese, say): add a case here, fill in its switch lines, and write its
/// table in Languages/. Every field of `Strings` is required, so an incomplete table does not compile.
enum Language: String, CaseIterable, Identifiable, Sendable {
    case en, th
    case zhHans = "zh-Hans"

    var id: String { rawValue }
    /// Always in its own language, so that anyone can find their way back.
    var name: String { switch self { case .en: "English"; case .th: "ไทย"; case .zhHans: "简体中文" } }
    var strings: Strings { switch self { case .en: .english; case .th: .thai; case .zhHans: .simplifiedChinese } }
    /// Name of this language in Apple's own string tables.
    var appleTable: String { switch self { case .en: "en"; case .th: "th"; case .zhHans: "zh_CN" } }
    /// Western digits in all three, as each is normally written on a computer.
    var locale: Locale { switch self { case .en: Locale(identifier: "en_US"); case .th: Locale(identifier: "th_TH@numbers=latn"); case .zhHans: Locale(identifier: "zh_Hans_CN") } }

    /// `tight` is for places where a long English word must share a narrow line; the other scripts are compact already.
    func font(_ size: CGFloat, _ weight: Font.Weight = .medium, tight: Bool = false) -> NSFont {
        let face: String? = switch self {
        case .en: nil
        case .th: weight == .bold ? "SukhumvitSet-Bold" : weight == .semibold ? "SukhumvitSet-SemiBold" : "SukhumvitSet-Medium"
        case .zhHans: weight == .bold || weight == .semibold ? "PingFangSC-Semibold" : "PingFangSC-Regular"
        }
        let w: NSFont.Weight = weight == .bold ? .bold : weight == .semibold ? .semibold : .regular
        return face.flatMap { NSFont(name: $0, size: size) } ?? .systemFont(ofSize: size, weight: w, width: tight ? .condensed : .standard)
    }
}

/// The chosen language. English until the user picks another, whatever the system language is.
@MainActor final class Localizer: ObservableObject {
    static let shared = Localizer()
    static let key = "language"
    @Published var language: Language {
        didSet { if language != oldValue { UserDefaults.standard.set(language.rawValue, forKey: Self.key); tellSystem() } }
    }
    private init() { language = UserDefaults.standard.string(forKey: Self.key).flatMap(Language.init) ?? .en }
    /// The words macOS owns (right-click menus, VoiceOver names of window buttons) are chosen once per launch, from this
    /// preference of our own domain. Called first thing at launch, so that they never follow the system language instead.
    func tellSystem() { UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages") }
}

/// Everything the user can read or hear. Whole phrases are functions, so each language keeps its own word order.
struct Strings: Sendable {
    // Parts of the machine
    let processor, graphics, memory, fan, disk, network, battery: String
    let fans: @Sendable (_ count: Int) -> String
    let cores: @Sendable (_ kind: Machine.CoreKind, _ count: Int) -> String
    let average: @Sendable (_ percent: Int) -> String

    // Headline
    let starting, comfortable, moderate, cpuBusy, gpuBusy, memoryTight, memoryFull: String
    let uptime: @Sendable (_ duration: String) -> String
    let duration: @Sendable (_ days: Int, _ hours: Int, _ minutes: Int) -> String

    // States and captions
    let unavailable, temperatureUnavailable: String
    let fanStopped, fanStoppedShort, stopped, fanMaxUnknown: String
    let rpm: String
    let fanMax: @Sendable (_ rpm: String) -> String
    let lastMinute: String
    let gpuKey: String
    let gpuCount: @Sendable (_ count: Int) -> String
    let busiestGPU: String
    let memoryUsed: @Sendable (_ used: String, _ total: String) -> String
    let appMemory, wiredMemory, compressedMemory: String
    let swap: @Sendable (_ size: String, _ traffic: String) -> String
    let diskFree: @Sendable (_ free: String, _ total: String) -> String
    let diskFreeShort: @Sendable (_ free: String) -> String
    let read, write, download, upload: String
    let graphTop: @Sendable (_ speed: String) -> String

    // Battery
    let charging, full, pluggedNotCharging, onBattery: String
    let chargingUntilFull, timeLeft: @Sendable (_ duration: String) -> String
    let cycles: @Sendable (_ count: Int) -> String
    let chargingShort, pluggedShort, onBatteryShort: String

    // VoiceOver
    let spokenPercent: @Sendable (_ percent: Int) -> String
    let spokenRPM: @Sendable (_ rpm: String) -> String
    let spokenDiskUsed: @Sendable (_ percent: String) -> String
    let spokenSpeed: @Sendable (_ number: String, _ unit: String) -> String
    let menuBarHint: String

    // Windows, menus, settings
    let openWindow, quit: String
    let about, settingsItem, hide, quitApp: String
    let viewMenu, followSystem, light, dark: String
    let windowMenu, openMainWindow, minimize, closeWindow: String
    let settings, language, languageNote: String
    let theme, celadon, asanoha: String
    let version: @Sendable (_ number: String) -> String
    let aboutLine: String
    let licenceLine: String
    let editMenu, undo, redo, cut, copy, paste, selectAll, helpMenu: String

    // Reporting a problem
    let reportItem, reportTitle, whatHappened, contact, contactHint: String
    let attach, appVersion, model, chip, unavailableSensors, none: String
    let reportPrivacy, reportNoAddress: String
    let send, sending, tryAgain, copyReport, copied, done: String
    let sent: String
    let failOffline, failTimeout, failTooMany, failRefused, failServer: String
    let tooLong: @Sendable (_ length: String, _ limit: String) -> String
    let contactTooLong: String
    let sensor: @Sendable (_ s: Report.Sensor) -> String
    let contactPrivate, sentNote: String
    let support, supportNote: String
}

extension Strings {
    func headline(_ s: Model.State) -> String {
        switch s {
        case .starting: starting
        case .comfortable: comfortable
        case .moderate: moderate
        case .cpuBusy: cpuBusy
        case .gpuBusy: gpuBusy
        case .memoryTight: memoryTight
        case .memoryFull: memoryFull
        }
    }
    func duration(minutes: Int) -> String { duration(minutes / 1440, minutes / 60 % 24, minutes % 60) }
}

// MARK: Use in views

/// Root of every window: hands the chosen language and theme down and redraws when either changes.
struct Localized<Content: View>: View {
    @ObservedObject private var localizer = Localizer.shared
    @ObservedObject private var themes = Themes.shared
    @ViewBuilder let content: () -> Content
    var body: some View { content().environment(\.language, localizer.language).environment(\.locale, localizer.language.locale).environment(\.theme, themes.theme) }
}

private struct LanguageKey: EnvironmentKey { static let defaultValue = Language.en }
extension EnvironmentValues { var language: Language { get { self[LanguageKey.self] } set { self[LanguageKey.self] = newValue } } }

private struct UIFont: ViewModifier {
    @Environment(\.language) private var language
    let size: CGFloat, weight: Font.Weight, tight: Bool
    func body(content: Content) -> some View { content.font(Font(language.font(size, weight, tight: tight) as CTFont)) }
}

#if SIMULATE
/// Reports text that had to shrink or was cut, which a glance at a screenshot can miss.
struct FitCheck: ViewModifier {
    @Environment(\.language) private var language
    let text: String, size: CGFloat, weight: Font.Weight, tight: Bool
    nonisolated(unsafe) static var seen = Set<String>()
    func body(content: Content) -> some View {
        content.background(GeometryReader { g -> Color in
            let need = (text as NSString).size(withAttributes: [.font: language.font(size, weight, tight: tight)]).width
            if g.size.width > 1, need > g.size.width + 1, FitCheck.seen.insert(text + "\(Int(g.size.width))").inserted {
                FileHandle.standardError.write("FIT \(language.rawValue) \(need > g.size.width / 0.85 ? "CUT" : "shrunk") \(Int(need))/\(Int(g.size.width)) \(text)\n".data(using: .utf8)!)
            }
            return .clear
        })
    }
}
#endif
extension View {
    /// Text on one line that must fit its place in every language.
    @ViewBuilder func fitChecked(_ text: String, _ size: CGFloat, _ weight: Font.Weight = .medium, tight: Bool = false) -> some View {
        #if SIMULATE
        modifier(FitCheck(text: text, size: size, weight: weight, tight: tight))
        #else
        self
        #endif
    }
    /// The interface face that suits the current script.
    func uiFont(_ size: CGFloat, _ weight: Font.Weight = .medium, tight: Bool = false) -> some View { modifier(UIFont(size: size, weight: weight, tight: tight)) }
}
