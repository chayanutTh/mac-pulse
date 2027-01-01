// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

private struct ScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
extension EnvironmentValues { var boardScale: CGFloat { get { self[ScaleKey.self] } set { self[ScaleKey.self] = newValue } } }

// MARK: Board

struct BoardView: View {
    @ObservedObject var model: Model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.theme) private var theme
    private var p: Palette { .of(theme, scheme) }

    var body: some View {
        GeometryReader { geo in
            let plan = Plan(geo.size, parts: .init(model.now)), s = plan.scale
            ZStack(alignment: .topLeading) {
                Backdrop(palette: p, plan: plan).equatable()
                Viz(TraceView.self) { [n = model.now] v, _ in
                    v.routes = plan.routes
                    v.intensities = [Tempo.load(n.cpu), Tempo.load(n.gpu), Tempo.bytes(n.memoryTraffic, decades: 7),
                                     Tempo.bytes(n.diskIO.map { $0.a + $0.b }), Tempo.bytes(n.net?.a), Tempo.bytes(n.net?.b)]
                }
                .allowsHitTesting(false).accessibilityHidden(true)
                Header(model: model, p: p.onRobe).place(plan.header)
                CPURegion(now: model.now, history: model.cpuHistory, wide: plan.parts.fans == 0, p: p).place(plan.cpu)
                if plan.parts.fans > 0 { FanRegion(now: model.now, p: p).place(plan.fan) }
                GPURegion(now: model.now, history: model.gpuHistory, p: p).place(plan.gpu)
                MemoryRegion(now: model.now, p: p).place(plan.memory)
                DiskRegion(now: model.now, p: p).place(plan.disk)
                NetworkRegion(now: model.now, down: model.downHistory, up: model.upHistory, p: p).place(plan.network)
                if plan.parts.battery { BatteryRegion(now: model.now, p: p).place(plan.battery) }
            }
            .environment(\.boardScale, s)
            .foregroundStyle(p.ink.ui)
        }
        .ignoresSafeArea()
    }
}

private extension View {
    func place(_ r: CGRect) -> some View { frame(width: r.width, height: r.height, alignment: .topLeading).offset(x: r.minX, y: r.minY) }
}

/// Floor plan of the board. Regions have no boxes; copper traces route through the gutters between them.
struct Plan: Equatable {
    /// What this Mac has. A part it lacks gives its space to its neighbour; one that cannot be read keeps its place.
    struct Parts: Equatable {
        var fans = 1, battery = true
        init() {}
        init(_ s: Sample) { fans = s.fans.isAbsent ? 0 : max(1, s.fans.value?.count ?? 1); battery = !s.battery.isAbsent }
    }
    let size: CGSize, scale: CGFloat, parts: Parts
    let header, cpu, fan, gpu, memory, disk, network, battery: CGRect
    let gutter: CGFloat

    init(_ size: CGSize, parts: Parts = .init()) {
        self.size = size; self.parts = parts
        scale = min(1.35, max(0.72, min(size.width / 1120, size.height / 760)))
        let m = 30 * scale, g = 46 * scale
        gutter = g
        let top = max(46, 46 * scale) + 22 * scale, w = size.width - m * 2
        header = CGRect(x: m, y: 0, width: w, height: top)
        let y0 = top + 18 * scale, h = size.height - y0 - m * 0.85 - g * 2
        let h1 = h * 0.45, h2 = h * 0.30, h3 = h * 0.25
        let fanW = parts.fans == 1 ? min((w - g) * 0.36, h1 * 1.5) : (w - g) * 0.35
        cpu = CGRect(x: m, y: y0, width: parts.fans == 0 ? w : w - g - fanW, height: h1)
        fan = CGRect(x: size.width - m - fanW, y: y0, width: fanW, height: h1)
        let y1 = y0 + h1 + g, cw = w - g * 2
        gpu = CGRect(x: m, y: y1, width: cw * 0.33, height: h2)
        memory = CGRect(x: gpu.maxX + g, y: y1, width: cw * 0.34, height: h2)
        disk = CGRect(x: memory.maxX + g, y: y1, width: cw * 0.33, height: h2)
        let y2 = y1 + h2 + g
        network = CGRect(x: m, y: y2, width: parts.battery ? w * 0.63 : w - g * 0.6, height: h3)
        battery = CGRect(x: network.maxX + g, y: y2, width: w * 0.37 - g, height: h3)
    }
}

