import Foundation
import NimbusCore

// La lógica del modo reloj, sin vistas: cuándo entra y sale, qué cara toca, por dónde va el naranja y qué pasa de noche.

/// Lo que se mira para saber si toca.
struct ClockConditions: Equatable {
    var isPluggedIn = false
    var isLandscape = false
    var isFullScreen = true
    var isInFront = true
    /// Se está escribiendo, hay algo abierto encima o la app aún arranca: no se interrumpe.
    var isBusy = false
}

/// Cuándo entra y cuándo sale.
struct ClockGate: Equatable {
    enum Entry: Equatable { case charger, button }
    /// Nil: fuera del modo.
    private(set) var entry: Entry?
    /// Tras «Salir», hasta desenchufar o girar.
    private(set) var isHeld = false
    var isOn: Bool { entry != nil }

    mutating func update(_ c: ClockConditions) {
        // Sin estar delante no se decide nada: al irse, iPadOS mide la app en vertical y en apaisado para sus fotos.
        guard c.isInFront else { return }
        if !c.isPluggedIn || !c.isLandscape { isHeld = false }
        if let entry {
            if !c.isLandscape || !c.isFullScreen || (entry == .charger && !c.isPluggedIn) { self.entry = nil }
        } else if c.isPluggedIn && c.isLandscape && c.isFullScreen && !c.isBusy && !isHeld {
            entry = .charger
        }
    }

    /// El botón de Hoy: también sin cargador.
    mutating func pressButton(_ c: ClockConditions) {
        guard c.isLandscape && c.isFullScreen else { return }
        isHeld = false
        entry = .button
    }

    /// «Salir».
    mutating func leave() {
        entry = nil
        isHeld = true
    }
}

/// Las dos caras de la concentración.
enum FocusFace: String, Equatable, CaseIterable {
    case blocks, face

    /// La que ya tiene la tarea; si es nueva, la otra que la última vez. La primera de todas, los bloques.
    static func choose(kept: String?, last: String?) -> FocusFace {
        if let kept, let face = FocusFace(rawValue: kept) { return face }
        return last == FocusFace.blocks.rawValue ? .face : .blocks
    }

    /// La de la tarea en marcha. La primera vez que se ve se apunta, y ya no cambia.
    @MainActor static func current(in window: WindowModel) -> FocusFace? {
        guard let id = window.runningSession?.taskID else { return nil }
        let kept = window.focus(of: id)?.face
        let face = choose(kept: kept, last: window.lastFocusFace)
        if kept == nil { window.keepFocusFace(face.rawValue, of: id) }
        return face
    }
}

/// Qué se enseña, sin contar el aviso de salir.
enum ClockScreen: Equatable {
    case day, night, focus

    /// Con algo en marcha, la concentración aunque sea de noche.
    static func choose(hasSession: Bool, isQuiet: Bool) -> ClockScreen { hasSession ? .focus : isQuiet ? .night : .day }
}

