import AppKit
import NimbusCore

/// Lo que dice el sistema de la sesión. No mira qué haces: solo si está bloqueada y cuánto hace del último toque.
enum SessionState {
    static var isScreenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    static var idleSeconds: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }
}

/// Alimenta a ReturnDetector: un temporizador holgado y los avisos de despertar, desbloquear y volver a la sesión.
@MainActor final class ReturnWatcher {
    private let detector: ReturnDetector
    private var timer: Timer?
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    var minimumHours: Double {
        didSet { detector.minimumAway = minimumHours * 3600 }
    }

    /// `lastSeen` y `save` los pone quien guarda (FileStore), para saludar también tras apagar el Mac.
    init(minimumHours: Double, calendar: Calendar = .current, lastSeen: Date?, save: @escaping (Date) -> Void,
         idleSeconds: @escaping () -> TimeInterval = { SessionState.idleSeconds },
         isLocked: @escaping () -> Bool = { SessionState.isScreenLocked },
         onReturn: @escaping (Greeting) -> Void) {
        self.minimumHours = minimumHours
        detector = ReturnDetector(lastSeen: lastSeen ?? Date(), minimumAway: minimumHours * 3600, calendar: calendar,
                                  idleSeconds: idleSeconds, isLocked: isLocked, save: save, greet: onReturn)
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            observe(workspace, name)
        }
        observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsUnlocked"))
        // La última vez se guarda como mucho cada minuto: lo pendiente se escribe al bloquear, dormir y salir.
        observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked"), flushes: true)
        observe(workspace, NSWorkspace.willSleepNotification, flushes: true)
        observe(.default, NSApplication.willTerminateNotification, flushes: true)
        check()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        detector.flush()
        for (center, token) in tokens { center.removeObserver(token) }
        tokens = []
    }

    func check(now: Date = Date()) { detector.check(now: now) }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, flushes: Bool = false) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if flushes { self?.detector.flush() } else { self?.check() } }
        }
        tokens.append((center, token))
    }
}
