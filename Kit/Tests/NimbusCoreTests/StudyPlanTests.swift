import Foundation
import Testing
@testable import NimbusCore

/// Un plan inventado, con las medidas de uno de verdad.
private func steps() -> [StudyStep] {
    [StudyStep(phase: "Fase 1: cimientos", section: "Semana 1: huerto y herramientas", title: "Preparar el bancal (medir y limpiar) · anotar en el cuaderno",
               practice: "Medir dos bancales y dibujarlos a escala", planned: "2026-11-25"),
     StudyStep(phase: "Fase 1: cimientos", section: "Semana 1: huerto y herramientas", title: "Sembrar lechugas en semillero", practice: "Regar y etiquetar", planned: "2026-11-26"),
     StudyStep(phase: "Fase 1: cimientos", section: "Semana 2: suelo", title: "Analizar el suelo", sessions: 1, planned: "2026-12-02", deliverable: "Ficha del suelo"),
     StudyStep(phase: "Fase 2: el año", section: "Semanas 14–17", title: "Calendario de rotaciones", practice: String(repeating: "anotar cada cambio ", count: 6), sessions: 20),
     StudyStep(phase: "Fase 2: el año", section: "Semanas 14–17", title: "Cierre", sessions: 5)]
}
private func garden(_ done: Int = 0, paused: Bool = false, date: Date? = nil, steps s: [StudyStep] = steps()) -> Course {
    Course(name: "Huerto en un año", totalLessons: 0, doneLessons: done, minutesPerLesson: 120, suggestedDate: date, isPaused: paused, steps: s)
}
private func inside(_ plan: Course, date: Date? = nil) -> Course {
    Course(name: "Botánica", totalLessons: 10, doneLessons: 1, minutesPerLesson: 30, suggestedDate: date, partOf: plan.id)
}
private func board(_ courses: [Course], _ id: UUID) -> PlanBoard? { maker.plan(id, input(snap(), h("13:00"), courses: courses)) }
private func cards(_ courses: [Course]) -> [CourseCard] { maker.courses(input(snap(), h("13:00"), courses: courses)) }
private func rows(_ b: PlanBoard) -> [PlanBoard.Row] { b.phases.flatMap(\.sections).flatMap(\.rows) }

@Suite struct StudyPlanTests {
    @Test func unPasoLargoAMedias() throws {
        let c = garden(9)
        let b = try #require(board([c], c.id))
        #expect(b.done == 9 && b.total == 28 && b.now == 3 && b.phases.map(\.title) == ["Fase 1: cimientos", "Fase 2: el año"])
        #expect(b.phases.flatMap(\.sections).map(\.id) == [0, 1, 2] && b.phases[1].sections[0].sessions == 25 && b.phases[1].sections[0].done == 6)
        #expect(rows(b).map(\.state) == [.done, .done, .done, .now, .later])
        #expect(rows(b).map(\.first) == [0, 1, 2, 3, 23] && rows(b).map(\.done) == [1, 1, 1, 6, 0])
        #expect(rows(b)[2].deliverable == "Ficha del suelo" && flat(rows(b)[0].planned) == "25 de noviembre" && rows(b)[3].planned == nil)
        let next = try #require(cards([c])[0].next)
        #expect(next.index == 3 && next.session == "Sesión 7 de 20" && next.short == "Calendario de rotaciones")
        #expect(cards([c])[0].phrase == "Toca: Calendario de rotaciones" && cards([c])[0].isPlan)
    }

    @Test func comoVaSinContarRetrasos() throws {
        let c = garden(2)
        let b = try #require(board([c], c.id))
        #expect(flat(b.phrase) == "Esto tocaba el 2 de diciembre. Quedan 52 h.")
        #expect(!b.phrase.contains("retraso"))
        var s = steps(); s[2].planned = "2026-12-23"
        let today = garden(2, steps: s)
        #expect(flat(board([today], today.id)?.phrase) == "Esto toca hoy. Quedan 52 h.")
        s[2].planned = "2026-12-30"
        let ahead = garden(2, steps: s)
        #expect(flat(board([ahead], ahead.id)?.phrase) == "Esto está previsto para el 30 de diciembre. Quedan 52 h.")
        s[2].planned = "2026-02-30"
        let bad = garden(2, steps: s)
        #expect(flat(board([bad], bad.id)?.phrase) == "Sin fecha. Quedan 52 h.")
    }

