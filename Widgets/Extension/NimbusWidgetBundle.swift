import NimbusCore
import SwiftUI
import WidgetKit

/// Un widget con su composición, con el fondo en `containerBackground` para que el sistema pueda apagarlo.
struct WidgetEntryView: View {
    let entry: DeckEntry
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var rendering

    var body: some View {
        let mode: WidgetMode = rendering == .vibrant ? .vibrant : rendering == .accented ? .accented : .full
        let state = WidgetState(entry.kind, deck: entry.deck, now: entry.date, calendar: .current, choice: entry.choice, press: entry.press)
        let style = WidgetStyle(look: state.look, scheme: scheme, mode: mode)
        GeometryReader { box in
            WidgetContentView(layout: WidgetLayout(state, style: style, size: box.size))
                .environment(\.widgetLessonButton) { course, undo, face in
                    AnyView(Button(intent: LessonIntent(course: course, undo: undo)) { face }.buttonStyle(.plain))
                }
        }
        .widgetURL(state.link.url)
        .containerBackground(for: .widget) {
            WidgetBackdropView(backdrop: WidgetLayout(state, style: style).backdrop, style: style, photo: entry.photo)
        }
    }
}

private func configured<C: WidgetConfiguration>(_ configuration: C, _ kind: WidgetKind) -> some WidgetConfiguration {
    let (name, description) = switch kind {
    case .next: ("Lo siguiente", "La hora de lo próximo que tienes.")
    case .free: ("Hueco libre", "Cuánto tiempo tienes hasta lo próximo.")
    case .day: ("Tu día", "Lo hecho se apaga; lo que queda, en grande.")
    case .waiting: ("Alguien te espera", "Quién espera tu respuesta.")
    case .due: ("Entrega", "Hoy, mañana o los días que faltan.")
    case .countdown: ("Cuenta atrás", "Para un examen o la fecha que elijas.")
    case .face: (AppName.text, "Cambia de cara según cómo va tu día.")
    case .weather: ("Tiempo", "El cielo de ahora, con lo que te afecta.")
    case .ask: ("Pregúntame", "Pulsa y se abre \(AppName.text) para escribir.")
    case .today: ("Hoy", "Todo lo importante en uno solo.")
    case .course: ("Curso", "Apunta la lección sin abrir la app.")
    case .week: ("Semana", "Qué día viene cargado.")
    }
    let family: WidgetFamily = switch WidgetShape.of(kind) {
    case .small: .systemSmall
    case .medium: .systemMedium
    case .large: .systemLarge
    }
    return configuration
        .configurationDisplayName(name)
        .description(description)
        .supportedFamilies([family])
        .contentMarginsDisabled()
}

private func deckWidget(_ kind: WidgetKind) -> some WidgetConfiguration {
    configured(StaticConfiguration(kind: kind.rawValue, provider: DeckProvider(kind: kind)) { WidgetEntryView(entry: $0) }, kind)
}

struct NextWidget: Widget { var body: some WidgetConfiguration { deckWidget(.next) } }
struct FreeWidget: Widget { var body: some WidgetConfiguration { deckWidget(.free) } }
struct DayWidget: Widget { var body: some WidgetConfiguration { deckWidget(.day) } }
struct AttentionWidget: Widget { var body: some WidgetConfiguration { deckWidget(.waiting) } }
struct DueWidget: Widget { var body: some WidgetConfiguration { deckWidget(.due) } }
struct FaceWidget: Widget { var body: some WidgetConfiguration { deckWidget(.face) } }
struct WeatherWidget: Widget { var body: some WidgetConfiguration { deckWidget(.weather) } }
struct AskWidget: Widget { var body: some WidgetConfiguration { deckWidget(.ask) } }
struct TodayWidget: Widget { var body: some WidgetConfiguration { deckWidget(.today) } }
struct WeekWidget: Widget { var body: some WidgetConfiguration { deckWidget(.week) } }

struct CountdownWidget: Widget {
    var body: some WidgetConfiguration {
        configured(AppIntentConfiguration(kind: WidgetKind.countdown.rawValue, intent: CountdownChoiceIntent.self, provider: CountdownProvider()) { WidgetEntryView(entry: $0) }, .countdown)
    }
}

struct CourseWidget: Widget {
    var body: some WidgetConfiguration {
        configured(AppIntentConfiguration(kind: WidgetKind.course.rawValue, intent: CourseChoiceIntent.self, provider: CourseProvider()) { WidgetEntryView(entry: $0) }, .course)
    }
}

// Cada bloque admite diez: van en dos.
private struct DayWidgets: WidgetBundle {
    var body: some Widget {
        NextWidget()
        FreeWidget()
        DayWidget()
        AttentionWidget()
        DueWidget()
        CountdownWidget()
    }
}

private struct OtherWidgets: WidgetBundle {
    var body: some Widget {
        FaceWidget()
        WeatherWidget()
        AskWidget()
        TodayWidget()
        CourseWidget()
        WeekWidget()
    }
}

@main struct NimbusWidgetBundle: WidgetBundle {
    var body: some Widget {
        DayWidgets().body
        OtherWidgets().body
    }
}
