import AppKit
import NimbusCore
import WidgetKit

struct DeckEntry: TimelineEntry {
    let date: Date
    let kind: WidgetKind
    var deck: WidgetDeck?
    var photo: NSImage?
    var choice = WidgetChoice()
    var press: LessonPress?
}

/// Lee una vez y reparte una entrada en cada momento en que cambia algo de ese widget.
enum DeckTimeline {
    static func entry(_ kind: WidgetKind, deck: WidgetDeck?, at date: Date, choice: WidgetChoice, folder: URL?) -> DeckEntry {
        var entry = DeckEntry(date: date, kind: kind, deck: deck, choice: choice)
        // Como en `WidgetState`: el elegido o, si ya no está, el primero.
        if kind == .course { entry.press = PressMemory.last(course: (deck?.courses.first { $0.id == choice.course } ?? deck?.courses.first)?.id) }
        if kind == .weather, case .sky(let sky) = deck?.weather.value(at: date) { entry.photo = WidgetDeckReader.photo(sky.image, in: folder) }
        return entry
    }

    /// En la galería, sin nada leído, los datos del catálogo.
    static func snapshot(_ kind: WidgetKind, choice: WidgetChoice, isPreview: Bool) -> DeckEntry {
        let folder = WidgetDeckReader.folder(), now = Date.now
        var deck = WidgetDeckReader.load(from: folder)
        if deck == nil, isPreview { deck = WidgetSample.deck(now: now, calendar: .current) }
        return entry(kind, deck: deck, at: now, choice: choice, folder: folder)
    }

    static func timeline(_ kind: WidgetKind, choice: WidgetChoice) -> Timeline<DeckEntry> {
        let folder = WidgetDeckReader.folder(), now = Date.now
        let deck = WidgetDeckReader.load(from: folder)
        // Al cerrarse el plazo, «Deshacer» vuelve a ser «Lección hecha».
        var extra = choice.dates(for: kind)
        if kind == .course, let press = entry(kind, deck: deck, at: now, choice: choice, folder: folder).press { extra = [press.at.addingTimeInterval(LessonPress.undoWindow)] }
        let schedule = WidgetTicks.schedule(for: kind, deck: deck, now: now, calendar: .current, extra: extra)
        // La foto se repite de una entrada a otra: se lee una vez.
        var photos: [String: NSImage] = [:]
        let entries = schedule.dates.map { date in
            var next = entry(kind, deck: deck, at: date, choice: choice, folder: nil)
            if kind == .weather, case .sky(let sky) = deck?.weather.value(at: date), let name = sky.image {
                next.photo = photos[name] ?? WidgetDeckReader.photo(name, in: folder)
                photos[name] = next.photo
            }
            return next
        }
        return Timeline(entries: entries, policy: schedule.refresh.map { .after($0) } ?? .atEnd)
    }
}

struct DeckProvider: TimelineProvider {
    let kind: WidgetKind
    func placeholder(in context: Context) -> DeckEntry { DeckEntry(date: .now, kind: kind, deck: WidgetSample.deck(now: .now, calendar: .current)) }
    func getSnapshot(in context: Context, completion: @escaping (DeckEntry) -> Void) {
        completion(DeckTimeline.snapshot(kind, choice: WidgetChoice(), isPreview: context.isPreview))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<DeckEntry>) -> Void) {
        completion(DeckTimeline.timeline(kind, choice: WidgetChoice()))
    }
}

struct CountdownProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> DeckEntry { DeckEntry(date: .now, kind: .countdown, deck: WidgetSample.deck(now: .now, calendar: .current)) }
    func snapshot(for configuration: CountdownChoiceIntent, in context: Context) async -> DeckEntry {
        DeckTimeline.snapshot(.countdown, choice: configuration.choice, isPreview: context.isPreview)
    }
    func timeline(for configuration: CountdownChoiceIntent, in context: Context) async -> Timeline<DeckEntry> {
        DeckTimeline.timeline(.countdown, choice: configuration.choice)
    }
}

struct CourseProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> DeckEntry { DeckEntry(date: .now, kind: .course, deck: WidgetSample.deck(now: .now, calendar: .current)) }
    func snapshot(for configuration: CourseChoiceIntent, in context: Context) async -> DeckEntry {
        DeckTimeline.snapshot(.course, choice: configuration.choice, isPreview: context.isPreview)
    }
    func timeline(for configuration: CourseChoiceIntent, in context: Context) async -> Timeline<DeckEntry> {
        DeckTimeline.timeline(.course, choice: configuration.choice)
    }
}