/// Copper routes. Each belongs to the part it runs beside, and its pulses carry that part's reading.
extension Plan {
    /// The centre lines, in the direction the pulses travel: CPU, GPU, memory, disk, network.
    private var spines: [[CGPoint]] {
        let g = gutter, y1 = cpu.maxY + g / 2, y2 = gpu.maxY + g / 2
        let x1 = fan.minX - g / 2, x2 = gpu.maxX + g / 2, x3 = disk.minX - g / 2
        let x4 = parts.battery ? battery.minX - g / 2 : fan.maxX - 5 * scale
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        let heat = parts.fans == 0 ? [p(cpu.minX, y1), p(x3 - g * 0.6, y1)] : [p(cpu.minX, y1), p(x1, y1), p(x1, cpu.minY)]   // towards the fan
        return [heat,
                [p(gpu.minX, y2), p(x2, y2), p(x2, gpu.minY)],
                [p(memory.minX, y2), p(memory.maxX, y2)],
                [p(fan.maxX, y1), p(x3, y1), p(x3, y2), p(fan.maxX, y2)],
                [p(x4, y2 + g * 0.5), p(x4, battery.maxY)]]
    }
    /// Three parallel tracks per route, corners chamfered.
    var bundles: [[[CGPoint]]] {
        let pitch = 4.5 * scale, cut = 15 * scale
        return spines.map { pts in
            [0, -1, 1].map { (k: CGFloat) in
                func normal(_ i: Int) -> CGPoint {
                    let a = pts[i], b = pts[i + 1], l = hypot(b.x - a.x, b.y - a.y)
                    return CGPoint(x: -(b.y - a.y) / l * pitch * k, y: (b.x - a.x) / l * pitch * k)
                }
                let q = pts.indices.map { i -> CGPoint in
                    var o = CGPoint.zero
                    if i < pts.count - 1 { let n = normal(i); o.x += n.x; o.y += n.y }
                    if i > 0 { let n = normal(i - 1); o.x += n.x; o.y += n.y }
                    return CGPoint(x: pts[i].x + o.x, y: pts[i].y + o.y)
                }
                func toward(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
                    let l = max(1, hypot(b.x - a.x, b.y - a.y)); return CGPoint(x: a.x + (b.x - a.x) / l * cut, y: a.y + (b.y - a.y) / l * cut)
                }
                return q.indices.flatMap { i in i == 0 || i == q.count - 1 ? [q[i]] : [toward(q[i], q[i - 1]), toward(q[i], q[i + 1])] }
            }
        }
    }
    /// CPU, GPU, memory, disk, then the network bundle split into a downward (received) and an upward (sent) track.
    var routes: [TraceView.Route] {
        let b = bundles
        return b.prefix(4).map { .init(tracks: $0) } + [.init(tracks: [b[4][2]]), .init(tracks: [b[4][1].reversed()])]
    }
}

private struct Backdrop: View, Equatable {
    let palette: Palette, plan: Plan
    nonisolated static func == (a: Self, b: Self) -> Bool { a.palette == b.palette && a.plan == b.plan }

    var body: some View {
        ZStack {
            LinearGradient(colors: [palette.boardTop.ui, palette.boardBottom.ui], startPoint: .top, endPoint: .bottom)
            if palette.theme == .celadon { Image(nsImage: Crackle.tile(palette)).resizable(resizingMode: .tile) }
            Canvas { ctx, size in
                if palette.theme == .asanoha { dress(ctx, size); return }
                for track in plan.bundles.joined() {
                    var path = Path(); path.addLines(track)
                    ctx.stroke(path, with: .color(palette.copper.ui.opacity(palette.dark ? 0.5 : 0.45)), lineWidth: 1)
                    for e in [track[0], track[track.count - 1]] {
                        let r = 2.1 * plan.scale
                        ctx.fill(Path(ellipseIn: CGRect(x: e.x - r, y: e.y - r, width: r * 2, height: r * 2)), with: .color(palette.copper.ui))
                    }
                }
            }
        }
    }

