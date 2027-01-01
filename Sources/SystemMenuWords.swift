// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// macOS adds its own items to our menus (full screen, tiling, Close All) in the language the app was launched in.
/// This relabels them with Apple's own translations, so they follow a live change too. Should a future system
/// keep its wording elsewhere, those items simply stay as macOS wrote them.
@MainActor enum SystemMenuWords {
    private static let tables: [Language: [String: String]] = {
        guard let url = Bundle(for: NSApplication.self).url(forResource: "MenuCommands", withExtension: "loctable"),
              let all = NSDictionary(contentsOf: url) as? [String: Any] else { return [:] }
        return Dictionary(uniqueKeysWithValues: Language.allCases.map { ($0, all[$0.appleTable] as? [String: String] ?? [:]) })
    }()
    /// Title in any of our languages → Apple's key. A key that equals its English title wins over look-alikes.
    private static let keys: [String: String] = {
        var out: [String: String] = [:]
        for table in tables.values { for (key, title) in table where out[title] == nil || tables[.en]?[key] == key { out[title] = key } }
        return out
    }()

    static func title(_ key: String, in language: Language) -> String { tables[language]?[key] ?? key }
    /// `ours`: titles we wrote ourselves, which keep our wording.
    static func relabel(_ menu: NSMenu, in language: Language, except ours: Set<String>) {
        for item in menu.items where !ours.contains(item.title) {
            if let key = keys[item.title], let title = tables[language]?[key], title != item.title { item.title = title }
            if let sub = item.submenu { relabel(sub, in: language, except: []) }
        }
    }
}
