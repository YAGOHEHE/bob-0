import NimbusCore
import SwiftUI

/// Planes de estudio para `--render`. Todo inventado:
/// 75 pasos que suman 210 sesiones en 4 fases. Nombres: `plan-<tamaño>-<color|claro>-<estado>`.
enum PlanRenderCases {
    typealias F = RenderFixtures

    static let planID = UUID(uuidString: "00000000-0000-0000-0000-0000000000a1")!
    static let longTitle = "Lectura guiada 4.1 a 4.6 del manual de cartografía + rehacer los mapas del cuaderno (curvas, escalas y rumbos)"
    static let longPractice = "Dibujar a mano tres perfiles topográficos, medir las pendientes con la regla y comparar los resultados con los de la hoja oficial"

    /// 12 semanas de cinco días y 15 bloques que suman 150 sesiones.
    static let steps: [StudyStep] = {
        let phases = ["Fase 1: base para orientarse", "Fase 2: leer el terreno", "Fase 3: cartografiar", "Fase 4: proyecto propio"]
        let themes = ["Escalas, coordenadas y montaje del cuaderno", "Curvas de nivel", "Rumbos y declinación", "Perfiles", "Proyecciones", "Mediciones en campo"]
        let works = ["Escalas y coordenadas en hoja cuadriculada", "Curvas de nivel: cumbres, collados y vaguadas + ejercicios 2.1 a 2.4",
                     "Rumbo directo e inverso", longTitle, "Repaso de la semana y cuaderno al día"]
        var out: [StudyStep] = []
        var day = F.calendar.date(from: DateComponents(year: 2026, month: 12, day: 28))!
        func planned(_ sessions: Int) -> String {
            let c = F.calendar.dateComponents([.year, .month, .day], from: day)
            day = F.calendar.date(byAdding: .day, value: sessions * 7 / 5 + (sessions == 1 ? 0 : 1), to: day)!
            return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
        }
        for week in 0..<12 {
            for d in 0..<5 {
                out.append(StudyStep(phase: phases[week < 6 ? 0 : 1], section: "Semana \(week + 1): \(themes[week % themes.count])",
                                     title: works[(week + d) % works.count], practice: d == 3 ? longPractice : "Tres ejercicios cortos en el cuaderno",
                                     planned: planned(1), deliverable: d == 4 ? "Hoja de la semana \(week + 1) entregada" : nil))
            }
        }
        let blocks = [20, 15, 10, 10, 5, 15, 10, 5, 20, 10, 5, 10, 5, 5, 5]
        for (n, sessions) in blocks.enumerated() {
            let phase = phases[n < 3 ? 1 : n < 10 ? 2 : 3]
            out.append(StudyStep(phase: phase, section: "Semanas \(13 + n * 2) y \(14 + n * 2): bloque \(n + 1)",
                                 title: n % 3 == 0 ? longTitle : "Levantamiento de una zona pequeña, parte \(n + 1) · memoria y plano",
                                 practice: longPractice, sessions: sessions, planned: planned(sessions), deliverable: n % 2 == 0 ? "Plano \(n + 1) con su memoria" : nil))
        }
        return out
    }()

    static func course(_ done: Int, paused: Bool = false) -> Course {
        Course(id: planID, name: "Cartografía en un año", totalLessons: 0, doneLessons: done, minutesPerLesson: 120,
               suggestedDate: F.at(0, day: 330), isPaused: paused, steps: steps)
    }

