// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import QuartzCore
import SwiftUI

// Everything that moves is a Core Animation layer: the app commits targets once a second and
// the system compositor draws the in-between frames, so motion costs this process almost nothing.

/// Every animation asks for the same even cadence; 60 divides 60, 120 and 180 Hz displays exactly.
let evenCadence = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)

/// How levels follow readings. Each new reading adds its own soft step on top of those still under way,
/// and a step lasts longer than the gap between samples, so a level keeps flowing instead of stopping every second.
final class Glide: NSObject, CALayerDelegate {
    static let shared = Glide()
    static let duration = 1.8
    private static let soft = CAMediaTimingFunction(name: .easeInEaseOut)

    private final class Step: NSObject, CAAction {
        let old: Any?
        init(_ old: Any?) { self.old = old }
        func run(forKey key: String, object: Any, arguments: [AnyHashable: Any]?) {
            guard let layer = object as? CALayer else { return }
            let a = CABasicAnimation(keyPath: key)
            switch (old, layer.value(forKey: key)) {
            case let (o as NSNumber, n as NSNumber):
                a.fromValue = o.doubleValue - n.doubleValue; a.toValue = 0.0
            case let (o as NSValue, n as NSValue) where key == "position":
                a.fromValue = NSValue(point: NSPoint(x: o.pointValue.x - n.pointValue.x, y: o.pointValue.y - n.pointValue.y)); a.toValue = NSValue(point: .zero)
            case let (o as NSValue, n as NSValue) where key == "bounds":
                let r = o.rectValue, q = n.rectValue
                a.fromValue = NSValue(rect: NSRect(x: 0, y: 0, width: r.width - q.width, height: r.height - q.height)); a.toValue = NSValue(rect: .zero)
            default: return
            }
            a.isAdditive = true
            a.duration = Glide.duration; a.timingFunction = Glide.soft; a.preferredFrameRateRange = evenCadence
            layer.add(a, forKey: nil)
        }
    }
    func action(for layer: CALayer, forKey event: String) -> CAAction? {
        switch event {
        case "position", "bounds", "opacity", "strokeEnd": return Step(layer.value(forKey: event))
        case "backgroundColor", "colors", "locations":                   // colours cannot be added up; a steady cross-fade
            let a = CABasicAnimation(keyPath: event)
            a.fromValue = (layer.presentation() ?? layer).value(forKey: event)
            a.duration = 1; a.timingFunction = CAMediaTimingFunction(name: .linear); a.preferredFrameRateRange = evenCadence
            return a
        default: return NSNull()
        }
    }
}

@MainActor class VizView: NSView {
    static var awake = true                 // window on screen
    static var reduceMotion = false
    static var moving: Bool { awake && !reduceMotion }
    static let motionChanged = Notification.Name("VizMotionChanged")

    var pal = Palette.light { didSet { if pal != oldValue, builtSize != .zero { rebuild(); refresh() } } }
    private var builtSize = CGSize.zero

    override var isFlipped: Bool { true }
    required override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        NotificationCenter.default.addObserver(self, selector: #selector(motionDidChange), name: Self.motionChanged, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func motionDidChange() { refresh() }

    override func layout() {
        super.layout()
        guard bounds.size != builtSize, bounds.width > 1, bounds.height > 1 else { return }
        builtSize = bounds.size
        rebuild(); refresh()
    }
    func rebuild() {}                       // create layers for this size and palette
    func apply(animated: Bool) {}           // push current values into layers
    final func refresh() { guard builtSize != .zero else { return }; still { apply(animated: false) } }
    final func update() {
        guard builtSize != .zero else { return }
        if Self.moving {
            // Never set a timing function on this transaction: it would override the curve of every
            // animation added below, including the constant-speed loops, and make them pulse.
            if let layer, layer.sublayers?.last?.delegate == nil { adopt(layer) }
            apply(animated: true)
        } else { refresh() }
    }
    final func still(_ body: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); body(); CATransaction.commit() }
    /// Hands every layer below to `Glide`; called after each rebuild.
    private func adopt(_ l: CALayer) { for s in l.sublayers ?? [] { s.delegate = Glide.shared; adopt(s) } }
    final func clear() { layer?.sublayers?.forEach { $0.removeFromSuperlayer() } }
    final func shape(_ parent: CALayer? = nil) -> CAShapeLayer {
        let l = CAShapeLayer(); l.contentsScale = 2; l.fillColor = nil; (parent ?? layer)?.addSublayer(l); return l
    }
}

/// The one rule for all motion: a reading becomes an intensity 0…1, and speed is proportional to intensity.
/// Nothing moves without a reading behind it, and zero load is stillness.
enum Tempo {
    static let beadSpeed = 130.0            // points per second at full intensity
    static let ease = 1.2                   // every speed change is spread over this long: just past the next sample
    static func load(_ v: Double?) -> Double { let v = v ?? 0; return v < 0.005 ? 0 : min(1, v) }
    /// Throughput spans six orders of magnitude, so its intensity is logarithmic: 1 KB/s → 0, 1 GB/s → 1
    /// (memory, which moves far more, reaches 1 at 10 GB/s).
    static func bytes(_ v: Double?, decades: Double = 6) -> Double { let v = v ?? 0; return v < 1000 ? 0 : min(1, 0.04 + 0.96 * log10(v / 1000) / decades) }
}

