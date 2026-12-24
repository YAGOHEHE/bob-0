import Foundation

/// Un curso que sale en el calendario y no está apuntado.
public struct CourseProposal: Sendable, Hashable {
    public var name: String
    public init(name: String) { self.name = name }

    /// Lo pasado más antiguo que aún cuenta.
    static let lookBack: TimeInterval = 7 * 86400
    public static let longestName = 120

    /// De varios, el de la fecha más cercana. Nil si no hay ninguno nuevo.
    public static func from(_ events: [DayEvent], courses: [Course], settled: [String], now: Date) -> CourseProposal? {
        let taken = courses.map { BoardText.folded($0.name) }.filter { !isBlank($0) }
        let refused = Set(settled.map { BoardText.folded($0) })
        var found: [(distance: TimeInterval, folded: String, name: String)] = []
        for e in events where e.source == .coursera && e.start >= now.addingTimeInterval(-lookBack) {
            guard let name = course(in: e.title) else { continue }
            let folded = BoardText.folded(name)
            // Con el espacio de cada lado, «empieza por» solo vale con palabras enteras.
            guard !isBlank(folded), !refused.contains(folded), !taken.contains(where: { $0.hasPrefix(folded) || folded.hasPrefix($0) }) else { continue }
            found.append((abs(e.start.timeIntervalSince(now)), folded, name))
        }
        return found.min { ($0.distance, $0.folded) < ($1.distance, $1.folded) }.map { CourseProposal(name: $0.name) }
    }

    /// Lo que va detrás del último separador: «Assignment due -- Nombre del curso».
    static func course(in title: String) -> String? {
        let title = BoardText.clean(title, empty: "")
        let ends = [" -- ", " — ", " – "].compactMap { title.range(of: $0, options: .backwards)?.upperBound }
        guard let start = ends.max() else { return nil }
        let name = BoardText.clean(String(title[start...]), empty: "")
        return name.isEmpty || name.count > longestName ? nil : name
    }

    private static func isBlank(_ folded: String) -> Bool { folded.allSatisfy { $0 == " " } }
}

extension BoardMaker {
    /// Con el ejemplo puesto, ninguna: añadirlo o descartarlo escribiría en los ajustes de verdad.
    public func courseProposal(_ i: BoardInput) -> CourseProposal? {
        guard !i.snapshot.isSample else { return nil }
        return CourseProposal.from(i.snapshot.events, courses: i.settings.courses, settled: i.settings.settledCourses, now: i.now)
    }
}
