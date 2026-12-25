import NimbusCore
import SwiftUI

/// Cursos para `--render`. Todo inventado. Nombres: `cursos-<tamaño>-<color|claro>-<estado>`.
enum CoursesRenderCases {
    typealias F = RenderFixtures

    static let sizes: [(String, CGFloat, CGFloat)] = [("pequena", 420, 600), ("mediana", 760, 600), ("grande", 1240, 780)]
    static let low: [(String, CGFloat, CGFloat)] = [("minima", 400, 520), ("baja", 760, 520), ("ancha-baja", 1240, 650)]

    /// El ejemplo de la app, que es lo que enseña el prototipo.
    static var sample: [Course] { SampleData.courses(now: F.now, calendar: F.calendar) }

    static func course(_ n: Int, _ name: String, _ done: Int, _ total: Int, paused: Bool = false) -> Course {
        Course(id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))!, name: name, totalLessons: total, doneLessons: done, isPaused: paused)
    }

    @MainActor static func model(_ courses: [Course], front: Int? = nil, status: StatusPill? = nil, toast: Toast? = nil) -> WindowModel {
        let app = F.model(courses: courses)
        var settings = AppSettings()
        settings.courses = courses
        let snapshot = F.snapshot()
        let plan = DayPlanner().plan(snapshot, settings: settings, now: F.now, calendar: F.calendar)
        let input = BoardInput(snapshot: snapshot, plan: plan, settings: settings, now: F.now, calendar: F.calendar)
        let model = WindowModel(testing: app, now: F.now, screen: .courses, courses: BoardMaker().courses(input), status: status, toast: toast)
        if let front { model.showCourse(courses[front].id) }
        return model
    }

    static let proposed = CourseProposal(name: "Fundamentos de botánica")

    static var seven: [Course] {
        sample + [course(4, "Mecánica clásica", 3, 18), course(5, "Lógica", 12, 12), course(6, "Geometría diferencial", 2, 10, paused: true), course(7, "Alemán A1", 7, 40)]
    }

    @MainActor static func all() -> [(name: String, view: AnyView)] {
        var cases: [(String, AnyView)] = []
        func add(_ state: String, _ sizes: [(String, CGFloat, CGFloat)], _ make: () -> WindowModel) {
            for (size, width, height) in sizes {
                for dark in [true, false] {
                    let view = StageView(model: make())
                        .frame(width: width, height: height)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .environment(\.isRendering, true)
                        .renderAppearance(dark: dark)
                    cases.append(("cursos-\(size)-\(dark ? "color" : "claro")-\(state)", AnyView(view)))
                }
            }
        }
        add("normal", sizes + low) { model(sample) }
        add("sin-fecha", sizes) { model(sample, front: 1) }
        add("sin-empezar", sizes) { model(sample, front: 2) }
        add("hecha", sizes) {
            var s = sample
            s[0].setDone(15, at: .distantPast)
            return model(s, front: 0, toast: Toast(text: "Lección 15 hecha.", undo: {}))
        }
        add("ninguno", sizes + low) { model([]) }
        add("uno", sizes + low) { model([sample[0]]) }
        add("dos", sizes) { model(Array(sample.prefix(2))) }
        add("siete", sizes + low) { model(seven) }
        add("terminado", sizes) { model([course(1, "Probabilidad", 40, 40), course(2, "Álgebra lineal", 5, 32), course(3, "Lógica", 0, 0)], front: 0) }
        add("pausa", sizes + low) { model([course(1, "Geometría", 2, 24, paused: true), course(2, "Alemán", 1, 30, paused: true), course(3, "Lógica", 0, 8, paused: true)]) }
        let long = [
            course(1, "Introducción a las ecuaciones diferenciales en derivadas parciales con aplicaciones a la física matemática", 999, 1200),
            course(2, "Fundamentos de programación funcional y teoría de categorías", 118, 240),
            course(3, "", 1, 5),
        ]
        add("largos", sizes + low) { model(long) }
        add("largos-siete", sizes) { model(long + seven.dropFirst(3)) }
        add("ejemplo", sizes + low) { model(sample, status: StatusPill(text: "Ejemplo", actionTitle: "Quitar", action: .leaveSample)) }
        func asking(_ courses: [Course], _ proposal: CourseProposal = proposed) -> WindowModel {
            let model = model(courses)
            model.preview(proposal: proposal)
            return model
        }
        let plan = PlanRenderCases.course(PlanRenderCases.going)
        add("propuesta-sin-cursos", sizes + low) { asking([]) }
        add("propuesta-uno", sizes + low) { asking([sample[0]]) }
        add("propuesta-plan-y-dos", sizes + low) { asking([plan] + sample.prefix(2)) }
        add("propuesta-dos", sizes + low) { asking(Array(sample.prefix(2))) }
        add("propuesta-larga", sizes + low) { asking([], CourseProposal(name: long[0].name)) }
        add("propuesta-larga-dos", sizes + low) { asking(Array(sample.prefix(2)), CourseProposal(name: long[0].name)) }
        add("propuesta-cuarenta-dos", sizes + low) { asking(Array(sample.prefix(2)), CourseProposal(name: "Historia de la arquitectura mediterránea")) }
        add("sin-lecciones", sizes + low) { model([course(1, proposed.name, 0, 0)]) }
        return cases
    }
}