    /// The kimono: its pattern, the cords that tie the parts together, and the robe across the shoulders.
    private func dress(_ ctx: GraphicsContext, _ size: CGSize) {
        Asanoha.draw(ctx, size, palette, side: 62 * plan.scale)
        let cord = palette.roles.trace.ui, s = plan.scale
        for bundle in plan.bundles {
            for (k, track) in bundle.enumerated() {
                var path = Path(); path.addLines(track)
                ctx.stroke(path, with: .color(cord.opacity(k == 0 ? 0.65 : 0.4)), lineWidth: k == 0 ? 1.5 : 1)
            }
            for e in [bundle[0][0], bundle[0][bundle[0].count - 1]] {       // one knot for the whole cord
                let w = 4.2 * s, h = 7.5 * s
                var leaf = Path(); leaf.addLines([CGPoint(x: e.x, y: e.y - h), CGPoint(x: e.x + w, y: e.y), CGPoint(x: e.x, y: e.y + h), CGPoint(x: e.x - w, y: e.y)]); leaf.closeSubpath()
                ctx.fill(leaf, with: .color(cord))
            }
        }
        let hem = plan.header.maxY + 8 * s
        ctx.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: hem)), with: .color(palette.roles.robe.ui))
        ctx.fill(Path(CGRect(x: 0, y: hem, width: size.width, height: 2)), with: .color(cord))
    }
}

// MARK: Shared text pieces

private struct Title: View {
    let text: String; var note: String? = nil; let p: Palette
    @Environment(\.boardScale) private var s
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text).uiFont(max(14, 17 * s), .bold).fixedSize()
            if let note { Text(note).uiFont(max(11.5, 13 * s)).foregroundStyle(p.inkSoft.ui).lineLimit(1).fitChecked(note, max(11.5, 13 * s)) }
        }
    }
}

private struct Percent: View {
    let value: Double?; let size: CGFloat; let p: Palette
    @Environment(\.language) private var language
    private var words: Strings { language.strings }
    var body: some View {
        if let value {
            let n = Fmt.percent(value), f = CounterView.font(size), pitch = ceil(f.capHeight * 1.28)
            HStack(alignment: .firstTextBaseline, spacing: size * 0.04) {
                Viz(CounterView.self) { v, _ in v.size = size; v.value = n }
                    .frame(width: CounterView.cell(size) * CGFloat(CounterView.digits(n).count), height: pitch)
                    .alignmentGuide(.firstTextBaseline) { _ in (pitch + f.capHeight) / 2 }
                Text("%").font(.numeral(size * 0.5, .medium)).foregroundStyle(p.inkSoft.ui)
            }
            .frame(height: size * 1.19)
            .fixedSize()
        } else {
            Text(words.unavailable).uiFont(max(14, size * 0.3), .semibold).foregroundStyle(p.inkSoft.ui).fixedSize()
        }
    }
}

private struct Detail: View {
    let text: String; let p: Palette; let tight: Bool
    @Environment(\.boardScale) private var s
    init(_ text: String, _ p: Palette, tight: Bool = false) { self.text = text; self.p = p; self.tight = tight }
    var body: some View { Text(text).uiFont(max(11.5, 13 * s), tight: tight).foregroundStyle(p.inkSoft.ui).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
            .fixedSize(horizontal: false, vertical: true)       // a crowded column takes height from the gauges, not the words
            .fitChecked(text, max(11.5, 13 * s), tight: tight)
    }
}

private extension Strings {
    func temperature(_ t: Double?) -> String { t.map { "\(Int($0.rounded())) °C" } ?? temperatureUnavailable }
    func speed(_ v: Double?) -> String { v.map { let s = Fmt.speed($0); return spokenSpeed(s.0, s.1) } ?? unavailable }
}
private extension View {
    /// Marks the text with its language, so that VoiceOver can pick a matching voice.
    func spoken(_ text: String, _ language: Language) -> some View {
        var a = AttributedString(text); a.languageIdentifier = language.rawValue
        return accessibilityElement(children: .ignore).accessibilityLabel(Text(a)).accessibilityAddTraits(.isStaticText)
    }
}

