// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

/// The look of the whole app; light and dark exist in each.
enum Theme: String, CaseIterable, Identifiable {
    case celadon, asanoha
    var id: String { rawValue }
}

/// The chosen theme, remembered and applied everywhere at once.
@MainActor final class Themes: ObservableObject {
    static let shared = Themes()
    @Published var theme: Theme { didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme") } }
    private init() { theme = UserDefaults.standard.string(forKey: "theme").flatMap(Theme.init) ?? .celadon }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme.celadon }
extension EnvironmentValues { var theme: Theme { get { self[ThemeKey.self] } set { self[ThemeKey.self] = newValue } } }

/// Celadon (ศิลาดล) glaze over a circuit board: jade ink, glaze greens, copper traces, vermilion for strain.
struct Palette: Equatable {
    /// Parts that share a colour in Celadon but have their own in another theme.
    struct Roles: Equatable { let trace, cpu, compressed, battery, base, tip, cream, robe, robeInk, robeInkSoft: NSColor }
    var theme = Theme.celadon
    let dark: Bool
    let boardTop, boardBottom, crackle: NSColor
    var ink, inkSoft: NSColor
    let well, wellEdge, glazeLight, glaze, glazeDeep, ochre, copper, vermilion: NSColor
    let roles: Roles

    static let light = Palette(dark: false,
        boardTop: hex(0xE3EDE4), boardBottom: hex(0xC9DCD0), crackle: hex(0x5C8674), ink: hex(0x12302A), inkSoft: hex(0x3D5C52),
        well: hex(0xF3F8F2), wellEdge: hex(0x9DBAAC), glazeLight: hex(0x86BFA9), glaze: hex(0x4B957E), glazeDeep: hex(0x22614F),
        ochre: hex(0xC0913A), copper: hex(0xAD5526), vermilion: hex(0xBE3325),
        roles: plain(trace: hex(0xAD5526), glaze: hex(0x4B957E)))
    static let dark = Palette(dark: true,
        boardTop: hex(0x12302A), boardBottom: hex(0x081915), crackle: hex(0x6FA692), ink: hex(0xE9F3EA), inkSoft: hex(0x9CBBAE),
        well: hex(0x0A201B), wellEdge: hex(0x31554A), glazeLight: hex(0xB5E3CF), glaze: hex(0x6DBBA0), glazeDeep: hex(0x2F7B66),
        ochre: hex(0xE6C274), copper: hex(0xE59A62), vermilion: hex(0xF2745C),
        roles: plain(trace: hex(0xE59A62), glaze: hex(0x6DBBA0)))
    /// Celadon has no robe or obi.
    private static func plain(trace: NSColor, glaze: NSColor) -> Roles {
        Roles(trace: trace, cpu: glaze, compressed: trace, battery: glaze, base: .black, tip: glaze, cream: .white, robe: .clear, robeInk: .black, robeInkSoft: .black)
    }

    static func of(_ theme: Theme, dark d: Bool) -> Palette {
        switch theme {
        case .celadon: d ? dark : light
        case .asanoha: d ? asanohaDark : asanohaLight
        }
    }
    static func of(_ theme: Theme, _ scheme: ColorScheme) -> Palette { of(theme, dark: scheme == .dark) }
    /// The same palette for words that sit on the brown robe.
    var onRobe: Palette {
        guard theme == .asanoha else { return self }
        var p = self; p.ink = roles.robeInk; p.inkSoft = roles.robeInkSoft; return p
    }
    /// The red of the obi, deep enough in both appearances for its check to read by lightness alone.
    var obi: NSColor { Self.hex(dark ? 0xC8242C : 0xAF1220) }
    /// Close to the limit. Asanoha then ties the obi check around the gauge, so the warning does not depend on telling its colours apart.
    func strained(_ load: Double) -> Bool { theme == .asanoha && load >= 0.85 }

