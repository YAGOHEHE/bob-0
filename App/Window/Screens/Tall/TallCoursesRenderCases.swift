import AppKit
import NimbusCore
import SwiftUI

/// Los estados de Cursos y del plan en vertical para `--render alto-…`: las fotos 20 a 27 y lo que no tiene foto.
extension TallRenderCases {
    private static func course(_ n: Int, _ name: String, _ done: Int, _ total: Int, minutes: Int = 0, date: Date? = nil) -> Course {
        Course(id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))!, name: name, totalLessons: total, doneLessons: done,
               minutesPerLesson: minutes, suggestedDate: date)
    }

    static func coursesCases() -> [(name: String, view: AnyView)] {
        var cases: [(String, AnyView)] = []
        let march = F.calendar.date(from: DateComponents(year: 2026, month: 3, day: 2))!
        let usual = courses(now: now)
        func algebra(_ done: Int) -> [Course] {
            var list = usual
            list[0].setDone(done, at: now)
            return list
        }
        func add(_ name: String, _ face: CoursesFace, courses list: [Course]? = nil, dark: Bool = true, size: CGSize = vertical,
                 act: (WindowModel) -> Void = { _ in }) {
            let model = model(courses: list)
            model.go(.courses)
            model.coursesFace = face
            act(model)
            cases.append((name, stage(model, size: size, dark: dark)))
        }
        for (face, key) in [(CoursesFace.bob, "bob"), (.pile, "pila"), (.path, "camino")] {
            add("alto-cursos-\(key)", face)
            add("alto-cursos-\(key)-claro", face, dark: false)
            for done in [0, 1, 30, 32] {
                // El terminado se va al final: hay que traerlo delante para verlo.
                add("alto-cursos-\(key)-\(done)", face, courses: algebra(done)) { $0.showCourse(usual[0].id) }
            }
            add("alto-cursos-\(key)-claro-30", face, courses: algebra(30), dark: false)
            add("alto-cursos-\(key)-deshacer", face) { model in
                if let first = model.courses.first { model.lessonDoneInPlace(first.id) }
            }
            add("alto-cursos-\(key)-solo", face, courses: [usual[0]])
            add("alto-cursos-\(key)-dos", face, courses: Array(usual.prefix(2)))
            add("alto-cursos-\(key)-cinco", face, courses: usual + [course(20, "Probabilidad", 0, 40), course(21, "Dibujo a lápiz", 9, 12, minutes: 45)])
            add("alto-cursos-\(key)-siete", face, courses: usual + (20...24).map { course($0, "Curso número \($0)", $0 - 18, 30) })
            add("alto-cursos-\(key)-largo", face, courses: [course(30, "Introducción a la estadística bayesiana con ejemplos de laboratorio", 118, 260, date: march)]
                + usual)
            add("alto-cursos-\(key)-mini", face, size: CGSize(width: 744, height: 1133))
            add("alto-cursos-\(key)-13", face, size: CGSize(width: 1024, height: 1366))
            add("alto-cursos-\(key)-plan", face) { model in
                if let plan = model.courses.first(where: \.isPlan) { model.showCourse(plan.id) }
            }
        }
        add("alto-cursos-ninguno", .bob, courses: [])
        add("alto-cursos-sinlecciones", .path, courses: [course(40, "Química orgánica", 0, 0)] + usual)
        add("alto-cursos-propuesta", .bob) { $0.preview(proposal: CourseProposal(name: "Fundamentos de electromagnetismo")) }
        for (name, dark, size) in [("alto-plan-lista", true, vertical), ("alto-plan-mini", true, CGSize(width: 744, height: 1133)),
                                   ("alto-plan-13", true, CGSize(width: 1024, height: 1366))] {
            add(name, .bob, dark: dark, size: size) { model in
                if let plan = model.courses.first(where: \.isPlan) { model.openPlan(plan.id); model.planShowsList = name.hasSuffix("lista") }
            }
        }
        return cases
    }
}
