import Foundation
import Testing
@testable import NimbusCore

@Suite struct BoardAssistantTests {
    @Test func lasCuatroSugerencias() {
        let list = maker.suggestions(sample())
        #expect(list.map(\.text) == ["¿Qué hago ahora?", "¿Qué hago con lo de mañana?", "Planifícame la semana", "¿Cuánto me falta de Álgebra lineal?"])
        #expect(list.map(\.tone) == [.orange, .pink, .veil, .paper])
        #expect(maker.suggestions(input(snap(), h("13:00"))).map(\.text) == ["¿Qué hago ahora?", "Planifícame la semana"])
    }

    @Test func ahora() {
        let a = maker.answer(.now, sample())
        #expect(a.text == "¿Empezamos con el tema 7?")
        #expect(a.detail == "El tema 7 se entrega hoy y te da tiempo antes de Física.")
        #expect(a.buttons.map(\.title) == ["Empezar", "Luego"] && a.buttons[0].action == .startTask("sample-hoja"))
        #expect(a.stones.map(\.id) == ["15:30|Física", "García|pregunta"])
        var w = SampleData.work
        w.done = ["sample-hoja": h("13:00")]
        var i = sample(); i.work = w
        #expect(maker.answer(.now, i).text == "¿Empezamos con el informe?")
        #expect(maker.answer(.now, i).detail == "El informe de laboratorio se entrega mañana y te da tiempo antes de Física.")
        i.work.session = WorkSession(taskID: "sample-informe", startedAt: h("13:00"), seconds: 7200)
        #expect(maker.answer(.now, i).text == "Sigue con el informe." && maker.answer(.now, i).detail == "Te quedan 1 h 55 min.")
    }

    @Test func ahoraSinTareas() {
        let mail = input(snap(mails: [letter("m", "¿Quedamos el jueves a las 16:00?", h("09:00"))]), h("13:00"))
        #expect(maker.answer(.now, mail).text == "Contesta a García.")
        #expect(maker.answer(.now, mail).detail == "Pregunta por mañana a las 16:00.")
        let calm = input(snap(events: [ev("f", h("15:30"), h("17:00"), title: "Física")]), h("13:00"))
        #expect(maker.answer(.now, calm).text == "Descansa.")
        #expect(maker.answer(.now, calm).detail == "No queda nada pendiente. Física empieza a las 15:30.")
        let down = input(snap(down: [.classroom: .offline]), h("13:00"))
        #expect(maker.answer(.now, down).text == "No he podido leer Classroom.")
    }

    @Test func elChoque() {
        let a = maker.answer(.clash(day: at("2026-12-24 00:00")), sample())
        #expect(a.text == "Proponle las 17:30 a García." && a.detail == "Es cuando acaba el grupo de estudio.")
        #expect(a.buttons.map(\.title) == ["Responder", "Mejor a las 16:00"])
        #expect(a.buttons[0].action == .reply(mailID: "sample-mail", at: at("2026-12-24 17:30")))
        #expect(a.stones.map(\.id) == ["16:00|Grupo", "16:00|García"])
        var i = sample(); i.work.answered = ["sample-mail": i.now]
        #expect(maker.answer(.clash(day: at("2026-12-24 00:00")), i).text == "Mañana ya no choca.")
        let two = input(snap(events: [ev("a", at("2026-12-24 16:00"), at("2026-12-24 17:00"), title: "Historia"),
                                      ev("b", at("2026-12-24 16:30"), at("2026-12-24 17:30"), title: "Dentista")]), h("13:00"))
        let b = maker.answer(.clash(day: at("2026-12-24 00:00")), two)
        #expect(b.text == "Mañana se pisan dos cosas." && b.detail == "Historia y Dentista coinciden a las 16:30.")
        #expect(b.buttons.map(\.title) == ["Ver mañana"])
    }