enum ClockRules {
    /// «8:05», como en el resto de la app.
    static func clock(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    static func theClock(_ date: Date, _ calendar: Calendar) -> String { "\(calendar.component(.hour, from: date) == 1 ? "la" : "las") \(clock(date, calendar))" }
    static func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    /// Las horas de silencio de Ajustes, sin mirar el «silenciar un rato».
    static func isQuiet(from: Int, to: Int, now: Date, calendar: Calendar) -> Bool {
        let c = calendar.dateComponents([.hour, .minute], from: now)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        if from == to { return false }
        return from < to ? m >= from && m < to : m >= from || m < to
    }

    /// Los minutos que quedan, como en Hoy: el último cuenta entero.
    static func minutes(_ seconds: Int) -> Int { (max(0, seconds) + 59) / 60 }

    /// Lo que queda del total, de 1 a 0, por minutos.
    static func fractionLeft(left: Int, total: Int) -> Double {
        let total = minutes(total)
        return total > 0 ? min(1, Double(minutes(left)) / Double(total)) : 0
    }

    /// El borde del naranja, en puntos desde arriba de 834. Para no partir «min» ni la tarea, se para en sus bordes.
    static func level(fractionLeft: Double) -> Double {
        var n = 834 * (1 - min(1, max(0, fractionLeft)))
        for (a, b) in [(512.0, 636.0), (636.0, 768.0)] where a < n && n < b { n = n - a < b - n ? a : b }
        return n
    }

    /// Bob-0 va detrás del borde, sin salirse por arriba ni bajar de «Hecho».
    static func headTop(level: Double) -> Double { max(-100, min(400, level - 268)) }

    /// Cuánto se ha movido todo para no marcar la pantalla: 4 puntos cada tres minutos.
    static func burnInOffset(now: Date) -> (x: Double, y: Double) {
        let steps: [(Double, Double)] = [(0, 0), (4, 0), (4, 4), (0, 4)]
        return steps[Int((now.timeIntervalSince1970 / 180).rounded(.down)) & 3]
    }

    /// Lo que dice el reloj debajo de la hora.
    static func line(events: [DayEvent], now: Date, calendar: Calendar) -> String {
        let next = events.filter { !$0.isAllDay && $0.isBusy && $0.response != .declined && $0.source != .coursera && $0.start > now && calendar.isDate($0.start, inSameDayAs: now) }
            .min { ($0.start, $0.id) < ($1.start, $1.id) }
        guard let next else { return "Nada más por hoy" }
        let title = capitalized(WidgetPrivacy.clean(next.title, limit: 40))
        return "\(title) a \(theClock(next.start, calendar))\(place(next.location))"
    }

    private static func place(_ location: String?) -> String {
        let text = WidgetPrivacy.clean(location ?? "", limit: 24)
        if text.isEmpty || text.contains("://") || text.hasSuffix("…") { return "" }
        return text.lowercased().hasPrefix("aula ") ? " en el \(text.lowercased())" : " en \(text)"
    }
}

/// «Sal en 10 minutos», llenando la pantalla.
struct LeaveAlert: Equatable {
    var id: String
    /// «Sal» o «Empieza».
    var verb: String
    var title: String
    var start: Date
    var clock: String

    func headline(now: Date) -> String {
        let m = max(1, Int((start.timeIntervalSince(now) / 60).rounded(.up)))
        return "\(verb) en \(m) \(m == 1 ? "minuto" : "minutos")"
    }
    var detail: String { "\(ClockRules.capitalized(title)) a \(clock)" }

    /// Lo mismo que avisaría el Mac (`NoticeDecider`), quitado lo ya visto. `current`: el que está puesto, que dura hasta la hora.
    static func next(current: LeaveAlert?, seen: Set<String>, snapshot: Snapshot, settings: AppSettings, now: Date, calendar: Calendar) -> LeaveAlert? {
        var settings = settings
        settings.notchNotices = true
        let decider = NoticeDecider()
        if decider.isSilenced(settings: settings, now: now, calendar: calendar) { return nil }
        if let current, !seen.contains(current.id), now < current.start,
           snapshot.events.contains(where: { NoticeDecider.leaveID($0) == current.id && $0.response != .declined }) { return current }
        let plan = DayPlanner().plan(snapshot, settings: settings, now: now, calendar: calendar)
        guard let notice = decider.next(plan: plan, snapshot: snapshot, settings: settings, shown: seen, lastShown: nil, now: now, calendar: calendar),
              notice.kind == .leaveSoon, let event = snapshot.events.first(where: { NoticeDecider.leaveID($0) == notice.id }) else { return nil }
        return LeaveAlert(id: notice.id, verb: notice.title.hasPrefix("Empieza") ? "Empieza" : "Sal", title: WidgetPrivacy.clean(event.title, limit: 40),
                          start: event.start, clock: ClockRules.theClock(event.start, calendar))
    }
}

/// El brillo de la persona: se guarda al bajarlo y se devuelve siempre.
struct BrightnessKeeper: Equatable {
    private(set) var saved: Double?
    init(saved: Double? = nil) { self.saved = saved }

    /// Al abrir la app: si murió con la pantalla bajada y sigue así, queda pendiente devolverlo. Si ya no está bajada
    /// (el iPad la devuelve al bloquearse), lo guardado es viejo y no se toca nada.
    mutating func recover(current: Double) {
        if current > 0.02 { saved = nil }
    }

    /// Devuelve el brillo que hay que poner, o nil si no hay que tocarlo.
    mutating func update(wantsDim: Bool, current: Double) -> Double? {
        if wantsDim {
            guard saved == nil else { return nil }
            saved = current
            return 0
        }
        defer { saved = nil }
        return saved
    }
}
