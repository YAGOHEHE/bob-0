import Foundation

// Lo que solo enseña la talla vertical del iPad, ya decidido y ya escrito.

/// La cápsula de después: lo que queda hoy tras lo siguiente.
public struct LaterCard: Sendable, Hashable {
    /// Cuántas cosas son.
    public var count: Int
    /// «18:00» y «Entrenamiento», los de la primera; `short`, por si el nombre no cabe.
    public var clock: String
    public var title: String
    public var short: String
    public var tone: Tone
    /// Cuándo acaba la última, «20:00».
    public var until: String
    /// Lo que dice la cápsula: con una, su hora y su nombre; con más, «4 más» y «y dos choques» o «hasta las 20:00».
    public var head: String
    public var foot: String
    /// Los colores de las que asoman detrás, dos como mucho. Solo con el día lleno.
    public var behind: [Tone]
    /// Dos o más cosas por venir: día lleno.
    public var isFull: Bool { count > 1 }
    public init(count: Int, clock: String, title: String, short: String, tone: Tone, until: String, head: String, foot: String, behind: [Tone] = []) {
        self.count = count; self.clock = clock; self.title = title; self.short = short; self.tone = tone; self.until = until
        self.head = head; self.foot = foot; self.behind = behind
    }
}

/// Cosas de hoy que se pisan, encadenadas: un solo «Resolver».
public struct TodayClash: Sendable, Hashable {
    /// Los de `WeekItem`, por hora.
    public var ids: [String]
    public var titles: [String]
    public init(ids: [String], titles: [String]) { self.ids = ids; self.titles = titles }
}

/// Lo primero de mañana.
public struct TomorrowCard: Sendable, Hashable {
    public var id: String
    public var clock: String
    public var title: String
    /// Vacío si no tiene sitio.
    public var place: String
    /// «Mañana, aula 7».
    public var label: String
    public var tone: Tone
    public var start: Date
    public var url: URL?
    public init(id: String, clock: String, title: String, place: String, label: String, tone: Tone, start: Date, url: URL? = nil) {
        self.id = id; self.clock = clock; self.title = title; self.place = place; self.label = label; self.tone = tone; self.start = start; self.url = url
    }
}

/// Qué dibujo de Hoy toca en vertical.
public struct TodayDrawing: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        /// 02, te toca ya.
        case due
        /// 05, lo siguiente es mañana; con tarea o alguien esperando, o sin nada.
        case night, nightFree
        /// 01, 03, 04b y 04.
        case normal, full, single, free
    }
    public var kind: Kind
    /// Falso: ni hoy ni mañana queda nada con hora, y en su sitio va «Nada más con hora.».
    public var hasHour: Bool
    /// El bloque de la tarea es el de 06, sea cual sea el dibujo.
    public var isRunning: Bool
    public init(kind: Kind, hasHour: Bool = true, isRunning: Bool = false) { self.kind = kind; self.hasHour = hasHour; self.isRunning = isRunning }
}

extension TodayBoard {
    /// A cuánto de empezar pasa a «te toca ya».
    public static let dueMinutes = 30

    /// Con los minutos contados como los dice el reloj. Sin `start`, `next` cuenta como de hoy.
    public func drawing(now: Date, calendar: Calendar) -> TodayDrawing {
        let running = task?.isRunning == true
        var days = 0
        if let next, let start = next.start {
            let minute = (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60
            if next.isNow || start.timeIntervalSinceReferenceDate - minute < Double(Self.dueMinutes + 1) * 60 {
                return TodayDrawing(kind: .due, isRunning: running)
            }
            days = SpanishText.days(from: now, to: start, calendar)
        } else if next?.isNow == true {
            return TodayDrawing(kind: .due, isRunning: running)
        }
        // Más allá de mañana es como no tener nada por delante.
        let hasHour = next != nil && days <= 1
        let both = task != nil && waiting != nil, any = task != nil || waiting != nil
        if hasHour && days == 1 { return TodayDrawing(kind: any ? .night : .nightFree, isRunning: running) }
        let kind: TodayDrawing.Kind = both ? (hasHour && later?.isFull == true ? .full : .normal) : any ? .single : .free
        return TodayDrawing(kind: kind, hasHour: hasHour, isRunning: running)
    }
}

extension WeekDay {
    private static func overlap(_ a: WeekItem, _ b: WeekItem) -> Bool { !a.isAllDay && !b.isAllDay && a.from < b.to && b.from < a.to }

    /// Con qué choca cada cosa.
    public func clashes(with item: WeekItem) -> [WeekItem] {
        item.clashes ? items.filter { $0.id != item.id && $0.clashes && Self.overlap($0, item) } : []
    }

