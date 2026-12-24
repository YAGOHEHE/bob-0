import AppIntents
import NimbusCore
import WidgetKit

enum PressMemory {
    static func last(course: UUID?) -> LessonPress? {
        WidgetDeckReader.folder().flatMap { LessonPresses(folder: $0, defaults: .standard).last(course: course) }
    }
}

struct LessonIntent: AppIntent {
    static let title: LocalizedStringResource = "Apuntar lección"
    static let isDiscoverable = false

    @Parameter(title: "Curso") var course: String
    @Parameter(title: "Deshacer") var undo: Bool

    init() {}
    init(course: UUID, undo: Bool) {
        self.course = course.uuidString
        self.undo = undo
    }

    func perform() async throws -> some IntentResult {
        guard let folder = WidgetDeckReader.folder(), let id = UUID(uuidString: course),
              try LessonPresses(folder: folder, defaults: .standard).press(course: id, undo: undo) else { return .result() }
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(WidgetInbox.notification as CFString), nil, nil, true)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.course.rawValue)
        return .result()
    }
}

struct CourseEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Curso"
    static let defaultQuery = CourseQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct CourseQuery: EntityQuery {
    private var all: [CourseEntity] {
        (WidgetDeckReader.load(from: WidgetDeckReader.folder())?.courses ?? []).map { CourseEntity(id: $0.id.uuidString, name: $0.name) }
    }
    func entities(for identifiers: [String]) async throws -> [CourseEntity] { all.filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [CourseEntity] { all }
}

struct DateEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Fecha"
    static let defaultQuery = DateQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct DateQuery: EntityQuery {
    private var all: [DateEntity] {
        (WidgetDeckReader.load(from: WidgetDeckReader.folder())?.dates ?? []).map { DateEntity(id: $0.key, name: $0.title) }
    }
    func entities(for identifiers: [String]) async throws -> [DateEntity] { all.filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [DateEntity] { all }
}

struct CourseChoiceIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Elegir curso"
    static let description = IntentDescription("Qué curso enseña el widget.")

    @Parameter(title: "Curso") var course: CourseEntity?

    var choice: WidgetChoice { WidgetChoice(course: course.flatMap { UUID(uuidString: $0.id) }) }
}

struct CountdownChoiceIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Elegir fecha"
    static let description = IntentDescription("Hasta qué día cuenta el widget.")

    @Parameter(title: "De la lista") var listed: DateEntity?
    @Parameter(title: "Nombre propio") var name: String?
    @Parameter(title: "Fecha propia", kind: .date) var day: Date?

    var choice: WidgetChoice { WidgetChoice(date: listed?.id, name: name, day: day) }
}
