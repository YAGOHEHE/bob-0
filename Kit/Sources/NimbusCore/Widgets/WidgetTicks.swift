import Foundation

/// Las entradas de una línea de tiempo y hasta cuándo vale.
public struct WidgetSchedule: Sendable, Equatable {
    /// La primera es ahora.
    public var dates: [Date]
    /// Cuándo pedir otra: hasta entonces no falta ningún cambio. Nil: lleva todo y se pide al acabar la última.
    /// Con solo la de ahora es la medianoche: «al acabar la última» sería en seguida, una y otra vez.
    public var refresh: Date?
}

/// Cuándo cambia algo de ese widget, empezando por ahora. Tope 60: macOS no enseña nada hasta tener todas las entradas.
public enum WidgetTicks {
    public static let limit = 60
    /// Las que van tal cual cuando no cabe todo.
    static let near = 40
    /// Desde cuánto antes se cuenta lo que falta.
    static let countingFrom = 24 * 60

    public static func schedule(for kind: WidgetKind, deck: WidgetDeck?, now: Date, calendar: Calendar, extra: [Date] = []) -> WidgetSchedule {
        /// Los cambios de contenido; aparte, los pasos de la cuenta atrás y, de ellos, las horas en punto.
        var found = Set(extra), steps = Set<Date>(), onTheHour = Set<Date>()
        // Más allá de un mes ya se habrá pedido otra línea de tiempo.
        let far = now.addingTimeInterval(31 * 86400)
        var midnights: [Date] = []
        var day = calendar.startOfDay(for: now)
        // Del principio de cada día: con el cambio de hora a medianoche, sumar días arrastraría la 1:00.
        while let next = calendar.date(byAdding: .day, value: 1, to: day).map(calendar.startOfDay), next <= far { midnights.append(next); day = next }

        func add<V>(_ track: Track<V>) {
            found.formUnion(track.beats.map(\.from))
            found.insert(track.until)
        }
        /// Los momentos en que cambia lo que falta para `target`, mientras ese valor esté puesto.
        func count(to target: Date, from: Date, until: Date) {
            let end = Date(timeIntervalSinceReferenceDate: Double(WidgetText.minute(target)) * 60)
            func tick(_ left: Int) -> Date? {
                let tick = end.addingTimeInterval(Double(-left * 60))
                return tick > from && tick < until ? tick : nil
            }
            // Llegar a la hora ya es un cambio de contenido.
            if let arrival = tick(0) { found.insert(arrival) }
            // Minuto a minuto la última hora; antes, cuando baja de un múltiplo de 5.
            steps.formUnion((Array(1..<60) + Array(stride(from: 64, through: countingFrom, by: 5))).compactMap(tick))
            onTheHour.formUnion(stride(from: 60, through: countingFrom, by: 60).compactMap(tick))
        }
        func spans<V>(_ track: Track<V>, _ body: (V, Date, Date) -> Void) {
            for (n, beat) in track.beats.enumerated() {
                let until = n + 1 < track.beats.count ? track.beats[n + 1].from : track.until
                if until > now { body(beat.value, max(beat.from, now), until) }
            }
        }
        func hours(_ track: Track<HourPiece>) {
            add(track)
            spans(track) { piece, from, until in
                if case .event(let e) = piece, e.day == nil { count(to: e.at, from: from, until: until) }
            }
        }
        func dues(_ track: Track<DuePiece>) {
            add(track)
            spans(track) { piece, _, _ in
                guard case .task(let t) = piece else { return }
                if let due = t.due { found.insert(due.addingTimeInterval(1)) }
                found.formUnion(midnights.prefix(2))
            }
        }

        if let deck {
            switch kind {
            case .next: hours(deck.next)
            case .free:
                add(deck.free)
                spans(deck.free) { piece, from, until in
                    if case .free(let end, _) = piece { count(to: end, from: from, until: until) }
                }
            case .day:
                add(deck.day)
                spans(deck.day) { piece, _, _ in
                    if case .caps(let caps) = piece { found.formUnion(caps.flatMap { [$0.start, $0.end] }) }
                }
            case .waiting: add(deck.waiting)
            case .due: dues(deck.due)
            case .countdown:
                // Los días que faltan cambian a medianoche, hasta la última fecha que se puede enseñar.
                if let last = (deck.dates.map(\.date) + extra).max() {
                    found.formUnion(midnights.filter { $0 <= last.addingTimeInterval(86400) })
                }
            case .face: add(deck.mood)
            case .weather: add(deck.weather)
            case .ask: add(deck.questions)
            case .today:
                hours(deck.next)
                dues(deck.due)
                add(deck.waiting)
                add(deck.mood)
            case .course: break
            case .week: add(deck.week)
            }
            // El paso a «Leído a las…», y de ahí a «ayer».
            if kind != .weather, kind != .course, let read = deck.readAt {
                let stale = read.addingTimeInterval(Snapshot.staleAfter + 1)
                found.insert(stale)
                found.formUnion(midnights.filter { $0 > stale }.prefix(2))
            }
        }
        func ahead(_ dates: Set<Date>, after: Date) -> [Date] { dates.filter { $0 > after && $0 <= far }.sorted() }
        let all = ahead(found.union(steps), after: now)
        if all.count < limit { return WidgetSchedule(dates: [now] + all, refresh: all.isEmpty ? midnights.first : nil) }
        // No cabe: las próximas tal cual y después solo lo que cambia, para que la cuenta no eche fuera nada.
        // Si macOS tarda en volver a pedirla, la cuenta va atrasada menos de una hora.
        let head = [now] + all.prefix(near - 1), last = head[head.count - 1]
        func first(_ dates: [Date], _ room: Int) -> [Date] { Array(dates.prefix(max(0, room))) }
        var tail = first(ahead(Set(extra), after: last), limit - near)
        // Mezclados por hora: si no, los cambios de mañana dejan sin horas en punto a esta tarde.
        tail += first(ahead(found.union(onTheHour).subtracting(tail), after: last), limit - near - tail.count)
        return WidgetSchedule(dates: head + tail.sorted(), refresh: last)
    }
}