    /// Lo que se pisa, encadenado y por orden de hora.
    public var clashGroups: [[WeekItem]] {
        var groups: [[WeekItem]] = []
        var reach = 0
        for item in items.filter(\.clashes).sorted(by: { ($0.from, $0.to, $0.id) < ($1.from, $1.to, $1.id) }) {
            if !groups.isEmpty, item.from < reach {
                groups[groups.count - 1].append(item)
                reach = max(reach, item.to)
            } else {
                groups.append([item])
                reach = item.to
            }
        }
        return groups.filter { $0.count > 1 }
    }
}

extension BoardMaker {
    /// Algo con hora, con el mismo id que su cápsula en Semana.
    struct Thing {
        var id: String
        var title: String
        var tone: Tone
        var start: Date
        var end: Date
        var place = ""
        var url: URL?
        /// La hora por la que pregunta un correo: choca, pero aún no es una cosa del día.
        var isAsked = false
        var isBusy = true
    }

    /// Todo lo que tiene hora, por comienzo.
    func things(_ f: BoardFacts) -> [Thing] {
        var out = f.events.filter { !$0.isAllDay && $0.isBusy && ($0.end > $0.start || $0.source == .coursera) }.map { e in
            Thing(id: e.id, title: BoardText.clean(e.title), tone: f.tone(title: e.title), start: e.start, end: e.end, place: BoardFacts.place(e),
                  url: e.url, isBusy: e.end > e.start && e.source != .coursera)
        }
        out += f.reserved.map { b in
            // Lo reservado de un plan dice lo que toca ahora, como en Semana.
            let next = b.end > f.now ? f.course(taskID: b.taskID)?.planNext : nil
            return Thing(id: "reserved:\(b.id)", title: next?.short ?? BoardText.clean(b.title), tone: f.tone(taskID: b.taskID), start: b.start, end: b.end)
        }
        out += f.waitingMails.compactMap { m in
            f.quote(m).map { q in
                let who = BoardText.person(m.fromName)
                return Thing(id: "asked:\(m.id)", title: "¿\(who.isEmpty ? "Correo" : who)?", tone: .pink, start: q.date, end: q.end, isAsked: true)
            }
        }
        return out.sorted { ($0.start, $0.end, $0.id) < ($1.start, $1.end, $1.id) }
    }

    /// Lo primero que empieza ese día.
    func firstThing(on day: Date, _ f: BoardFacts) -> Thing? {
        things(f).first { !$0.isAsked && f.cal.isDate($0.start, inSameDayAs: day) }
    }

    func addTall(_ board: inout TodayBoard, _ f: BoardFacts) {
        let all = things(f)
        let tomorrow = f.dayStart(1)
        // Lo de hoy que aún no ha acabado, aunque empezara ayer.
        let left = all.filter { $0.end > f.now && $0.start < tomorrow }

        var groups: [[Thing]] = []
        var reach = Date.distantPast
        for t in left where t.isBusy {
            if !groups.isEmpty, t.start < reach {
                groups[groups.count - 1].append(t)
                reach = max(reach, t.end)
            } else {
                groups.append([t])
                reach = t.end
            }
        }
        board.clashes = groups.filter { $0.count > 1 }.map { TodayClash(ids: $0.map(\.id), titles: $0.map(\.title)) }

        if f.calendarRead, let first = firstThing(on: tomorrow, f) {
            let place = BoardText.clipped(first.place, to: 40)
            board.tomorrow = TomorrowCard(id: first.id, clock: SpanishText.clock(first.start, f.cal), title: first.title, place: place,
                                          label: place.isEmpty ? "Mañana" : "Mañana, \(Self.inSentence(place))", tone: first.tone,
                                          start: first.start, url: first.url)
        }

        guard var next = board.next, let start = next.start, let end = next.end else { return }
        let others = left.filter { $0.id != next.id && !$0.isAsked && $0.isBusy && $0.start < end && start < $0.end }
        if end > start, let other = others.first {
            next.clashLine = others.count == 1 ? "Choca con \(SpanishText.sentence(BoardText.named(other.title)))"
                : "Choca con \(SpanishText.count(others.count)) cosas."
            board.next = next
        }
        // Si lo siguiente es otro día, hoy no queda nada detrás.
        guard start < tomorrow else { return }
        let after = left.filter { $0.id != next.id && !$0.isAsked && $0.start > f.now && $0.start >= start }
        guard let first = after.first else { return }
        let clock = SpanishText.clock(first.start, f.cal)
        let last = after.map(\.end).max() ?? first.end
        let count = after.count, clashes = board.clashes.count
        let foot = clashes == 0 ? "hasta \(SpanishText.theClock(last, f.cal))"
            : clashes == 1 ? "y un choque" : "y \(SpanishText.count(clashes)) choques"
        board.later = LaterCard(count: count, clock: clock, title: first.title, short: BoardText.short(first.title), tone: first.tone,
                                until: SpanishText.clock(last, f.cal), head: count == 1 ? clock : "\(count) más", foot: count == 1 ? first.title : foot,
                                behind: count == 1 ? [] : after.dropFirst().prefix(2).map(\.tone))
    }

    /// «aula 7», pero «Polideportivo Sur» como está.
    private static func inSentence(_ place: String) -> String {
        let common: Set<String> = ["aula", "sala", "salón", "lab", "laboratorio", "biblioteca", "despacho", "seminario", "en"]
        let first = place.split(separator: " ").first.map { $0.lowercased() } ?? ""
        return common.contains(first) ? SpanishText.uncapitalized(place) : place
    }
}
