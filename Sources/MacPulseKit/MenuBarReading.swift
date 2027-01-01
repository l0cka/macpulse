import Foundation

public struct MenuBarReading: Equatable {
    public var load: Int?
    public var temperature: Int?
    public var level: Level = .normal

    public init() {}

    public init(_ snapshot: Snapshot) {
        load = snapshot.cpu.map { Int(($0 * 100).rounded()) }
        temperature = snapshot.cpuTemperature.map { Int($0.rounded()) }
        let hot = snapshot.thermalState == .serious || snapshot.thermalState == .critical
        level = hot ? .critical : Level.temperature(snapshot.cpuTemperature)
    }

    public var spoken: String {
        "CPU \(load.map { "\($0)%" } ?? Format.missing), \(temperature.map { "\($0)°" } ?? Format.missing)"
    }
}