/// Endless motion at a speed that changes without jumps: position is tracked analytically, and a new
/// speed is reached by constant acceleration (a parabola, which a cubic timing curve reproduces exactly).
@MainActor final class Drift {
    private let layers: [CALayer], keyPath: String, span: Double
    private var phase = 0.0, v0 = 0.0, v1 = 0.0, start = 0.0
    private var paused = true               // coming back from a pause, motion is already at speed
    init(_ layers: [CALayer], _ keyPath: String, span: Double) { self.layers = layers; self.keyPath = keyPath; self.span = span }

    private func state(_ now: Double) -> (phase: Double, velocity: Double) {
        let t = now - start, T = Tempo.ease
        if t >= T { return (phase + (v0 + v1) / 2 * T + v1 * (t - T), v1) }
        return (phase + v0 * t + (v1 - v0) * t * t / (2 * T), v0 + (v1 - v0) * t / T)
    }
    func set(velocity target: Double, moving: Bool) {
        let target = moving ? target : 0
        if moving, abs(target - v1) <= v1 * 0.01 { return }
        if !moving, paused { return }
        let now = CACurrentMediaTime(), s = state(now)
        phase = s.phase.truncatingRemainder(dividingBy: span); start = now
        v0 = moving ? (paused ? target : s.velocity) : 0; v1 = target
        paused = !moving
        let T = Tempo.ease, mid = phase + (v0 + v1) / 2 * T
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for l in layers {
            l.removeAnimation(forKey: "ramp"); l.removeAnimation(forKey: "cruise")
            l.setValue(mid.truncatingRemainder(dividingBy: span), forKeyPath: keyPath)
            guard v0 + v1 > 0 else { continue }
            let q = v0 / (v0 + v1)
            let ramp = CABasicAnimation(keyPath: keyPath)
            ramp.fromValue = phase; ramp.toValue = mid; ramp.duration = T
            ramp.timingFunction = CAMediaTimingFunction(controlPoints: 1 / 3, Float(2 * q / 3), 2 / 3, Float(2 * q / 3 + 1 / 3))
            add(ramp, "ramp", to: l, at: now)
            guard v1 > 0 else { continue }
            let from = mid.truncatingRemainder(dividingBy: span)
            let cruise = CABasicAnimation(keyPath: keyPath)
            cruise.fromValue = from; cruise.toValue = from + span; cruise.duration = span / v1; cruise.repeatCount = .infinity
            cruise.timingFunction = CAMediaTimingFunction(name: .linear)
            add(cruise, "cruise", to: l, at: now + T)
        }
        CATransaction.commit()
    }
    private func add(_ a: CAAnimation, _ key: String, to l: CALayer, at t: Double) {
        a.beginTime = l.convertTime(t, from: nil)
        a.preferredFrameRateRange = evenCadence
        l.add(a, forKey: key)
    }
}

/// Pulses running along a polyline: the shared motif for every kind of load.
@MainActor final class Beads {
    static let spacing: CGFloat = 44
    private let host = CALayer(), drift: Drift
    /// `rank` 0 is the main track; higher ranks only light up as intensity climbs.
    private let rank: Int
    init(_ parent: CALayer, path pts: [CGPoint], color: NSColor, rank: Int = 0, width: CGFloat = 5) {
        self.rank = rank
        parent.addSublayer(host)
        host.opacity = 0; host.allowsGroupOpacity = false
        var strips: [CALayer] = [], run: CGFloat = rank == 0 ? 0 : Self.spacing / 2
        let lead = Self.spacing * 2 + Tempo.beadSpeed * Tempo.ease
        for (a, b) in zip(pts, pts.dropFirst()) {
            let len = hypot(b.x - a.x, b.y - a.y)
            guard len > 0.5 else { continue }
            let clip = CALayer()
            clip.anchorPoint = CGPoint(x: 0, y: 0.5)
            clip.bounds = CGRect(x: 0, y: 0, width: len, height: width); clip.position = a
            clip.transform = CATransform3DMakeRotation(atan2(b.y - a.y, b.x - a.x), 0, 0, 1)
            clip.masksToBounds = true
            let strip = CALayer(), shift = run.truncatingRemainder(dividingBy: Self.spacing)
            let w = ceil((len + lead) / Self.spacing + 2) * Self.spacing
            strip.frame = CGRect(x: -lead - shift, y: 0, width: w, height: width)
            strip.contents = Self.pattern(width: w, height: width, offset: lead, color); strip.contentsScale = 2
            clip.addSublayer(strip); host.addSublayer(clip); strips.append(strip)
            run += len
        }
        drift = Drift(strips, "transform.translation.x", span: Self.spacing)
    }
    func drive(_ intensity: Double) {
        let shown = rank == 0 ? (intensity > 0 ? 0.55 + 0.45 * intensity : 0) : min(0.75, max(0, (intensity - 0.3) / 0.6))
        if host.opacity != Float(shown) { host.opacity = Float(shown) }
        drift.set(velocity: intensity * Tempo.beadSpeed, moving: VizView.moving)
    }
    private static func pattern(width: CGFloat, height: CGFloat, offset: CGFloat, _ c: NSColor) -> CGImage? {
        guard let g = CGContext(data: nil, width: Int(width * 2), height: Int(height * 2), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        g.scaleBy(x: 2, y: 2)
        let grad = CGGradient(colorsSpace: nil, colors: [c.withAlphaComponent(0).cgColor, c.cgColor, c.cgColor] as CFArray, locations: [0, 0.7, 1])!
        var x = offset.truncatingRemainder(dividingBy: spacing) - spacing
        while x < width {
            g.saveGState()
            g.addPath(CGPath(roundedRect: CGRect(x: x, y: 0, width: 17, height: height), cornerWidth: height / 2, cornerHeight: height / 2, transform: nil)); g.clip()
            g.drawLinearGradient(grad, start: CGPoint(x: x, y: 0), end: CGPoint(x: x + 17, y: 0), options: [])
            g.restoreGState()
            x += spacing
        }
        return g.makeImage()
    }
}

/// Pulses on the board's copper traces, each route carrying one reading.
final class TraceView: VizView {
    struct Route: Equatable { var tracks: [[CGPoint]] }     // tracks[0] is the main one
    var routes: [Route] = [] { didSet { if routes != oldValue { stale = true } } }
    var intensities: [Double] = []
    private var stale = true, beads: [[Beads]] = []
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func rebuild() {
        clear(); stale = false
        guard let layer else { return }
        beads = routes.map { r in r.tracks.enumerated().map { Beads(layer, path: $1, color: pal.roles.trace, rank: $0, width: $0 == 0 ? 3.5 : 2) } }
    }
    override func apply(animated: Bool) {
        if stale { still { rebuild() } }
        for (route, i) in zip(beads, intensities) { route.forEach { $0.drive(i) } }
    }
}

// MARK: Figures — a counter whose digits roll to the new reading

final class CounterView: VizView {
    var value = 0, size: CGFloat = 40
    private var columns: [(strip: CALayer, index: Int)] = []
    private var built: (CGFloat, Int) = (0, 0)
    private static var cache: [String: (CGImage, CGFloat, CGFloat)] = [:]

