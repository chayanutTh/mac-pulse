// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

// Draws the app icon: a celadon dish with a copper-marked impeller.
import AppKit
func hex(_ v: Int) -> CGColor { CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
let dir = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
func draw(_ px: Int) -> Data {
    let g = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let sq = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    g.saveGState(); g.addPath(sq); g.clip()
    g.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [hex(0x1B4A3F), hex(0x0A201B)] as CFArray, locations: nil)!, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])
    g.restoreGState()
    g.translateBy(x: 512, y: 512)
    g.setLineWidth(30); g.setLineCap(.round)
    g.setStrokeColor(hex(0x31554A)); g.addArc(center: .zero, radius: 338, startAngle: -.pi / 4, endAngle: .pi * 1.25, clockwise: false); g.strokePath()
    g.setStrokeColor(hex(0xE59A62)); g.addArc(center: .zero, radius: 338, startAngle: .pi * 0.35, endAngle: .pi * 1.25, clockwise: false); g.strokePath()
    let R: CGFloat = 282, hub: CGFloat = 92
    func pt(_ r: CGFloat, _ d: CGFloat) -> CGPoint { CGPoint(x: r * cos(d * .pi / 180), y: r * sin(d * .pi / 180)) }
    for i in 0..<9 {
        g.saveGState(); g.rotate(by: CGFloat(i) / 9 * 2 * .pi + 0.2)
        let b = CGMutablePath()
        b.move(to: pt(hub * 0.9, 0)); b.addCurve(to: pt(R, 36), control1: pt(R * 0.55, -2), control2: pt(R * 0.84, 12))
        b.addLine(to: pt(R, 52)); b.addCurve(to: pt(hub * 0.9, 32), control1: pt(R * 0.8, 32), control2: pt(R * 0.55, 22)); b.closeSubpath()
        g.addPath(b); g.clip()
        let c = i == 2 ? [hex(0xC6773F), hex(0xE59A62), hex(0xF2BE92)] : [hex(0x2F7B66), hex(0x6DBBA0), hex(0xC9EEDD)]
        g.drawRadialGradient(CGGradient(colorsSpace: nil, colors: c as CFArray, locations: [0.2, 0.7, 1])!, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: R, options: [])
        g.restoreGState()
    }
    g.setFillColor(hex(0xDDEFE4)); g.fillEllipse(in: CGRect(x: -hub, y: -hub, width: hub * 2, height: hub * 2))
    g.setFillColor(hex(0xAD5526)); g.fillEllipse(in: CGRect(x: -24, y: -24, width: 48, height: 48))
    return NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!
}
for s in [16, 32, 128, 256, 512] {
    try! draw(s).write(to: URL(fileURLWithPath: "\(dir)/icon_\(s)x\(s).png"))
    try! draw(s * 2).write(to: URL(fileURLWithPath: "\(dir)/icon_\(s)x\(s)@2x.png"))
}
