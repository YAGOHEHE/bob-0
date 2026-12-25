import AppKit
import NimbusCore
import NimbusWeather
import SwiftUI

/// Las pantallas del iPad para `--render`, para ponerlas junto a las fotos de `vertical/final/png`.
/// `alto-hoy`, `alto-semana`… en 834×1194 con los datos de las fotos (miércoles 14 de enero, 13:05);
/// `alto-…-claro` en Claro; `apaisado-…` en 1194×834 y `partida-…` en 375×834.
@MainActor enum TallRenderCases {
    typealias F = RenderFixtures

    static let now = F.calendar.date(from: DateComponents(year: 2026, month: 1, day: 14, hour: 13, minute: 5))!
    static let vertical = CGSize(width: 834, height: 1194)

    /// El modelo de verdad con el día del ejemplo y los cursos de las fotos. Sin la cápsula «Ejemplo».
    static func model(now: Date = now, courses list: [Course]? = nil) -> WindowModel {
        var env = AppEnvironment.inert
        env.now = { now }
        env.calendar = { F.calendar }
        env.toastDuration = .seconds(3600)
        env.workStore = Work()
        var snapshot = SampleData.snapshot(now: now, calendar: F.calendar)
        snapshot.isSample = false
        var settings = AppSettings()
        settings.courses = list ?? courses(now: now)
        let place = TallWeatherRenderCases.place
        let forecast = TallWeatherRenderCases.forecast(now: now)
        return WindowModel(app: AppModel(testing: snapshot, plan: DayPlanner().plan(snapshot, settings: settings, now: now, calendar: F.calendar), settings: settings,
                                         connection: .connected, connectionError: nil, hasClientFile: true, isRefreshing: false,
                                         weather: WeatherState(place: place, forecast: forecast), environment: env))
    }

    /// Álgebra lineal 14 de 32, Cálculo en varias variables 5 de 24 y un plan de 260 sesiones con 2 hechas.
    static func courses(now: Date) -> [Course] {
        var courses = Array(SampleData.courses(now: now, calendar: F.calendar).prefix(2))
        let first = [("Escalas y coordenadas", ""), ("Curvas de nivel", ""), ("Rumbo directo e inverso", "Tres ejercicios cortos en el cuaderno"),
                     ("Lectura guiada 4.1 a 4.6 del manual de cartografía", ""), ("Repaso de la semana y cuaderno al día", "")]
        let steps = first.map { StudyStep(phase: "Fase 1", section: "Semana 1", title: $0.0, practice: $0.1) } + (2...52).map { week in
            StudyStep(phase: "Fase 1", section: "Semana \(week)", title: "Lectura de mapas \(week)", sessions: 5)
        }
        courses.append(Course(id: UUID(uuidString: "00000000-0000-4000-8000-000000000009")!, name: "Cartografía en un año",
                              totalLessons: 0, doneLessons: 2, steps: steps))
        return courses
    }

    private struct Work: WorkStoring {
        func loadWork() -> WorkBook { SampleData.work }
        func save(_ w: WorkBook) throws {}
    }

    static func stage(_ model: WindowModel, size: CGSize = vertical, dark: Bool = true) -> AnyView {
        AnyView(StageView(model: model)
            .frame(width: size.width, height: size.height)
            .environment(\.isPad, true)
            .environment(\.isRendering, true)
            .renderAppearance(dark: dark))
    }

    static func all() -> [(name: String, view: AnyView)] {
        let states: [(String, (WindowModel) -> Void)] = [
            ("hoy", { _ in }),
            ("hoy-en-marcha", { $0.startTask() }),
            ("preguntar", { $0.askResting() }),
            ("semana", { $0.go(.week) }),
            ("cursos", { $0.go(.courses) }),
            ("plan", { model in
                model.go(.courses)
                if let plan = model.courses.first(where: \.isPlan) { model.openPlan(plan.id) }
            }),
            ("tiempo", { $0.go(.weather) }),
        ]
        var cases: [(String, AnyView)] = []
        for (name, act) in states {
            for (suffix, dark) in [("", true), ("-claro", false)] {
                let model = model()
                act(model)
                cases.append(("alto-\(name)\(suffix)", stage(model, dark: dark)))
            }
            for (prefix, size) in [("apaisado", CGSize(width: 1194, height: 834)), ("partida", CGSize(width: 375, height: 834))] {
                let model = model()
                act(model)
                cases.append(("\(prefix)-\(name)", stage(model, size: size)))
            }
        }
        // Con la cápsula de estado arriba y un aviso en el sitio de «Pregúntame algo» (`hoy-prueba-estado`).
        let model = model()
        let tested = WindowModel(testing: model.app, now: now, today: model.today,
                                 status: StatusPill(text: "Ejemplo", actionTitle: "Quitar", action: .leaveSample),
                                 toast: Toast(text: "Vuelve dentro de 3 horas.", undo: {}))
        cases.append(("alto-hoy-estado", stage(tested)))
        cases += TallTodayRenderCases.all() + TallTodayRenderCases.expiring() + TallTodayRenderCases.asking() + TallTodayRenderCases.typing()
        cases += TallWeekRenderCases.all()
        cases += coursesCases()
        cases += TallWeatherRenderCases.all()
        return cases
    }
}