    static func font(_ size: CGFloat) -> NSFont { .systemFont(ofSize: size, weight: .semibold, width: .condensed) }
    static func cell(_ size: CGFloat) -> CGFloat { ceil(("0" as NSString).size(withAttributes: [.font: font(size)]).width) }
    static func digits(_ v: Int) -> [Int] { String(max(0, v)).compactMap(\.wholeNumberValue) }

    /// Digits 0–9 three times over, so that 9 → 0 rolls on by one step instead of back by nine.
    private static func strip(_ size: CGFloat, _ p: Palette) -> (CGImage, CGFloat, CGFloat) {
        let key = "\(size) \(p.theme) \(p.dark)"
        if let c = cache[key] { return c }
        if cache.count > 24 { cache = [:] }                 // live resizing leaves old sizes behind
        let f = font(size), w = cell(size), pitch = ceil(f.capHeight * 1.28), h = pitch * 30
        let g = CGContext(data: nil, width: Int(w * 2), height: Int(h * 2), bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.scaleBy(x: 2, y: 2)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: false)
        for i in 0..<30 {
            let t = NSAttributedString(string: "\(i % 10)", attributes: [.font: f, .foregroundColor: p.ink])
            let baseline = h - CGFloat(i + 1) * pitch + (pitch - f.capHeight) / 2
            t.draw(at: NSPoint(x: (w - t.size().width) / 2, y: baseline + f.descender))
        }
        NSGraphicsContext.restoreGraphicsState()
        let out = (g.makeImage()!, w, pitch)
        cache[key] = out
        return out
    }
    override func rebuild() {
        clear(); columns = []
        let (image, w, pitch) = Self.strip(size, pal), d = Self.digits(value)
        built = (size, d.count)
        layer?.masksToBounds = true
        let edge = CAGradientLayer()                        // digits soften as they roll past the edge
        edge.frame = CGRect(x: 0, y: 0, width: w * CGFloat(d.count), height: pitch)
        edge.colors = [0, 1, 1, 0].map { NSColor.black.withAlphaComponent($0).cgColor }; edge.locations = [0, 0.11, 0.89, 1]
        layer?.mask = edge
        for (i, n) in d.enumerated() {
            let s = CALayer()
            s.anchorPoint = .zero; s.bounds = CGRect(x: 0, y: 0, width: w, height: pitch * 30)
            s.contents = image; s.contentsScale = 2
            s.position = CGPoint(x: CGFloat(i) * w, y: -CGFloat(n + 10) * pitch)
            layer?.addSublayer(s); columns.append((s, n + 10))
        }
    }
    override func apply(animated: Bool) {
        let d = Self.digits(value)
        if built != (size, d.count) { still { rebuild() }; return }
        let pitch = bounds.height
        for (i, n) in d.enumerated() {
            let old = columns[i].index % 10
            var step = n - old
            if step == 0 { continue }
            if step > 5 { step -= 10 } else if step < -5 { step += 10 }
            let s = columns[i].strip, x = s.position.x
            columns[i].index = old + 10 + step
            let end = CGPoint(x: x, y: -CGFloat(old + 10 + step) * pitch)
            s.removeAllAnimations()
            still { s.position = end }
            guard animated else { continue }
            let roll = CABasicAnimation(keyPath: "position.y")
            roll.fromValue = -CGFloat(old + 10) * pitch; roll.toValue = end.y; roll.duration = 0.6
            roll.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); roll.preferredFrameRateRange = evenCadence
            s.add(roll, forKey: "roll")
        }
    }
}

