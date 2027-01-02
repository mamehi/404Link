// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import IOKit
import SystemConfiguration

/// How busy this Mac is, for the hub to show. Only public interfaces, so no temperatures. Always asked on one queue: it remembers the time before.
final class Load {
    struct Report: Equatable {
        var name = "", cpu: Int32 = 0, gpu: Int32 = -1 // -1: it does not tell
        var memory: (used: Int32, all: Int32) = (0, 0), disk: (used: Int32, all: Int32) = (0, 0) // MB, GB
        var received: Int32 = 0, sent: Int32 = 0, read: Int32 = 0, written: Int32 = 0 // KB a second

        static func == (one: Report, other: Report) -> Bool {
            one.name == other.name && one.cpu == other.cpu && one.gpu == other.gpu && one.memory == other.memory && one.disk == other.disk
                && one.received == other.received && one.sent == other.sent && one.read == other.read && one.written == other.written
        }
    }
    struct Ticks { var busy: UInt64, all: UInt64 }
    struct Bytes { var received: UInt64, sent: UInt64, at: Double, read: UInt64 = 0, written: UInt64 = 0 }

    /// Fast ones and efficient ones; all in the first where they are alike.
    static let cores: (fast: Int32, efficient: Int32) = {
        guard let efficient = number("hw.perflevel1.physicalcpu"), let fast = number("hw.perflevel0.physicalcpu") else { return (number("hw.physicalcpu") ?? 0, 0) }
        return (fast, efficient)
    }()
    static let gpuCores = gpu()["gpu-core-count"] as? Int32 ?? 0

    private var ticks: Ticks?, bytes: Bytes?

