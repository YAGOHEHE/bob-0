import Foundation

/// Las tres caras de Cursos en vertical, en su orden: Bob-0 que sube, la pila y el camino.
public enum CoursesFace: String, Codable, Sendable, CaseIterable {
    case bob, pile, path
    var following: CoursesFace { Self.allCases[(Self.allCases.firstIndex(of: self)! + 1) % Self.allCases.count] }
}

/// Un solo turno para todos los cursos.
public struct CoursesTurn: Codable, Sendable, Hashable {
    public var face: CoursesFace
    /// Lo hecho de cada curso al entrar la última vez: así se sabe si se ha marcado algo, venga de donde venga.
    public var seen: [String: Int]
    public init(face: CoursesFace = .bob, seen: [String: Int] = [:]) { self.face = face; self.seen = seen }
}

extension WorkBook {
    /// Se llama al entrar en Cursos, nunca con la pantalla delante. Pasa de cara si desde la última vez
    /// ha subido algún curso, y devuelve la que toca. Si no cambia nada, el cuaderno queda igual.
    public mutating func enterCourses(_ courses: [Course]) -> CoursesFace {
        var turn = coursesTurn ?? CoursesTurn()
        let now = Dictionary(courses.map { ($0.id.uuidString, $0.doneLessons) }, uniquingKeysWith: { a, _ in a })
        if now.contains(where: { id, done in turn.seen[id].map { $0 < done } ?? false }) { turn.face = turn.face.following }
        turn.seen = now
        if turn != coursesTurn { coursesTurn = turn }
        return turn.face
    }
}
