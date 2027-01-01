// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// Where people can donate, set by build.sh. A service without a proper https address is mentioned nowhere.
enum Support {
    static let pages: [(name: String, url: URL)] = [("Ko-fi", "MPKofiURL"), ("Buy Me a Coffee", "MPBuyMeACoffeeURL")].compactMap { name, key in
        Delivery.usable(Bundle.main.infoDictionary?[key] as? String).map { (name, $0) }
    }
}

/// The three languages, each in its own name.
struct LanguagePicker: View {
    @ObservedObject private var localizer = Localizer.shared
    @Environment(\.language) private var language
    var body: some View {
        Picker(language.strings.language, selection: $localizer.language) {
            ForEach(Language.allCases) { Text($0.name).tag($0) }
        }
        .labelsHidden()
    }
}

/// The looks of the app, named in the current language.
struct ThemePicker: View {
    @ObservedObject private var themes = Themes.shared
    @Environment(\.language) private var language
    var body: some View {
        Picker(language.strings.theme, selection: $themes.theme) {
            Text(language.strings.celadon).tag(Theme.celadon)
            Text(language.strings.asanoha).tag(Theme.asanoha)
        }
        .labelsHidden()
    }
}

private struct Plate: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        let p = Palette.of(theme, scheme)
        content.foregroundStyle(p.ink.ui).padding(.horizontal, 30).padding(.top, 14).padding(.bottom, 28)
            .frame(width: 360, alignment: .leading)
            .background(Ground(palette: p).equatable().ignoresSafeArea())
    }
}

struct SettingsView: View {
    @Environment(\.language) private var language
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(language.strings.language).uiFont(15, .bold)
            LanguagePicker().pickerStyle(.radioGroup)
            Text(language.strings.languageNote).uiFont(12).opacity(0.8)
            Divider().padding(.vertical, 4)
            Text(language.strings.theme).uiFont(15, .bold)
            ThemePicker().pickerStyle(.radioGroup)
            if !Support.pages.isEmpty {
                Divider().padding(.vertical, 4)
                Text(language.strings.support).uiFont(15, .bold)
                HStack { ForEach(Support.pages, id: \.name) { page in Button(page.name) { NSWorkspace.shared.open(page.url) } } }.uiFont(13)
                Text(language.strings.supportNote).uiFont(12).opacity(0.8)
            }
        }
        .modifier(Plate())
    }
}

/// The system's own About panel keeps the language the app was launched in, so this one is ours.
struct AboutView: View {
    @Environment(\.language) private var language
    var body: some View {
        HStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Mac Pulse").uiFont(18, .bold)
                Text(language.strings.version(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")).uiFont(12)
                Text(language.strings.aboutLine).uiFont(12).fixedSize(horizontal: false, vertical: true)
                Text("© 2027 chayanutTh").uiFont(11).padding(.top, 4)
                Text(language.strings.licenceLine).uiFont(11).fixedSize(horizontal: false, vertical: true)
            }
        }
        .modifier(Plate())
    }
}
