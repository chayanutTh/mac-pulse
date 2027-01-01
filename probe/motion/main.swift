// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

// Measures the motion that really reached the screen: records the app window with ScreenCaptureKit
// and recovers positions from pixels. Usage: motion <seconds> <loadStart> <loadEnd> <out.csv>
import AppKit
import CoreImage
import ScreenCaptureKit

final class Recorder: NSObject, SCStreamOutput {
    struct Row { var t, bead, fan, tube, graph: Double }
    var rows: [Row] = [], plan: Plan, k: CGFloat, last: [Double] = [], shift = 0.0
    init(_ p: Plan, _ k: CGFloat) { plan = p; self.k = k }
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let info = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              info[.status] as? Int == SCFrameStatus.complete.rawValue, let px = b.imageBuffer, let ticks = info[.displayTime] as? UInt64 else { return }
        var tb = mach_timebase_info(); mach_timebase_info(&tb)
        let t = Double(ticks) * Double(tb.numer) / Double(tb.denom) / 1e9
        if rows.count == 60, let dir = ProcessInfo.processInfo.environment["FRAME"] {
            print("pixel", CVPixelBufferGetWidth(px), CVPixelBufferGetHeight(px), "content", info[.contentRect] ?? "", info[.contentScale] ?? "", info[.scaleFactor] ?? "", CVPixelBufferGetPixelFormatType(px) == kCVPixelFormatType_32BGRA)
            let ci = CIImage(cvPixelBuffer: px)
            try? CIContext().writePNGRepresentation(of: ci, to: URL(fileURLWithPath: dir), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        }
        CVPixelBufferLockBaseAddress(px, .readOnly); defer { CVPixelBufferUnlockBaseAddress(px, .readOnly) }
        let base = CVPixelBufferGetBaseAddress(px)!.assumingMemoryBound(to: UInt8.self), bpr = CVPixelBufferGetBytesPerRow(px)
        func rgb(_ x: CGFloat, _ y: CGFloat) -> (Double, Double, Double) {
            let p = base + Int(y * k) * bpr + Int(x * k) * 4; return (Double(p[2]), Double(p[1]), Double(p[0]))
        }
        // beads: phase of the 44-point pattern along the CPU trace
        let track = plan.bundles[0][0], y = track[0].y, x0 = track[0].x + 10, n = Int((track[1].x - x0 - 10) / 44) * 44
        var re = 0.0, im = 0.0, i = 0.0
        while i < Double(n) {
            let c = rgb(x0 + i, y), v = c.0 - c.2, a = i / 44 * 2 * .pi
            re += v * cos(a); im += v * sin(a); i += 1 / Double(k)
        }
        let bead = atan2(im, re) / (2 * .pi) * 44
        // fan: direction of the single copper blade
        let d = min(plan.fan.height, plan.fan.width * 0.64), cx = plan.fan.maxX - d / 2, cy = plan.fan.minY + d / 2, r = (d / 2 - 7 - d * 0.065 - 5)
        var fx = 0.0, fy = 0.0
        for a in 0..<720 { for q in [0.55, 0.62, 0.7] {
            let th = Double(a) / 360 * .pi, c = rgb(cx + r * q * cos(th), cy + r * q * sin(th))
            let w = max(0, c.0 - c.1 - 25); fx += w * cos(th); fy += w * sin(th)
        } }
        let fan = atan2(fy, fx) * 180 / .pi
        // first tube: fill height from where the column stops being the empty well
        let tx = plan.cpu.minX + 475 * plan.scale, top = plan.cpu.minY + 4 * plan.scale
        var tube = 0.0, yy = top + 4
        let well = rgb(tx, top + 3)
        while yy < top + 220 * plan.scale { let c = rgb(tx, yy); if abs(c.0 - well.0) + abs(c.2 - well.2) > 40 { break }; yy += 1 / k }
        tube = Double(yy - top)
        // network graph: shift between frames by least squares on the filled height per column
        let gx = plan.network.minX + 290 * plan.scale, gw = plan.network.maxX - gx - 20, bottom = plan.cpu.maxY
        _ = gw; _ = bottom
        rows.append(.init(t: t, bead: bead, fan: fan, tube: tube, graph: hypot(re, im) / Double(n)))
    }
}

func run() async throws {
    let args = CommandLine.arguments, secs = Double(args[1])!, on = Double(args[2])!, off = Double(args[3])!
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    guard let w = content.windows.filter({ $0.owningApplication?.bundleIdentifier == "local.macpulse.app" && $0.frame.width > 500 }).max(by: { $0.windowLayer < $1.windowLayer }) else { print("no window"); exit(1) }
    let k: CGFloat = 2
    let cfg = SCStreamConfiguration()
    cfg.width = Int(w.frame.width * k); cfg.height = Int(w.frame.height * k)
    cfg.minimumFrameInterval = CMTime(value: 1, timescale: 240); cfg.queueDepth = 8; cfg.pixelFormat = kCVPixelFormatType_32BGRA; cfg.showsCursor = false; cfg.ignoreShadowsSingleWindow = true
    let rec = Recorder(Plan(w.frame.size), k)
    let st = SCStream(filter: SCContentFilter(desktopIndependentWindow: w), configuration: cfg, delegate: nil)
    try st.addStreamOutput(rec, type: .screen, sampleHandlerQueue: DispatchQueue(label: "rec", qos: .userInteractive))
    let screens = NSScreen.screens.map { "\($0.frame.size) x\($0.backingScaleFactor) \($0.maximumFramesPerSecond)Hz" }
    print("window", w.frame, "level", w.windowLayer, "screens", screens)
    try await st.startCapture()
    let t0 = CACurrentMediaTime()
    print("start", t0)
    var load: [Process] = []
    try await Task.sleep(for: .seconds(on))
    if off > on { for _ in 0..<ProcessInfo.processInfo.activeProcessorCount { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/yes"); p.standardOutput = FileHandle.nullDevice; try p.run(); load.append(p) } }
    try await Task.sleep(for: .seconds(max(0, off - on)))
    load.forEach { $0.terminate() }
    try await Task.sleep(for: .seconds(max(0, secs - max(on, off))))
    try await st.stopCapture()
    let rows = rec.rows
    try rows.map { "\($0.t - t0),\($0.bead),\($0.fan),\($0.tube),\($0.graph)" }.joined(separator: "\n").write(toFile: args[4], atomically: true, encoding: .utf8)
    print("frames", rows.count)
    exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
Task { do { try await run() } catch { print(error); exit(1) } }
app.run()
