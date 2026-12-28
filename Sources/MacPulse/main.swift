import AppKit
import MacPulseKit
import ServiceManagement
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    private let panel = PanelView()
    private let loginItem = NSMenuItem(title: "Start at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let queue = DispatchQueue(label: "sampler", qos: .utility)
    private lazy var sampler = Sampler()
    private let alertsOffItem = NSMenuItem(title: "Alerts Are Off – Turn On…", action: #selector(openNotificationSettings), keyEquivalent: "")
    private var monitor = AlertMonitor()
    private var timer: Timer?
    private var isOpen = false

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
        statusItem.button?.font = font
        statusItem.button?.title = "–"
        statusItem.menu = menu
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted, CommandLine.arguments.contains("--test-alert") else { return }
            self.queue.async { self.send(.sustainedHeat) }
        }
        refresh(full: true)
        schedule(every: 5)
    }

    func menuWillOpen(_ menu: NSMenu) {
        isOpen = true
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let denied = settings.authorizationStatus == .denied
            RunLoop.main.perform(inModes: [.common]) { self.alertsOffItem.isHidden = !denied }
        }
        refresh(full: true)
        schedule(every: 2)
    }

    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
        schedule(every: 5)
    }

    private func schedule(every interval: TimeInterval) {
        timer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.refresh(full: self.isOpen)
        }
        timer.tolerance = interval / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func refresh(full: Bool) {
        queue.async {
            let snapshot = self.sampler.sample(full: full)
            DispatchQueue.main.async { self.show(snapshot) }
            self.monitor.update(snapshot, at: ProcessInfo.processInfo.systemUptime).forEach(self.send)
        }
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

    private func show(_ snapshot: Snapshot) {
        panel.snapshot = snapshot
        guard let button = statusItem.button else { return }
        let title = Format.title(snapshot)
        if let colored = Format.coloredTitle(snapshot, font: font) {
            button.attributedTitle = colored
        } else {
            button.title = title
        }
        let width = ceil(button.attributedTitle.size().width)
        if statusItem.length != width { statusItem.length = width }
        button.setAccessibilityLabel("MacPulse, CPU \(title)")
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
