import AppKit
import NimbusCore

extension AppModel {
    static let locationSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!

    var atollStatus: AtollStatus { environment.atollStatus() }

    /// Temporizador, vuelta del reposo o del bloqueo, saludo al volver y pulsaciones de los widgets.
    func watchSystem() {
        startClock()

        let back: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { _ = Task { await self?.cameBack() } } }
        let woke: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { _ = Task { await self?.cameBack(woke: true) } } }
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: woke),
                     workspace.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main, using: back)]
        observers.append(DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main, using: back))

        let store = environment.store
        let w = ReturnWatcher(minimumHours: settings.greetingHours, calendar: environment.calendar(), lastSeen: store?.loadLastSeen(),
                              save: { try? store?.saveLastSeen($0) },
                              onReturn: { [weak self] greeting in Task { await self?.greet(greeting) } })
        watcher = w
        w.start()

        watchWidgetPresses()
    }
}
