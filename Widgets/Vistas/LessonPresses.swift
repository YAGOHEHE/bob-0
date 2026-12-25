import Foundation
import NimbusCore

/// Lo que hace «Lección hecha» y «Deshacer», sin App Intents para poder probarlo.
struct LessonPresses {
    let folder: URL
    let defaults: UserDefaults
    var now: Date = .now

    private static func key(_ course: UUID) -> String { "pulsacion.\(course.uuidString)" }

    func last(course: UUID?) -> LessonPress? {
        guard let course, let data = defaults.data(forKey: Self.key(course)) else { return nil }
        return try? JSONDecoder().decode(LessonPress.self, from: data)
    }

    /// Deja la pulsación para la app. Con el curso borrado, o terminado y sin deshacer, no hace nada.
    /// Devuelve si ha apuntado algo. `send`: por dónde más le llega a la app, antes de dejar nada en la carpeta.
    @discardableResult
    func press(course id: UUID, undo: Bool, send: (WidgetAction) throws -> Void = { _ in }) throws -> Bool {
        guard let course = WidgetDeckReader.load(from: folder)?.courses.first(where: { $0.id == id }) else { return false }
        let action: WidgetAction
        if undo {
            guard let previous = last(course: id) else { return false }
            action = WidgetAction(kind: .lessonUndone(id, of: previous.action), at: now)
        } else {
            guard course.done < course.total else { return false }
            action = WidgetAction(kind: .lessonDone(id), at: now)
        }
        try send(action)
        try WidgetInbox(group: folder).drop(action)
        if undo {
            defaults.removeObject(forKey: Self.key(id))
        } else {
            defaults.set(try JSONEncoder().encode(LessonPress(course: id, action: action.id, at: now)), forKey: Self.key(id))
        }
        return true
    }
}