// MARK: CPU cores — one glazed tube each, grouped the way the chip groups them, wider for the fastest

final class CoresView: VizView {
    var cores: [CoreLoad] = [], groups: [Machine.CoreGroup] = [], language = Language.en
    private var tubes: [(fill: CAGradientLayer, obi: CALayer?, label: CATextLayer?, height: CGFloat)] = []
    private var captions: [CATextLayer] = [], captionRoom: [CGFloat] = []
    private var built: [Int] = []
    private var captionLanguage: Language?

    override func rebuild() {
        clear(); tubes = []; captions = []; captionRoom = []; captionLanguage = nil; built = cores.map(\.group)
        guard !cores.isEmpty, bounds.width > 1 else { return }
        let ids = Set(built).sorted(), counts = ids.map { id in built.filter { $0 == id }.count }
        // Side by side while the tubes stay wide enough to tell apart; otherwise each group gets its own rows.
        let weights = ids.indices.map { $0 == 0 && ids.count > 1 ? 1.55 : 1.0 }
        let gap = max(4, min(9, bounds.width * 0.013)), split = gap * 2.4
        let units = zip(counts, weights).reduce(0) { $0 + CGFloat($1.0) * $1.1 }
        let unit = (bounds.width - gap * CGFloat(cores.count - 1) - split * CGFloat(ids.count - 1)) / units
        var start = 0
        if unit >= 13 {
            let u = min(unit, 64)
            var x: CGFloat = 0
            for (i, n) in counts.enumerated() {
                let w = u * weights[i], width = CGFloat(n) * (w + gap) - gap
                row(start..<start + n, x: x, y: 0, tube: w, gap: gap, height: bounds.height - 37)
                caption(i, x: x + width / 2, y: bounds.height - 18, room: width + split, centred: true)
                x += width + gap + split; start += n
            }
            return
        }
        let perRow = max(1, Int((bounds.width + 3) / 11)), rows = counts.map { ($0 + perRow - 1) / perRow }
        let blockGap: CGFloat = 7, tight: CGFloat = 4
        let free = bounds.height - CGFloat(ids.count) * 18 - blockGap * CGFloat(ids.count - 1) - CGFloat(rows.reduce(0) { $0 + $1 - 1 }) * tight
        let h = max(6, free / CGFloat(rows.reduce(0, +)))
        let widest = zip(counts, rows).map { ($0 + $1 - 1) / $1 }.max() ?? 1, pitch = (bounds.width + 3) / CGFloat(widest)
        var y: CGFloat = 0
        for (i, n) in counts.enumerated() {
            let per = (n + rows[i] - 1) / rows[i]
            for r in 0..<rows[i] {
                let lo = start + r * per, hi = min(start + n, lo + per)
                row(lo..<hi, x: 0, y: y, tube: min(pitch * 1.5, (bounds.width + 3) / CGFloat(per), 40) - 3, gap: 3, height: h, labelled: false)
                y += h + (r < rows[i] - 1 ? tight : 0)
            }
            caption(i, x: 0, y: y + 1, room: bounds.width, centred: false)
            y += 18 + blockGap; start += n
        }
    }
    private func row(_ range: Range<Int>, x: CGFloat, y: CGFloat, tube w: CGFloat, gap: CGFloat, height h: CGFloat, labelled: Bool = true) {
        for (k, _) in range.enumerated() {
            let left = x + CGFloat(k) * (w + gap), well = CALayer()
            well.frame = CGRect(x: left, y: y, width: w, height: h)
            well.cornerRadius = min(w * 0.32, 12); well.masksToBounds = true
            well.backgroundColor = pal.well.cgColor; well.borderColor = pal.wellEdge.cgColor; well.borderWidth = 1
            let fill = CAGradientLayer()
            fill.anchorPoint = .zero
            fill.bounds = CGRect(x: 0, y: 0, width: w, height: h)
            fill.position = CGPoint(x: 0, y: h)
            well.addSublayer(fill)
            var obi: CALayer?
            if pal.theme == .asanoha {
                let side = w / (w < 16 ? 2 : 4)
                let band = Asanoha.band(CGRect(x: 0, y: side, width: w, height: side * 4), rows: 4, pal)
                band.opacity = 0; fill.addSublayer(band); obi = band
            }
            // the sheen of glaze on a rounded surface
            let sheen = CAGradientLayer(), white = NSColor.white
            sheen.frame = well.bounds; sheen.startPoint = CGPoint(x: 0, y: 0.5); sheen.endPoint = CGPoint(x: 1, y: 0.5)
            sheen.colors = [white.withAlphaComponent(0), white.withAlphaComponent(pal.sheen(0.42)), white.withAlphaComponent(0), NSColor.black.withAlphaComponent(0.10)].map(\.cgColor)
            sheen.locations = [0.06, 0.24, 0.46, 1]
            well.addSublayer(sheen)
            layer?.addSublayer(well)
            var label: CATextLayer?
            if labelled, w + gap >= 20 {                    // room for "100"
                let t = CATextLayer()
                t.contentsScale = 2; t.alignmentMode = .center; t.fontSize = 11
                t.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
                t.foregroundColor = pal.inkSoft.cgColor
                t.frame = CGRect(x: left - 6, y: y + h + 3, width: w + 12, height: 14)
                layer?.addSublayer(t); label = t
            }
            tubes.append((fill, obi, label, h))
        }
    }
    private func caption(_ i: Int, x: CGFloat, y: CGFloat, room: CGFloat, centred: Bool) {
        let t = CATextLayer()
        t.contentsScale = 2; t.alignmentMode = centred ? .center : .left
        t.fontSize = 11.5; t.foregroundColor = pal.inkSoft.cgColor
        t.frame = CGRect(x: centred ? x - 110 : x, y: y, width: centred ? 220 : bounds.width, height: 18)
        layer?.addSublayer(t); captions.append(t); captionRoom.append(room)
    }
    override func apply(animated: Bool) {
        if cores.map(\.group) != built { rebuild() }
        for (tube, c) in zip(tubes, cores) {
            tube.fill.position = CGPoint(x: 0, y: tube.height * (1 - c.load))
            tube.fill.colors = pal.tube(c.load)
            if let obi = tube.obi {
                // the fade is as long as the fill, so that a short tube is black with an orange end too
                tube.fill.locations = [0, NSNumber(value: c.load * 0.42), NSNumber(value: max(0.01, c.load * 0.92))]
                let on: Float = pal.strained(c.load) ? 1 : 0; if obi.opacity != on { obi.opacity = on }
            }
            if let label = tube.label { still { label.string = "\(Fmt.percent(c.load))" } }
        }
        let words = language.strings
        if captionLanguage != language {            // only the captions change; the tubes carry on undisturbed
            captionLanguage = language
            for (i, t) in captions.enumerated() where i < groups.count {
                let longest = (words.cores(groups[i].kind, groups[i].count) + "  " + words.average(100)) as NSString
                func width(_ f: NSFont) -> CGFloat { longest.size(withAttributes: [.font: f]).width }
                let normal = language.font(11.5), font = width(normal) <= captionRoom[i] ? normal : language.font(11.5, tight: true)
                #if SIMULATE
                if width(font) > captionRoom[i] { FileHandle.standardError.write("FIT \(language.rawValue) CAPTION \(Int(width(font)))/\(Int(captionRoom[i])) \(longest)\n".data(using: .utf8)!) }
                #endif
                still { t.font = font }
            }
        }
        for (i, t) in captions.enumerated() where i < groups.count {
            let part = cores.filter { $0.group == i }, mean = part.map(\.load).reduce(0, +) / Double(max(1, part.count))
            still { t.string = words.cores(groups[i].kind, groups[i].count) + "  " + words.average(Fmt.percent(mean)) }
        }
    }
}

