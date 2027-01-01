// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import IOKit
import IOKit.ps
import QuartzCore

// MARK: - Sample types. `nil` always means "could not be read" and is shown as such.

/// A part of the machine: one it does not have disappears from the board; one that cannot be read says so.
enum Part<T: Sendable>: Sendable {
    case absent, unreadable, ok(T)
    var value: T? { if case .ok(let v) = self { v } else { nil } }
    var isAbsent: Bool { if case .absent = self { true } else { false } }
}

struct CoreLoad: Sendable { var load: Double; var group: Int }
struct GPUReading: Sendable { var name: String; var load: Double?; var temperature: Double? }

struct MemoryReading: Sendable {
    var total: Double, app: Double, wired: Double, compressed: Double, swapUsed: Double
    var pressure: Int            // 1 normal, 2 warning, 4 critical, 0 unknown
    var used: Double { app + wired + compressed }
    var fraction: Double { used / total }
}
struct FanReading: Sendable {
    var rpm: Double; var maxRPM: Double?
    var fraction: Double? { maxRPM.map { min(1, max(0, rpm / $0)) } }
}
struct DiskSpace: Sendable { var total: Double; var free: Double; var fraction: Double { (total - free) / total } }
struct Rate: Sendable { var a: Double; var b: Double }   // bytes/s — read/write or down/up
struct BatteryReading: Sendable {
    var fraction: Double, charging: Bool, onAC: Bool, charged: Bool
    var minutes: Int?, watts: Double?, cycles: Int?, temperature: Double?
}

struct Sample: Sendable {
    var time: Double = 0          // CACurrentMediaTime timebase
    var cpu: Double?
    var cores: [CoreLoad] = []
    var gpus: [GPUReading] = []
    var gpu: Double? { gpus.compactMap(\.load).max() }      // the busiest one
    var memory: MemoryReading?
    var fans: Part<[FanReading]> = .unreadable
    var fan: FanReading? { fans.value?.max { ($0.fraction ?? 0) < ($1.fraction ?? 0) } }   // the fastest one
    var space: DiskSpace?
    var memoryTraffic: Double?    // bytes/s compressed, decompressed and swapped
    var diskIO: Rate?
    var net: Rate?
    var battery: Part<BatteryReading> = .unreadable
    var cpuTemp: Double?
}

// MARK: - SMC (read-only)