    static var covered: Course {
        Course(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000a2")!, name: "Introducción a los mapas", totalLessons: 24, doneLessons: 6, partOf: planID)
    }

    /// Por dónde va cada estado: recién empezado, con el plan andado, a medias de un bloque de 20 y terminado.
    static let started = 0, going = 2, inBlock = 60 + 7, finished = 210

    static func input(_ courses: [Course]) -> BoardInput {
        var settings = AppSettings()
        settings.courses = courses
        let snapshot = F.snapshot()
        let plan = DayPlanner().plan(snapshot, settings: settings, now: F.now, calendar: F.calendar)
        return BoardInput(snapshot: snapshot, plan: plan, settings: settings, now: F.now, calendar: F.calendar)
    }

    static func board(_ done: Int, paused: Bool = false) -> PlanBoard { BoardMaker().plan(planID, input([course(done, paused: paused)]))! }

    @MainActor static func cards(_ done: Int, extra: [Course]? = nil, toast: Toast? = nil) -> WindowModel {
        let courses = [course(done)] + (extra ?? [covered] + Array(CoursesRenderCases.sample.dropFirst().prefix(1)))
        let model = CoursesRenderCases.model(courses, toast: toast)
        model.showCourse(planID)
        return model
    }

    @MainActor static func open(_ done: Int, step: Int? = nil, open: Set<Int>? = nil, toast: Toast? = nil, status: StatusPill? = nil) -> WindowModel {
        let model = CoursesRenderCases.model([course(done)], status: status, toast: toast)
        model.preview(plan: board(done), step: step, open: open)
        return model
    }

    /// Abierto, con otro nombre o con lo que toca fechado a `days` días de hoy.
    @MainActor static func changed(name: String? = nil, days: Int? = nil) -> WindowModel {
        var plan = course(going)
        if let name { plan.name = name }
        if let days {
            let day = F.calendar.dateComponents([.year, .month, .day], from: F.at(0, day: days))
            plan.steps[going].planned = String(format: "%04d-%02d-%02d", day.year!, day.month!, day.day!)
        }
        let model = CoursesRenderCases.model([plan])
        model.preview(plan: BoardMaker().plan(planID, input([plan]))!)
        return model
    }

    /// La ventana de Hoy y la de Preguntar, con el plan.
    @MainActor static func today(_ done: Int) -> WindowModel {
        let input = input([course(done)])
        let maker = BoardMaker()
        var today = maker.today(input)
        today.next = WindowRenderCases.next
        let card = maker.courses(input)[0]
        if today.task == nil, let next = card.next {
            today.task = TaskCard(id: "course:\(planID.uuidString)", title: next.short, tone: card.tone, lines: ["Sesión \(done + 1) de 210.", "Tres ejercicios cortos en el cuaderno."])
        }
        return WindowModel(testing: F.model(courses: [course(done)]), now: F.now, screen: .today, today: today)
    }

    @MainActor static func all() -> [(name: String, view: AnyView)] {
        var cases: [(String, AnyView)] = []
        func add(_ state: String, _ sizes: [(String, CGFloat, CGFloat)], _ make: () -> WindowModel) {
            for (size, width, height) in sizes {
                for dark in [true, false] {
                    cases.append(("plan-\(size)-\(dark ? "color" : "claro")-\(state)", WindowRenderCases.stage(make(), width: width, height: height, dark: dark)))
                }
            }
        }
        let sizes = CoursesRenderCases.sizes, low = CoursesRenderCases.low
        add("tarjeta", sizes + low) { cards(going) }
        add("tarjeta-sola", sizes) { cards(inBlock, extra: []) }
        add("tarjeta-terminado", sizes) { cards(finished, extra: []) }
        add("abierto", sizes + low) { open(going) }
        // Con varias semanas hechas encima, y con la cápsula de «Ejemplo» puesta.
        add("semanas-hechas", sizes) { open(17) }
        add("ejemplo", sizes + low) { open(going, status: StatusPill(text: "Ejemplo", actionTitle: "Salir", action: .leaveSample)) }
        add("bloque-de-20", sizes) { open(inBlock) }
        add("recien-empezado", sizes) { open(started) }
        add("terminado", sizes) { open(finished) }
        add("elegido", sizes + low) { open(going, step: 3) }
        add("elegido-bloque", sizes) { open(going, step: 65) }
        add("hecha", sizes) { open(going + 1, toast: Toast(text: "Sesión 3 hecha.", undo: {})) }
        add("hoy", sizes) { today(going) }
        add("toca-hoy", sizes) { changed(days: 0) }
        add("por-venir", sizes) { changed(days: 30) }
        add("nombre-largo", sizes + low) { changed(name: "Cartografía: relieve, rumbos, proyecciones y trabajo de campo") }
        add("nombre-sin-dos-puntos", sizes + low) { changed(name: "Cartografía, relieve, rumbos, proyecciones y trabajo de campo") }
        return cases
    }
}