// MARK: GPU — one hundred tiles in ten blocks of ten: one tile is one percent of that GPU

final class TilesView: VizView {
    var value: Double?
    private var tiles: [CALayer] = []
    override func rebuild() {
        clear(); tiles = []
        let rows = bounds.height >= 20 ? 5 : bounds.height >= 9 ? 2 : 1, colsPerBlock = 10 / rows
        let gap: CGFloat = bounds.height >= 44 ? 2.5 : 1.5, blockGap = gap * 2.8
        let w = (bounds.width - blockGap * 9 - gap * CGFloat(10 * (colsPerBlock - 1))) / CGFloat(10 * colsPerBlock)
        let h = (bounds.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
        for i in 0..<100 {                  // block by block, so the whole strip fills as one gauge
            let block = i / 10, k = i % 10, col = k / rows, row = k % rows
            let x = CGFloat(block) * (CGFloat(colsPerBlock) * (w + gap) - gap + blockGap) + CGFloat(col) * (w + gap)
            let frame = CGRect(x: x, y: bounds.height - CGFloat(row + 1) * (h + gap) + gap, width: w, height: h)
            let base = CALayer(), lit = CALayer()
            base.frame = frame; base.cornerRadius = min(w, h) * (pal.theme == .asanoha ? 0.08 : 0.24)
            base.backgroundColor = pal.well.cgColor; base.borderColor = pal.wellEdge.withAlphaComponent(0.7).cgColor; base.borderWidth = 0.75
            lit.frame = frame; lit.cornerRadius = base.cornerRadius; lit.opacity = 0
            layer?.addSublayer(base); layer?.addSublayer(lit); tiles.append(lit)
        }
    }
    override func apply(animated: Bool) {
        let n = Fmt.percent(value ?? 0), color = pal.heat(value ?? 0)
        if pal.strained(value ?? 0) { return check(n) }
        for (i, t) in tiles.enumerated() {
            let on: Float = i < n ? 1 : 0
            if t.opacity != on { t.opacity = on }
            if t.borderWidth != 0 { t.borderWidth = 0 }
            if i < n { t.backgroundColor = (color.blended(withFraction: Double(i * 37 % 11) / 45, of: .white) ?? color).cgColor }
        }
    }
    /// The whole strip becomes the red and white of the obi. Every tile still counts as one percent.
    private func check(_ n: Int) {
        let rows = bounds.height >= 20 ? 5 : bounds.height >= 9 ? 2 : 1, perBlock = 10 / rows
        for (i, t) in tiles.enumerated() {
            let on: Float = i < n ? 1 : 0, red = (i / 10 * perBlock + i % 10 / rows + i % 10 % rows).isMultiple(of: 2)
            if t.opacity != on { t.opacity = on }
            guard i < n else { continue }
            t.backgroundColor = (red ? pal.obi : pal.roles.cream).cgColor; t.borderColor = pal.obi.cgColor; t.borderWidth = 1
        }
    }
}

// MARK: Memory, disk, battery — cells filled in order by coloured segments

final class CellsView: VizView {
    var cols = 8, rows = 1
    var segments: [(fraction: Double, color: NSColor)] = []
    /// Close to the limit: a band of the obi check lies over the filled part.
    var strained = false
    private var cells: [[CALayer]] = [], obi: [CALayer] = []
    override func rebuild() {
        clear(); cells = []; obi = []
        let gap: CGFloat = cols * rows == 1 ? 0 : 5
        let w = (bounds.width - gap * CGFloat(cols - 1)) / CGFloat(cols), h = (bounds.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
        for i in 0..<cols * rows {
            let c = CALayer()
            c.frame = CGRect(x: CGFloat(i % cols) * (w + gap), y: CGFloat(i / cols) * (h + gap), width: w, height: h)
            c.cornerRadius = min(7, h * 0.3); c.masksToBounds = true
            c.backgroundColor = pal.well.cgColor; c.borderColor = pal.wellEdge.cgColor; c.borderWidth = 1
            layer?.addSublayer(c)
            cells.append((0..<3).map { _ in
                let s = CALayer(); s.anchorPoint = .zero; s.bounds = CGRect(x: 0, y: 0, width: 0, height: h); c.addSublayer(s); return s
            })
            if pal.theme == .asanoha {
                let tall = h < 14 ? h : (h * 0.44).rounded(), clip = CALayer()
                clip.anchorPoint = .zero; clip.bounds = CGRect(x: 0, y: 0, width: 0, height: h); clip.masksToBounds = true; clip.opacity = 0
                clip.addSublayer(Asanoha.band(CGRect(x: 0, y: (h - tall) / 2, width: w, height: tall), rows: 2, pal))
                c.addSublayer(clip); obi.append(clip)
            }
            let sheen = CAGradientLayer(), white = NSColor.white
            sheen.frame = c.bounds
            sheen.colors = [white.withAlphaComponent(0), white.withAlphaComponent(pal.sheen(0.30)), white.withAlphaComponent(0), NSColor.black.withAlphaComponent(0.12)].map(\.cgColor)
            sheen.locations = [0.04, 0.22, 0.46, 1]
            c.addSublayer(sheen)
        }
    }
    override func apply(animated: Bool) {
        let n = Double(cells.count)
        for (i, parts) in cells.enumerated() {
            guard let w = parts[0].superlayer?.bounds.width, let h = parts[0].superlayer?.bounds.height else { continue }
            var start = 0.0
            for (k, part) in parts.enumerated() {
                let f = k < segments.count ? segments[k].fraction : 0
                let lo = min(1, max(0, start * n - Double(i))), hi = min(1, max(0, (start + f) * n - Double(i)))
                part.position = CGPoint(x: w * lo, y: 0)
                part.bounds = CGRect(x: 0, y: 0, width: w * (hi - lo), height: h)
                if k < segments.count { part.backgroundColor = segments[k].color.cgColor }
                start += f
            }
            if i < obi.count {
                let on: Float = strained ? 1 : 0
                if obi[i].opacity != on { obi[i].opacity = on }
                obi[i].bounds = CGRect(x: 0, y: 0, width: w * min(1, max(0, start * n - Double(i))), height: h)
            }
        }
    }
}

// MARK: Fan — impeller inside a graduated shroud

final class FanView: VizView {
    var fan: FanReading?
    private var rotor: CALayer?, lit: CAShapeLayer?, drift: Drift?

