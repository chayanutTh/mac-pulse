// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import QuartzCore

struct Point: Equatable { var t: Double; var v: Double }

@MainActor final class Model: ObservableObject {
    static let window = 60.0         // seconds of history on screen
    @Published private(set) var now = Sample()
    private(set) var cpuHistory: [Point] = [], gpuHistory: [Point] = []
    private(set) var downHistory: [Point] = [], upHistory: [Point] = []
    private(set) var latest = Sample()
    private let sampler = Sampler()
    var onSample: ((Sample) -> Void)?

    /// Views are only refreshed while something is on screen; history keeps recording either way.
    var visible = false {
        didSet {
            guard visible != oldValue else { return }
            sampler.setDetailed(visible)
            if visible { now = latest }
        }
    }

    func start() {
        sampler.start { [weak self] s in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(s) } }
        }
    }

    private func receive(_ raw: Sample) {
        #if SIMULATE
        let s = Simulated.profile?.sample(at: raw.time) ?? raw
        #else
        let s = raw
        #endif
        latest = s
        Self.push(&cpuHistory, s.time, s.cpu)
        Self.push(&gpuHistory, s.time, s.gpu)
        Self.push(&downHistory, s.time, s.net?.a)
        Self.push(&upHistory, s.time, s.net?.b)
        if visible || now.time == 0 { now = s }        // the first one always, so a window that opens covered is not blank
        onSample?(s)
    }
    private static func push(_ h: inout [Point], _ t: Double, _ v: Double?) {
        if let v { h.append(Point(t: t, v: v)) }
        if let i = h.firstIndex(where: { $0.t > t - window - 4 }), i > 0 { h.removeFirst(i) }
    }

    enum State { case starting, comfortable, moderate, cpuBusy, gpuBusy, memoryTight, memoryFull }
    /// How the machine is doing, from the last ten seconds. `Strings.headline` says it in one plain sentence.
    var state: State {
        func recent(_ h: [Point]) -> Double { let r = h.suffix(10); return r.isEmpty ? 0 : r.reduce(0) { $0 + $1.v } / Double(r.count) }
        if cpuHistory.isEmpty && gpuHistory.isEmpty { return .starting }
        if let p = now.memory?.pressure, p >= 4 { return .memoryFull }
        let c = recent(cpuHistory), g = recent(gpuHistory)
        if max(c, g) > 0.75 { return c >= g ? .cpuBusy : .gpuBusy }
        if now.memory?.pressure == 2 { return .memoryTight }
        return max(c, g) > 0.35 ? .moderate : .comfortable
    }
}