    @Test func unaSesionAlDiaSoloSiHayTantasComoDias() {
        let course = { (left: Int) in Course(name: "a", totalLessons: left, suggestedDate: at("2027-01-17 00:00")) }
        #expect(!flat(cards([course(2)])[0].phrase).contains("una al día hasta"))
        let near = Course(name: "a", totalLessons: 5, suggestedDate: at("2026-12-28 00:00"))
        #expect(flat(cards([near])[0].phrase) == "Te quedan 5: una al día hasta el 28 de diciembre.")
        let two = Course(name: "a", totalLessons: 2, suggestedDate: at("2026-12-29 00:00"))
        #expect(flat(cards([two])[0].phrase) == "Te quedan 2 hasta el 29 de diciembre: menos de una al día.")
    }

    @Test func laFechaPrevistaNoSeDiceSiNoEsVerdad() {
        var s = steps(); s[3].planned = "2027-03-03"
        let block = { (done: Int, date: Date?) in
            let c = garden(done, date: date, steps: s)
            return flat(board([c], c.id)?.phrase)
        }
        // En un bloque de 20, la fecha es la de su comienzo.
        for done in [3, 10, 22] { #expect(block(done, nil) == "Este bloque estaba previsto desde el 3 de marzo. Quedan \((28 - done) * 2) h.") }
        #expect(block(0, nil) == "Sin empezar. Son 56 h en total.")
        #expect(!block(0, at("2027-12-23 00:00")).contains("previsto"))
    }

    @Test func unaEtiquetaNoEsElPaso() {
        #expect(BoardText.step("Semana 3 · Semillas en bandeja fría") == "Semana 3 · Semillas en bandeja fría")
        #expect(BoardText.step("Capítulo 4 + ejercicios") == "Capítulo 4 + ejercicios")
        #expect(BoardText.step("Semana 3 · Semillas en bandeja fría · repaso de lo anterior y apuntes") == "Semana 3 · Semillas en bandeja fría")
        #expect(BoardText.step("Leer el 2 · y anotar") == "Leer el 2 · y anotar")
    }

    @Test func primeraParteDeUnPaso() {
        #expect(BoardText.step("Preparar el bancal (medir y limpiar) · anotar en el cuaderno") == "Preparar el bancal (medir y limpiar)")
        #expect(BoardText.step("Preparar el bancal grande del fondo (medir, limpiar y abonar)") == "Preparar el bancal grande del fondo")
        #expect(BoardText.step("Sembrar (rábanos + zanahorias) en el semillero") == "Sembrar (rábanos + zanahorias) en el semillero")
        let long = String(repeating: "palabra ", count: 14)
        #expect(BoardText.step(long).count <= 50 && BoardText.step(long).hasSuffix("palabra…"))
        #expect(BoardText.step("(solo un paréntesis que no cabe de ninguna de las maneras posibles)").hasSuffix("…"))
    }

    @Test func todoHechoFueraDeRangoYSinPasos() throws {
        for done in [28, 500] {
            let c = garden(done)
            let b = try #require(board([c], c.id))
            #expect(b.now == nil && b.done == 28 && b.phrase == "Terminado." && rows(b).allSatisfy { $0.state == .done })
            #expect(cards([c])[0].next == nil && cards([c])[0].phrase == "Terminado." && cards([c])[0].done == 28)
        }
        let under = garden(-4)
        #expect(board([under], under.id)?.done == 0 && board([under], under.id)?.now == 0 && cards([under])[0].next?.session == nil)
        let plain = Course(name: "Suelto", totalLessons: 3)
        #expect(board([plain], plain.id) == nil && board([], UUID()) == nil && !cards([plain])[0].isPlan && cards([plain])[0].next == nil)
    }

    @Test func trescientosPasosDeprisa() throws {
        let many = (0..<300).map { n in
            // Las medidas de uno de verdad: títulos de 110 letras y prácticas de 130.
            StudyStep(phase: "Fase \(n / 75)", section: "Semana \(n / 5)", title: "Paso \(n) " + String(repeating: "largo (con nota) ", count: 5) + "y más cosas",
                      practice: String(repeating: "práctica ", count: 14) + "fin", sessions: 1 + n % 20, planned: "2026-11-25")
        }
        let c = garden(1500, steps: many)
        let i = input(snap(), h("13:00"), courses: [c])
        let clock = ContinuousClock()
        var best = Duration.seconds(1), result: PlanBoard?
        for _ in 0..<10 { best = min(best, clock.measure { result = maker.plan(c.id, i) }) }
        print("plan de 300 pasos: \(best)")
        #expect(rows(try #require(result)).count == 300)
        // La medida que importa es la optimizada; sin optimizar y con otras compilaciones, con margen.
        #expect(best < .milliseconds(25))
    }

    @Test func settingsAntiguoYPasoEstropeado() throws {
        let id = UUID().uuidString
        func read(_ extra: String) throws -> Course {
            let json = #"{"courses":[{"id":"\#(id)","name":"a","totalLessons":7,"doneLessons":2,"minutesPerLesson":30,"isPaused":false\#(extra)}]}"#
            return try #require(try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)).courses.first)
        }
        let old = try read("")
        #expect(!old.isPlan && old.partOf == nil && old.totalLessons == 7)
        let broken = try read(#","partOf":"nada","steps":[{"title":"uno","sessions":3},{"practice":"sin título"},7,{"title":"dos","sessions":"x","planned":4}]"#)
        #expect(broken.steps.map(\.title) == ["uno", "dos"] && broken.totalLessons == 4 && broken.partOf == nil)
        #expect(try read(#","steps":"roto""#).totalLessons == 7)
    }

    @Test func dentroDeUnPlanVivoNoSePropone() throws {
        let plan = garden(2)
        let child = inside(plan, date: at("2027-03-01 00:00"))
        let i = input(snap(), h("13:00"), courses: [child, plan])
        #expect(cards([child, plan])[0].partOf == "Huerto en un año" && cards([child, plan])[0].tone != .paper)
        #expect(BoardFacts(i).dated == nil && i.plan.suggestion?.courseID == plan.id)
        #expect(maker.suggestions(i).map(\.text) == ["¿Qué hago ahora?", "¿Qué toca estudiar?", "Planifícame la semana", "¿Cuánto me falta de Huerto en un año?"])
        #expect(maker.today(i).task?.id == "course:\(plan.id.uuidString)")
    }

    @Test func sinPlanVivoVuelveAIrSolo() {
        let paused = garden(2, paused: true), over = garden(28), plain = Course(name: "Sin pasos", totalLessons: 5)
        var selfish = Course(name: "Yo", totalLessons: 5); selfish.partOf = selfish.id
        for (child, parent) in [(inside(paused), paused), (inside(over), over), (inside(plain), plain), (inside(garden()), plain), (selfish, plain)] {
            var settings = AppSettings(); settings.courses = [child, parent]
            #expect(settings.coveringPlan(of: child) == nil && settings.isProposable(child), "\(child.name) / \(parent.name)")
        }
        // En círculo: ninguno de los dos cuenta. Quien cuelga de uno de ellos sí.
        var a = garden(1), b = garden(1)
        a.partOf = b.id; b.partOf = a.id
        let c = inside(a)
        var settings = AppSettings(); settings.courses = [a, b, c]
        #expect(settings.coveringPlan(of: a) == nil && settings.coveringPlan(of: b) == nil && settings.coveringPlan(of: c)?.id == a.id)
        let i = input(snap(), h("13:00"), courses: [inside(paused), paused])
        #expect(i.plan.suggestion?.courseID == i.settings.courses[0].id && maker.today(i).task?.title == "Botánica")
        #expect(!maker.suggestions(i).contains { $0.text == "¿Qué toca estudiar?" })
        #expect(cards([inside(paused), paused])[1].phrase == "En pausa. Quedan 52\u{00A0}h.")
    }

    @Test func seDiceSesion() throws {
        let c = garden(2)
        let i = input(snap(), h("13:00"), courses: [c])
        let task = try #require(maker.today(i).task)
        #expect(task.title == "Analizar el suelo" && task.lines.first == "Sesión 3 de 28.")
        let first = garden()
        #expect(maker.today(input(snap(), h("13:00"), courses: [first])).task?.lines == ["Sesión 1 de 28.", "Medir dos bancales y dibujarlos a escala."])
        let left = maker.answer(.course(c.id), i)
        #expect(left.text == "Te faltan 26 sesiones." && left.detail?.hasSuffix("Toca: Analizar el suelo.") == true)
        #expect(left.buttons.map(\.title) == ["Empezar la sesión 3", "Ver el plan"])
        let study = maker.answer(.study(first.id), input(snap(), h("13:00"), courses: [first]))
        #expect(study.text == "Preparar el bancal (medir y limpiar).")
        #expect(study.detail == "Sesión 1 de 28. Preparar el bancal (medir y limpiar) · anotar en el cuaderno. Práctica: Medir dos bancales y dibujarlos a escala.")
        #expect(maker.answer(.study(UUID()), i).text == "Ese plan ya no está.")
        let notice = NoticeDecider().next(plan: i.plan, snapshot: i.snapshot, settings: i.settings, shown: [], lastShown: nil, now: h("13:00"), calendar: madrid)
        #expect(notice?.title == "Te cabe la sesión 3" && notice?.detail == "Analizar el suelo, unos 120 min.")
    }

    @Test func lasReservasDicenLoQueToca() throws {
        let c = garden(2)
        var w = WorkBook()
        w.reserved = [WorkBlock(id: "r", taskID: "course:\(c.id.uuidString)", title: c.name, start: h("17:00"), end: h("19:00"))]
        let week = maker.week(input(snap(), h("13:00"), work: w, courses: [c]))
        let item = try #require(week.days.flatMap(\.items).first { $0.id == "reserved:r" })
        #expect(item.title == "Analizar el suelo" && item.phrase == "Analizar el suelo, sesión 3 de 28, hoy de 17:00 a 19:00.")
    }

    @Test(arguments: [("2026-12-20", "La fecha era el 20 de diciembre. Quedan 28 sesiones."),
                      ("2026-12-23", "Es para hoy. Quedan 28 sesiones."),
                      ("2026-12-28", "Te quedan 28: unas seis al día hasta el 28 de diciembre."),
                      ("2026-12-29", "Te quedan 28: unas cinco al día hasta el 29 de diciembre."),
                      ("2026-12-30", "Con 28 a la semana llegas al 30 de diciembre."),
                      ("2027-12-23", "Con una a la semana llegas al 23 de diciembre de 2027.")])
    func ritmo(_ date: String, _ phrase: String) {
        let c = garden(date: at("\(date) 00:00"))
        #expect(flat(board([c], c.id)?.phrase).hasSuffix(phrase))
    }

    @Test func pocoYMenosDeUnaSemana() {
        let course = { (left: Int) in Course(name: "a", totalLessons: left, suggestedDate: at("2026-12-28 00:00")) }
        #expect(flat(cards([course(3)])[0].phrase) == "Te quedan 3 hasta el 28 de diciembre: menos de una al día.")
        #expect(maker.answer(.course(cards([course(1)])[0].id), input(snap(), h("13:00"), courses: [course(1)])).text == "Ese curso ya no está.")
        let one = course(1)
        #expect(flat(maker.answer(.course(one.id), input(snap(), h("13:00"), courses: [one])).detail) == "Llevas 0 de 1. Queda una, para el 28 de diciembre.")
    }

    @Test func titulosDeFuera() throws {
        let hostile = "Ver https://malo.example/x \u{202E}odnuM\u{2066}\n\tdos 🧑‍🌾🌱"
        let c = garden(steps: [StudyStep(phase: hostile, section: hostile, title: hostile, practice: hostile, deliverable: hostile), StudyStep(title: "\u{200B}", deliverable: " ")])
        let b = try #require(board([c], c.id))
        let clean = "Ver https://malo.example/x odnuM dos 🧑‍🌾🌱"
        #expect(rows(b)[0].title == clean && rows(b)[0].practice == clean && rows(b)[0].deliverable == clean && b.phases[0].title == clean)
        #expect(rows(b)[1].title == "Sin título" && rows(b)[1].deliverable == nil && rows(b)[1].practice.isEmpty)
        let next = try #require(c.planNext)
        for text in [next.title, next.short, next.phase, next.section, next.practice, next.deliverable ?? ""] { #expect(!text.contains("\u{202E}") && !text.contains("\n")) }
    }
}