// MARK: Regions

private struct Header: View {
    @ObservedObject var model: Model; let p: Palette
    @Environment(\.language) private var language
    private var words: Strings { language.strings }
    @Environment(\.boardScale) private var s
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(words.headline(model.state)).uiFont(max(18, 24 * s), .bold).lineLimit(1).fitChecked(words.headline(model.state), max(18, 24 * s), .bold)
            Spacer(minLength: 20)
            Detail("\(Machine.current.note.map { $0 + "   " } ?? "")\(Machine.current.chip)   \(Machine.current.memoryGB) GB   \(words.uptime(words.duration(minutes: Machine.uptimeMinutes)))", p)
        }
        .foregroundStyle(p.ink.ui)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}

private struct CPURegion: View {
    let now: Sample; let history: [Point]; let wide: Bool; let p: Palette
    @Environment(\.language) private var language
    private var words: Strings { language.strings }
    @Environment(\.boardScale) private var s
    var body: some View {
        GeometryReader { g in
            HStack(alignment: .top, spacing: 26 * s) {
                VStack(alignment: .leading, spacing: 0) {
                    Title(text: "CPU", note: words.processor, p: p)
                    Percent(value: now.cpu, size: 104 * s, p: p).padding(.vertical, now.cpu == nil ? 3 : -6 * s)
                    Detail(words.temperature(now.cpuTemp), p)
                    Spacer(minLength: 8 * s)
                    Viz(GraphView.self) { v, pal in
                        v.series = [.init(points: history, color: pal.roles.cpu)]
                    }
                    .frame(maxHeight: 116 * s)
                    Detail(words.lastMinute, p).padding(.top, 3)
                }
                .frame(width: wide ? g.size.width * 0.44 : 236 * s, alignment: .leading)
                Viz(CoresView.self) { v, _ in v.cores = now.cores; v.groups = Machine.current.groups; v.language = language }
                    .padding(.top, 4 * s)
            }
        }
        .spoken("CPU, \(now.cpu.map { words.spokenPercent(Fmt.percent($0)) } ?? words.unavailable), \(words.temperature(now.cpuTemp))", language)
    }
}

private struct FanRegion: View {
    let now: Sample; let p: Palette
    @Environment(\.language) private var language
    private var words: Strings { language.strings }
    @Environment(\.boardScale) private var s
    private func note(_ f: FanReading) -> String {
        if f.rpm < 1 { return words.fanStopped }
        return f.maxRPM.map { words.fanMax(Fmt.whole($0, language)) } ?? words.fanMaxUnknown
    }
    private func figures(_ f: FanReading?, size: CGFloat, compact: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Percent(value: f?.fraction, size: size, p: p)
            if let f {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Fmt.whole(f.rpm, language)).font(.numeral(max(15, 21 * s), .semibold))
                    Detail(compact ? f.maxRPM.map { "/ \(Fmt.whole($0, language)) \(words.rpm)" } ?? words.rpm : words.rpm, p)
                }
                if !compact || f.rpm < 1 { Text(compact ? words.fanStoppedShort : note(f)).uiFont(max(11.5, 13 * s)).foregroundStyle(p.inkSoft.ui)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 2) }
            }
        }
    }
    var body: some View {
        let fans = now.fans.value ?? []
        GeometryReader { g in
            if fans.count < 2 {
                let d = min(g.size.height, g.size.width * 0.64)
                HStack(alignment: .top, spacing: 12 * s) {
                    VStack(alignment: .leading, spacing: 0) { Title(text: words.fan, p: p); figures(fans.first, size: 60 * s) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Viz(FanView.self) { v, _ in v.fan = fans.first }.frame(width: d, height: d)
                }
            } else {
                // Two sit side by side, each with its own figures below; more (Mac Pro) shrink into two rows.
                let cols = fans.count > 2 ? (fans.count + 1) / 2 : 2, rows = (fans.count + cols - 1) / cols
                let cellW = (g.size.width - 16 * s * CGFloat(cols - 1)) / CGFloat(cols), cellH = (g.size.height - 30 * s) / CGFloat(rows)
                VStack(alignment: .leading, spacing: 6 * s) {
                    Title(text: words.fans(fans.count), p: p)
                    ForEach(0..<rows, id: \.self) { r in
                        HStack(alignment: .top, spacing: 16 * s) {
                            ForEach(r * cols..<min(fans.count, (r + 1) * cols), id: \.self) { i in
                                if rows == 1 {
                                    let d = min(cellW, cellH - 84 * s)
                                    VStack(alignment: .leading, spacing: 4 * s) {
                                        Viz(FanView.self) { v, _ in v.fan = fans[i] }.frame(width: d, height: d)
                                        figures(fans[i], size: 38 * s, compact: true)
                                    }
                                    .frame(width: cellW, alignment: .leading)
                                } else {
                                    let d = min(cellW * 0.5, cellH - 8 * s)
                                    HStack(alignment: .top, spacing: 6 * s) {
                                        Viz(FanView.self) { v, _ in v.fan = fans[i] }.frame(width: d, height: d)
                                        VStack(alignment: .leading, spacing: 0) {
                                            Percent(value: fans[i].fraction, size: 26 * s, p: p); Detail("\(Fmt.whole(fans[i].rpm, language)) \(words.rpm)", p)
                                        }
                                    }
                                    .frame(width: cellW, alignment: .leading)
                                }
                            }
                        }
                    }
                }
            }
        }
        .spoken(words.fan + ", " + (fans.isEmpty ? words.unavailable : fans.map { f in
            f.rpm < 1 ? words.stopped : (f.fraction.map { words.spokenPercent(Fmt.percent($0)) + ", " } ?? "") + words.spokenRPM(Fmt.whole(f.rpm, language))
        }.joined(separator: ", ")), language)
    }
}

