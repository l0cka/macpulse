import Foundation
import IOKit

public final class Sampler {
    struct Traffic {
        var received: UInt64
        var sent: UInt64
        var time: TimeInterval
    }

    private let smc = SMC()
    private let cpuSensors: [String]
    private let gpuSensors: [String]
    private let batterySensors: [String]
    private let fanCount: Int
    private var ticks: [UInt32]?
    private var traffic: Traffic?
    private var last = Snapshot()

    public init() {
        let sensors = smc?.keys(withPrefixes: ["Tp", "Tg", "TB"]) ?? []
        cpuSensors = sensors.filter { $0.hasPrefix("Tp") }
        gpuSensors = sensors.filter { $0.hasPrefix("Tg") }
        batterySensors = sensors.filter { $0.hasPrefix("TB") && $0.hasSuffix("T") }
        fanCount = Int(smc?.value("FNum") ?? 0)
    }

    public func sample(full: Bool) -> Snapshot {
        sampleCPU()
        sampleNetwork()
        last.cpuTemperature = temperature(cpuSensors)
        last.thermalState = ProcessInfo.processInfo.thermalState
        last.gpu = Self.gpuUsage()
        last.gpuTemperature = temperature(gpuSensors)
        last.memoryPressure = Self.memoryPressure()
        last.fans = (0..<fanCount).compactMap { smc?.value("F\($0)Ac") }
        last.batteryTemperature = batterySensors.compactMap { smc?.value($0) }.filter { $0 > 0 && $0 < 100 }.max()
        if full {
            last.memoryUsed = Self.memoryUsed()
            last.watts = smc?.value("PSTR")
            last.battery = Self.battery()
            sampleDisk()
            let processes = Self.processes()
            last.topByCPU = Self.top(4, of: processes, by: \.percent)
            last.topByMemory = Self.top(3, of: processes, by: \.memory)
        }
        last.history.add(cpu: last.cpu, temperature: last.cpuTemperature, at: Self.clock())
        return last
    }

    static func usage(from old: [UInt32], to new: [UInt32]) -> Double? {
        let delta = zip(new, old).map { UInt64($0 &- $1) }
        let total = delta.reduce(0, +)
        guard total > 0 else { return nil }
        return Double(total - delta[Int(CPU_STATE_IDLE)]) / Double(total)
    }

    static func rate(from old: UInt64, to new: UInt64, seconds: TimeInterval) -> Double? {
        guard new >= old, seconds > 0 else { return nil }
        return Double(new - old) / seconds
    }

    static func average(_ readings: [Double]) -> Double? {
        let valid = readings.filter { $0 > 10 && $0 < 130 }
        return valid.isEmpty ? nil : valid.reduce(0, +) / Double(valid.count)
    }

    static func parseProcesses(_ output: String) -> [ProcessUsage] {
        output.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let percent = Double(parts[0]), let kilobytes = UInt64(parts[1]) else { return nil }
            let path = parts[2].trimmingCharacters(in: .whitespaces)
            let name = path.split(separator: "/").last.map(String.init) ?? path
            return name == "ps" ? nil : ProcessUsage(name: name, percent: percent, memory: kilobytes * 1024, owner: ProcessUsage.owner(ofPath: path))
        }
    }

    static func grouped(_ processes: [ProcessUsage]) -> [ProcessUsage] {
        var groups: [String: ProcessUsage] = [:]
        for process in processes {
            var usage = process
            if case .app(let app) = process.owner { usage.name = app }
            let key = "\(usage.owner) \(usage.name)"
            if let group = groups[key] {
                usage.percent += group.percent
                usage.memory += group.memory
            }
            groups[key] = usage
        }
        return Array(groups.values)
    }

    static func top<Value: Comparable>(_ limit: Int, of processes: [ProcessUsage], by value: KeyPath<ProcessUsage, Value>) -> [ProcessUsage] {
        Array(processes.sorted {
            $0[keyPath: value] == $1[keyPath: value] ? $0.name < $1.name : $0[keyPath: value] > $1[keyPath: value]
        }.prefix(limit))
    }

    private static func clock() -> TimeInterval {
        TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000
    }

    private func temperature(_ sensors: [String]) -> Double? {
        Self.average(sensors.compactMap { smc?.value($0) })
    }

    private func sampleCPU() {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(Self.host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return }
        let new = [load.cpu_ticks.0, load.cpu_ticks.1, load.cpu_ticks.2, load.cpu_ticks.3]
        if let ticks, let usage = Self.usage(from: ticks, to: new) { last.cpu = usage }
        ticks = new
    }

    private func sampleNetwork() {
        guard let new = Self.readTraffic() else { return }
        if let old = traffic {
            let seconds = new.time - old.time
            last.download = Self.rate(from: old.received, to: new.received, seconds: seconds)
            last.upload = Self.rate(from: old.sent, to: new.sent, seconds: seconds)
        }
        traffic = new
    }

    private func sampleDisk() {
        let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        last.diskFree = values?.volumeAvailableCapacityForImportantUsage
        last.diskTotal = values?.volumeTotalCapacity.map(Int64.init)
    }

    private static let host = mach_host_self()

    private static func gpuUsage() -> Double? {
        guard let statistics = property("PerformanceStatistics", ofService: "IOAccelerator") as? [String: Any],
              let percent = statistics["Device Utilization %"] as? Int else { return nil }
        return Double(percent) / 100
    }

    private static func memoryUsed() -> UInt64? {
        var statistics = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &statistics) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        let app = UInt64(statistics.internal_page_count) - min(UInt64(statistics.purgeable_count), UInt64(statistics.internal_page_count))
        return (app + UInt64(statistics.wire_count) + UInt64(statistics.compressor_page_count)) * UInt64(getpagesize())
    }

    private static func memoryPressure() -> Level {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
        return level >= 4 ? .critical : level >= 2 ? .warning : .normal
    }

    private static func battery() -> Battery? {
        let service = "AppleSmartBattery"
        guard let percent = property("CurrentCapacity", ofService: service) as? Int else { return nil }
        let charging = property("IsCharging", ofService: service) as? Bool ?? false
        let connected = property("ExternalConnected", ofService: service) as? Bool ?? false
        let details = property("BatteryData", ofService: service) as? [String: Any] ?? [:]
        var health: Int?
        if let full = details["NominalChargeCapacity"] as? Int, let design = details["DesignCapacity"] as? Int, design > 0 {
            health = min(100, Int((Double(full) / Double(design) * 100).rounded()))
        }
        return Battery(
            percent: percent,
            state: charging ? "charging" : connected ? "plugged in" : "on battery",
            health: health,
            cycles: property("CycleCount", ofService: service) as? Int)
    }

    private static func property(_ name: String, ofService className: String) -> Any? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(className))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func readTraffic() -> Traffic? {
        var query: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&query, 6, nil, &length, nil, 0) == 0 else { return nil }
        length += 4096
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&query, 6, &buffer, &length, nil, 0) == 0 else { return nil }
        var result = Traffic(received: 0, sent: 0, time: ProcessInfo.processInfo.systemUptime)
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(message.ifm_index), &name) != nil, String(cString: name).hasPrefix("en") {
                        result.received += message.ifm_data.ifi_ibytes
                        result.sent += message.ifm_data.ifi_obytes
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return result
    }

    private static func processes() -> [ProcessUsage] {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-Axo", "pcpu,rss,comm"]
        process.environment = ["LC_ALL": "C"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return grouped(parseProcesses(String(decoding: data, as: UTF8.self)))
    }
}
