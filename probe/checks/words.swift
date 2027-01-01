// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

// Every word in every language: present, in the right script, drawable in its font, and really translated.
import SwiftUI

@main struct Checks {
    static func main() {
        var bad = 0
        func fail(_ s: String) { print("FAIL", s); bad += 1 }
        /// All texts of a table by name. Phrases with arguments are called with sample values.
        func texts(_ t: Strings) -> [String: String] {
            var out: [String: String] = [:]
            func add(_ n: String, _ more: String, _ s: String) { out["\(n) \(more)"] = s }
            func one(_ n: String, _ s: String) { out[n] = s }
            for n in [1, 2] {
                add("fans", "\(n)", t.fans(n)); add("average", "\(n)", t.average(n)); add("gpuCount", "\(n)", t.gpuCount(n)); add("cycles", "\(n)", t.cycles(n)); add("spokenPercent", "\(n)", t.spokenPercent(n))
            }
            for k in [Machine.CoreKind.fastest, .performance, .efficiency, .plain, .threads(cores: 8), .other("X")] { add("cores", "\(k)", t.cores(k, 4)) }
            for (n, d, h) in [("days", 2, 3), ("day", 1, 3), ("hours", 0, 3), ("minutes", 0, 0)] { add("duration", n, t.duration(d, h, 4)) }
            for u in ["KB/s", "MB/s", "GB/s"] { add("spokenSpeed", u, t.spokenSpeed("7", u)) }
            for s in Report.Sensor.allCases { add("sensor", "\(s)", t.sensor(s)) }
            one("uptime", t.uptime("7")); one("fanMax", t.fanMax("7")); one("memoryUsed", t.memoryUsed("7", "8")); one("swap", t.swap("7", "8")); one("diskFree", t.diskFree("7", "8"))
            one("diskFreeShort", t.diskFreeShort("7")); one("graphTop", t.graphTop("7")); one("chargingUntilFull", t.chargingUntilFull("7")); one("timeLeft", t.timeLeft("7"))
            one("spokenRPM", t.spokenRPM("7")); one("spokenDiskUsed", t.spokenDiskUsed("7")); one("version", t.version("7")); one("tooLong", t.tooLong("7", "8"))
            let called = Set(out.keys.map { $0.split(separator: " ")[0] })
            for (name, v) in Mirror(reflecting: t).children {
                if Mirror(reflecting: v).subjectType == String.self { out[name!] = (v as! String) } else if !called.contains(Substring(name!)) { fail("\(name!) is not covered by this check") }
            }
            return out
        }
        let all = Dictionary(uniqueKeysWithValues: Language.allCases.map { ($0, texts($0.strings)) }), en = all[.en]!
        // Terms that are normally written the same way
        let same: Set<String> = ["rpm", "sensor cpu", "sensor gpu"]
        for l in Language.allCases {
            let t = all[l]!
            if Set(t.keys) != Set(en.keys) { fail("\(l) differs in keys: \(Set(t.keys).symmetricDifference(en.keys))") }
            for (k, s) in t.sorted(by: { $0.key < $1.key }) {
                if s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { fail("\(l) \(k) is empty") }
                let thai = s.unicodeScalars.contains { (0x0E00...0x0E7F).contains($0.value) }, han = s.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
                if l != .th && thai || l != .zhHans && han { fail("\(l) \(k) has another language's script: \(s)") }
                if l != .en, s == en[k], !same.contains(k), !(l == .zhHans && k == "appMemory") { fail("\(l) \(k) is still English: \(s)") }
                if s.contains("  ") && !["swap", "gpuCount 1", "gpuCount 2"].contains(k) { fail("\(l) \(k) has a double space") }
                for w in [Font.Weight.medium, .semibold, .bold] {
                    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: l.font(13, w)]))
                    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
                        let f = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
                        if (CTFontCopyPostScriptName(f) as String).contains("LastResort") { fail("\(l) \(k) has a character without a glyph") }
                    }
                }
            }
            let face = l.font(13).fontName; print("\(l.rawValue): \(t.count) texts, face \(face)")
            if l == .th && !face.hasPrefix("SukhumvitSet") || l == .zhHans && !face.hasPrefix("PingFangSC") { fail("\(l) lacks its font") }
        }
        print(bad == 0 ? "ok" : "\(bad) problems"); exit(bad == 0 ? 0 : 1)
    }
}
