import AppKit
import Testing
@testable import MacPulseKit

@Test func cpuUsageHandlesCounterWrap() {
    #expect(Sampler.usage(from: [UInt32.max - 9, 0, 0, 0], to: [15, 0, 75, 0]) == 0.25)
    #expect(Sampler.usage(from: [1, 1, 1, 1], to: [1, 1, 1, 1]) == nil)
}

@Test func networkRateIgnoresCounterReset() {
    #expect(Sampler.rate(from: 1_000, to: 5_000, seconds: 2) == 2_000)
    #expect(Sampler.rate(from: 5_000, to: 0, seconds: 2) == nil)
}

@Test func averageSkipsDeadSensors() {
    #expect(Sampler.average([0, 40, 50, 500]) == 45)
    #expect(Sampler.average([]) == nil)
}

@Test func processNamesKeepSpaces() {
    let output = " %CPU    RSS COMM\n 99.5   1000 /bin/ps\n 41.0   2048 /Applications/Google Chrome.app/Contents/Helpers/Google Chrome Helper\n  3.2    512 /System/Library/WindowServer\n"
    var owners: [String: (name: String, owner: ProcessUsage.Owner)] = ["/gone": ("gone", .other)]
    let expected = [
        ProcessUsage(name: "Google Chrome Helper", percent: 41, memory: 2 << 20, owner: .app("Google Chrome")),
        ProcessUsage(name: "WindowServer", percent: 3.2, memory: 1 << 19, owner: .system),
    ]
    #expect(Sampler.parseProcesses(Data(output.utf8), owners: &owners) == expected)
    #expect(owners["/gone"] == nil)
    #expect(Sampler.parseProcesses(Data(output.utf8), owners: &owners) == expected)
}

@Test func slowReadingsWaitUntilDue() {
    var due = Sampler.Due(every: 30)
    let results = [100.0, 129, 130].map { due.check(at: $0) }
    #expect(results == [true, false, true])
    let forced = due.check(at: 131, force: true)
    let later = [160.0, 5].map { due.check(at: $0) }
    #expect(forced && later == [false, true])
}

@Test func networkCountersMatchTheSystem() throws {
    func expected() -> UInt32 {
        var first: UnsafeMutablePointer<ifaddrs>?
        getifaddrs(&first)
        defer { freeifaddrs(first) }
        return sequence(first: first, next: { $0?.pointee.ifa_next }).reduce(UInt32(0)) { total, item in
            guard let entry = item?.pointee, entry.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  String(cString: entry.ifa_name).hasPrefix("en"), let data = entry.ifa_data else { return total }
            return total &+ data.assumingMemoryBound(to: if_data.self).pointee.ifi_ibytes
        }
    }
    let before = expected()
    let traffic = try #require(Sampler.readTraffic())
    #expect(UInt32(truncatingIfNeeded: traffic.received) &- before <= expected() &- before)
}

@Test func helpersAreAddedToTheirApp() {
    let groups = Sampler.grouped([
        ProcessUsage(name: "Brave Browser", percent: 10, memory: 100, owner: .app("Brave Browser")),
        ProcessUsage(name: "Brave Browser Helper", percent: 30, memory: 700, owner: .app("Brave Browser")),
        ProcessUsage(name: "node", percent: 35, memory: 200, owner: .other),
        ProcessUsage(name: "node", percent: 1, memory: 300, owner: .other),
        ProcessUsage(name: "node", percent: 2, memory: 50, owner: .system),
    ])
    #expect(groups.count == 3)
    #expect(Sampler.top(1, of: groups, by: \.percent) == [ProcessUsage(name: "Brave Browser", percent: 40, memory: 800, owner: .app("Brave Browser"))])
    #expect(Sampler.top(2, of: groups, by: \.memory).map(\.memory) == [800, 500])
}

