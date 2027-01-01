// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import IOKit

/// What this Mac is, read once. Nothing here is assumed from a model list.
struct Machine: Sendable {
    /// Neutral on purpose: `Strings.cores` puts it into words.
    enum CoreKind: Equatable, Sendable { case fastest, performance, efficiency, plain, threads(cores: Int), other(String) }
    struct CoreGroup: Equatable, Sendable { var kind: CoreKind; var count: Int }

    var chip = "", memoryGB = 0
    var groups: [CoreGroup] = []            // fastest first; a single entry when the chip has no split
    var groupOfCPU: [Int] = []              // logical CPU → index into `groups`
    var note: String?                       // shown in the header by simulated builds

    #if SIMULATE
    nonisolated(unsafe) static var current = Machine.detect()
    #else
    static let current = Machine.detect()
    #endif

    static func detect() -> Machine {
        var m = Machine()
        m.chip = tidy(string("machdep.cpu.brand_string") ?? "Mac")
        m.memoryGB = Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded())
        let logical = int("hw.logicalcpu_max") ?? ProcessInfo.processInfo.processorCount
        let physical = int("hw.physicalcpu_max") ?? logical
        let levels = (0..<(int("hw.nperflevels") ?? 0)).compactMap { i -> (String, Int)? in
            guard let n = int("hw.perflevel\(i).logicalcpu_max"), n > 0 else { return nil }
            return (string("hw.perflevel\(i).name") ?? "", n)
        }
        if let map = assign(types: clusterTypes(), levels: levels.map(\.1), logical: logical) {
            m.groups = levels.map { CoreGroup(kind: kind($0.0), count: $0.1) }
            m.groupOfCPU = map
        } else {
            m.groups = [CoreGroup(kind: physical < logical ? .threads(cores: physical) : .plain, count: logical)]
            m.groupOfCPU = Array(repeating: 0, count: logical)
        }
        return m
    }

    /// Matches device-tree cluster letters to the system's performance levels. Returns nil, meaning
    /// "do not claim a split", unless both sources agree on the number of groups and the size of each.
    static func assign(types: [Int: Character], levels: [Int], logical: Int) -> [Int]? {
        guard levels.count > 1, levels.reduce(0, +) == logical, types.count == logical else { return nil }
        let speed: [Character: Int] = ["S": 0, "P": 1, "M": 2, "E": 3]
        let letters = Set(types.values)
        guard letters.count == levels.count, letters.allSatisfy({ speed[$0] != nil }) else { return nil }
        let order = letters.sorted { speed[$0]! < speed[$1]! }
        for (i, l) in order.enumerated() where types.values.filter({ $0 == l }).count != levels[i] { return nil }
        let map = (0..<logical).compactMap { cpu in types[cpu].flatMap { order.firstIndex(of: $0) } }
        return map.count == logical ? map : nil
    }
    static func kind(_ name: String) -> CoreKind {
        switch name {
        case "Super": .fastest
        case "Performance": .performance
        case "Efficiency": .efficiency
        default: name.isEmpty ? .plain : .other(name)
        }
    }
    /// "Intel(R) Core(TM) i9-9980HK CPU @ 2.40GHz" → "Intel Core i9-9980HK"
    static func tidy(_ s: String) -> String {
        var t = s.components(separatedBy: " @").first ?? s
        for junk in ["(R)", "(TM)", " CPU", " Processor"] { t = t.replacingOccurrences(of: junk, with: "") }
        return t.split(separator: " ").joined(separator: " ")
    }

    private static func clusterTypes() -> [Int: Character] {
        var out: [Int: Character] = [:]
        let root = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard root != 0 else { return out }
        defer { IOObjectRelease(root) }
        var it: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(root, "IODeviceTree", &it) == KERN_SUCCESS else { return out }
        defer { IOObjectRelease(it) }
        while case let e = IOIteratorNext(it), e != 0 {
            defer { IOObjectRelease(e) }
            func p(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(e, k as CFString, nil, 0)?.takeRetainedValue() }
            if let id = p("logical-cpu-id") as? Int, let t = (p("cluster-type") as? Data)?.first { out[id] = Character(UnicodeScalar(t)) }
        }
        return out
    }
    static func string(_ n: String) -> String? {
        var size = 0
        guard sysctlbyname(n, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var b = [CChar](repeating: 0, count: size)
        return sysctlbyname(n, &b, &size, nil, 0) == 0 ? String(cString: b) : nil
    }
    static func int(_ n: String) -> Int? {
        var v: Int64 = 0, size = MemoryLayout<Int64>.size
        return sysctlbyname(n, &v, &size, nil, 0) == 0 ? Int(size == 4 ? Int64(Int32(truncatingIfNeeded: v)) : v) : nil
    }
    /// Real time since boot, sleep included.
    static var uptimeMinutes: Int {
        var tv = timeval(), size = MemoryLayout<timeval>.size
        sysctlbyname("kern.boottime", &tv, &size, nil, 0)
        return max(0, Int(Date().timeIntervalSince1970) - Int(tv.tv_sec)) / 60
    }
}
