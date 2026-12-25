import CoreGraphics
import Foundation
import IOKit.ps
import TopbarCore

/// Показания вкладки «Mac». Читаются только пока вкладка на экране: раз в две секунды, в фоне.
@MainActor
final class MacStatsModel: ObservableObject {
    struct Snapshot: Sendable {
        var cpu: Double?
        var memory: (used: UInt64, total: UInt64)?
        var battery: (percent: Int, isPluggedIn: Bool)?
        var disk: (free: Int64, total: Int64)?
        var network: MacStats.Rates?
        var swap: UInt64?
        var apps: [MacStats.AppLoad]?
    }

    /// Сырые счётчики: доли и скорости считаются по двум таким подряд.
    private struct Reading: Sendable {
        var snapshot = Snapshot()
        var ticks: MacStats.CPUTicks?
        var traffic: [String: MacStats.Traffic]?
        var time = Date()
    }

    @Published private(set) var snapshot = Snapshot()
    private var task: Task<Void, Never>?

    /// Начать читать; `isWanted` проверяется перед каждым чтением, и на «нет» чтение кончается само.
    func start(while isWanted: @escaping @MainActor () -> Bool) {
        guard task == nil else { return }
        task = Task { [weak self] in
            var previous: Reading?
            var pause: UInt64 = 500_000_000   // второй снимок — быстро, чтобы прочерки не висели
            while isWanted() {
                // Под замком и при погасшем экране вкладку никто не видит.
                if !Self.isScreenOff {
                    let reading = await Task.detached(priority: .utility) { Self.read() }.value
                    guard let self else { return }
                    var next = reading.snapshot
                    if let previous {
                        if let a = previous.ticks, let b = reading.ticks { next.cpu = MacStats.cpuLoad(from: a, to: b) }
                        if let a = previous.traffic, let b = reading.traffic {
                            next.network = MacStats.rates(from: a, to: b, seconds: reading.time.timeIntervalSince(previous.time))
                        }
                    }
                    self.snapshot = next
                    previous = reading
                } else {
                    previous = nil
                }
                try? await Task.sleep(nanoseconds: pause)
                pause = 2_000_000_000
            }
            // Старые цифры при следующем открытии выглядели бы свежими.
            self?.snapshot = Snapshot()
            self?.task = nil
        }
    }

    static var isScreenOff: Bool {
        CGDisplayIsAsleep(CGMainDisplayID()) != 0
            || (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
    }

    // MARK: чтение

    private nonisolated static let host = mach_host_self()

    private nonisolated static func read() -> Reading {
        var reading = Reading(ticks: cpuTicks(), traffic: traffic())
        reading.snapshot.memory = memory()
        reading.snapshot.battery = battery()
        reading.snapshot.disk = disk()
        reading.snapshot.swap = swap()
        reading.snapshot.apps = processes().map { MacStats.topApps(ps: $0) }
        return reading
    }

    private nonisolated static func cpuTicks() -> MacStats.CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        return .init(busy: user &+ system &+ nice, idle: idle)
    }

    private nonisolated static func memory() -> (used: UInt64, total: UInt64)? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        var pageSize: vm_size_t = 0
        guard result == KERN_SUCCESS, host_page_size(host, &pageSize) == KERN_SUCCESS else { return nil }
        let used = MacStats.memoryUsed(internalPages: UInt64(info.internal_page_count), purgeable: UInt64(info.purgeable_count),
                                       wired: UInt64(info.wire_count), compressed: UInt64(info.compressor_page_count),
                                       pageSize: UInt64(pageSize))
        return (used, ProcessInfo.processInfo.physicalMemory)
    }

    private nonisolated static func swap() -> UInt64? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 ? usage.xsu_used : nil
    }

    private nonisolated static func traffic() -> [String: MacStats.Traffic]? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var result: [String: MacStats.Traffic] = [:]
        var next = list
        while let item = next {
            next = item.pointee.ifa_next
            guard item.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let data = item.pointee.ifa_data else { continue }
            let counters = data.assumingMemoryBound(to: if_data.self).pointee
            result[String(cString: item.pointee.ifa_name)] = .init(received: counters.ifi_ibytes, sent: counters.ifi_obytes)
        }
        return result
    }

    private nonisolated static func battery() -> (percent: Int, isPluggedIn: Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return (current * 100 / max, d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }

    private nonisolated static func disk() -> (free: Int64, total: Int64)? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: keys),
              let free = values.volumeAvailableCapacityForImportantUsage, let total = values.volumeTotalCapacity, total > 0 else { return nil }
        return (free, Int64(total))
    }

    /// `ps` видит и системные процессы, которые самому приложению загрузку не отдают.
    private nonisolated static func processes() -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-A", "-o", "pcpu=,comm="]
        // Запущенному из Finder приложению язык не передан, и `ps` калечит русские пути.
        process.environment = ["LC_ALL": "en_US.UTF-8"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}