@Test func memoryAlertNamesTheBiggestAppItIsSafeToQuit() {
    var snapshot = Snapshot()
    snapshot.topByMemory = [
        ProcessUsage(name: "WindowServer", percent: 0, memory: 9 << 30, owner: .system),
        ProcessUsage(name: "Brave Browser", percent: 0, memory: 9 << 29, owner: .app("Brave Browser")),
    ]
    #expect(AlertMessage(.memoryCritical, snapshot: snapshot).body == "Brave Browser is using about 4.5 GB. Save your work, then quit it if you don't need it.")
    snapshot.topByMemory[1].owner = .other
    #expect(!AlertMessage(.memoryCritical, snapshot: snapshot).body.contains("quit"))
    snapshot.topByMemory.removeLast()
    #expect(AlertMessage(.memoryCritical, snapshot: snapshot).body.contains("Activity Monitor"))
}

@Test func historyKeepsTenMinutes() {
    var history = History()
    for time in stride(from: 0.0, through: 3600, by: 5) {
        history.add(cpu: time == 0 ? 1 : 0.5, temperature: 65, at: time)
    }
    #expect(history.points.count == 121)
    #expect(history.points.first?.time == 3000)
    #expect(history.peak(\.cpu) == 0.5)
    let line = history.lines(\.temperature, in: 30...100)
    #expect(line.count == 1)
    #expect(line.first?.first == CGPoint(x: 0, y: 0.5))
    #expect(line.first?.last == CGPoint(x: 1, y: 0.5))
}

@Test func historyBreaksTheLineAcrossSleep() {
    var history = History()
    for time in [0.0, 5, 10, 200, 205] { history.add(cpu: 0.2, temperature: nil, at: time) }
    #expect(history.lines(\.cpu, in: 0...1).map(\.count) == [3, 2])
    #expect(history.lines(\.temperature, in: 30...100).isEmpty)
    #expect(history.peak(\.temperature) == nil)
}

@Test func smcDecoding() {
    #expect(SMC.decode([0, 0, 0x3C, 0x42], type: "flt ") == 47)
    #expect(SMC.decode([1, 2], type: "ui16") == 258)
    #expect(SMC.string(SMC.encode("Tp00")) == "Tp00")
}

@Test func formatting() {
    #expect(Format.fans([0, 0]) == "Off")
    #expect(Format.fans([1350, 1400.4]) == "1350 / 1400 rpm")
    #expect(Format.size(877 << 20) == "877 MB")
    #expect(Format.size(1010 << 20) == "1.0 GB")
    #expect(Format.rate(1_250_000) == "1.2 MB/s")
    var snapshot = Snapshot()
    snapshot.cpu = 0.07
    snapshot.cpuTemperature = 46.6
    #expect(Format.title(snapshot) == "7%\u{2007}  47°")
}

@Test func temperatureColors() {
    #expect(Level.temperature(nil) == .normal)
    #expect(Level.temperature(74.9) == .normal)
    #expect(Level.temperature(75) == .warning)
    #expect(Level.temperature(90) == .critical)
    let font = NSFont.systemFont(ofSize: 12)
    var snapshot = Snapshot()
    snapshot.cpu = 0.5
    snapshot.cpuTemperature = 50
    #expect(Format.titleLevel(snapshot) == .normal)
    snapshot.cpuTemperature = 80
    #expect(Format.titleLevel(snapshot) == .warning)
    let title = Format.coloredTitle(Format.title(snapshot), level: .warning, font: font)
    #expect(title.string == Format.title(snapshot))
    #expect(title.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == .labelColor)
    #expect(title.attribute(.foregroundColor, at: 6, effectiveRange: nil) as? NSColor == .systemYellow)
    snapshot.thermalState = .serious
    #expect(Format.titleLevel(snapshot) == .critical)
}

private func hotSnapshot(cpu: Double = 0.9, temperature: Double = 95) -> Snapshot {
    var snapshot = Snapshot()
    snapshot.cpu = cpu
    snapshot.gpu = 0
    snapshot.cpuTemperature = temperature
    snapshot.fans = [3000, 3000]
    return snapshot
}

@Test func sustainedHeatAlertsOncePerHour() {
    var monitor = AlertMonitor()
    var alerts: [TimeInterval] = []
    for time in stride(from: 0.0, through: 4000, by: 5) where !monitor.update(hotSnapshot(), at: time).isEmpty {
        alerts.append(time)
    }
    #expect(alerts == [300, 3900])
}

