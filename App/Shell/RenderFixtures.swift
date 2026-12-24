import AppKit
import NimbusCore
import NimbusWeather
import SwiftUI

/// Datos inventados con una hora y una zona fijas, para que las imágenes no cambien de un día a otro.
enum RenderFixtures {
    static var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Madrid")!
        c.locale = Locale(identifier: "es_ES")
        return c
    }()
    static func at(_ h: Int, _ m: Int = 0, day: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: 12 + day, hour: h, minute: m))!
    }
    static let now = at(13, 5)

    static let courses = [
        Course(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Estadística", totalLessons: 32, doneLessons: 14, suggestedDate: at(0, day: 5)),
        Course(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Álgebra lineal", totalLessons: 24, doneLessons: 5),
    ]
    static let edgeCourses = courses + [
        Course(name: "Cálculo en varias variables", totalLessons: 40, doneLessons: 0),
        Course(name: "Probabilidad", totalLessons: 12, doneLessons: 12),
        Course(name: "Lógica", totalLessons: 0),
        Course(name: "Geometría", totalLessons: 10, doneLessons: 2, isPaused: true),
    ]
    static let longCourses = [
        Course(name: "Introducción a las ecuaciones diferenciales en derivadas parciales con aplicaciones a la física matemática", totalLessons: 1200, doneLessons: 999),
    ]

    static func event(_ id: String, _ title: String, _ from: Date, _ to: Date, _ place: String? = nil, response: DayEvent.Response = .accepted) -> DayEvent {
        DayEvent(id: id, title: title, start: from, end: to, response: response, location: place, url: URL(string: "https://example.com"))
    }
    static func snapshot(_ overrides: [Source: SourceStatus] = [:], sample: Bool = false, generatedAt: Date = at(13, 2)) -> Snapshot {
        var statuses: [Source: SourceStatus] = [:]
        for s in [Source.calendar, .classroom, .gmail] { statuses[s] = SourceStatus(state: .ok, lastSuccess: generatedAt) }
        statuses.merge(overrides) { $1 }
        return Snapshot(generatedAt: generatedAt, isSample: sample, statuses: statuses)
    }
    @MainActor static func model(snapshot: Snapshot? = nil, plan: DayPlan? = nil, courses: [Course] = [], connection: AppModel.Connection = .connected, error: String? = nil, hasClientFile: Bool = true, refreshing: Bool = false, settings: AppSettings = AppSettings(), unknown: Bool = false, account: String? = nil, weather: WeatherState = WeatherState(),
                                 placeChoice: PlaceChoice? = nil, locationStatus: LocationStatus = .notAsked, isLocating: Bool = false, atoll: AtollStatus = .ready) -> AppModel {
        var environment = AppEnvironment.inert
        environment.atollStatus = { atoll }
        var settings = settings
        settings.courses = courses
        return AppModel(testing: snapshot, plan: plan, settings: settings, connection: connection, connectionError: error, hasClientFile: hasClientFile, isRefreshing: refreshing,
                        connectionIsUnknown: unknown, accountAddress: account, weather: weather,
                        placeChoice: placeChoice, locationStatus: locationStatus, isLocating: isLocating, environment: environment)
    }
}

/// Fija claro u oscuro en la ventana de dibujo, para que también cambien los controles de AppKit.
private struct AppearanceSetter: NSViewRepresentable {
    var dark: Bool
    final class Host: NSView {
        var dark = false
        override func viewDidMoveToWindow() { window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
    }
    func makeNSView(context: Context) -> Host { let h = Host(); h.dark = dark; return h }
    func updateNSView(_ v: Host, context: Context) {}
}

extension View {
    /// Solo para `--render`.
    func renderAppearance(dark: Bool) -> some View {
        environment(\.colorScheme, dark ? .dark : .light).background(AppearanceSetter(dark: dark).accessibilityHidden(true))
    }
}
