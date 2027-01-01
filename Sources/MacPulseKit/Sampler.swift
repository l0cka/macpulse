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
    private var owners: [String: (name: String, owner: ProcessUsage.Owner)] = [:]
    private var gpuTemperatureDue = Due(every: 14)
    private var batteryTemperatureDue = Due(every: 29)
    private var batteryDue = Due(every: 10)
    private var diskDue = Due(every: 30)
    private var processesDue = Due(every: 3.5)

    struct Due {
        let every: TimeInterval
        private var last: TimeInterval?

        init(every: TimeInterval) { self.every = every }

        mutating func check(at time: TimeInterval, force: Bool = false) -> Bool {
            if !force, let last, time >= last, time - last < every { return false }
            last = time
            return true
        }
    }

    public init() {
        let sensors = smc?.keys(withPrefixes: ["Tp", "Tg", "TB"]) ?? []
        cpuSensors = sensors.filter { $0.hasPrefix("Tp") }
        gpuSensors = sensors.filter { $0.hasPrefix("Tg") }
        batterySensors = sensors.filter { $0.hasPrefix("TB") && $0.hasSuffix("T") }
        fanCount = Int(smc?.value("FNum") ?? 0)
    }

    public func sample(full: Bool) -> Snapshot {
        let now = Self.clock()
        sampleCPU()
        sampleNetwork()
        last.cpuTemperature = temperature(cpuSensors)
        last.thermalState = ProcessInfo.processInfo.thermalState
        last.memoryPressure = Self.memoryPressure()
        let isWarm = Self.hottest(last) >= Self.warmFrom
        if gpuTemperatureDue.check(at: now, force: full || isWarm) { last.gpuTemperature = temperature(gpuSensors) }
        let hottest = Self.hottest(last)
        if full || hottest >= AlertKind.idleLoadMattersFrom { last.gpu = Self.gpuUsage() }
        if full || hottest >= AlertKind.fansMatterFrom { last.fans = (0..<fanCount).compactMap { smc?.value("F\($0)Ac") } }
        if batteryTemperatureDue.check(at: now) {
            last.batteryTemperature = batterySensors.compactMap { smc?.value($0) }.filter { $0 > 0 && $0 < 100 }.max()
        }
        if full {
            last.memoryUsed = Self.memoryUsed()
            last.watts = smc?.value("PSTR")
            if batteryDue.check(at: now) { last.battery = Self.battery() }
            if diskDue.check(at: now) { sampleDisk() }
            if processesDue.check(at: now) { sampleProcesses() }
        }
        last.history.add(cpu: last.cpu, temperature: last.cpuTemperature, at: now)
        return last
    }

    private static let warmFrom: Double = 65

    private static func hottest(_ snapshot: Snapshot) -> Double {
        max(snapshot.cpuTemperature ?? 0, snapshot.gpuTemperature ?? 0)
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

    static func parseProcesses(
        _ output: Data, owners: inout [String: (name: String, owner: ProcessUsage.Owner)]
    ) -> [ProcessUsage] {
        var seen: [String: (name: String, owner: ProcessUsage.Owner)] = [:]
        let processes = output.withUnsafeBytes { buffer in
            buffer.split(separator: UInt8(ascii: "\n")).compactMap { line -> ProcessUsage? in
                let parts = line.split(separator: UInt8(ascii: " "), maxSplits: 2)
                guard parts.count == 3, let percent = Double(String(decoding: parts[0], as: UTF8.self)),
                      let kilobytes = UInt64(String(decoding: parts[1], as: UTF8.self)) else { return nil }
                let path = String(decoding: parts[2], as: UTF8.self)
                let known = seen[path] ?? owners[path] ?? identify(path)
                seen[path] = known
                return known.name == "ps" ? nil : ProcessUsage(name: known.name, percent: percent, memory: kilobytes * 1024, owner: known.owner)
            }
        }
        owners = seen
        return processes
    }

    private static func identify(_ padded: String) -> (name: String, owner: ProcessUsage.Owner) {
        let path = padded.trimmingCharacters(in: .whitespaces)
        return (path.split(separator: "/").last.map(String.init) ?? path, ProcessUsage.owner(ofPath: path))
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

    static func readTraffic() -> Traffic? {
        var query: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&query, 6, nil, &length, nil, 0) == 0 else { return nil }
        length += 4096
        return withUnsafeTemporaryAllocation(byteCount: length, alignment: 8) { buffer in
            guard sysctl(&query, 6, buffer.baseAddress, &length, nil, 0) == 0 else { return nil }
            var result = Traffic(received: 0, sent: 0, time: ProcessInfo.processInfo.systemUptime)
            let headerSize = MemoryLayout<if_msghdr2>.size
            let nameOffset = headerSize + MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data)!
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = buffer.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + nameOffset + 2 <= length,
                   buffer[offset + nameOffset] == UInt8(ascii: "e"), buffer[offset + nameOffset + 1] == UInt8(ascii: "n") {
                    let message = buffer.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    result.received += message.ifm_data.ifi_ibytes
                    result.sent += message.ifm_data.ifi_obytes
                }
                offset += Int(header.ifm_msglen)
            }
            return result
        }
    }

    private func sampleProcesses() {
        let processes = Self.grouped(Self.parseProcesses(Self.processList(), owners: &owners))
        last.topByCPU = Self.top(4, of: processes, by: \.percent)
        last.topByMemory = Self.top(3, of: processes, by: \.memory)
    }

    private static func processList() -> Data {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-Axo", "pcpu,rss,comm"]
        process.environment = ["LC_ALL": "C"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return Data() }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return data
    }
}
