import Foundation
import NimbusCore
import Observation

extension MascotMood {
    /// Con lo mismo que la postura del icono de la barra. Un fallo manda sobre el sueño.
    static func current(plan: DayPlan?, snapshot: Snapshot?, connection: AppModel.Connection, isSilenced: Bool) -> MascotMood {
        // Sin conectar no es un fallo, y con el ejemplo no se lee nada que pueda fallar.
        if connection == .needsReconnect || (connection == .connected && plan?.pose == .offline) { return .worried }
        if isSilenced { return .asleep }
        // Con algo sin leer no se puede decir que no quede nada.
        let isAllRead = [Source.calendar, .classroom, .gmail].allSatisfy { snapshot?.statuses[$0]?.state == .ok }
        if plan?.pose == .calm, isAllRead { return .happy }
        return .awake
    }
}

/// La mascota conectada a la app: cuándo sale y cómo está.
@MainActor final class MascotLink {
    private struct State {
        var settings: AppSettings
        var plan: DayPlan?
        var snapshot: Snapshot?
        var connection: AppModel.Connection
        var hasAccount: Bool
    }

    let controller: MascotController
    private let model: AppModel
    private let environment: MascotEnvironment
    private var recheck: MascotEnvironment.Cancel?
    private var isRunning = false

    init(model: AppModel, environment: MascotEnvironment) {
        self.model = model
        self.environment = environment
        controller = MascotController(environment: environment)
    }

    func start() {
        isRunning = true
        observe()
    }

    /// Al salir de la app.
    func stop() {
        isRunning = false
        recheck?()
        recheck = nil
        controller.stop()
    }

    private func observe() {
        guard isRunning else { return }
        // Solo se vigila lo que se lee de la app: aplicarlo toca el personaje, que también es observable.
        let state = withObservationTracking { read() } onChange: { [weak self] in Task { @MainActor in self?.observe() } }
        apply(state)
    }

    private func read() -> State {
        let connection = model.connection, snapshot = model.snapshot, address = model.accountAddress
        // Volviendo a dar permiso se sigue sabiendo de quién es; en la primera configuración, aún no.
        let hasAccount = connection == .connected || connection == .needsReconnect || (connection == .connecting && address != nil)
        return State(settings: model.settings, plan: model.plan, snapshot: snapshot, connection: connection,
                     hasAccount: hasAccount || snapshot?.isSample == true)
    }

    private func apply(_ state: State) {
        guard isRunning else { return }
        let settings = state.settings, now = model.environment.now(), calendar = model.environment.calendar()
        controller.mood = .current(plan: state.plan, snapshot: state.snapshot, connection: state.connection,
                                   isSilenced: NoticeDecider().isSilenced(settings: settings, now: now, calendar: calendar))
        let isOn = settings.mascot && state.hasAccount
        controller.update(isOn: isOn, front: settings.mascotFront, look: settings.look)
        recheck?()
        recheck = nil
        guard isOn else { return }
        // El silencio empieza y acaba sin que cambie nada en la app.
        let edges = [settings.quietFrom, settings.quietTo].compactMap {
            calendar.nextDate(after: now, matching: DateComponents(hour: $0 / 60, minute: $0 % 60), matchingPolicy: .nextTime)
        }
        let next = (edges + [settings.mutedUntil].compactMap { $0 }).filter { $0 > now }.min()
        // Como mucho un minuto, por si cambian el reloj o la zona.
        recheck = environment.after(min(60, next?.timeIntervalSince(now) ?? 60)) { [weak self] in
            guard let self else { return }
            apply(read())
        }
    }
}
