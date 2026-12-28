import AppKit

public enum Level: Equatable {
    case normal, warning, critical

    public static func temperature(_ celsius: Double?) -> Level {
        guard let celsius else { return .normal }
        return celsius >= 90 ? .critical : celsius >= 75 ? .warning : .normal
    }

    static func batteryTemperature(_ celsius: Double?) -> Level {
        guard let celsius else { return .normal }
        return celsius >= 50 ? .critical : celsius >= 45 ? .warning : .normal
    }

    public var color: NSColor? {
        switch self {
        case .normal: return nil
        case .warning: return .systemYellow
        case .critical: return .systemRed
        }
    }
}

public struct Battery: Equatable {
    public var percent: Int
    public var state: String
    public var health: Int?
    public var cycles: Int?
}

public struct ProcessUsage: Equatable {
    public enum Owner: Equatable {
        case app(String), system, other
    }

    public var name: String
    public var percent: Double
    public var memory: UInt64 = 0
    public var owner: Owner = .other

    static func owner(ofPath path: String) -> Owner {
        let systemPaths = ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"]
        let appPaths = ["/System/Applications/", "/System/Cryptexes/App/"]
        if systemPaths.contains(where: path.hasPrefix), !appPaths.contains(where: path.hasPrefix) { return .system }
        guard let app = path.split(separator: "/").first(where: { $0.hasSuffix(".app") }) else { return .other }
        return .app(String(app.dropLast(4)))
    }
}

public struct Snapshot {
    public var cpu: Double?
    public var cpuTemperature: Double?
    public var gpu: Double?
    public var gpuTemperature: Double?
    public var memoryUsed: UInt64?
    public var memoryTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
    public var memoryPressure: Level = .normal
    public var thermalState: ProcessInfo.ThermalState = .nominal
    public var fans: [Double] = []
    public var watts: Double?
    public var battery: Battery?
    public var batteryTemperature: Double?
    public var download: Double?
    public var upload: Double?
    public var diskFree: Int64?
    public var diskTotal: Int64?
    public var topByCPU: [ProcessUsage] = []
    public var topByMemory: [ProcessUsage] = []
    public var history = History()

    public init() {}
}