    override func rebuild() {
        clear()
        let d = min(bounds.width, bounds.height), c = CGPoint(x: bounds.midX, y: bounds.midY), r = d / 2 - 7
        // 270° scale, 0 at lower left, the hardware maximum at lower right
        let arc = CGMutablePath()
        arc.addArc(center: c, radius: r, startAngle: .pi * 0.75, endAngle: .pi * 2.25, clockwise: false)
        let step = r * .pi * 1.5 / 60
        let track = shape(), lit = shape()
        for l in [track, lit] { l.path = arc; l.lineWidth = d * 0.05; l.lineDashPattern = [2.2, NSNumber(value: step - 2.2 - 0.036)] }
        track.strokeColor = pal.wellEdge.cgColor; lit.strokeColor = pal.roles.trace.cgColor; lit.strokeEnd = 0
        self.lit = lit
        let plate = CALayer(), pr = r - d * 0.065
        plate.frame = CGRect(x: c.x - pr, y: c.y - pr, width: pr * 2, height: pr * 2)
        plate.cornerRadius = pr; plate.backgroundColor = pal.well.cgColor; plate.borderColor = pal.wellEdge.cgColor; plate.borderWidth = 1
        layer?.addSublayer(plate)
        let rotor = CALayer(), rr = pr - 5
        rotor.frame = CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)
        rotor.contents = Self.impeller(diameter: rr * 2, pal); rotor.contentsScale = 2
        layer?.addSublayer(rotor)
        self.rotor = rotor
        drift = Drift([rotor], "transform.rotation.z", span: .pi * 2)
    }
    override func apply(animated: Bool) {
        lit?.strokeEnd = fan?.fraction ?? 0
        lit?.strokeColor = pal.roles.trace.cgColor
        rotor?.opacity = fan == nil ? 0.35 : 1
        // Real speed would only blur, so the drawing turns 60 times slower — still exactly proportional.
        drift?.set(velocity: (fan?.rpm ?? 0) / 60 / 60 * 2 * .pi, moving: Self.moving)
    }