private struct GPURegion: View {
    let now: Sample; let history: [Point]; let p: Palette
    @Environment(\.language) private var language
    private var words: Strings { language.strings }
    @Environment(\.boardScale) private var s
    var body: some View {
        Group {
            if now.gpus.count < 2 {
                let g = now.gpus.first
                VStack(alignment: .leading, spacing: 7 * s) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 0) {
                            Title(text: "GPU", note: words.graphics, p: p)
                            Detail(words.temperature(g?.temperature), p)
                        }
                        Spacer()
                        Percent(value: g?.load, size: 50 * s, p: p).padding(.top, -6 * s)
                    }
                    Viz(TilesView.self) { v, _ in v.value = g?.load }
                    Detail(words.gpuKey, p)
                    Viz(GraphView.self) { v, pal in v.series = [.init(points: history, color: pal.glaze)] }.frame(height: 26 * s)
                }
            } else {
                VStack(alignment: .leading, spacing: 5 * s) {
                    Title(text: "GPU", note: words.gpuCount(now.gpus.count), p: p)
                    ForEach(now.gpus.indices, id: \.self) { i in
                        let g = now.gpus[i]
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Detail(g.name.replacingOccurrences(of: "Graphics ", with: "") + (g.temperature.map { "   \(words.temperature($0))" } ?? ""), p)
                            Spacer(minLength: 4)
                            Percent(value: g.load, size: 24 * s, p: p)
                        }
                        Viz(TilesView.self) { v, _ in v.value = g.load }
                    }
                }
            }
        }
        .spoken("GPU, " + (now.gpus.isEmpty ? words.unavailable : now.gpus.map { "\($0.name), \($0.load.map { words.spokenPercent(Fmt.percent($0)) } ?? words.unavailable)" }.joined(separator: ", ")), language)
    }
}

