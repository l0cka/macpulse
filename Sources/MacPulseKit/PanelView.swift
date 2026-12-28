import AppKit

public final class PanelView: NSView {
    enum Row: Equatable {
        case meter(String, Double?, String, Level)
        case meterWithTemperature(String, Double?, String, Double?)
        case detail(String, String, Level)
        case heading(String, String)
        case trends(History)
        case separator

        var height: CGFloat {
            switch self {
            case .separator: return 13
            case .trends: return 50
            default: return 22
            }
        }
    }

    public var snapshot = Snapshot() {
        didSet { reload() }
    }

    private static let width: CGFloat = 300
    private static let inset: CGFloat = 14
    private static let trendGap: CGFloat = 16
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
            .trends(snapshot.history),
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
            .heading("Top CPU", "% of one core"),
        ]
        rows += list(snapshot.topByCPU, count: 4) { String(format: "%.0f%%", $0.percent) }
        rows += [.separator, .heading("Top memory", "approximate")]
        rows += list(snapshot.topByMemory, count: 3) { Format.size($0.memory) }
        return rows
    }

    private static func list(_ processes: [ProcessUsage], count: Int, value: (ProcessUsage) -> String) -> [Row] {
        (0..<count).map { index in
            guard index < processes.count else { return .detail(Format.missing, "", .normal) }
            return .detail(processes[index].name, value(processes[index]), .normal)
        }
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
        case .trends(let history):
            return "Last 10 minutes, CPU peak \(Format.percent(history.peak(\.cpu))), temperature peak \(Format.temperature(history.peak(\.temperature)))"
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
            case .trends(let history):
                let width = (right - Self.inset - Self.trendGap) / 2
                let load = NSRect(x: Self.inset, y: y, width: width, height: row.height)
                trend("CPU, 10 min", history.lines(\.cpu, in: 0...1), peak: Format.percent(history.peak(\.cpu)), in: load)
                trend(
                    "Temp, 10 min", history.lines(\.temperature, in: 30...100), peak: Format.temperature(history.peak(\.temperature)),
                    in: load.offsetBy(dx: width + Self.trendGap, dy: 0))
            case .separator:
                NSColor.separatorColor.setFill()
                NSRect(x: Self.inset, y: y + 6, width: right - Self.inset, height: 1).fill()
            }
            y += row.height
        }
    }

    private func trend(_ label: String, _ lines: [[CGPoint]], peak: String, in area: NSRect) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        text(label, x: area.minX, y: area.minY, right: area.maxX, color: .secondaryLabelColor, font: font)
        text("peak \(peak)", x: area.minX, y: area.minY, right: area.maxX, color: .secondaryLabelColor, font: font, alignRight: true)
        let plot = NSRect(x: area.minX, y: area.minY + 22, width: area.width - 3, height: area.height - 26)
        NSColor.quaternaryLabelColor.setFill()
        NSRect(x: area.minX, y: plot.maxY + 1, width: area.width, height: 1).fill()
        let path = NSBezierPath()
        path.lineWidth = 1.5
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        var end: NSPoint?
        for line in lines {
            for (index, point) in line.enumerated() {
                let position = NSPoint(x: plot.minX + point.x * plot.width, y: plot.maxY - point.y * plot.height)
                if index == 0 { path.move(to: position) } else { path.line(to: position) }
                end = position
            }
        }
        NSColor.controlAccentColor.set()
        path.stroke()
        guard let end else { return }
        NSBezierPath(ovalIn: NSRect(x: end.x - 2.5, y: end.y - 2.5, width: 5, height: 5)).fill()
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
        _ string: String, x: CGFloat = PanelView.inset, y: CGFloat, right: CGFloat, color: NSColor = .labelColor,
        font: NSFont = .monospacedDigitSystemFont(ofSize: 13, weight: .regular), alignRight: Bool = false
    ) -> CGFloat {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = alignRight ? .right : .left
        let attributed = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
        let size = attributed.size()
        attributed.draw(in: NSRect(x: x, y: y + (22 - size.height) / 2, width: right - x, height: size.height))
        return ceil(size.width)
    }
}
