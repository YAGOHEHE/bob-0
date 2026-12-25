import Foundation
import NimbusCore
import NimbusWeather

/// Rehace fuera del hilo principal lo que enseñan los widgets, lo guarda y pide recargar solo los que cambian.
/// También lleva la cuenta de lo que se ha pulsado en ellos, para no apuntarlo dos veces.
@MainActor final class WidgetPublisher {
    /// Todo lo que hace falta para rehacerlos.
    struct Input: Sendable, Equatable {
        var snapshot: Snapshot?
        var settings: AppSettings
        var work = WorkBook()
        var weatherNotes: [String: String] = [:]
        var weather: WeatherState
        var events: [DayEvent] = []
        var isConnected: Bool
        var calendar: Calendar
        var now: Date
        /// Lo pone quien publica.
        var applied: [UUID] = []

        /// Pasada una hora o cambiado el día se rehace aunque lo demás siga igual.
        func isSame(as other: Input) -> Bool {
            var moved = other
            moved.now = now
            return self == moved && (0..<3600).contains(now.timeIntervalSince(other.now)) && calendar.isDate(now, inSameDayAs: other.now)
        }
    }

    static let pressesPerRound = 50

    /// Lo último guardado: lo que están enseñando los widgets.
    private(set) var deck: WidgetDeck?
    private let store: FileStore
    private let inbox: WidgetInbox
    private let delay: Duration
    private let reload: (Set<WidgetKind>) -> Void
    /// Cuándo se apuntó cada pulsación: se quedan en el deck mientras sirve «Deshacer».
    private var applied: [UUID: Date]
    private var undone: Set<UUID> = []
    private var requested: Input?
    private var next: Input?
    /// Cambia al guardar algo en el acto: lo que se estuviera haciendo ya es viejo.
    private var turn = 0
    private var waiting: Task<Void, Never>?
    private var making: Task<Void, Never>?

    init(store: FileStore, delay: Duration, now: Date, reload: @escaping (Set<WidgetKind>) -> Void) {
        self.store = store
        inbox = WidgetInbox(group: store.directory)
        self.delay = delay
        self.reload = reload
        deck = store.loadWidgetDeck()
        applied = Dictionary((deck?.applied ?? []).map { ($0, now) }, uniquingKeysWith: { a, _ in a })
    }

    /// Lo que hace falta se junta al acabar la espera, para que sea lo último.
    func request(_ gather: @escaping @MainActor () -> Input?) {
        waiting?.cancel()
        waiting = Task { [weak self, delay] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled, let input = gather() else { return }
            self?.submit(input)
        }
    }

    /// Sin espera ni hilo aparte: para lo que no puede quedar a la vista ni un momento.
    func replaceNow(_ input: Input) {
        discardPending()
        var input = input
        input.applied = recent(input.now)
        commit(Self.make(input, folder: store.directory))
    }

    /// Para las pruebas: hasta que no queda nada por publicar.
    func settle() async {
        await waiting?.value
        await making?.value
    }

    private func submit(_ input: Input) {
        var input = input
        input.applied = recent(input.now)
        if let requested, input.isSame(as: requested) { return }
        requested = input
        next = input
        if making == nil { making = Task { await self.drain() } }
    }

    /// De uno en uno, y manda la última: lo que llega mientras tanto deja vieja la que se está haciendo.
    private func drain() async {
        while let input = next {
            next = nil
            let turn = turn, folder = store.directory
            let made = await Task.detached(priority: .utility) { Self.make(input, folder: folder) }.value
            if next == nil && turn == self.turn { commit(made) }
        }
        making = nil
    }

    private func discardPending() {
        turn += 1
        next = nil
        requested = nil
    }

    nonisolated private static func make(_ input: Input, folder: URL) -> WidgetDeck {
        let sky = WidgetSky(folder: folder)
        var photos = Set<String>()
        let weather = WeatherDeck.track(input.weather, events: input.events, now: input.now, calendar: input.calendar) { today, _ in
            let look = sky.look(today, taking: photos.count < WidgetSky.limit)
            if let name = look.image { photos.insert(name) }
            return look
        }
        return WidgetDeckMaker.make(snapshot: input.snapshot, settings: input.settings, work: input.work, weatherNotes: input.weatherNotes, weather: weather,
                                    isConnected: input.isConnected, applied: input.applied, now: input.now, calendar: input.calendar)
    }

    private func commit(_ new: WidgetDeck) {
        do { try store.save(new) } catch {
            requested = nil
            return
        }
        let kinds = new.changed(from: deck)
        deck = new
        // Primero el deck con sus ids y después sus archivos: si la app muere entre medias, no se vuelven a contar.
        inbox.remove(new.applied)
        WidgetSky(folder: store.directory).prune(keeping: new)
        #if os(macOS)
        if !kinds.isEmpty { reload(kinds) }
        #else
        // Aun sin nada que recargar hay que pasar lo guardado al llavero.
        reload(kinds)
        #endif
    }

    // MARK: Lo pulsado

    private func recent(_ now: Date) -> [UUID] {
        applied = applied.filter { id, at in
            // Con su archivo todavía ahí, olvidarla sería contarla otra vez.
            now.timeIntervalSince(at) < LessonPress.undoWindow || inbox.holds(id)
        }
        return applied.keys.sorted { $0.uuidString < $1.uuidString }
    }

    /// Apunta lo pulsado en los widgets. `waits`: ese curso no se puede apuntar ahora y la pulsación se queda.
    /// `apply` dice si ha cambiado algo. `known`: las que los ajustes ya dan por sumadas. `isLocked`: esa ya no se puede restar.
    /// El orden es: ajustes guardados (lo hace `apply`), deck con los ids y, al final, los archivos.
    func takePresses(now: Date, known: [UUID], isLocked: (UUID, Course.ID) -> Bool, waits: (Course.ID) -> Bool, apply: (WidgetAction) -> Bool, courses: () -> [Course]) {
        var ignored: [UUID] = [], taken = 0, didApply = false
        // Sumadas y con su archivo aún ahí: la app murió antes de guardar el deck.
        for id in known where applied[id] == nil && inbox.holds(id) {
            applied[id] = now
            didApply = true
        }
        for action in inbox.pending() where applied[action.id] == nil {
            guard taken < Self.pressesPerRound else { break }
            var target: UUID?
            let course: Course.ID
            switch action.kind {
            case .lessonDone(let id): course = id
            case .lessonUndone(let id, let of): course = id; target = of
            }
            if waits(course) { continue }
            taken += 1
            // Solo se deshace lo que está contado, y una vez.
            let isKnown = target.map { applied[$0] != nil && !undone.contains($0) && !isLocked($0, course) } ?? true
            guard isKnown, apply(action) else {
                ignored.append(action.id)
                continue
            }
            applied[action.id] = now
            if let target { undone.insert(target) }
            didApply = true
        }
        if didApply { record(now: now, courses: courses()) }
        if !ignored.isEmpty {
            inbox.remove(ignored)
            // El widget la daba por contada.
            reload([.course])
        }
    }

    /// En el acto, lo apuntado sobre lo último guardado: rehacerlo entero tarda, y entre tanto la app puede morir.
    private func record(now: Date, courses: [Course]) {
        discardPending()
        guard var new = deck else { return }
        new.applied = recent(now)
        for i in new.courses.indices {
            guard let course = courses.first(where: { $0.id == new.courses[i].id }) else { continue }
            let done = min(new.courses[i].total, max(0, course.doneLessons))
            // Con el paso que toca ya puesto: la próxima publicación tarda unos segundos.
            new.courses[i] = new.courses[i].moved(to: done)
        }
        commit(new)
    }
}