private struct MemoryRegion: View {
    let now: Sample; let p: Palette
    @Environment(\.language) private var language
    private var words: Strings { language.strings }
    @Environment(\.boardScale) private var s
    private func legend(_ name: String, _ v: Double, _ c: NSColor) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2.5).fill(c.ui).frame(width: 9, height: 9)
            Detail("\(name) \(Fmt.gib(v))", p, tight: s < 0.95)
        }
    }
    var body: some View {
        let m = now.memory
        VStack(alignment: .leading, spacing: 8 * s) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Title(text: words.memory, p: p)
                    if let m { Detail(words.memoryUsed(Fmt.gib(m.used), "\(Int(m.total / 1_073_741_824))"), p) }
                }
                Spacer()
                Percent(value: m?.fraction, size: 50 * s, p: p).padding(.top, -6 * s)
            }
            // sixteen chips; on this 16 GB machine each one is exactly 1 GB
            Viz(CellsView.self) { v, pal in
                v.cols = 8; v.rows = 2
                v.segments = m.map { [($0.app / $0.total, pal.glaze), ($0.wired / $0.total, pal.glazeDeep), ($0.compressed / $0.total, pal.roles.compressed)] } ?? []
                v.strained = pal.strained(m?.fraction ?? 0)
            }
            if let m {
                HStack(spacing: 12 * s) {
                    legend(words.appMemory, m.app, p.glaze); legend(words.wiredMemory, m.wired, p.glazeDeep); legend(words.compressedMemory, m.compressed, p.roles.compressed)
                }
                Detail(words.swap(Fmt.gib(m.swapUsed), now.memoryTraffic.map(Fmt.speedText) ?? words.unavailable), p)
            }
        }
        .spoken("\(words.memory), \((m?.fraction).map { words.spokenPercent(Fmt.percent($0)) } ?? words.unavailable)", language)
    }
}

private struct DiskRegion: View {
    let now: Sample; let p: Palette
    @Environment(\.language) private var language
    private var words: Strings { language.strings }
    @Environment(\.boardScale) private var s
    private func lane(_ name: String, _ v: Double?) -> some View {
        HStack(spacing: 10 * s) {
            Detail(name, p).frame(width: max(32, 36 * s), alignment: .leading)
            Viz(FlowView.self) { f, _ in f.intensity = Tempo.bytes(v) }.frame(height: 10)
            SpeedText(value: v, size: max(13, 17 * s), p: p).frame(width: max(80, 92 * s), alignment: .trailing)
        }
    }
    var body: some View {
        let d = now.space
        VStack(alignment: .leading, spacing: 8 * s) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Title(text: words.disk, p: p)
                    if let d { Detail(words.diskFree(Fmt.whole((d.free / 1e9).rounded(.down), language), Fmt.whole((d.total / 1e9).rounded(.down), language)), p) }
                }
                Spacer()
                Percent(value: d?.fraction, size: 50 * s, p: p).padding(.top, -6 * s)
            }
            Viz(CellsView.self) { v, pal in
                v.cols = 1
                v.segments = d.map { [($0.fraction, pal.heat($0.fraction - 0.1))] } ?? []
                v.strained = pal.strained((d?.fraction ?? 0) - 0.1)
            }
            lane(words.read, now.diskIO?.a)
            lane(words.write, now.diskIO?.b)
        }
        .spoken("\(d.map { words.spokenDiskUsed(words.spokenPercent(Fmt.percent($0.fraction))) } ?? words.disk + ", " + words.unavailable), \(words.read) \(words.speed(now.diskIO?.a)), \(words.write) \(words.speed(now.diskIO?.b))", language)
    }
}

private struct SpeedText: View {
    let value: Double?; let size: CGFloat; let p: Palette
    @Environment(\.language) private var language
    private var words: Strings { language.strings }
    var body: some View {
        if let value {
            let t = Fmt.speed(value)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(t.0).font(.numeral(size, .semibold))
                Text(t.1).font(.numeral(max(11, size * 0.66), .medium)).foregroundStyle(p.inkSoft.ui)
            }.fixedSize()
        } else { Text(words.unavailable).uiFont(max(11.5, size * 0.6)).foregroundStyle(p.inkSoft.ui).fixedSize() }
    }
}

