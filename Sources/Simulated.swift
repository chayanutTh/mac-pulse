// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

#if SIMULATE
import Foundation

/// Made-up machines for checking layouts. This file is empty in the release build, which also refuses to build with the flag.
struct Simulated {
    let machine: Machine, gpus: [String], fans: [Double], fanState: Part<[FanReading]>?, battery: Part<BatteryReading>, memoryGB: Double
    nonisolated(unsafe) static let profile: Simulated? = make(UserDefaults.standard.string(forKey: "simulate") ?? "")

    private static func make(_ id: String) -> Simulated? {
        func mac(_ chip: String, _ gb: Int, _ groups: [(Machine.CoreKind, Int)]) -> Machine {
            Machine(chip: chip, memoryGB: gb, groups: groups.map { .init(kind: $0.0, count: $0.1) },
                    groupOfCPU: groups.enumerated().flatMap { Array(repeating: $0.offset, count: $0.element.1) }, note: "Simulated data")
        }
        let bat = Part.ok(BatteryReading(fraction: 0.63, charging: false, onAC: false, charged: false, minutes: 412, watts: -7.4, cycles: 88, temperature: 31))
        let p = Machine.CoreKind.performance, e = Machine.CoreKind.efficiency
        switch id {
        case "air": return .init(machine: mac("Apple M2", 8, [(p, 4), (e, 4)]), gpus: ["Apple M2"], fans: [], fanState: .absent, battery: bat, memoryGB: 8)
        case "mini": return .init(machine: mac("Apple M4", 24, [(p, 4), (e, 6)]), gpus: ["Apple M4"], fans: [4900], fanState: nil, battery: .absent, memoryGB: 24)
        case "mbp2fan": return .init(machine: mac("Apple M5 Max", 64, [(.fastest, 6), (p, 12)]), gpus: ["Apple M5 Max"], fans: [5777, 6241], fanState: nil, battery: bat, memoryGB: 64)
        case "ultra": return .init(machine: mac("Apple M3 Ultra", 512, [(p, 24), (e, 8)]), gpus: ["Apple M3 Ultra"], fans: [3500, 3500], fanState: nil, battery: .absent, memoryGB: 512)
        case "intel": return .init(machine: mac("Intel Core i9-9980HK", 32, [(.threads(cores: 8), 16)]), gpus: ["Intel UHD Graphics 630", "AMD Radeon Pro 5500M"], fans: [5616, 5200], fanState: nil, battery: bat, memoryGB: 32)
        case "fanstop": return .init(machine: mac("Apple M5", 16, [(.fastest, 4), (e, 6)]), gpus: ["Apple M5"], fans: [-6550], fanState: nil, battery: bat, memoryGB: 16)
        case "unavailable": return .init(machine: mac("Apple M5", 16, [(p, 10)]), gpus: [], fans: [], fanState: .unreadable, battery: .unreadable, memoryGB: 0)
        case "": return nil
        default: fatalError("unknown profile \(id)")
        }
    }
    func sample(at t: Double) -> Sample {
        var s = Sample()
        s.time = t; s.battery = battery
        if memoryGB == 0 { s.fans = .unreadable; return s }
        func wave(_ k: Double, _ lo: Double, _ hi: Double) -> Double { lo + (hi - lo) * (0.5 + 0.5 * sin(t / 3 + k)) }
        s.cores = machine.groupOfCPU.enumerated().map { .init(load: wave(Double($0.offset) * 0.7, 0.05, $0.element == 0 ? 0.98 : 0.6), group: $0.element) }
        s.cpu = s.cores.map(\.load).reduce(0, +) / Double(s.cores.count); s.cpuTemp = 61
        s.gpus = gpus.enumerated().map { .init(name: $0.element, load: wave(Double($0.offset) * 2, 0.1, 0.7), temperature: $0.offset == 0 ? 54 : nil) }
        let g = 1_073_741_824.0, total = memoryGB * g
        s.memory = .init(total: total, app: total * wave(1, 0.3, 0.45), wired: total * 0.14, compressed: total * 0.09, swapUsed: 1.2 * g, pressure: 1)
        s.memoryTraffic = wave(2, 1e4, 4e7)
        s.fans = fanState ?? .ok(fans.enumerated().map { .init(rpm: $0.element < 0 ? 0 : $0.element * wave(Double($0.offset), 0.3, 0.6), maxRPM: abs($0.element)) })
        s.space = .init(total: 994e9, free: 412e9); s.diskIO = .init(a: wave(3, 1e4, 9e7), b: wave(5, 1e4, 2e7)); s.net = .init(a: wave(1, 1e4, 4e6), b: wave(4, 1e3, 6e5))
        return s
    }
}
#endif