    /// Drawn once to a bitmap so that spinning is a pure compositor transform.
    private static func impeller(diameter d: CGFloat, _ p: Palette) -> CGImage? {
        let px = Int(d * 2)
        guard px > 4, let g = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        g.scaleBy(x: 2, y: 2); g.translateBy(x: d / 2, y: d / 2)
        let R = d / 2 - 1, hub = R * 0.34, blades = 13
        for i in 0..<blades {
            g.saveGState(); g.rotate(by: CGFloat(i) / CGFloat(blades) * 2 * .pi)
            let b = CGMutablePath()
            func pt(_ r: CGFloat, _ deg: CGFloat) -> CGPoint { CGPoint(x: r * cos(deg * .pi / 180), y: r * sin(deg * .pi / 180)) }
            b.move(to: pt(hub * 0.9, 0))
            b.addCurve(to: pt(R, 34), control1: pt(R * 0.55, -2), control2: pt(R * 0.84, 12))
            b.addLine(to: pt(R, 43))
            b.addCurve(to: pt(hub * 0.9, 20), control1: pt(R * 0.8, 24), control2: pt(R * 0.55, 15))
            b.closeSubpath()
            g.addPath(b); g.clip()
            let base = i == 0 ? p.copper : p.glaze, deep = i == 0 ? p.copper : p.glazeDeep
            let grad = CGGradient(colorsSpace: nil, colors: [deep.cgColor, base.cgColor, p.glazeLight.cgColor] as CFArray, locations: [0.2, 0.7, 1])!
            g.drawRadialGradient(grad, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: R, options: [])
            g.restoreGState()
        }
        let hr = CGRect(x: -hub, y: -hub, width: hub * 2, height: hub * 2)
        g.setFillColor(p.glazeDeep.cgColor); g.fillEllipse(in: hr)
        g.setStrokeColor(p.glazeLight.withAlphaComponent(0.7).cgColor); g.setLineWidth(1.2); g.strokeEllipse(in: hr.insetBy(dx: hub * 0.22, dy: hub * 0.22))
        g.setFillColor(p.roles.trace.cgColor); g.fillEllipse(in: CGRect(x: -hub * 0.2, y: -hub * 0.2, width: hub * 0.4, height: hub * 0.4))
        return g.makeImage()
    }
}

// MARK: A single straight lane of pulses

final class FlowView: VizView {
    var intensity = 0.0
    private var beads: Beads?
    override func rebuild() {
        clear()
        guard let layer else { return }
        let line = CALayer()
        line.frame = CGRect(x: 0, y: bounds.midY - 0.5, width: bounds.width, height: 1)
        line.backgroundColor = pal.roles.trace.withAlphaComponent(0.45).cgColor
        layer.addSublayer(line)
        beads = Beads(layer, path: [CGPoint(x: 0, y: bounds.midY), CGPoint(x: bounds.width, y: bounds.midY)], color: pal.roles.trace, width: min(4.5, bounds.height))
    }
    override func apply(animated: Bool) { beads?.drive(intensity) }
}

// MARK: Menu bar glyph — the same tube and pulses in one ink, both driven by CPU load

final class StatusGlyph: VizView {
    var load = 0.0
    private var fill: CALayer?, beads: Beads?
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); guard fill != nil else { return }; rebuild(); refresh() }
    override func rebuild() {
        clear()
        guard let layer else { return }
        var ink = NSColor.labelColor
        effectiveAppearance.performAsCurrentDrawingAppearance { ink = NSColor.labelColor.usingColorSpace(.sRGB) ?? ink }
        let tube = CALayer(), f = CALayer(), h = bounds.height
        tube.frame = CGRect(x: 0, y: 0, width: 8, height: h); tube.cornerRadius = 3; tube.masksToBounds = true
        tube.borderWidth = 1; tube.borderColor = ink.withAlphaComponent(0.7).cgColor
        f.anchorPoint = .zero; f.bounds = CGRect(x: 0, y: 0, width: 8, height: h); f.position = CGPoint(x: 0, y: h); f.backgroundColor = ink.cgColor
        tube.addSublayer(f); layer.addSublayer(tube); fill = f
        beads = Beads(layer, path: [CGPoint(x: 12, y: h), CGPoint(x: 12, y: 0)], color: ink, width: 2)
    }
    override func apply(animated: Bool) {
        fill?.position = CGPoint(x: 0, y: bounds.height * (1 - load))
        beads?.drive(Tempo.load(load))
    }
    func show(_ v: Double) { load = v; update() }
}