private struct NetworkRegion: View {
    let now: Sample; let down: [Point], up: [Point]; let p: Palette
    @Environment(\.language) private var language
    private var words: Strings { language.strings }
    @Environment(\.boardScale) private var s
    /// Axis top: next 1-2-5 step above the busiest second on screen.
    private var scale: Double {
        let peak = max(10_000, (down + up).map(\.v).max() ?? 0), e = pow(10, floor(log10(peak)))
        return [1, 2, 5, 10].map { $0 * e }.first { $0 >= peak } ?? peak
    }
    private func number(_ icon: String, _ name: String, _ v: Double?, _ c: NSColor) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: max(9, 10 * s), weight: .bold)).foregroundStyle(c.ui)
                Detail(name, p)
            }
            SpeedText(value: v, size: 30 * s, p: p)
        }
    }
    var body: some View {
        HStack(alignment: .top, spacing: 22 * s) {
            VStack(alignment: .leading, spacing: 4 * s) {
                Title(text: words.network, p: p)
                HStack(alignment: .top, spacing: 14 * s) {
                    number("arrow.down", words.download, now.net?.a, p.glaze).frame(width: 104 * s, alignment: .leading)
                    number("arrow.up", words.upload, now.net?.b, p.roles.trace).frame(width: 104 * s, alignment: .leading)
                }
            }
            Viz(GraphView.self) { v, pal in
                v.mirrored = true; v.scale = scale
                v.series = [.init(points: down, color: pal.glaze), .init(points: up, color: pal.roles.trace, below: true)]
            }
            .overlay(alignment: .topLeading) { Detail(words.graphTop(Fmt.speedText(scale)), p) }
        }
        .spoken("\(words.network), \(words.download) \(words.speed(now.net?.a)), \(words.upload) \(words.speed(now.net?.b))", language)
    }
}

private struct BatteryRegion: View {
    let now: Sample; let p: Palette
    @Environment(\.language) private var language
    private var words: Strings { language.strings }
    @Environment(\.boardScale) private var s
    private var state: String {
        guard let b = now.battery.value else { return "" }
        if b.charging { return b.minutes.map { words.chargingUntilFull(words.duration(minutes: $0)) } ?? words.charging }
        if b.onAC { return b.charged ? words.full : words.pluggedNotCharging }
        return b.minutes.map { words.timeLeft(words.duration(minutes: $0)) } ?? words.onBattery
    }
    private var extra: String {
        guard let b = now.battery.value else { return "" }
        var t: [String] = []
        if let w = b.watts, abs(w) >= 0.1 { t.append(String(format: "%.1f W", abs(w))) }
        if let c = b.temperature { t.append(words.temperature(c)) }
        if let c = b.cycles { t.append(words.cycles(c)) }
        return t.joined(separator: "   ")
    }
    var body: some View {
        let b = now.battery.value
        VStack(alignment: .leading, spacing: 7 * s) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Title(text: words.battery, p: p)
                    Detail(state, p)
                }
                Spacer()
                Percent(value: b?.fraction, size: 50 * s, p: p).padding(.top, -6 * s)
            }
            Viz(CellsView.self) { v, pal in
                v.cols = 3
                v.segments = b.map { [($0.fraction, $0.fraction < 0.2 && !$0.onAC ? pal.vermilion : pal.roles.battery)] } ?? []
                v.strained = pal.theme == .asanoha && b.map { $0.fraction < 0.2 && !$0.onAC } == true
            }
            Detail(extra, p)
        }
        .spoken("\(words.battery), \((b?.fraction).map { words.spokenPercent(Fmt.percent($0)) } ?? words.unavailable) \(state)", language)
    }
}

// MARK: Menu bar panel

/// Asanoha: the robe behind the panel's first line, up into its arrow.
private struct Collar: ViewModifier {
    let p: Palette
    func body(content: Content) -> some View {
        if p.theme == .asanoha {
            content.foregroundStyle(p.roles.robeInk.ui).padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .bottom) { p.roles.trace.ui.frame(height: 2) }
                .background(p.roles.robe.ui.ignoresSafeArea())
                .padding(.horizontal, -16).padding(.top, -16)
        } else { content }
    }
}

struct CompactView: View {
    @ObservedObject var model: Model
    let openWindow: () -> Void, reportProblem: () -> Void
    @Environment(\.language) private var language
    private var words: Strings { language.strings }
    @Environment(\.colorScheme) private var scheme
    @Environment(\.theme) private var theme
    private var p: Palette { .of(theme, scheme) }

