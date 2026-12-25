import NimbusCore
import Observation
@preconcurrency import UserNotifications

/// Los avisos del iPad: se rehacen con lo último leído y al tocarlos llevan a su sitio. Qué sale y cuándo lo decide
/// `NoticeSchedule`.
@MainActor final class PadNotices: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PadNotices()

    private nonisolated static let prefix = "bob."
    private static let memory = "padNoticesSet"

    /// Cuándo caduca la app. En el simulador no se sabe.
    var expires: () -> Date? = { PadSettingsHooks.expiry?.date }
    /// Con el modo reloj delante, «Sal en 10 minutos» lo enseña y lo hace sonar él: aquí no se repite.
    var isClockShowing: () -> Bool = { false }

    private var center: UNUserNotificationCenter { .current() }
    private weak var model: AppModel?
    private var open: (URL) -> Void = { _ in }
    private var running: Task<Void, Never>?
    private var isStale = false

    /// Al arrancar, antes de que llegue el toque de un aviso.
    func start(_ model: AppModel, open: @escaping (URL) -> Void) {
        self.model = model
        self.open = open
        center.delegate = self
        // Una tarea hecha o apartada deja de avisar en el acto.
        model.onWorkChanged = { [weak self] in Task { await self?.reschedule() } }
        follow()
    }

    /// El interruptor de Ajustes. Solo aquí se pide el permiso. Falso: se ha negado y se queda apagado.
    @discardableResult
    func setEnabled(_ on: Bool) async -> Bool {
        let granted = on ? (try? await center.requestAuthorization(options: [.alert, .sound])) == true : false
        model?.settings.padNotices = granted
        await reschedule()
        return granted == on
    }

    /// Con cada lectura y cada cambio de ajustes.
    private func follow() {
        guard let model else { return }
        withObservationTracking {
            _ = model.snapshot
            _ = model.settings
        } onChange: { [weak self] in
            Task { @MainActor in
                // Primero volver a mirar: lo que cambie mientras se ponen también cuenta.
                self?.follow()
                await self?.reschedule()
            }
        }
    }

    /// De uno en uno. Lo que se pida mientras tanto se junta en otra vuelta.
    func reschedule() async {
        isStale = true
        if running == nil {
            running = Task {
                while isStale {
                    isStale = false
                    await place()
                }
                running = nil
            }
        }
        await running?.value
    }

    private func place() async {
        guard let model, model.isStarted else { return }
        // Negados después en los Ajustes del iPad: el interruptor no puede seguir diciendo que sí.
        if model.settings.padNotices, await center.notificationSettings().authorizationStatus == .denied { model.settings.padNotices = false }
        let shown = await center.deliveredNotifications().map(\.request).filter { $0.identifier.hasPrefix(Self.prefix) }
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(Self.prefix) }
        func id(_ request: UNNotificationRequest) -> String { String(request.identifier.dropFirst(Self.prefix.count)) }

        let now = Date(), calendar = Calendar.autoupdatingCurrent, defaults = UserDefaults.standard
        let settings = model.settings, snapshot = model.snapshot, work = model.workBook(), expires = expires()
        let old = (defaults.dictionary(forKey: Self.memory) as? [String: Date] ?? [:]).filter { now.timeIntervalSince($0.value) < 8 * 86400 }
        // Los que ya tocaban cuentan como sonados, aunque se hayan quitado del centro de avisos.
        var set = old.filter { $0.value <= now }
        for request in shown where set[id(request)] == nil { set[id(request)] = now }

        // Fuera de la vista los que ya no son verdad.
        center.removeDeliveredNotifications(withIdentifiers: NoticeSchedule.outdated(
            shown.map { (id($0), $0.content.title) }, snapshot: snapshot, settings: settings, work: work, expires: expires, now: now, calendar: calendar
        ).map { Self.prefix + $0 })

        let notices = settings.padNotices ? NoticeSchedule.make(snapshot: snapshot, settings: settings, work: work, expires: expires,
                                                                delivered: Set(set.keys), now: now, calendar: calendar) : []
        let wanted = Set(notices.map(\.id))
        center.removePendingNotificationRequests(withIdentifiers: pending.filter { !wanted.contains(id($0)) }.map(\.identifier))
        let placed = Dictionary(pending.map { (id($0), $0.content) }, uniquingKeysWith: { a, _ in a })
        // Solo lo nuevo o cambiado: si iPadOS corta a medias, lo demás sigue puesto. Y los más cercanos al final, porque de
        // pasarse del límite se perderían los primeros en llegar.
        for notice in notices.reversed() {
            if let content = placed[notice.id], old[notice.id] == notice.fireAt, content.title == notice.title, content.body == notice.body {
                set[notice.id] = notice.fireAt
                continue
            }
            let content = UNMutableNotificationContent()
            content.title = notice.title
            content.body = notice.body
            content.sound = .default
            content.userInfo = ["link": notice.link.url.absoluteString, "kind": notice.kind.rawValue]
            let wait = max(1, notice.fireAt.timeIntervalSinceNow)
            let request = UNNotificationRequest(identifier: Self.prefix + notice.id, content: content,
                                                trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false))
            if (try? await center.add(request)) != nil { set[notice.id] = notice.fireAt }
        }
        defaults.set(set, forKey: Self.memory)
    }

    // MARK: Lo que pide el sistema

    // En el hilo principal los dos: si la versión `async` termina en otro, UIKit cierra la app al tocar el aviso.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // Con la app delante, el curso ya se ve en ella.
        switch (notification.request.content.userInfo["kind"] as? String).flatMap(ScheduledNotice.Kind.init) {
        case .course: []
        case .leave where isClockShowing(): [.list]
        default: [.banner, .list, .sound]
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let link = (response.notification.request.content.userInfo["link"] as? String).flatMap(URL.init(string:)) else { return }
        open(link)
    }
}
