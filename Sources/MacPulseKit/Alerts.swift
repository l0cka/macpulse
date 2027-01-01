import Foundation

public enum AlertKind: CaseIterable {
    case fansStopped, throttling, hotWhileIdle, sustainedHeat, hotBattery, memoryCritical

    static let fansMatterFrom: Double = 85
    static let idleLoadMattersFrom: Double = 75

    var isChipHeat: Bool {
        switch self {
        case .fansStopped, .throttling, .hotWhileIdle, .sustainedHeat: return true
        case .hotBattery, .memoryCritical: return false
        }
    }

    var requiredSeconds: TimeInterval {
        switch self {
        case .throttling: return 30
        case .fansStopped, .memoryCritical: return 60
        case .hotWhileIdle, .sustainedHeat, .hotBattery: return 300
        }
    }

    func applies(to snapshot: Snapshot) -> Bool {
        let hottest = max(snapshot.cpuTemperature ?? 0, snapshot.gpuTemperature ?? 0)
        switch self {
        case .fansStopped:
            return hottest >= Self.fansMatterFrom && !snapshot.fans.isEmpty && snapshot.fans.allSatisfy { $0 < 1 }
        case .throttling:
            return snapshot.thermalState == .serious || snapshot.thermalState == .critical
        case .hotWhileIdle:
            guard let cpu = snapshot.cpu, let gpu = snapshot.gpu else { return false }
            return hottest >= Self.idleLoadMattersFrom && cpu < 0.2 && gpu < 0.2
        case .sustainedHeat:
            return hottest >= 90
        case .hotBattery:
            return (snapshot.batteryTemperature ?? 0) >= 45
        case .memoryCritical:
            return snapshot.memoryPressure == .critical
        }
    }
}

public struct AlertMonitor {
    private static let grace: TimeInterval = 30
    private static let cooldown: TimeInterval = 3600
    private var active: [AlertKind: (start: TimeInterval, last: TimeInterval)] = [:]
    private var fired: [AlertKind: TimeInterval] = [:]

    public init() {}

    public mutating func update(_ snapshot: Snapshot, at time: TimeInterval) -> [AlertKind] {
        var due: [AlertKind] = []
        for kind in AlertKind.allCases {
            if kind.applies(to: snapshot) {
                active[kind] = (active[kind]?.start ?? time, time)
            } else if let last = active[kind]?.last, time - last > Self.grace {
                active[kind] = nil
            }
            guard let state = active[kind], state.last == time, time - state.start >= kind.requiredSeconds else { continue }
            if isQuiet(kind, at: time) { continue }
            fired[kind] = time
            due.append(kind)
        }
        return due
    }

    private func isQuiet(_ kind: AlertKind, at time: TimeInterval) -> Bool {
        let order = AlertKind.allCases
        let rank = order.firstIndex(of: kind)!
        return order.enumerated().contains { index, other in
            guard let last = fired[other], time - last < Self.cooldown else { return false }
            return other == kind || (kind.isChipHeat && other.isChipHeat && index < rank)
        }
    }
}

public struct AlertMessage: Equatable {
    public let title: String
    public let body: String

    public init(_ kind: AlertKind, snapshot: Snapshot) {
        let temperature = Format.temperature([snapshot.cpuTemperature, snapshot.gpuTemperature].compactMap { $0 }.max())
        let culprit = Self.advice(for: snapshot.topByCPU.first)
        switch kind {
        case .fansStopped:
            title = "Hot, but the fans are off (\(temperature))"
            body = "Save your work and shut down to let it cool. If this happens again, contact Apple Support, as it may be a fan fault."
        case .throttling:
            title = "Your Mac is slowing down to cool off (\(temperature))"
            body = "\(culprit) Move it to a hard, cool surface with the vents clear."
        case .hotWhileIdle:
            title = "Hot without much running (\(temperature))"
            body = "Check the vents aren't covered by a bed, cushion or your lap, and move it out of the sun or warm air."
        case .sustainedHeat:
            title = "Very hot for 5 minutes (\(temperature))"
            body = "\(culprit) If you're expecting heavy work, this is OK. Keep the vents clear."
        case .hotBattery:
            title = "Battery is hot (\(Format.temperature(snapshot.batteryTemperature)))"
            body = "Unplug the charger and move your Mac somewhere cooler until it drops below 40°. Heat ages the battery."
        case .memoryCritical:
            title = "Memory is nearly full"
            body = Self.memoryAdvice(for: snapshot.topByMemory)
        }
    }

    static func memoryAdvice(for processes: [ProcessUsage]) -> String {
        let biggest = processes.first { $0.owner != .system && $0.memory >= 1 << 30 }
        guard let biggest else {
            return "Save your work, then quit apps you aren't using. Activity Monitor's Memory tab shows the biggest ones."
        }
        let usage = "\(biggest.name) is using about \(Format.size(biggest.memory))."
        if case .app = biggest.owner { return "\(usage) Save your work, then quit it if you don't need it." }
        return "\(usage) Save your work, then check whether you still need it running."
    }

    static func advice(for process: ProcessUsage?) -> String {
        guard let process, process.percent >= 50 else { return "Pause any heavy work." }
        switch process.owner {
        case .app(let name): return "\(name) is using the most CPU. Pause its work, or quit it if you don't need it."
        case .system: return "macOS is busy with \(process.name), which normally finishes by itself. Pause other heavy work."
        case .other: return "\(process.name) is using the most CPU. Check whether you still need it running."
        }
    }
}
