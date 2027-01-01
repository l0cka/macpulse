import AppKit

public enum Format {
    static let missing = "–"

    public static func title(_ snapshot: Snapshot) -> String {
        cpu(snapshot) + temperature(snapshot.cpuTemperature)
    }

    public static func titleLevel(_ snapshot: Snapshot) -> Level {
        let hot = snapshot.thermalState == .serious || snapshot.thermalState == .critical
        return hot ? .critical : Level.temperature(snapshot.cpuTemperature)
    }

    static func coloredTitle(_ title: String, level: Level, font: NSFont) -> NSAttributedString {
        let colored = NSMutableAttributedString(string: title, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        if let color = level.color, let gap = title.range(of: titleGap) {
            colored.addAttribute(.foregroundColor, value: color, range: NSRange(gap.upperBound..., in: title))
        }
        return colored
    }

    private static let titleGap = "  "

    private static func cpu(_ snapshot: Snapshot) -> String {
        let cpu = snapshot.cpu.map { percentKeepingWidth(Int(($0 * 100).rounded())) } ?? missing
        return cpu + titleGap
    }

    static func percentKeepingWidth(_ number: Int) -> String {
        number < 10 ? "\(number)%\u{2007}" : "\(number)%"
    }

    static func percent(_ fraction: Double?) -> String {
        fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? missing
    }

    static func temperature(_ celsius: Double?) -> String {
        celsius.map { "\(Int($0.rounded()))°" } ?? missing
    }

    static func memory(_ used: UInt64?, of total: UInt64) -> String {
        guard let used else { return missing }
        let gigabyte = Double(1 << 30)
        return String(format: "%.1f of %.0f GB", Double(used) / gigabyte, Double(total) / gigabyte)
    }

    static func size(_ bytes: UInt64) -> String {
        let megabytes = Double(bytes) / Double(1 << 20)
        return megabytes < 1000 ? String(format: "%.0f MB", megabytes) : String(format: "%.1f GB", megabytes / 1024)
    }

    static func fans(_ speeds: [Double]) -> String {
        guard !speeds.isEmpty else { return missing }
        if speeds.allSatisfy({ $0 < 1 }) { return "Off" }
        return speeds.map { "\(Int($0.rounded()))" }.joined(separator: " / ") + " rpm"
    }

    static func rate(_ bytesPerSecond: Double?) -> String {
        guard let value = bytesPerSecond else { return missing }
        if value < 1_000_000 { return String(format: "%.0f KB/s", value / 1_000) }
        if value < 1_000_000_000 { return String(format: "%.1f MB/s", value / 1_000_000) }
        return String(format: "%.1f GB/s", value / 1_000_000_000)
    }

    static func disk(_ free: Int64?) -> String {
        free.map { "\($0 / 1_000_000_000) GB free" } ?? missing
    }

    static func battery(_ battery: Battery, temperature celsius: Double?) -> String {
        "\(battery.percent)%, \(battery.state)" + (celsius.map { ", " + temperature($0) } ?? "")
    }

    static func health(_ battery: Battery) -> String {
        [battery.health.map { "\($0)%" }, battery.cycles.map { "\($0) cycles" }]
            .compactMap { $0 }.joined(separator: ", ")
    }

    static func thermal(_ state: ProcessInfo.ThermalState) -> (String, Level) {
        switch state {
        case .nominal: return ("Normal", .normal)
        case .fair: return ("Warm", .normal)
        case .serious: return ("Hot, slowing down", .warning)
        case .critical: return ("Critical", .critical)
        @unknown default: return ("Unknown", .normal)
        }
    }

    static func pressure(_ level: Level) -> String {
        switch level {
        case .normal: return "Normal"
        case .warning: return "High"
        case .critical: return "Critical"
        }
    }
}