    @Test func planificar() {
        let a = maker.answer(.plan, sample())
        #expect(a.text == "Te caben las tres entregas." && a.detail == "Cada una antes de su plazo y sin pisar nada.")
        #expect(a.stones.map(\.id) == ["13:15|Hoy", "9:00|Mañana", "14:30|Viernes"] && a.stones.allSatisfy(\.isLoose))
        #expect(a.buttons.map(\.title) == ["Reservar", "Verlo antes"] && a.buttons[0].action == .reservePlan)
        var i = sample(); i.work.reserved = maker.plan(i).blocks
        #expect(maker.answer(.plan, i).text == "Todo tiene su hueco.")
        #expect(maker.answer(.plan, input(snap(), h("13:00"))).text == "No queda nada que planificar.")
        #expect(maker.answer(.plan, input(snap(down: [.gmail: .offline]), h("13:00"))).text == "No veo entregas que planificar.")
        let tight = input(snap(work: [task("x", h("13:30"), title: "Corta")]), h("13:00"))
        #expect(maker.answer(.plan, tight).text == "No encuentro hueco antes del plazo." && maker.answer(.plan, tight).detail == "Corta.")
    }

    @Test func curso() {
        let i = sample()
        let a = maker.answer(.course(i.settings.courses[0].id), i)
        #expect(a.text == "Te faltan 18 lecciones.")
        #expect(flat(a.detail) == "Llevas 14 de 32. Con tres a la semana llegas al 8 de febrero.")
        #expect(a.progress == 14.0 / 32 && a.buttons.map(\.title) == ["Empezar la lección 15", "Ver los cursos"])
        #expect(maker.answer(.course(UUID()), i).text == "Ese curso ya no está.")
    }

    @Test func elCursoConSuNombreCorto() {
        let long = Course(name: "Formación: Huertos, Abonos, Semillas y Riego", totalLessons: 10, doneLessons: 2)
        func asked(_ courses: [Course]) -> String? {
            maker.suggestions(input(snap(), h("13:00"), courses: courses)).first { if case .course = $0.kind { true } else { false } }?.text
        }
        #expect(asked([long]) == "¿Cuánto me falta de Formación?")
        // Otro con el mismo corto: el largo, también si el otro no lleva dos puntos.
        for other in ["formacion: Riego", "Formación"] {
            #expect(asked([long, Course(name: other, totalLessons: 3)]) == "¿Cuánto me falta de Formación: Huertos, Abonos, Semillas y Riego?", "\(other)")
        }
        var finished = long
        finished.setDone(10, at: .distantPast)
        let done = maker.answer(.course(finished.id), input(snap(), h("13:00"), courses: [finished]))
        #expect(done.detail == "Las 10 lecciones de Formación.")
        var empty = long
        empty.totalLessons = 0
        #expect(maker.answer(.course(empty.id), input(snap(), h("13:00"), courses: [empty])).detail == "Formación.")
    }

    @Test func cursos() {
        let cards = maker.courses(sample())
        #expect(cards.map(\.tone) == [.paper, .orange, .veil])
        #expect(flat(cards[0].phrase) == "Con tres a la semana llegas al 8 de febrero.")
        #expect(flat(cards[1].phrase) == "Sin fecha. Quedan 12 h 40 min.")
        #expect(flat(cards[2].phrase) == "Sin empezar. Son 20 h en total.")
    }

    @Test func frasesDeCurso() {
        func card(_ c: Course) -> CourseCard { maker.courses(input(snap(), h("13:00"), courses: [c]))[0] }
        #expect(card(Course(name: "a", totalLessons: 5, doneLessons: 9)).phrase == "Terminado.")
        #expect(card(Course(name: "a", totalLessons: 5, doneLessons: 9)).done == 5)
        #expect(card(Course(name: "a", totalLessons: 5, doneLessons: 4)).phrase == "Solo queda una lección.")
        #expect(flat(card(Course(name: "a", totalLessons: 5, doneLessons: 3, isPaused: true)).phrase) == "En pausa. Quedan 1 h 10 min.")
        #expect(card(Course(name: "", totalLessons: 0)).phrase == "Sin lecciones." && card(Course(name: "", totalLessons: 0)).name == "Sin título")
        #expect(flat(card(Course(name: "a", totalLessons: 9, suggestedDate: at("2026-12-20 00:00"))).phrase) == "La fecha era el 20 de diciembre. Quedan 9 lecciones.")
        #expect(flat(card(Course(name: "a", totalLessons: 9, suggestedDate: h("23:00"))).phrase) == "Es para hoy. Quedan 9 lecciones.")
        #expect(flat(card(Course(name: "a", totalLessons: 30, suggestedDate: at("2026-12-26 00:00"))).phrase) == "Te quedan 30: unas 10 al día hasta el 26 de diciembre.")
    }
}