// MARK: History — a minute of samples gliding left without steps

final class GraphView: VizView {
    struct Series: Equatable { var points: [Point]; var color: NSColor; var below = false }
    var series: [Series] = []
    var scale = 1.0                         // value at full height
    var mirrored = false
    private var strip: CALayer?, baseline: CALayer?
    private var drawn: [(area: CAShapeLayer, line: CAShapeLayer)] = []
    private var lastScale = 1.0
    private let lag = 1.15                  // newest segment is already drawn when it scrolls in

    override func rebuild() {
        clear(); drawn = []
        layer?.masksToBounds = true
        let s = CALayer(); s.anchorPoint = .zero; layer?.addSublayer(s); strip = s
        let b = CALayer(); b.backgroundColor = pal.wellEdge.cgColor
        b.frame = CGRect(x: 0, y: mirrored ? bounds.midY - 0.5 : bounds.height - 1, width: bounds.width, height: 1)
        layer?.addSublayer(b); baseline = b
    }
    override func apply(animated: Bool) {
        guard let strip else { return }
        while drawn.count < series.count { drawn.append((shape(strip), shape(strip))) }
        let pps = bounds.width / Model.window, now = CACurrentMediaTime()
        guard let ref = series.compactMap({ $0.points.last?.t }).max() else { return }
        for (s, d) in zip(series, drawn) {
            d.area.fillColor = s.color.withAlphaComponent(pal.dark ? 0.26 : 0.22).cgColor
            d.line.strokeColor = s.color.cgColor; d.line.lineWidth = 1.75; d.line.lineJoin = .round
            let new = paths(s, scale, ref, pps)
            still { d.area.path = new.area; d.line.path = new.line }
            if animated, lastScale != scale {   // ease the axis change instead of snapping
                let old = paths(s, lastScale, ref, pps)
                for (l, from, to) in [(d.area, old.area, new.area), (d.line, old.line, new.line)] {
                    let a = CABasicAnimation(keyPath: "path"); a.fromValue = from; a.toValue = to; a.duration = 0.5
                    l.add(a, forKey: "scale")
                }
            }
        }
        lastScale = scale
        func x(_ t: Double) -> CGFloat { bounds.width - (t - ref) * pps }
        strip.removeAnimation(forKey: "scroll")
        still { strip.position = CGPoint(x: animated ? x(now - lag) : bounds.width, y: 0) }
        if animated {
            let a = CABasicAnimation(keyPath: "position.x")
            a.fromValue = x(now - lag); a.toValue = x(now - lag + 4); a.duration = 4; a.fillMode = .both; a.isRemovedOnCompletion = false
            a.beginTime = strip.convertTime(now, from: nil)    // anchored to the clock, not to when this commit lands
            a.timingFunction = CAMediaTimingFunction(name: .linear); a.preferredFrameRateRange = evenCadence
            strip.add(a, forKey: "scroll")
        }
    }
    /// Monotone cubic through the samples: smooth, and never over- or undershoots a real reading.
    private func paths(_ s: Series, _ scale: Double, _ ref: Double, _ pps: Double) -> (area: CGPath, line: CGPath) {
        let line = CGMutablePath(), pts = s.points
        guard pts.count > 1 else { return (line, line) }
        let base = mirrored ? bounds.midY : bounds.height - 1, span = (mirrored ? bounds.midY : bounds.height) - 2.5
        let p = pts.map { CGPoint(x: ($0.t - ref) * pps, y: base - CGFloat(min(1, $0.v / scale)) * span * (s.below ? -1 : 1)) }
        let d = zip(p, p.dropFirst()).map { ($1.y - $0.y) / max(0.001, $1.x - $0.x) }
        func m(_ i: Int) -> CGFloat {
            if i == 0 || i == p.count - 1 || d[i - 1] * d[i] <= 0 { return 0 }
            return 2 * d[i - 1] * d[i] / (d[i - 1] + d[i])
        }
        line.move(to: p[0])
        for i in 1..<p.count {
            let h = (p[i].x - p[i - 1].x) / 3
            line.addCurve(to: p[i], control1: CGPoint(x: p[i - 1].x + h, y: p[i - 1].y + m(i - 1) * h), control2: CGPoint(x: p[i].x - h, y: p[i].y - m(i) * h))
        }
        let area = line.mutableCopy()!
        area.addLine(to: CGPoint(x: p.last!.x, y: base)); area.addLine(to: CGPoint(x: p[0].x, y: base)); area.closeSubpath()
        return (area, line)
    }
}

// MARK: SwiftUI bridge

struct Viz<V: VizView>: NSViewRepresentable {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.theme) private var theme
    let update: (V, Palette) -> Void
    init(_ type: V.Type, _ update: @escaping (V, Palette) -> Void) { self.update = update }
    func makeNSView(context: Context) -> V { V(frame: .zero) }
    func updateNSView(_ v: V, context: Context) {
        let p = Palette.of(theme, scheme)
        update(v, p)
        v.pal = p
        v.update()
    }
}
