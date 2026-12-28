import Foundation

public struct History: Equatable {
    struct Point: Equatable {
        var time: TimeInterval
        var cpu: Double?
        var temperature: Double?
    }

    static let window: TimeInterval = 600
    static let maximumGap: TimeInterval = 20

    private(set) var points: [Point] = []

    mutating func add(cpu: Double?, temperature: Double?, at time: TimeInterval) {
        points.append(Point(time: time, cpu: cpu, temperature: temperature))
        points.removeAll { $0.time < time - Self.window || $0.time > time }
    }

    func peak(_ value: KeyPath<Point, Double?>) -> Double? {
        points.compactMap { $0[keyPath: value] }.max()
    }

    func lines(_ value: KeyPath<Point, Double?>, in range: ClosedRange<Double>) -> [[CGPoint]] {
        guard let now = points.last?.time else { return [] }
        var lines: [[CGPoint]] = []
        var previous: TimeInterval?
        for point in points {
            guard let reading = point[keyPath: value] else { continue }
            let height = (reading - range.lowerBound) / (range.upperBound - range.lowerBound)
            let position = CGPoint(x: 1 - (now - point.time) / Self.window, y: min(1, max(0, height)))
            if let previous, point.time - previous <= Self.maximumGap {
                lines[lines.count - 1].append(position)
            } else {
                lines.append([position])
            }
            previous = point.time
        }
        return lines
    }
}
