// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// Asanoha (麻の葉, hemp leaf): a pink kimono with a dark brown robe and green obi cord; the gauges run from black to orange.
/// The red and white obi check is kept for one meaning only: something is close to its limit.
extension Palette {
    static let asanohaLight = Palette(theme: .asanoha, dark: false,
        boardTop: hex(0xFADFE4), boardBottom: hex(0xF3C8D1), crackle: hex(0xC4607D), ink: hex(0x341A1A), inkSoft: hex(0x6A3741),
        well: hex(0xFFF3F3), wellEdge: hex(0xD097A4), glazeLight: hex(0xE59AAF), glaze: hex(0xB94A6F), glazeDeep: hex(0x54302A),
        ochre: hex(0xCC6B2C), copper: hex(0xB84A1C), vermilion: hex(0xAF1220),
        roles: Roles(trace: hex(0x2E7656), cpu: hex(0xB4501C), compressed: hex(0x6FB890), battery: hex(0x388562),
                     base: hex(0x241614), tip: hex(0xE07C38), cream: hex(0xFFFAF3),
                     robe: hex(0x49291F), robeInk: hex(0xFFEFEA), robeInkSoft: hex(0xEBC3C2)))
    static let asanohaDark = Palette(theme: .asanoha, dark: true,
        boardTop: hex(0x2A1815), boardBottom: hex(0x150B0A), crackle: hex(0xE58BA0), ink: hex(0xFDECEA), inkSoft: hex(0xD9B0B3),
        well: hex(0x1A0E0D), wellEdge: hex(0x6B4340), glazeLight: hex(0xF6B9C6), glaze: hex(0xDB7C97), glazeDeep: hex(0x94604D),
        ochre: hex(0xEB9350), copper: hex(0xF0813A), vermilion: hex(0xF2625A),
        roles: Roles(trace: hex(0x78C29A), cpu: hex(0xF29A55), compressed: hex(0x86CFA6), battery: hex(0x6DB58D),
                     base: hex(0x4A2B23), tip: hex(0xF0A063), cream: hex(0xFFF3E6),
                     robe: hex(0x432720), robeInk: hex(0xFDECEA), robeInkSoft: hex(0xE0BBBB)))
}

enum Asanoha {
    /// The exact figure: equilateral triangles, each joined from its centre to its corners, so that twelve lines
    /// meet in every star and six leaves surround it. Laid out from the middle of the area and drawn straight to
    /// its edges, as lines rather than as a repeated picture, so there is no seam at any size.
    static func lines(in size: CGSize, side a: CGFloat) -> Path {
        var path = Path()
        let h = a * 3.0.squareRoot() / 2, o = CGPoint(x: size.width / 2, y: size.height / 2)
        let rows = Int(ceil(size.height / 2 / h)) + 1, cols = Int(ceil(size.width / 2 / a)) + 1
        for r in -rows...rows {
            let y = o.y + CGFloat(r) * h, shift = r.isMultiple(of: 2) ? 0 : a / 2
            for c in -cols - 1...cols {
                let p = CGPoint(x: o.x + CGFloat(c) * a + shift, y: y), q = CGPoint(x: p.x + a, y: y)
                let down = CGPoint(x: p.x + a / 2, y: y + h), next = CGPoint(x: q.x + a / 2, y: y + h)
                path.addLines([q, p, down, q])                              // the sides; the neighbours bring the rest
                for (centre, corners) in [(CGPoint(x: p.x + a / 2, y: y + h / 3), [p, q, down]),
                                          (CGPoint(x: q.x, y: y + h * 2 / 3), [q, down, next])] {
                    for corner in corners { path.move(to: centre); path.addLine(to: corner) }
                }
            }
        }
        return path
    }
    static func draw(_ ctx: GraphicsContext, _ size: CGSize, _ p: Palette, side: CGFloat) {
        #if SIMULATE
        FileHandle.standardError.write("PATTERN drawn \(Int(size.width))x\(Int(size.height))\n".data(using: .utf8)!)
        #endif
        ctx.stroke(lines(in: size, side: side), with: .color(p.crackle.ui.opacity(p.dark ? 0.17 : 0.24)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round, lineJoin: .round))
    }

    private static var checks: [String: CGImage] = [:]
    /// A band of the obi: squares of red and cream, drawn once for each size.
    static func check(_ size: CGSize, rows: Int, _ p: Palette) -> CGImage? {
        let key = "\(size) \(rows) \(p.dark)"
        if let c = checks[key] { return c }
        if checks.count > 48 { checks = [:] }
        let w = Int(size.width * 2), h = Int(size.height * 2)
        guard w > 0, h > 0, let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let s = CGFloat(h) / CGFloat(rows), cols = max(2, Int((CGFloat(w) / s).rounded())), t = CGFloat(w) / CGFloat(cols)
        g.setFillColor(p.obi.cgColor); g.fill(CGRect(x: 0, y: 0, width: w, height: h))
        g.setFillColor(p.roles.cream.cgColor)
        for r in 0..<rows { for c in 0..<cols where (r + c).isMultiple(of: 2) { g.fill(CGRect(x: CGFloat(c) * t, y: CGFloat(r) * s, width: t, height: s)) } }
        let out = g.makeImage()
        checks[key] = out
        return out
    }
    static func band(_ frame: CGRect, rows: Int, _ p: Palette) -> CALayer {
        let l = CALayer()
        l.frame = frame; l.contents = check(frame.size, rows: rows, p); l.contentsScale = 2; l.magnificationFilter = .nearest
        return l
    }
}

/// The background of the panel and the small windows.
struct Ground: View, Equatable {
    let palette: Palette
    nonisolated static func == (a: Self, b: Self) -> Bool { a.palette == b.palette }
    var body: some View {
        ZStack {
            LinearGradient(colors: [palette.boardTop.ui, palette.boardBottom.ui], startPoint: .top, endPoint: .bottom)
            if palette.theme == .asanoha { Canvas { ctx, size in Asanoha.draw(ctx, size, palette, side: 44) } }
        }
    }
}
