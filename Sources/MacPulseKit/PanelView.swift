import AppKit

public final class PanelView: NSView {
    enum Row: Equatable {
        case meter(String, Double?, String, Level)
        case meterWithTemperature(String, Double?, String, Double?)
        case detail(String, String, Level)
        case heading(String, String)
        case separator

        var height: CGFloat { self == .separator ? 13 : 22 }
    }

    public var snapshot = Snapshot() {
        didSet { reload() }
    }

    private static let width: CGFloat = 300
    private static let inset: CGFloat = 14
    private static let processCount = 4
    private var rows: [Row] = []

    public init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        reload()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public override var isFlipped: Bool { true }

    static func rows(for snapshot: Snapshot) -> [Row] {
        let memory = snapshot.memoryUsed.map { Double($0) / Double(snapshot.memoryTotal) }
        let (thermal, thermalLevel) = Format.thermal(snapshot.thermalState)
        var rows: [Row] = [
            .meterWithTemperature("CPU", snapshot.cpu, Format.percent(snapshot.cpu), snapshot.cpuTemperature),
            .meterWithTemperature("GPU", snapshot.gpu, Format.percent(snapshot.gpu), snapshot.gpuTemperature),
            .meter("Memory", memory, Format.memory(snapshot.memoryUsed, of: snapshot.memoryTotal), snapshot.memoryPressure),
            .separator,
            .detail("Heat", thermal, thermalLevel),
            .detail("Memory pressure", Format.pressure(snapshot.memoryPressure), snapshot.memoryPressure),
            .detail("Fans", Format.fans(snapshot.fans), .normal),
            .detail("Power use", snapshot.watts.map { String(format: "%.0f W", $0) } ?? Format.missing, .normal),
        ]
        if let battery = snapshot.battery {
            rows.append(.detail("Battery", Format.battery(battery, temperature: snapshot.batteryTemperature), Level.batteryTemperature(snapshot.batteryTemperature)))
            rows.append(.detail("Battery health", Format.health(battery), .normal))
        }
        rows += [
            .detail("Network", "↓ \(Format.rate(snapshot.download))   ↑ \(Format.rate(snapshot.upload))", .normal),
            .detail("Disk", Format.disk(snapshot.diskFree), .normal),
            .separator,
            .heading("Top processes", "% of one core"),
        ]
        for index in 0..<processCount {
            let process = index < snapshot.processes.count ? snapshot.processes[index] : nil
            rows.append(.detail(process?.name ?? Format.missing, process.map { String(format: "%.0f%%", $0.percent) } ?? "", .normal))
        }
        return rows
    }

    private func reload() {
        rows = Self.rows(for: snapshot)
        let height = rows.reduce(8) { $0 + $1.height }
        if frame.height != height { setFrameSize(NSSize(width: Self.width, height: height)) }
        setAccessibilityValue(rows.compactMap(Self.spoken).joined(separator: ". "))
        needsDisplay = true
    }

    private static func spoken(_ row: Row) -> String? {
        switch row {
        case .meter(let label, _, let value, _), .detail(let label, let value, _), .heading(let label, let value):
            return "\(label) \(value)"
        case .meterWithTemperature(let label, _, let value, let temperature):
            return "\(label) \(value) \(Format.temperature(temperature))"
        case .separator:
            return nil
        }
    }

    public override func draw(_ dirtyRect: NSRect) {
        var y: CGFloat = 4
        let right = bounds.width - Self.inset
        for row in rows {
            switch row {
            case .meter(let label, let fraction, let value, let level):
                text(label, y: y, right: 90)
                bar(fraction, y: y, right: 176, level: level)
                text(value, y: y, right: right, alignRight: true)
            case .meterWithTemperature(let label, let fraction, let value, let temperature):
                text(label, y: y, right: 90)
                bar(fraction, y: y, right: 176, level: .normal)
                text(value, y: y, right: right - 44, alignRight: true)
                text(Format.temperature(temperature), y: y, right: right, color: Level.temperature(temperature).color ?? .labelColor, alignRight: true)
            case .detail(let label, let value, let level):
                let width = text(value, y: y, right: right, color: level.color ?? .labelColor, alignRight: true)
                text(label, y: y, right: right - width - 8, color: .secondaryLabelColor)
            case .heading(let label, let value):
                text(label, y: y, right: 176, font: .systemFont(ofSize: 11, weight: .semibold))
                text(value, y: y, right: right, color: .secondaryLabelColor, font: .systemFont(ofSize: 11), alignRight: true)
            case .separator:
                NSColor.separatorColor.setFill()
                NSRect(x: Self.inset, y: y + 6, width: right - Self.inset, height: 1).fill()
            }
            y += row.height
        }
    }

    private func bar(_ fraction: Double?, y: CGFloat, right: CGFloat, level: Level) {
        let track = NSRect(x: 76, y: y + 8, width: right - 76, height: 6)
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: track, xRadius: 3, yRadius: 3).fill()
        guard let fraction, fraction > 0 else { return }
        var filled = track
        filled.size.width = max(6, track.width * min(1, fraction))
        (level.color ?? .controlAccentColor).setFill()
        NSBezierPath(roundedRect: filled, xRadius: 3, yRadius: 3).fill()
    }

    @discardableResult
    private func text(
        _ string: String, y: CGFloat, right: CGFloat, color: NSColor = .labelColor,
        font: NSFont = .monospacedDigitSystemFont(ofSize: 13, weight: .regular), alignRight: Bool = false
    ) -> CGFloat {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = alignRight ? .right : .left
        let attributed = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
        let size = attributed.size()
        attributed.draw(in: NSRect(x: Self.inset, y: y + (22 - size.height) / 2, width: right - Self.inset, height: size.height))
        return ceil(size.width)
    }
}