    static func hex(_ v: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    /// Glaze while comfortable, ochre then copper when busy, vermilion near the limit.
    func heat(_ load: Double) -> NSColor {
        if load < 0.6 { return glaze }
        if load < 0.7 { return glaze.blended(withFraction: (load - 0.6) / 0.1, of: ochre) ?? ochre }
        if load < 0.85 { return ochre.blended(withFraction: (load - 0.7) / 0.15, of: copper) ?? copper }
        return copper.blended(withFraction: min(1, (load - 0.85) / 0.12), of: vermilion) ?? vermilion
    }
    /// Glazed ware shines; cloth hardly does.
    func sheen(_ light: CGFloat) -> CGFloat { theme == .asanoha ? 0.10 : dark ? 0.16 : light }
    /// A processor tube, from the surface down.
    func tube(_ load: Double) -> [CGColor] {
        guard theme == .asanoha else { return glazed(heat(load)) }
        // Black, fading to orange at the end. The orange runs further down as the core gets busier, then turns red.
        let busy = min(1, max(0, (load - 0.5) / 0.35)), tip = load < 0.85 ? roles.tip : obi
        let middle = roles.base.blended(withFraction: 0.18 + 0.72 * busy, of: load < 0.85 ? copper : obi) ?? copper
        return [tip.cgColor, middle.cgColor, roles.base.cgColor]
    }
    /// Glaze runs thin and pale at the top of a fill and pools darker at the bottom.
    func glazed(_ c: NSColor) -> [CGColor] {
        [(c.blended(withFraction: 0.24, of: .white) ?? c).cgColor, c.cgColor, (c.blended(withFraction: 0.30, of: .black) ?? c).cgColor]
    }
}

extension NSColor { var ui: Color { Color(nsColor: self) } }

extension Font {
    static func numeral(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight).width(.condensed).monospacedDigit()
    }
}

enum Fmt {
    static func percent(_ v: Double) -> Int { Int((v * 100).rounded()) }
    static func speed(_ v: Double) -> (String, String) {
        if v < 999.5 * 1e3 { return (String(format: "%.0f", v / 1e3), "KB/s") }
        if v < 99.95 * 1e6 { return (String(format: "%.1f", v / 1e6), "MB/s") }
        if v < 999.5 * 1e6 { return (String(format: "%.0f", v / 1e6), "MB/s") }
        return (String(format: "%.2f", v / 1e9), "GB/s")
    }
    static func speedText(_ v: Double) -> String { let s = speed(v); return s.0 + " " + s.1 }
    static func gib(_ v: Double) -> String { { String(format: $0 < 99.95 ? "%.1f" : "%.0f", $0) }(v / 1_073_741_824) }
    static func whole(_ v: Double, _ l: Language) -> String { Int(v.rounded()).formatted(.number.locale(l.locale)) }
}

/// Fine crackle of celadon glaze: a seamless Voronoi edge tile, computed once per appearance.
enum Crackle {
    private static var cache: [Bool: NSImage] = [:]
    static func tile(_ p: Palette) -> NSImage {
        if let c = cache[p.dark] { return c }
        let n = 768, cells = 9, size = Double(n) / Double(cells)
        var rng = SystemRandomNumberGeneratorSeeded(seed: 7)
        let pts = (0..<cells * cells).map { _ in (Double.random(in: 0.08...0.92, using: &rng), Double.random(in: 0.08...0.92, using: &rng)) }
        var px = [UInt8](repeating: 0, count: n * n * 4)
        let c = p.crackle, rgb = [c.redComponent, c.greenComponent, c.blueComponent], strength = p.dark ? 0.13 : 0.17
        for y in 0..<n {
            for x in 0..<n {
                let u = Double(x) / size, v = Double(y) / size, cx = Int(u), cy = Int(v)
                var f1 = 9.0, f2 = 9.0
                for j in -1...1 { for i in -1...1 {
                    let q = pts[(cy + j + cells) % cells * cells + (cx + i + cells) % cells]
                    let dx = Double(cx + i) + q.0 - u, dy = Double(cy + j) + q.1 - v, d = (dx * dx + dy * dy).squareRoot()
                    if d < f1 { f2 = f1; f1 = d } else if d < f2 { f2 = d }
                } }
                let a = max(0, 1 - (f2 - f1) * size / 2.2) * strength, o = (y * n + x) * 4
                for k in 0..<3 { px[o + k] = UInt8(rgb[k] * a * 255) }
                px[o + 3] = UInt8(a * 255)
            }
        }
        let provider = CGDataProvider(data: Data(px) as CFData)!
        let img = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                          provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        let out = NSImage(cgImage: img, size: NSSize(width: n / 2, height: n / 2))
        cache[p.dark] = out
        return out
    }
    struct SystemRandomNumberGeneratorSeeded: RandomNumberGenerator {
        var seed: UInt64
        mutating func next() -> UInt64 {
            seed &+= 0x9E3779B97F4A7C15
            var z = seed
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }
}