final class SMC {
    private var conn: io_connect_t = 0
    private struct Info { var size: UInt32; var type: UInt32 }
    private var infos: [UInt32: Info] = [:]
    // Kernel struct SMCParamStruct, 80 bytes: key@0, keyInfo.size@28, keyInfo.type@32,
    // result@40, command@42, index@44, payload@48.
    private var input = [UInt8](repeating: 0, count: 80)
    private var output = [UInt8](repeating: 0, count: 80)

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &conn) == kIOReturnSuccess else { return nil }
    }
    deinit { IOServiceClose(conn) }

    static func code(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
    static func name(_ v: UInt32) -> String {
        String(decoding: [UInt8(v >> 24 & 255), UInt8(v >> 16 & 255), UInt8(v >> 8 & 255), UInt8(v & 255)], as: UTF8.self)
    }
    private func word(_ offset: Int) -> UInt32 {
        output.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
    }
    private func call(key: UInt32, size: UInt32 = 0, command: UInt8, index: UInt32 = 0) -> Bool {
        input.withUnsafeMutableBytes {
            $0.storeBytes(of: key, toByteOffset: 0, as: UInt32.self)
            $0.storeBytes(of: size, toByteOffset: 28, as: UInt32.self)
            $0[42] = command
            $0.storeBytes(of: index, toByteOffset: 44, as: UInt32.self)
        }
        var n = 80
        return IOConnectCallStructMethod(conn, 2, input, 80, &output, &n) == kIOReturnSuccess && output[40] == 0
    }
    func read(_ key: UInt32) -> Double? {
        let info: Info
        if let known = infos[key] { info = known } else {
            guard call(key: key, command: 9) else { return nil }
            info = Info(size: word(28), type: word(32)); infos[key] = info
        }
        guard info.size <= 32, call(key: key, size: info.size, command: 5) else { return nil }
        return Self.decode(type: Self.name(info.type), Array(output[48..<(48 + Int(info.size))]))
    }
    /// Apple silicon and T2 Macs report little-endian floats; older Intel Macs use big-endian fixed point,
    /// named by integer and fraction bits in hex: fpe2 = unsigned 14.2 (fans), sp78 = signed 7.8 (temperatures).
    static func decode(type: String, _ b: [UInt8]) -> Double? {
        let big = b.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        switch type {
        case "flt " where b.count == 4: return Double(b.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
        case "ui8 ", "ui16", "ui32": return Double(big)
        default:
            guard b.count == 2, type.count == 4, let bits = type.last?.hexDigitValue else { return nil }
            if type.hasPrefix("fp") { return Double(big) / Double(1 << bits) }
            if type.hasPrefix("sp") { return Double(Int16(bitPattern: UInt16(big))) / Double(1 << bits) }
            return nil
        }
    }
    /// Whether the controller has this key; nil when the controller itself did not answer.
    func has(_ key: String) -> Bool? {
        if call(key: Self.code(key), command: 9) { return true }
        return output[40] == 0x84 ? false : nil           // 0x84: key not found
    }
    func read(_ key: String) -> Double? { read(Self.code(key)) }

    /// Every key whose name starts with one of the prefixes and currently reads as a plausible temperature.
    func temperatureKeys(prefixes: [String]) -> [String: [UInt32]] {
        var found: [String: [UInt32]] = [:]
        guard let count = read("#KEY") else { return found }
        for i in 0..<UInt32(count) {
            guard call(key: 0, command: 8, index: i) else { continue }
            let key = word(0), n = Self.name(key)
            guard let p = prefixes.first(where: { n.hasPrefix($0) }), let v = read(key), Self.plausible(v) else { continue }
            found[p, default: []].append(key)
        }
        return found
    }
    static func plausible(_ v: Double) -> Bool { v > 10 && v < 125 }
    func average(_ keys: [UInt32]) -> Double? {
        let v = keys.compactMap { read($0) }.filter(Self.plausible)
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }
}

// MARK: - Sampler

/// Reads everything once a second on its own queue. All state below is confined to that queue.
final class Sampler: @unchecked Sendable {
    private let queue = DispatchQueue(label: "macpulse.sampler", qos: .utility)
    private var timer: DispatchSourceTimer?
    private let smc = SMC()
    private var cpuTempKeys: [UInt32] = [], gpuTempKeys: [UInt32] = [], discreteTempKeys: [UInt32] = []
    private var groupOfCPU: [Int] = []
    private var lastTicks: [(busy: UInt32, total: UInt32)] = []
    private var lastNet: [UInt16: (rx: UInt64, tx: UInt64)] = [:]
    private var lastDisk: [UInt64: (r: UInt64, w: UInt64)] = [:]
    private var lastMemoryPages: UInt64?
    private var lastTime = 0.0
    private var tick = 0
    private var fanMax: [Int: Double] = [:]
    private var held = Sample()          // slow-changing values carried between refreshes
    private var detailed = true
    private var gpuTemps: (own: Double?, discrete: Double?) = (nil, nil)

    /// When nobody is looking, skip the sensors that only the window shows.
    func setDetailed(_ on: Bool) { queue.async { self.detailed = on } }

    func start(_ deliver: @escaping @Sendable (Sample) -> Void) {
        queue.async { [self] in
            groupOfCPU = Machine.current.groupOfCPU
            _ = sample()                 // baseline for the delta-based readings
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 0.5, repeating: 1, leeway: .milliseconds(40))
            t.setEventHandler { [self] in deliver(sample()) }
            t.resume()
            timer = t
        }
    }

    private func sample() -> Sample {
        let now = CACurrentMediaTime(), dt = now - lastTime
        var s = held
        s.time = now
        (s.cpu, s.cores) = readCPU()
        s.gpus = readGPUs()
        (s.memory, s.memoryTraffic) = readMemory(dt)
        s.diskIO = readDiskIO(dt)
        s.net = readNetwork(dt)
        if tick % 10 == 0 { s.space = readSpace() }
        if tick % 5 == 0 { s.battery = readBattery() }
        if tick == 2 { findTemperatureKeys() }       // takes a moment, so not before the first figures are up
        if detailed || tick == 0 {
            s.fans = readFans()
            if tick % 3 == 2 {
                s.cpuTemp = smc?.average(cpuTempKeys)
                gpuTemps = (smc?.average(gpuTempKeys), smc?.average(discreteTempKeys))
            }
        }
        for i in s.gpus.indices { s.gpus[i].temperature = isDiscrete(s.gpus[i]) ? gpuTemps.discrete : gpuTemps.own }
        lastTime = now; tick += 1; held = s
        return s
    }

    // CPU ------------------------------------------------------------------
    private func readCPU() -> (Double?, [CoreLoad]) {
        var n: natural_t = 0, info: processor_info_array_t?, count: mach_msg_type_number_t = 0
        guard host_processor_info(Self.host, PROCESSOR_CPU_LOAD_INFO, &n, &info, &count) == KERN_SUCCESS, let info else { return (nil, []) }
        defer { vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), vm_size_t(Int(count) * MemoryLayout<integer_t>.stride)) }
        var ticks: [(busy: UInt32, total: UInt32)] = []
        for c in 0..<Int(n) {
            func v(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[c * Int(CPU_STATE_MAX) + Int(state)]) }
            let busy = v(CPU_STATE_USER) &+ v(CPU_STATE_SYSTEM) &+ v(CPU_STATE_NICE)
            ticks.append((busy, busy &+ v(CPU_STATE_IDLE)))
        }
        defer { lastTicks = ticks }
        guard lastTicks.count == ticks.count else { return (nil, []) }
        var busy = 0.0, total = 0.0, cores: [CoreLoad] = []
        for (i, t) in ticks.enumerated() {
            let b = Double(t.busy &- lastTicks[i].busy), all = Double(t.total &- lastTicks[i].total)
            busy += b; total += all
            cores.append(CoreLoad(load: all > 0 ? min(1, b / all) : 0, group: i < groupOfCPU.count ? groupOfCPU[i] : 0))
        }
        cores = Set(cores.map(\.group)).sorted().flatMap { g in cores.filter { $0.group == g } }
        return (total > 0 ? busy / total : nil, cores)
    }
    private static let host = mach_host_self()

    // GPU ------------------------------------------------------------------
    private func readGPUs() -> [GPUReading] {
        var out: [GPUReading] = []
        Self.each("IOAccelerator") { e in
            let d = Self.property(e, "PerformanceStatistics") as? [String: Any]
            // The second name is what older AMD drivers use.
            let u = (d?["Device Utilization %"] ?? d?["GPU Activity(%)"]) as? NSNumber
            let name = Self.gpuName(e)
            // Nameless and without a usage figure is not a GPU: Rosetta, for one, adds a stand-in like that.
            if name == nil, u == nil { return }
            out.append(GPUReading(name: name ?? "GPU", load: u.map { min(1, max(0, $0.doubleValue / 100)) }))
        }
        return out
    }
    /// The accelerator names itself on Apple silicon; on Intel Macs the name is on the PCI device above it.
    private static func gpuName(_ accelerator: io_registry_entry_t) -> String? {
        func text(_ e: io_registry_entry_t) -> String? {
            switch property(e, "model") {
            case let s as String: s
            case let d as Data: String(decoding: d.prefix { $0 != 0 }, as: UTF8.self)
            default: nil
            }
        }
        if let own = text(accelerator) { return own }
        var e = accelerator
        IOObjectRetain(e)
        defer { IOObjectRelease(e) }
        for _ in 0..<6 {
            var up: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(e, kIOServicePlane, &up) == KERN_SUCCESS else { break }
            IOObjectRelease(e); e = up
            if IOObjectConformsTo(e, "IOPCIDevice") != 0 { return text(e) ?? "GPU" }
        }
        return nil
    }
    private func isDiscrete(_ g: GPUReading) -> Bool { ["AMD", "ATI", "Radeon", "NVIDIA"].contains { g.name.contains($0) } }

    // Temperature --------------------------------------------------------------
    /// Apple documents none of these names. Only families with a well-established meaning are used;
    /// if a chip lacks them the temperature is reported as unavailable rather than guessed from a neighbour.
    private func findTemperatureKeys() {
        guard let smc else { return }
        #if arch(arm64)
        let t = smc.temperatureKeys(prefixes: ["Tp", "Te", "Tg"])
        cpuTempKeys = t["Tp"].map { $0 + (t["Te"] ?? []) } ?? []
        gpuTempKeys = t["Tg"] ?? []
        #else
        func first(_ names: [String]) -> [UInt32] { names.first { smc.read($0).map(SMC.plausible) ?? false }.map { [SMC.code($0)] } ?? [] }
        cpuTempKeys = first(["TC0D", "TC0E", "TC0F", "TCAD", "TC0P"])      // die, then package, then beside it
        gpuTempKeys = first(["TCGC"])                                       // Intel graphics inside the CPU
        discreteTempKeys = first(["TGDD", "TG0D", "TG0P"])
        #endif
    }

    // Memory — same definition as Activity Monitor's "Memory Used" ----------
    private func readMemory(_ dt: Double) -> (MemoryReading?, Double?) {
        var v = vm_statistics64_data_t()
        var n = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &v) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(Self.host, HOST_VM_INFO64, $0, &n) }
        }
        guard r == KERN_SUCCESS else { return (nil, nil) }
        let page = Double(vm_kernel_page_size)        // the kernel's unit, also right under Rosetta
        let moved = v.compressions + v.decompressions + v.swapins + v.swapouts
        let traffic = lastMemoryPages.flatMap { moved >= $0 && dt > 0 ? Double(moved - $0) * page / dt : nil }
        lastMemoryPages = moved
        var swap = xsw_usage(), size = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &size, nil, 0)
        var level: Int32 = 0; size = 4
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
        return (MemoryReading(
            total: Double(ProcessInfo.processInfo.physicalMemory),
            app: max(0, Double(v.internal_page_count) - Double(v.purgeable_count)) * page,
            wired: Double(v.wire_count) * page,
            compressed: Double(v.compressor_page_count) * page,
            swapUsed: Double(swap.xsu_used), pressure: Int(level)), traffic)
    }

    // Fan ------------------------------------------------------------------
    private func readFans() -> Part<[FanReading]> {
        guard let smc else { return .unreadable }
        guard let n = smc.read("FNum") else {
            // No fan keys at all on a controller that answers: the Mac has no fan.
            return smc.has("FNum") == false && smc.has("F0Ac") == false ? .absent : .unreadable
        }
        if n < 1 { return .absent }
        let fans = (0..<min(8, Int(n))).compactMap { i -> FanReading? in
            if fanMax[i] == nil, let m = smc.read("F\(i)Mx"), m > 0 { fanMax[i] = m }
            return smc.read("F\(i)Ac").map { FanReading(rpm: max(0, $0), maxRPM: fanMax[i]) }
        }
        return fans.count == min(8, Int(n)) ? .ok(fans) : .unreadable
    }

    // Disk -----------------------------------------------------------------
    private func readSpace() -> DiskSpace? {
        var f = statfs()
        guard statfs("/System/Volumes/Data", &f) == 0 || statfs("/", &f) == 0, f.f_blocks > 0 else { return nil }
        return DiskSpace(total: Double(f.f_blocks) * Double(f.f_bsize), free: Double(f.f_bavail) * Double(f.f_bsize))
    }

    private func readDiskIO(_ dt: Double) -> Rate? {
        var current: [UInt64: (r: UInt64, w: UInt64)] = [:]
        Self.each("IOBlockStorageDriver") { e in
            // Mounted disk images would count the same bytes twice.
            let proto = IORegistryEntrySearchCFProperty(e, kIOServicePlane, "Protocol Characteristics" as CFString, nil,
                IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? [String: Any]
            if proto?["Physical Interconnect"] as? String == "Virtual Interface" { return }
            guard let d = Self.property(e, "Statistics") as? [String: Any],
                  let r = (d["Bytes (Read)"] as? NSNumber)?.uint64Value,
                  let w = (d["Bytes (Write)"] as? NSNumber)?.uint64Value else { return }
            var id: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(e, &id)
            current[id] = (r, w)
        }
        defer { lastDisk = current }
        guard !current.isEmpty, !lastDisk.isEmpty, dt > 0 else { return nil }
        var a = 0.0, b = 0.0
        for (id, c) in current { if let p = lastDisk[id], c.r >= p.r, c.w >= p.w { a += Double(c.r - p.r); b += Double(c.w - p.w) } }
        return Rate(a: a / dt, b: b / dt)
    }

    // Network — physical en* ports only, so VPN tunnels are not double counted
    private func readNetwork(_ dt: Double) -> Rate? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0 else { return nil }
        len += 2048
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return nil }
        var current: [UInt16: (rx: UInt64, tx: UInt64)] = [:]
        buf.withUnsafeBytes { p in
            var o = 0
            while o + MemoryLayout<if_msghdr>.size <= len {
                let size = Int(p.loadUnaligned(fromByteOffset: o, as: UInt16.self))
                if size == 0 { break }
                if p[o + 3] == UInt8(RTM_IFINFO2), o + MemoryLayout<if_msghdr2>.size <= len {
                    let m = p.loadUnaligned(fromByteOffset: o, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(m.ifm_index), &name) != nil, name[0] == 101, name[1] == 110 { // "en"
                        current[m.ifm_index] = (m.ifm_data.ifi_ibytes, m.ifm_data.ifi_obytes)
                    }
                }
                o += size
            }
        }
        defer { lastNet = current }
        guard !current.isEmpty, !lastNet.isEmpty, dt > 0 else { return nil }
        var a = 0.0, b = 0.0
        for (i, c) in current { if let p = lastNet[i], c.rx >= p.rx, c.tx >= p.tx { a += Double(c.rx - p.rx); b += Double(c.tx - p.tx) } }
        return Rate(a: a / dt, b: b / dt)
    }

    // Battery ----------------------------------------------------------------
    private func readBattery() -> Part<BatteryReading> {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return .unreadable }
        for src in list {
            guard let d = IOPSGetPowerSourceDescription(blob, src)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Double, let mx = d[kIOPSMaxCapacityKey] as? Double, mx > 0 else { continue }
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let mins = d[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
            var b = BatteryReading(fraction: cur / mx, charging: charging,
                                   onAC: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                                   charged: d[kIOPSIsChargedKey] as? Bool ?? false,
                                   minutes: (mins ?? -1) > 0 ? mins : nil)
            Self.each("AppleSmartBattery") { e in
                b.cycles = Self.property(e, "CycleCount") as? Int
                if let v = (Self.property(e, "Voltage") as? NSNumber)?.doubleValue,
                   let a = (Self.property(e, "Amperage") as? NSNumber)?.int64Value { b.watts = v * Double(a) / 1e6 }
                // "Temperature" is in 0.1 K
                if let t = (Self.property(e, "Temperature") as? NSNumber)?.doubleValue {
                    let c = t / 10 - 273.15
                    b.temperature = SMC.plausible(c) ? c : nil
                }
            }
            return .ok(b)
        }
        // Nothing listed: a desktop, unless the hardware itself says a battery is installed.
        var installed = false
        Self.each("AppleSmartBattery") { e in if Self.property(e, "BatteryInstalled") as? Bool == true { installed = true } }
        return installed ? .unreadable : .absent
    }

    // IOKit helpers ----------------------------------------------------------
    private static func property(_ e: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(e, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
    private static func each(_ cls: String, _ body: (io_registry_entry_t) -> Void) {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(cls), &it) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(it) }
        while case let e = IOIteratorNext(it), e != 0 { body(e); IOObjectRelease(e) }
    }
}