    /// Since the last call. Nil the first time.
    func report() -> Report? {
        let before = (ticks, bytes)
        ticks = Self.ticks()
        bytes = Self.bytes()
        let drives = Self.drives()
        bytes?.read = drives.read
        bytes?.written = drives.written
        guard let old = before.0, let new = ticks, let from = before.1, let to = bytes else { return nil }
        var report = Report(name: SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Mac", cpu: Self.percent(old, new), memory: Self.memory(), disk: Self.disk())
        if let used = (Self.gpu()["PerformanceStatistics"] as? [String: Any])?["Device Utilization %"] as? Int32 { report.gpu = max(0, min(100, used)) }
        report.received = Self.rate(from.received, to.received, to.at - from.at)
        report.sent = Self.rate(from.sent, to.sent, to.at - from.at)
        report.read = Self.rate(from.read, to.read, to.at - from.at)
        report.written = Self.rate(from.written, to.written, to.at - from.at)
        return report
    }

    static func percent(_ old: Ticks, _ new: Ticks) -> Int32 {
        guard new.all > old.all, new.busy >= old.busy else { return 0 }
        return Int32(min(100, (Double(new.busy - old.busy) / Double(new.all - old.all) * 100).rounded()))
    }

    /// 0 also when a network went away and its bytes with it.
    static func rate(_ old: UInt64, _ new: UInt64, _ seconds: Double) -> Int32 {
        guard new > old, seconds > 0 else { return 0 }
        return Int32(min(Double(Int32.max), Double(new - old) / 1000 / seconds))
    }

    private static func number(_ name: String) -> Int32? {
        var value: Int32 = 0, size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 && value > 0 ? value : nil
    }

    private static func ticks() -> Ticks? {
        var info = host_cpu_load_info(), count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let done = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) } }
        guard done == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks, busy = UInt64(user) + UInt64(system) + UInt64(nice)
        return Ticks(busy: busy, all: busy + UInt64(idle))
    }

    /// As in Activity Monitor: of apps, wired and compressed.
    private static func memory() -> (used: Int32, all: Int32) {
        var info = vm_statistics64(), count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self(), all = ProcessInfo.processInfo.physicalMemory
        defer { mach_port_deallocate(mach_task_self_, host) }
        let done = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) } }
        guard done == KERN_SUCCESS else { return (0, Int32(all >> 20)) }
        let apps = UInt64(info.internal_page_count) - min(UInt64(info.internal_page_count), UInt64(info.purgeable_count))
        let used = (apps + UInt64(info.wire_count) + UInt64(info.compressor_page_count)) * UInt64(getpagesize())
        return (Int32(min(used, all) >> 20), Int32(all >> 20))
    }

    /// As in Finder: what it can clear by itself counts as free.
    private static func disk() -> (used: Int32, all: Int32) {
        let values = try? URL(fileURLWithPath: "/System/Volumes/Data").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        guard let all = values?.volumeTotalCapacity, let free = values?.volumeAvailableCapacityForImportantUsage else { return (0, 0) }
        return (Int32(max(0, Int64(all) - free) / 1_000_000_000), Int32(all / 1_000_000_000))
    }

    /// Bytes from and to all drives, those of disk images left out: they are on one of the others.
    private static func drives() -> (read: UInt64, written: UInt64) {
        var found: io_iterator_t = 0, sum: (read: UInt64, written: UInt64) = (0, 0)
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &found) == KERN_SUCCESS else { return sum }
        defer { IOObjectRelease(found) }
        while case let one = IOIteratorNext(found), one != 0 {
            defer { IOObjectRelease(one) }
            let way = IORegistryEntrySearchCFProperty(one, kIOServicePlane, "Protocol Characteristics" as CFString, kCFAllocatorDefault,
                                                      IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? [String: Any]
            if way?["Physical Interconnect"] as? String == "Virtual Interface" { continue }
            let counts = IORegistryEntryCreateCFProperty(one, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any]
            sum.read += (counts?["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            sum.written += (counts?["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return sum
    }

    private static func gpu() -> [String: Any] {
        let found = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        defer { IOObjectRelease(found) }
        var all: Unmanaged<CFMutableDictionary>?
        guard found != 0, IORegistryEntryCreateCFProperties(found, &all, kCFAllocatorDefault, 0) == KERN_SUCCESS else { return [:] }
        return all?.takeRetainedValue() as? [String: Any] ?? [:]
    }

    /// Through all wires and Wi-Fi (en0, en1…); what goes through a VPN goes through one of them too.
    private static func bytes() -> Bytes? {
        var name = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], size = 0
        guard sysctl(&name, 6, nil, &size, nil, 0) == 0 else { return nil }
        var room = [UInt8](repeating: 0, count: size)
        guard sysctl(&name, 6, &room, &size, nil, 0) == 0 else { return nil }
        var sum = Bytes(received: 0, sent: 0, at: ProcessInfo.processInfo.systemUptime), at = 0
        room.withUnsafeBytes { raw in
            while at + MemoryLayout<if_msghdr>.size <= size {
                let head = raw.loadUnaligned(fromByteOffset: at, as: if_msghdr.self)
                if head.ifm_msglen == 0 { return }
                if Int32(head.ifm_type) == RTM_IFINFO2, at + MemoryLayout<if_msghdr2>.size <= size {
                    let one = raw.loadUnaligned(fromByteOffset: at, as: if_msghdr2.self)
                    var text = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(one.ifm_index), &text) != nil, String(cString: text).hasPrefix("en") {
                        sum.received += one.ifm_data.ifi_ibytes
                        sum.sent += one.ifm_data.ifi_obytes
                    }
                }
                at += Int(head.ifm_msglen)
            }
        }
        return sum
    }

    /// 404Link --check
    static func check() {
        precondition(percent(Ticks(busy: 10, all: 100), Ticks(busy: 48, all: 200)) == 38 && percent(Ticks(busy: 9, all: 9), Ticks(busy: 1, all: 2)) == 0)
        precondition(rate(1_000_000, 5_000_000, 2) == 2000 && rate(5, 1, 2) == 0 && rate(0, .max, 1) == .max)
        precondition(drives().read > 0)
        let load = Load()
        precondition(load.report() == nil)
        usleep(200_000)
        guard let now = load.report() else { preconditionFailure("no report") }
        precondition(!now.name.isEmpty && 0...100 ~= now.cpu && -1...100 ~= now.gpu && now.memory.used > 0 && now.memory.used <= now.memory.all
            && now.disk.used > 0 && now.disk.used <= now.disk.all && cores.fast > 0, "\(now)")
        print("Load OK")
    }
}