@Test func briefHeatDoesNotAlert() {
    var monitor = AlertMonitor()
    for time in stride(from: 0.0, through: 3000, by: 5) {
        let hot = time.truncatingRemainder(dividingBy: 400) < 250
        #expect(monitor.update(hotSnapshot(temperature: hot ? 95 : 60), at: time).isEmpty)
    }
}

@Test func worseHeatStillAlertsButLesserHeatStaysQuiet() {
    var monitor = AlertMonitor()
    _ = monitor.update(hotSnapshot(), at: 0)
    #expect(monitor.update(hotSnapshot(), at: 300) == [.sustainedHeat])
    var worse = hotSnapshot()
    worse.thermalState = .serious
    _ = monitor.update(worse, at: 305)
    #expect(monitor.update(worse, at: 335) == [.throttling])
    var fresh = AlertMonitor()
    _ = fresh.update(worse, at: 0)
    #expect(fresh.update(worse, at: 30) == [.throttling])
    #expect(fresh.update(worse, at: 300) == [])
}

@Test func alertConditions() {
    #expect(AlertKind.hotWhileIdle.applies(to: hotSnapshot(cpu: 0.05, temperature: 80)))
    #expect(!AlertKind.hotWhileIdle.applies(to: hotSnapshot(cpu: 0.5, temperature: 80)))
    var snapshot = hotSnapshot()
    #expect(!AlertKind.fansStopped.applies(to: snapshot))
    snapshot.fans = [0, 0]
    #expect(AlertKind.fansStopped.applies(to: snapshot))
    snapshot.fans = []
    #expect(!AlertKind.fansStopped.applies(to: snapshot))
    #expect(!AlertKind.hotBattery.applies(to: snapshot))
    snapshot.batteryTemperature = 45
    #expect(AlertKind.hotBattery.applies(to: snapshot))
    snapshot.memoryPressure = .critical
    #expect(AlertKind.memoryCritical.applies(to: snapshot))
}

@Test func adviceNeverSuggestsQuittingSystemProcesses() {
    let system = ProcessUsage(name: "WindowServer", percent: 90, owner: ProcessUsage.owner(ofPath: "/System/Library/X/WindowServer"))
    #expect(!AlertMessage.advice(for: system).contains("quit"))
    let app = ProcessUsage(name: "Helper", percent: 90, owner: ProcessUsage.owner(ofPath: "/Applications/Foo.app/Contents/Helper.app/Helper"))
    #expect(AlertMessage.advice(for: app).hasPrefix("Foo is using"))
}

@MainActor @Test func liveSampleRenders() throws {
    let sampler = Sampler()
    _ = sampler.sample(full: false)
    Thread.sleep(forTimeInterval: 1)
    let snapshot = sampler.sample(full: true)
    #expect(snapshot.cpu != nil)
    #expect(snapshot.topByCPU.count == 4)
    #expect(snapshot.topByMemory.count == 3)
    print(snapshot)
    guard let path = ProcessInfo.processInfo.environment["PANEL_PNG"] else { return }
    let panel = PanelView()
    var hot = snapshot
    hot.cpuTemperature = 93
    hot.gpuTemperature = 80
    hot.history = History()
    for step in 0...120 where !(50...58).contains(step) {
        let wave = sin(Double(step) / 9)
        hot.history.add(cpu: 0.4 + 0.35 * wave, temperature: 70 + 23 * wave, at: Double(step) * 5)
    }
    panel.snapshot = hot
    for appearance in [NSAppearance.Name.aqua, .darkAqua] {
        panel.appearance = NSAppearance(named: appearance)
        let window = NSWindow(contentRect: panel.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = panel.appearance
        window.contentView = panel
        let bitmap = try #require(panel.bitmapImageRepForCachingDisplay(in: panel.bounds))
        panel.appearance?.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            NSColor.windowBackgroundColor.setFill()
            NSRect(origin: .zero, size: panel.bounds.size).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        panel.cacheDisplay(in: panel.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(path)-\(appearance.rawValue).png"))
    }
}
