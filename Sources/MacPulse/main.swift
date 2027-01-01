import AppKit
import MacPulseKit
import ServiceManagement
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let label = MenuBarLabel()
    private let panel = PanelView()
    private let loginItem = NSMenuItem(title: "Start at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let queue = DispatchQueue(label: "sampler", qos: .utility, autoreleaseFrequency: .workItem)
    private lazy var sampler = Sampler()
    private let alertsOffItem = NSMenuItem(title: "Alerts Are Off – Turn On…", action: #selector(openNotificationSettings), keyEquivalent: "")
    private var monitor = AlertMonitor()
    private var timer: DispatchSourceTimer?
    private var isOpen = false
    private var screensAreAsleep = false
    private var latest = Snapshot()
    private var shown: (title: String, level: Level)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        let panelItem = NSMenuItem()
        panelItem.view = panel
        menu.addItem(panelItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Open Activity Monitor", action: #selector(openActivityMonitor), keyEquivalent: "").target = self
        alertsOffItem.target = self
        alertsOffItem.isHidden = true
        menu.addItem(alertsOffItem)
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(withTitle: "Quit MacPulse", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        if let button = statusItem.button {
            label.frame = button.bounds
            label.autoresizingMask = [.width, .height]
            button.addSubview(label)
        }
        showTitle("–", level: .normal)
        statusItem.menu = menu
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted, CommandLine.arguments.contains("--test-alert") else { return }
            self.queue.async { self.send(.sustainedHeat) }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(screensDidSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(screensDidWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        queue.async { self.refresh(full: true, showPanel: false) }
        schedule()
    }

    func menuWillOpen(_ menu: NSMenu) {
        isOpen = true
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let denied = settings.authorizationStatus == .denied
            RunLoop.main.perform(inModes: [.common]) { self.alertsOffItem.isHidden = !denied }
        }
        panel.snapshot = queue.sync { latest }
        queue.async { self.refresh(full: true, showPanel: true) }
        schedule()
    }

    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
        schedule()
    }

    @objc private func screensDidSleep() {
        screensAreAsleep = true
        schedule()
    }

    @objc private func screensDidWake() {
        screensAreAsleep = false
        schedule()
    }

    private func schedule() {
        timer?.cancel()
        let isOpen = isOpen
        let seconds = isOpen ? 2 : screensAreAsleep ? 15 : 5
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .seconds(seconds), repeating: .seconds(seconds), leeway: .milliseconds(seconds * 200))
        timer.setEventHandler { [weak self] in self?.refresh(full: isOpen, showPanel: isOpen) }
        timer.resume()
        self.timer = timer
    }

    private func refresh(full: Bool, showPanel: Bool) {
        let snapshot = sampler.sample(full: full)
        latest = snapshot
        let title = Format.title(snapshot)
        let level = Format.titleLevel(snapshot)
        let titleChanged = shown.map { $0 != (title, level) } ?? true
        shown = (title, level)
        if titleChanged || showPanel {
            DispatchQueue.main.async {
                if titleChanged { self.showTitle(title, level: level) }
                if showPanel { self.panel.snapshot = snapshot }
            }
        }
        monitor.update(snapshot, at: ProcessInfo.processInfo.systemUptime).forEach(send)
    }

    private func send(_ kind: AlertKind) {
        let message = AlertMessage(kind, snapshot: sampler.sample(full: true))
        let content = UNMutableNotificationContent()
        content.title = message.title
        content.body = message.body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "\(kind)", content: content, trigger: nil)) { error in
            if let error { NSLog("MacPulse alert failed: %@", error.localizedDescription) }
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier { openActivityMonitor() }
        completionHandler()
    }

    private func showTitle(_ title: String, level: Level) {
        let width = label.show(title, level: level)
        if statusItem.length != width { statusItem.length = width }
        statusItem.button?.setAccessibilityLabel("MacPulse, CPU \(title)")
    }

    @objc private func openActivityMonitor() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
    }

    @objc private func openNotificationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
