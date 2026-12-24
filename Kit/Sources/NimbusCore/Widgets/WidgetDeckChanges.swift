import Foundation

extension WidgetDeck {
    /// Con las pulsaciones que la app aún no ha apuntado ya contadas.
    public func counting(_ actions: [WidgetAction]) -> WidgetDeck {
        var deck = self
        var seen = Set(applied), undone = Set<UUID>()
        /// Las de ahora que no han sumado porque el curso ya estaba terminado.
        var full = Set<UUID>()
        for action in actions.inOrder() where !seen.contains(action.id) {
            switch action.kind {
            case .lessonDone(let course):
                guard let i = deck.courses.firstIndex(where: { $0.id == course }) else { continue }
                if deck.courses[i].done < deck.courses[i].total { deck.courses[i].done += 1 } else { full.insert(action.id) }
            case .lessonUndone(let course, let of):
                // Solo se deshace lo que está contado, y una vez.
                guard let i = deck.courses.firstIndex(where: { $0.id == course }), seen.contains(of), undone.insert(of).inserted else { continue }
                if !full.contains(of) { deck.courses[i].done = max(0, deck.courses[i].done - 1) }
            }
            seen.insert(action.id)
            deck.applied.append(action.id)
        }
        // Con el avance movido, toca el paso de al lado.
        for i in deck.courses.indices { deck.courses[i] = courses[i].moved(to: deck.courses[i].done) }
        return deck
    }

    /// Los widgets cuyo contenido ha cambiado respecto a `old`.
    public func changed(from old: WidgetDeck?) -> Set<WidgetKind> {
        guard let old else { return Set(WidgetKind.allCases) }
        if isSample != old.isSample || isConnected != old.isConnected || look != old.look { return Set(WidgetKind.allCases) }
        var kinds = Set<WidgetKind>()
        // Se lee cada pocos minutos: basta con recargar al cambiar de hora para que ninguno diga que lo leído es viejo.
        func hour(_ d: Date?) -> Int? { d.map { Int(($0.timeIntervalSinceReferenceDate / 3600).rounded(.down)) } }
        if hour(readAt) != hour(old.readAt) { kinds.formUnion(WidgetKind.allCases.filter { $0 != .weather && $0 != .course }) }
        let next = Self.differ(self.next, old.next), waiting = Self.differ(self.waiting, old.waiting)
        let due = Self.differ(self.due, old.due), mood = Self.differ(self.mood, old.mood)
        let each: [(Bool, [WidgetKind])] = [
            (next, [.next, .today]),
            (Self.differ(free, old.free), [.free]),
            (Self.differ(day, old.day), [.day]),
            (waiting, [.waiting, .today]),
            (due, [.due, .today]),
            (mood, [.face, .today]),
            (Self.differ(weather, old.weather), [.weather]),
            (Self.differ(questions, old.questions), [.ask]),
            (Self.differ(week, old.week), [.week]),
            (courses != old.courses || applied != old.applied, [.course]),
            (dates != old.dates, [.countdown]),
        ]
        for (differs, which) in each where differs { kinds.formUnion(which) }
        return kinds
    }

    /// Dos líneas hechas en momentos distintos dicen lo mismo si coinciden desde que empiezan las dos.
    private static func differ<V>(_ a: Track<V>, _ b: Track<V>) -> Bool {
        guard a.until == b.until, let first = a.beats.first?.from, let other = b.beats.first?.from else { return a != b }
        let start = max(first, other)
        return ([start] + (a.beats + b.beats).map(\.from).filter { $0 > start }).contains { a.value(at: $0) != b.value(at: $0) }
    }
}
