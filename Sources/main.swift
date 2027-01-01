// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Combine
import SwiftUI

// `MacPulse --dump 10` prints ten raw samples and exits: handy for checking against system tools.
if let i = CommandLine.arguments.firstIndex(of: "--dump") {
    let count = i + 1 < CommandLine.arguments.count ? Int(CommandLine.arguments[i + 1]) ?? 5 : 5
    dump(samples: count)
} else {
    MainActor.assumeIsolated {
        Localizer.shared.tellSystem()
        let app = NSApplication.shared, delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}

func dump(samples: Int) -> Never {
    let sampler = Sampler(), m = Machine.current
    print(m.chip, "\(m.memoryGB) GB", m.groups.map { Strings.english.cores($0.kind, $0.count) }.joined(separator: " + "))
    nonisolated(unsafe) var left = samples
    @Sendable func f(_ v: Double?, _ scale: Double = 100, _ d: Int = 1) -> String { v.map { String(format: "%.\(d)f", $0 * scale) } ?? "unavailable" }
    sampler.start { s in
        let time = Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().second())
        print(time, "cpu%", f(s.cpu), "cores", s.cores.map { "\($0.group):" + f($0.load, 100, 0) }.joined(separator: ","),
              "gpu%", s.gpus.map { f($0.load) }.joined(separator: "/"), "mem%", f(s.memory?.fraction), "memMoveMB/s", f(s.memoryTraffic, 1e-6, 1), "memGB", f(s.memory?.used, 1 / 1_073_741_824, 2),
              "fan%", s.fans.isAbsent ? "none" : s.fans.value?.map { f($0.fraction) }.joined(separator: "/") ?? "unavailable", "rpm", s.fans.value?.map { f($0.rpm, 1, 0) }.joined(separator: "/") ?? "-", "disk%", f(s.space?.fraction),
              "readMB/s", f(s.diskIO?.a, 1e-6, 2), "writeMB/s", f(s.diskIO?.b, 1e-6, 2),
              "downMB/s", f(s.net?.a, 1e-6, 3), "upMB/s", f(s.net?.b, 1e-6, 3),
              "batt%", s.battery.isAbsent ? "none" : f(s.battery.value?.fraction), "cpuC", f(s.cpuTemp, 1), "gpuC", s.gpus.map { f($0.temperature, 1) }.joined(separator: "/"))
        fflush(stdout)
        left -= 1
        if left <= 0 { exit(0) }
    }
    dispatchMain()
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate, NSMenuDelegate, NSMenuItemValidation {
    private let model = Model()
    private var window: NSWindow!
    private var statusItem: NSStatusItem!
    private let glyph = StatusGlyph(frame: .zero)
    private let popover = NSPopover()
    private var outsideClicks: Any?
    private var activity: NSObjectProtocol?
    private var reportOpened = false
    private var ownTitles = Set<String>()
    private var languageWatch: AnyCancellable?, themeWatch: AnyCancellable?
    private lazy var settings: NSWindow = panel(SettingsView())
    private lazy var about: NSWindow = panel(AboutView())
    private lazy var draft = ReportDraft(diagnostics: .current(model.now, Localizer.shared.language))
    private lazy var report: NSWindow = panel(ReportView(draft: draft) { [weak self] in self?.report.performClose(nil) })
    private let defaults = UserDefaults.standard

    func applicationDidFinishLaunching(_ note: Notification) {
        defaults.register(defaults: ["NSFullScreenMenuItemEverywhere": false])
        applyAppearance()
        buildWindow(); buildStatusItem()
        // Delivers the current language now and every later choice as it is made.
        languageWatch = Localizer.shared.$language.sink { [weak self] l in MainActor.assumeIsolated { self?.speak(l) } }
        themeWatch = Themes.shared.$theme.dropFirst().sink { [weak self] t in MainActor.assumeIsolated { self?.dress(t) } }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(motionPreferenceChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        motionPreferenceChanged()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(otherAppActivated), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(closePanel), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        // Keep the menu bar figure live: without this App Nap would stretch the one-second timer.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Live figure in the menu bar")
        #if SIMULATE
        if let m = Simulated.profile?.machine { Machine.current = m }
        #endif
        floatIfAsked()
        // The first sample tells which parts exist, so the window opens with its final layout.
        var opened = false
        model.onSample = { [weak self] s in
            self?.updateStatus(s); self?.updateReport(s)
            if !opened { opened = true; self?.showWindow() }
        }
        model.start()
    }

    // Window -----------------------------------------------------------------
    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 760),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Mac Pulse"
        window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true; window.isReleasedWhenClosed = false
        window.delegate = self
        let host = NSHostingView(rootView: Localized { BoardView(model: self.model) })
        host.sizingOptions = []
        window.contentView = host
        window.contentMinSize = NSSize(width: 820, height: 600)
        window.center()
        // development: -windowSize 820x600
        if let wh = defaults.string(forKey: "windowSize")?.split(separator: "x").compactMap({ Double($0) }), wh.count == 2 {
            window.setContentSize(NSSize(width: wh[0], height: wh[1])); window.center()
        }
        else { window.setFrameAutosaveName("board") }
    }
    /// Development builds only: stay on top so that motion can be measured while other windows are in use.
    private func floatIfAsked() {
        #if SIMULATE
        // macOS sends no visibility event while the screen is locked, so -awake YES asks once itself.
        if defaults.bool(forKey: "awake") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.visibilityChanged() } }
        if defaults.bool(forKey: "floating") { window.level = .floating; window.ignoresMouseEvents = true }
        // -show settings|about   -cycleLanguage <seconds>   -listMenus YES
        switch defaults.string(forKey: "show") { case "settings": showSettings(); settings.level = .floating; case "about": showAbout(); about.level = .floating; case "report":
            // -reportText <text>   -reportURL http://127.0.0.1:…   -reportSend YES
            showReport(); report.level = .floating
            draft.text = (defaults.string(forKey: "reportText") ?? "").replacingOccurrences(of: "|", with: "\n")
            if defaults.bool(forKey: "reportSend") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.draft.send() } }
        default: break }
        let every = defaults.double(forKey: "cycleLanguage")
        if every > 0 {
            Timer.scheduledTimer(withTimeInterval: every, repeats: true) { _ in MainActor.assumeIsolated {
                let all = Language.allCases, i = all.firstIndex(of: Localizer.shared.language)!
                Localizer.shared.language = all[(i + 1) % all.count]
                FileHandle.standardError.write("\(CACurrentMediaTime()) language=\(Localizer.shared.language.rawValue)\n".data(using: .utf8)!)
            } }
        }
        if defaults.bool(forKey: "listMenus") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                for i in NSApp.mainMenu!.items {
                    i.submenu!.update(); i.submenu!.delegate?.menuNeedsUpdate?(i.submenu!)
                    FileHandle.standardError.write("MENU \(i.submenu!.title): \(i.submenu!.items.map { $0.isSeparatorItem ? "-" : $0.title + ($0.isHidden ? " (hidden)" : "") })\n".data(using: .utf8)!)
                }
            }
        }
        #endif
    }
    private func panel(_ view: some View) -> NSWindow {
        let host = NSHostingController(rootView: Localized { view })
        let w = NSWindow(contentViewController: host)
        w.styleMask = [.titled, .closable, .fullSizeContentView]; w.isReleasedWhenClosed = false
        w.titlebarAppearsTransparent = true; w.center()
        // The title bar shows this wherever SwiftUI's own background does not reach under it.
        w.backgroundColor = ground(Themes.shared.theme)
        return w
    }
    private func ground(_ theme: Theme) -> NSColor {
        NSColor(name: nil) { Palette.of(theme, dark: $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua).boardTop }
    }
    private func dress(_ theme: Theme) {
        for w in [settings, about] + (reportOpened ? [report] : []) { w.backgroundColor = ground(theme) }
    }
    @objc private func showSettings() { settings.makeKeyAndOrderFront(nil) }
    @objc private func openSupport(_ item: NSMenuItem) { if let url = item.representedObject as? URL { NSWorkspace.shared.open(url) } }
    @objc private func showAbout() { about.makeKeyAndOrderFront(nil) }
    /// Keeps the listed details true while the window is open; temperatures, for one, need a few seconds after launch.
    private func updateReport(_ s: Sample) {
        if reportOpened, report.isVisible { draft.refresh(.current(s, Localizer.shared.language), opening: false) }
    }
    @objc func showReport() {
        reportOpened = true
        popover.performClose(nil)
        if !report.isVisible { draft.refresh(.current(model.latest, Localizer.shared.language), opening: true) }
        report.title = Localizer.shared.language.strings.reportTitle
        report.makeKeyAndOrderFront(nil)
        bringForward()
    }
    private func bringForward() { if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) } }
    /// Everything outside SwiftUI that carries words.
    private func speak(_ l: Language) {
        let words = l.strings
        buildMenu(l)
        settings.title = words.settings; about.title = words.about
        if reportOpened { report.title = words.reportTitle; draft.refresh(.current(model.latest, l), opening: false) }
        statusItem.button?.toolTip = "Mac Pulse: \(words.menuBarHint)"
        statusItem.button?.setAccessibilityHelp(words.menuBarHint)
    }
    @objc func showWindow() {
        popover.performClose(nil)
        window.makeKeyAndOrderFront(nil)
        bringForward()
    }
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { showWindow(); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }
    func windowDidChangeOcclusionState(_ n: Notification) { visibilityChanged() }
    func popoverDidClose(_ n: Notification) {
        if let m = outsideClicks { NSEvent.removeMonitor(m); outsideClicks = nil }
        visibilityChanged()
    }
    /// A panel opened without bringing the app forward is not told about clicks and switches elsewhere, so it watches for them.
    private func closeOnOutsideClick() {
        guard outsideClicks == nil else { return }
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.clicked(at: NSEvent.mouseLocation) }
        }
    }
    /// The panel and its menu bar item answer clicks themselves.
    private func clicked(at p: NSPoint) {
        let own = [popover.contentViewController?.view.window, statusItem.button?.window]
        if !own.contains(where: { $0?.frame.contains(p) == true }) { closePanel() }
    }
    @objc private func closePanel() { if popover.isShown { popover.performClose(nil) } }
    @objc private func otherAppActivated(_ n: Notification) {
        if n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication != .current { closePanel() }
    }

    /// Hidden, covered, minimised or on another Space: no view updates and no animations at all.
    private func visibilityChanged() {
        var on = window.occlusionState.contains(.visible) || popover.isShown
        #if SIMULATE
        on = on || defaults.bool(forKey: "awake")        // screenshots while the screen is locked
        #endif
        model.visible = on
        #if SIMULATE
        FileHandle.standardError.write("\(CACurrentMediaTime()) visible=\(on)\n".data(using: .utf8)!)
        #endif
        if VizView.awake != on { VizView.awake = on; NotificationCenter.default.post(name: VizView.motionChanged, object: nil) }
    }
    @objc private func motionPreferenceChanged() {
        VizView.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || defaults.bool(forKey: "reduceMotion")
        NotificationCenter.default.post(name: VizView.motionChanged, object: nil)
    }

    // Menu bar item ------------------------------------------------------------
    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: 62)
        guard let b = statusItem.button else { return }
        let blank = NSImage(size: NSSize(width: 15, height: 14))      // holds the glyph's place beside the title
        blank.accessibilityDescription = "CPU"
        b.image = blank; b.imagePosition = .imageLeading
        b.addSubview(glyph)
        b.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        b.title = "–"
        b.target = self; b.action = #selector(togglePopover)
        b.sendAction(on: .leftMouseDown)         // like the system's own items; a pointer that drifts before release still counts
        popover.behavior = .transient; popover.delegate = self
        let panel = NSHostingController(rootView: Localized { CompactView(model: self.model, openWindow: { [weak self] in self?.showWindow() }, reportProblem: { [weak self] in self?.showReport() }) })
        panel.sizingOptions = .preferredContentSize         // follows the language while the panel is open
        popover.contentViewController = panel
        #if SIMULATE
        if defaults.bool(forKey: "showPopover") { popover.behavior = .applicationDefined }      // stays for a screenshot
        #endif
        if defaults.bool(forKey: "showPopover") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.togglePopover() } }
    }
    private func updateStatus(_ s: Sample) {
        let t = s.cpu.map { "\(Fmt.percent($0))%" } ?? "–"
        if let b = statusItem.button, b.title != t { b.title = t }
        if let b = statusItem.button, let cell = b.cell as? NSButtonCell {
            let r = cell.imageRect(forBounds: b.bounds)
            if r.width > 0, glyph.frame != r { glyph.frame = r }
        }
        glyph.show(s.cpu ?? 0)
    }
    @objc private func togglePopover() {
        guard let b = statusItem.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        popover.appearance = NSApp.effectiveAppearance     // not the menu bar's wallpaper-driven one
        // Placed by this size. Left unset, macOS assumes a smaller panel, which then grows up over the menu bar
        // and covers the item, so that clicking the item again cannot close it.
        if let size = popover.contentViewController?.view.fittingSize { popover.contentSize = size }
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        closeOnOutsideClick()
        visibilityChanged()
    }

    // Menus --------------------------------------------------------------------
    private func applyAppearance() {
        switch defaults.string(forKey: "appearance") {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }
    @objc private func chooseAppearance(_ item: NSMenuItem) { defaults.set(item.representedObject as? String, forKey: "appearance"); applyAppearance() }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(chooseAppearance) {
            item.state = (defaults.string(forKey: "appearance") ?? "auto") == item.representedObject as? String ? .on : .off
        }
        if item.action == #selector(toggleFullScreen) {
            item.title = SystemMenuWords.title(window.styleMask.contains(.fullScreen) ? "Exit Full Screen" : "Enter Full Screen", in: Localizer.shared.language)
            return window.isVisible
        }
        return true
    }
    @objc private func toggleFullScreen() { window.toggleFullScreen(nil) }
    private func buildMenu(_ language: Language) {
        let words = language.strings
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu { let i = NSMenuItem(), m = NSMenu(title: title); i.submenu = m; bar.addItem(i); return m }
        let app = menu("Mac Pulse")
        app.addItem(withTitle: words.about, action: #selector(showAbout), keyEquivalent: "").target = self
        app.addItem(.separator())
        app.addItem(withTitle: words.settingsItem, action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: words.hide, action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: words.quitApp, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        // Typing a report needs the usual editing keys, and macOS takes those from this menu.
        let edit = menu(words.editMenu)
        edit.addItem(withTitle: words.undo, action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: words.redo, action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: words.cut, action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: words.copy, action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: words.paste, action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: words.selectAll, action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let view = menu(words.viewMenu)
        for (title, key) in [(words.followSystem, "auto"), (words.light, "light"), (words.dark, "dark")] {
            let i = view.addItem(withTitle: title, action: #selector(chooseAppearance), keyEquivalent: "")
            i.target = self; i.representedObject = key
        }
        let win = menu(words.windowMenu)
        win.addItem(withTitle: words.openMainWindow, action: #selector(showWindow), keyEquivalent: "0").target = self
        win.addItem(withTitle: words.minimize, action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: words.closeWindow, action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let help = menu(words.helpMenu)
        help.addItem(withTitle: words.reportItem, action: #selector(showReport), keyEquivalent: "").target = self
        if !Support.pages.isEmpty {
            let list = NSMenu(title: words.support)
            for page in Support.pages {
                let i = list.addItem(withTitle: page.name, action: #selector(openSupport), keyEquivalent: "")
                i.target = self; i.representedObject = page.url
            }
            help.addItem(withTitle: words.support, action: nil, keyEquivalent: "").submenu = list
        }
        ownTitles = Set([app, edit, view, win, help].flatMap { $0.items.map(\.title) })
        // macOS would add this one itself, but only to a menu titled in the language the app was launched in,
        // so it is switched off at launch and written here.
        view.addItem(.separator())
        let full = view.addItem(withTitle: "", action: #selector(toggleFullScreen), keyEquivalent: "f")
        full.keyEquivalentModifierMask = [.control, .command]; full.target = self
        for m in [app, edit, view, win, help] { m.delegate = self }
        NSApp.mainMenu = bar
        NSApp.windowsMenu = win
    }
    func menuNeedsUpdate(_ menu: NSMenu) { SystemMenuWords.relabel(menu, in: Localizer.shared.language, except: ownTitles) }
    func menuWillOpen(_ menu: NSMenu) {
        // Again just after opening: macOS writes "Quit and Keep Windows" last.
        RunLoop.main.perform(inModes: [.eventTracking, .common]) { MainActor.assumeIsolated { self.menuNeedsUpdate(menu) } }
    }
}