    private func row(_ name: String, _ fraction: Double?, _ note: String, heat: Bool = true, calm: KeyPath<Palette, NSColor> = \.glaze, flow: Double? = nil) -> some View {
        HStack(spacing: 10) {
            Text(name).uiFont(13, .semibold).frame(width: 86, alignment: .leading)
            VStack(spacing: 3) {
                Viz(CellsView.self) { v, pal in
                    v.cols = 1
                    v.segments = fraction.map { [($0, heat ? pal.heat($0) : pal[keyPath: calm])] } ?? []
                    v.strained = heat && pal.strained(fraction ?? 0)
                }.frame(height: 9)
                if let flow { Viz(FlowView.self) { v, _ in v.intensity = flow }.frame(height: 4) }
            }
            Text(fraction.map { "\(Fmt.percent($0))%" } ?? "–").font(.numeral(15, .semibold)).frame(width: 42, alignment: .trailing)
            Text(fraction == nil ? words.unavailable : note).uiFont(11.5).monospacedDigit().foregroundStyle(p.inkSoft.ui).frame(width: 92, alignment: .trailing)
        }
        .frame(height: 24)
        .accessibilityElement(children: .combine)
    }
    private func speeds(_ name: String, _ a: String, _ b: String, _ r: Rate?) -> some View {
        func side(_ label: String, _ v: Double?) -> some View {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(label) \(v.map(Fmt.speedText) ?? words.unavailable)").uiFont(12).monospacedDigit().lineLimit(1)
                Viz(FlowView.self) { f, _ in f.intensity = Tempo.bytes(v) }.frame(height: 4)
            }
        }
        return HStack(spacing: 12) {
            Text(name).uiFont(13, .semibold).frame(width: 86, alignment: .leading)
            side(a, r?.a); side(b, r?.b)
        }
        .frame(height: 28)
    }
    var body: some View {
        let n = model.now
        VStack(alignment: .leading, spacing: 3) {
            Text(words.headline(model.state)).uiFont(15, .bold).modifier(Collar(p: p)).padding(.bottom, 4)
            row("CPU", n.cpu, n.cpuTemp.map { "\(Int($0.rounded())) °C" } ?? "", flow: Tempo.load(n.cpu))
            row("GPU", n.gpu, n.gpus.count > 1 ? words.busiestGPU : n.gpus.first?.temperature.map { "\(Int($0.rounded())) °C" } ?? "", flow: Tempo.load(n.gpu))
            row(words.memory, n.memory?.fraction, n.memory.map { "\(Fmt.gib($0.used)) GB" } ?? "", flow: Tempo.bytes(n.memoryTraffic, decades: 7))
            if !n.fans.isAbsent {
                row(words.fan, n.fan?.fraction, n.fan.map { $0.rpm < 1 ? words.stopped : "\(Fmt.whole($0.rpm, language)) \(words.rpm)" } ?? "", heat: false, flow: Tempo.load(n.fan?.fraction))
            }
            row(words.disk, n.space?.fraction, n.space.map { words.diskFreeShort(Fmt.whole(($0.free / 1e9).rounded(.down), language)) } ?? "", heat: false)
            if !n.battery.isAbsent {
                row(words.battery, n.battery.value?.fraction, n.battery.value.map { $0.charging ? words.chargingShort : $0.onAC ? words.pluggedShort : words.onBatteryShort } ?? "", heat: false, calm: \.roles.battery)
            }
            Rectangle().fill(p.roles.trace.ui.opacity(0.5)).frame(height: 1).padding(.vertical, 5)
            speeds(words.network, words.download, words.upload, n.net)
            speeds(words.disk, words.read, words.write, n.diskIO)
            LanguagePicker().pickerStyle(.segmented).padding(.top, 8)
            ThemePicker().pickerStyle(.segmented).padding(.top, 4)
            HStack {
                Button(words.openWindow, action: openWindow)
                Spacer()
                Button(words.reportItem, action: reportProblem)
                Spacer()
                Button(words.quit) { NSApp.terminate(nil) }
            }
            .uiFont(13).padding(.top, 8)
        }
        .foregroundStyle(p.ink.ui)
        .padding(16)
        .frame(width: 388)
        .background(Ground(palette: p).equatable().ignoresSafeArea())
    }
}
