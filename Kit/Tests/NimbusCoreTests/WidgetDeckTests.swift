import Foundation
import Testing
@testable import NimbusCore

/// 2026-12-23 es miércoles.
@Suite struct WidgetDeckMakerTests {
    @Test func diaVacio() throws {
        let d = deck(snap(), h("13:00"))
        #expect(say(d.next.value(at: h("13:00")))?.title == "Nada más en la agenda.")
        #expect(say(d.free.value(at: h("13:00"))) == SayPiece(title: "Libre", detail: "No tienes nada más en la agenda.", face: .happy))
        #expect(say(d.day.value(at: h("13:00")))?.title == "Nada hoy.")
        #expect(say(d.waiting.value(at: h("13:00")))?.title == "Nadie te espera.")
        #expect(say(d.due.value(at: h("13:00")))?.title == "Sin entregas")
        #expect(d.mood.value(at: h("13:00")) == SayPiece(title: "Nada", detail: "pendiente", face: .happy))
        #expect(title(d.week.value(at: h("13:00"))) == "Semana tranquila")
        #expect(d.next.until == at("2026-12-25 00:00") && d.readAt == h("13:00") && d.dates.isEmpty && d.courses.isEmpty)
        #expect(d.questions.value(at: h("13:00"))?.map(\.key) == [.now, .plan])
        // Silencio de 22:30 a 7:30.
        #expect(d.mood.value(at: h("22:30")) == SayPiece(title: "Hasta mañana.", face: .asleep))
        #expect(d.mood.value(at: at("2026-12-24 07:30"))?.face == .happy)
    }

    @Test func cadaHoraDiceLoSuyo() throws {
        let s = snap(events: [ev("f", h("15:30"), h("17:00"), title: "Física"), ev("e", h("18:00"), h("19:30"), title: "Entreno")])
        let d = deck(s, h("13:05"), notes: ["f": "Llueve al salir"])
        let first = try #require(event(d.next.value(at: h("13:05"))))
        #expect(first.clock == "15:30" && first.title == "Física" && first.note == "Llueve al salir." && !first.isNow && first.at == h("15:30") && first.day == nil)
        #expect(d.free.value(at: h("13:05")) == .free(until: h("15:30"), before: "Física"))
        let during = try #require(event(d.next.value(at: h("15:45"))))
        #expect(during.isNow && during.clock == "17:00" && during.at == h("17:00"))
        #expect(d.free.value(at: h("15:45")) == .busy(until: h("17:00"), clock: "17:00", after: "Física"))
        // Quince minutos antes de lo siguiente ya manda lo siguiente.
        #expect(event(d.next.value(at: h("17:00")))?.title == "Entreno")
        #expect(caps(d.day.value(at: h("17:00")))?.map(\.title) == ["Física", "Entreno"])
        #expect(say(d.day.value(at: h("19:30")))?.title == "Nada más en la agenda.")
        // Lo ya leído se da por leído también a esas horas.
        #expect(say(d.free.value(at: h("21:00")))?.title == "Libre")
        #expect(say(d.next.value(at: at("2026-12-24 12:00")))?.title == "Nada más en la agenda.")
    }

    @Test func elHuecoDiceHastaCuando() {
        func free(_ day: String, _ times: [String]) -> [String?] {
            let d = deck(snap(events: [ev("f", at("\(day) 10:00"), at("\(day) 11:00"), title: "Física")]), h("14:00"))
            return times.map { say(d.free.value(at: at($0)))?.detail }
        }
        let hours = ["2026-12-23 14:00", "2026-12-23 23:00"]
        #expect(free("2026-12-24", hours) == ["Nada hasta mañana a las 10:00.", "Nada hasta mañana a las 10:00."])
        // Al cruzar medianoche, «el viernes» pasa a ser mañana; y el mismo día, el hueco contado.
        #expect(free("2026-12-25", hours + ["2026-12-24 00:00"]) == ["Nada hasta el viernes.", "Nada hasta el viernes.", "Nada hasta mañana a las 10:00."])
        let next = deck(snap(events: [ev("f", at("2026-12-24 10:00"), at("2026-12-24 11:00"), title: "Física")]), h("14:00"))
        #expect(next.free.value(at: at("2026-12-24 00:00")) == .free(until: at("2026-12-24 10:00"), before: "Física"))
        #expect(free("2026-12-29", ["2026-12-23 14:00"]) == ["Nada hasta el martes."])
        #expect(free("2026-12-30", ["2026-12-23 14:00", "2026-12-24 00:00"]) == ["Nada hasta el 30 de diciembre.", "Nada hasta el miércoles."])
        #expect(free("2027-01-04", ["2026-12-23 14:00"]) == ["Nada hasta el 4 de enero."])
    }

    @Test func dosQueChocan() {
        let s = snap(events: [ev("a", h("15:00"), h("16:30"), title: "Tutoría"), ev("b", h("16:00"), h("17:00"), title: "Ensayo")])
        let d = deck(s, h("13:00"))
        #expect(d.free.value(at: h("15:10")) == .busy(until: h("17:00"), clock: "17:00", after: "Ensayo"))
        #expect(d.questions.value(at: h("13:00"))?.contains { $0.key == .clash } == true)
        #expect(columns(d.week.value(at: h("13:00")))?[2].spoken == "miércoles, 2 h", "lo que se pisa no cuenta dos veces")
    }

    @Test func deVariosDiasNoEsLoSiguienteNiTapaElHueco() {
        let s = snap(events: [ev("v", at("2026-12-22 09:00"), at("2026-12-25 18:00"), title: "Viaje"), ev("f", h("15:30"), h("17:00"), title: "Física")])
        let d = deck(s, h("13:00"))
        #expect(event(d.next.value(at: h("13:00")))?.title == "Física")
        #expect(d.free.value(at: h("13:00")) == .free(until: h("15:30"), before: "Física"))
        #expect(caps(d.day.value(at: h("13:00")))?.map(\.title) == ["Física"])
    }

    @Test func mananaSeDiceYAMedianocheDejaDeDecirse() {
        let d = deck(snap(events: [ev("f", at("2026-12-24 09:00"), at("2026-12-24 10:00"), title: "Física")]), h("23:50"))
        #expect(event(d.next.value(at: h("23:50")))?.day == "Mañana")
        #expect(event(d.next.value(at: at("2026-12-24 00:00")))?.day == nil)
        #expect(say(d.day.value(at: h("23:50")))?.title == "Nada hoy.")
        #expect(caps(d.day.value(at: at("2026-12-24 00:00")))?.count == 1)
    }

    @Test(arguments: [("2026-03-28", "2026-03-30", 47.0), ("2026-10-24", "2026-10-26", 49.0)])
    func cambioDeHora(first: String, end: String, hours: Double) {
        let now = at("\(first) 00:00"), sunday = first == "2026-03-28" ? "2026-03-29" : "2026-10-25"
        let s = snap(events: [ev("f", at("\(sunday) 01:00"), at("\(sunday) 04:00"), title: "Guardia"), ev("c", at("\(sunday) 17:00"), at("\(sunday) 18:00"), title: "Cena")])
        let d = deck(s, now)
        #expect(d.next.until == at("\(end) 00:00") && d.next.until.timeIntervalSince(now) == hours * 3600)
        #expect(event(d.next.value(at: at("\(sunday) 16:00")))?.clock == "17:00")
        #expect(columns(d.week.value(at: at("\(sunday) 12:00")))?[6].spoken == "domingo, \(first == "2026-03-28" ? "3 h" : "5 h")")
    }

    @Test func sinLeerUnaFuenteNoSeAfirmaNada() {
        let calendar = deck(snap(down: [.calendar: .offline]), h("13:00"))
        #expect(say(calendar.next.value(at: h("13:00")))?.detail == "No he podido leer Calendar.")
        #expect(say(calendar.free.value(at: h("13:00")))?.title == "No lo sé")
        #expect(say(calendar.day.value(at: h("13:00")))?.title == "No lo sé")
        #expect(say(calendar.week.value(at: h("13:00")))?.title == "No lo sé")
        #expect(calendar.mood.value(at: h("13:00")) == SayPiece(title: "Falta algo", detail: "por leer"))
        #expect(say(calendar.waiting.value(at: h("13:00")))?.detail == "No he podido leer Calendar.")
        let classroom = deck(snap(down: [.classroom: .offline]), h("13:00"))
        #expect(say(classroom.due.value(at: h("13:00")))?.detail == "No he podido leer Classroom.")
        #expect(say(classroom.free.value(at: h("13:00")))?.title == "Libre")
    }

    @Test func leidaAMedias() {
        let why = "No he podido leer uno de tus calendarios."
        let d = deck(snap(events: [ev("f", h("15:30"), h("17:00"), title: "Física")], down: [.calendar: .partial(why)]), h("13:00"))
        #expect(event(d.next.value(at: h("13:00")))?.title == "Física" && caps(d.day.value(at: h("13:00")))?.count == 1)
        #expect(say(d.free.value(at: h("13:00")))?.title == "No lo sé")
        #expect(say(d.next.value(at: h("20:00")))?.detail == "No he podido leer todo tu calendario.")
        #expect(say(d.day.value(at: h("20:00"))) == nil)
    }

    @Test func viejaSigueVieja() {
        // `ok()` las da por leídas a las 7:00.
        let d = deck(snap(events: [ev("f", h("15:30"), h("17:00"), title: "Física")]), h("13:00"), fresh: false)
        #expect(say(d.free.value(at: h("13:00")))?.detail?.hasPrefix("Lo último que he leído") == true)
        #expect(say(d.day.value(at: h("13:00")))?.title == "No lo sé")
        #expect(d.readAt == h("07:00"))
    }

    @Test func sinConectarYSinArchivo() {
        var settings = AppSettings()
        settings.courses = [Course(name: "Álgebra", totalLessons: 10)]
        let off = deck(snap(events: [ev("f", h("15:30"), h("17:00"), title: "Física")]), h("13:00"), settings: settings, connected: false)
        #expect(say(off.next.value(at: h("13:00"))) == SayPiece(title: "Sin conectar", detail: "Abre Bob-0 y conecta Google."))
        #expect(off.mood.value(at: h("13:00"))?.title == "Sin conectar")
        #expect(off.readAt == nil && !off.isConnected && off.courses.count == 1 && off.questions.value(at: h("13:00"))?.map(\.key) == [.now, .plan, .course])
        let nothing = deck(nil, h("13:00"), settings: settings)
        #expect(say(nothing.week.value(at: h("13:00"))) == SayPiece(title: "Abre Bob-0", detail: "Todavía no he leído nada."))
        #expect(nothing.courses.count == 1)
    }

    @Test func elEjemplo() throws {
        let d = sampleDeck()
        #expect(d.isSample && d.readAt == nil && d.next.until == at("2026-12-24 00:00"))
        #expect(event(d.next.value(at: h("13:05")))?.title == "Física")
        #expect(task(d.due.value(at: h("13:05")))?.title == "Problemas del tema 7")
        let p = try #require(person(d.waiting.value(at: h("13:05"))))
        // La hora está en el extracto, que no sale de la app: queda el asunto.
        #expect(p.title == "Tutoría" && p.detail == "García espera tu respuesta." && p.short == "Responder a García" && p.tone == .pink)
        #expect(p.link == .reply(key: WidgetLink.key(for: "sample-mail")))
        #expect(d.courses.map(\.name) == ["Álgebra lineal", "Cálculo en varias variables", "Probabilidad"])
        #expect(columns(d.week.value(at: h("13:05")))?.count == 7)
    }

    @Test func quienEspera() throws {
        var mail = letter("m", "¿Tutoría el jueves a las 16:00?", h("12:00"), from: "Prof. García")
        mail.snippet = "clave-secreta"
        var s = snap(mails: [mail])
        s.assignments = [work("Informe", h("23:00"))]
        var w = WorkBook()
        w.done = ["Informe": h("12:00")]
        let d = deck(s, h("21:00"), work: w)
        let p = try #require(person(d.waiting.value(at: h("21:00"))))
        #expect(p.title == "Entrega Informe" && p.link == .today && p.more == 1 && p.button == "Abrir")
        let m = try #require(person(deck(s, h("13:00"), work: w).waiting.value(at: h("13:00"))))
        #expect(m.title == "¿Tutoría con García mañana a las 16:00?" && m.detail == "No choca con tu calendario." && m.more == 0)
    }

    @Test func losEnviosNoVanALosWidgets() {
        var w = WorkBook()
        w.attempts = ["m": SendAttempt(threadID: "m", at: h("12:00"))]
        let d = deck(snap(mails: [letter("m", "Jueves", h("12:00"))]), h("13:00"), work: w)
        #expect(say(d.waiting.value(at: h("13:00")))?.title == "Nadie te espera.")
    }

    @Test func laCara() {
        var s = snap(mails: [letter("m", "Jueves", h("12:00"))], down: [:])
        s.assignments = [work("hoy", h("23:59")), work("ayer", at("2026-12-22 10:00")), work("lejos", at("2026-12-29 10:00"))]
        let d = deck(s, h("13:00"))
        #expect(d.mood.value(at: h("13:00")) == SayPiece(title: "Te esperan", detail: "3 cosas"))
        s.assignments = []
        #expect(deck(s, h("13:00")).mood.value(at: h("13:00")) == SayPiece(title: "Te espera", detail: "1 cosa"))
        // En mitad de algo no se duerme.
        let late = deck(snap(events: [ev("c", h("22:00"), h("23:30"), title: "Cena")]), h("21:00"))
        #expect(late.mood.value(at: h("22:45"))?.face == .happy)
        #expect(late.mood.value(at: h("23:30"))?.face == .asleep)
    }

    @Test func entregas() {
        var s = snap()
        s.assignments = [work("Informe", h("14:00"))]
        let d = deck(s, h("13:00"))
        #expect(task(d.due.value(at: h("13:00")))?.due == h("14:00"))
        s.assignments = [work("Sin plazo", nil)]
        #expect(task(deck(s, h("13:00")).due.value(at: h("13:00")))?.due == nil)
    }

    @Test func semanaCargada() {
        func week(_ events: [DayEvent], _ now: Date = h("08:00")) -> String? { title(deck(snap(events: events), now).week.value(at: now)) }
        let thursday = ev("j", at("2026-12-24 09:00"), at("2026-12-24 17:00"), title: "Prácticas")
        #expect(week([ev("x", h("09:00"), h("11:00")), thursday]) == "Mañana viene cargado")
        #expect(week([ev("v", at("2026-12-25 09:00"), at("2026-12-25 17:00"))]) == "El viernes viene cargado")
        #expect(week([ev("x", h("09:00"), h("17:00"))]) == "Hoy viene cargado")
        #expect(week([ev("x", h("09:00"), h("17:00"))], h("18:00")) == "Semana tranquila")
        let even = (23...27).map { ev("\($0)", at("2026-12-\($0) 09:00"), at("2026-12-\($0) 12:00")) }
        #expect(week(even) == "Te quedan 15 h esta semana")
        let c = columns(deck(snap(events: [thursday]), h("08:00")).week.value(at: h("08:00")))!
        #expect(c.map(\.letter) == ["L", "M", "X", "J", "V", "S", "D"] && c[3].load == 1 && c[2].isToday && c[1].isPast && c[0].tone == .veil && c[0].load == 0)
        #expect(c[3].spoken == "jueves, 8 h")
    }

    @Test func fechas() {
        var s = snap(events: [ev("e", at("2027-01-04 09:00"), at("2027-01-04 11:00"), title: "Exámenes de Historia"),
                              ev("d", at("2026-12-29 00:00"), at("2026-10-21 00:00"), title: "EVAU", allDay: true),
                              ev("n", h("18:00"), h("19:00"), title: "Controlar gastos"),
                              ev("v", at("2026-12-22 10:00"), at("2026-12-22 11:00"), title: "Parcial pasado")])
        s.assignments = [work("Test de Física", at("2027-01-08 10:00")), work("Informe", at("2026-12-24 10:00")), work("Vieja", at("2026-12-01 10:00")), work("Sin fecha", nil)]
        let d = deck(s, h("13:00"))
        #expect(d.dates.map(\.title) == ["EVAU", "Exámenes de Historia", "Test de Física", "Informe"])
        #expect(d.dates.map(\.isExam) == [true, true, true, false])
        #expect(d.dates.first?.key == WidgetLink.key(for: "event:d") && d.dates.last?.key == WidgetLink.key(for: "assignment:Informe"))
        s.assignments = (0..<30).map { work("t\($0)", at("2026-12-29 10:00")) }
        #expect(deck(s, h("13:00")).dates.count == 12)
    }

    @Test func cursosPorOrden() {
        var settings = AppSettings()
        settings.courses = [Course(name: "Terminado", totalLessons: 3, doneLessons: 3), Course(name: "Nuevo", totalLessons: 3),
                            Course(name: "Empezado", totalLessons: 3, doneLessons: 1), Course(name: "Con fecha", totalLessons: 3, suggestedDate: at("2026-12-01 00:00")),
                            Course(name: " \u{202E} ", totalLessons: 3)]
        #expect(deck(snap(), h("13:00"), settings: settings).courses.map(\.name) == ["Con fecha", "Empezado", "Nuevo", "Sin título", "Terminado"])
    }

    @Test func unCursoEnPausaNoVaDelanteDelPlan() {
        for done in [0, 5] {
            var settings = AppSettings()
            let paused = Course(name: "Alemán", totalLessons: 10, doneLessons: 4, isPaused: true)
            let plan = Course(name: "Huerto", totalLessons: 0, doneLessons: done, steps: [StudyStep(title: "Sembrar", sessions: 40)])
            settings.courses = [paused, plan]
            #expect(deck(nil, h("13:05"), settings: settings).courses.map(\.id) == [plan.id, paused.id])
        }
    }

    @Test func deUnPlanSoloSaleLoQueToca() throws {
        let steps = [StudyStep(section: "Semana reservada", title: "Sembrar lechugas · anotar en https://huerto.example/x?pwd=1", practice: "PRACTICA", sessions: 2),
                     StudyStep(title: "Regar", practice: "PRACTICA", deliverable: "ENTREGABLE")]
        let plan = Course(name: "Huerto en un año", totalLessons: 0, minutesPerLesson: 60, steps: steps)
        var settings = AppSettings()
        settings.courses = [plan, Course(name: "Empezado dentro", totalLessons: 5, doneLessons: 2, partOf: plan.id), Course(name: "Terminado", totalLessons: 3, doneLessons: 3),
                            Course(name: "Suelto", totalLessons: 4)]
        let d = deck(snap(), h("13:00"), settings: settings)
        #expect(d.courses.map(\.name) == ["Huerto en un año", "Suelto", "Empezado dentro", "Terminado"])
        #expect(d.courses[0].isPlan && !d.courses[1].isPlan && d.courses[1].next == nil)
        let next = try #require(d.courses[0].next)
        #expect(next.hasPrefix("Sembrar lechugas") && !next.contains("://") && !next.contains("pwd"))
        let text = String(decoding: try JSONEncoder().encode(d), as: UTF8.self)
        #expect(!text.contains("PRACTICA") && !text.contains("ENTREGABLE") && !text.contains("Semana reservada") && !text.contains("Regar"))
        #expect(d.questions.value(at: h("13:00"))?.contains { $0.key == .study } == true)

        // Contada y sin apuntar, toca el paso de la sesión siguiente, aquí el mismo; deshecha, el de antes.
        let press = WidgetAction(kind: .lessonDone(plan.id), at: h("13:00"))
        let counted = d.counting([press])
        #expect(counted.courses[0].done == 1 && counted.courses[0].next == next && counted.courses[1] == d.courses[1])
        #expect(d.counting([press, WidgetAction(kind: .lessonUndone(plan.id, of: press.id), at: h("13:01"))]).courses[0].next == next)
    }

    @Test func alPulsarPasaAlPasoQueToca() throws {
        let plan = Course(name: "Plan", totalLessons: 0, steps: [StudyStep(title: "Sembrar", sessions: 2), StudyStep(title: "Regar", sessions: 2),
                                                                 StudyStep(title: "Podar", sessions: 1)])
        func made(_ done: Int) -> WidgetDeck {
            var course = plan
            course.setDone(done, at: .distantPast)
            var settings = AppSettings()
            settings.courses = [course]
            return deck(snap(), h("13:00"), settings: settings)
        }
        func names(_ c: CoursePiece) -> [String?] { [c.previous, c.next, c.following] }
        let press = WidgetAction(kind: .lessonDone(plan.id), at: h("13:00")), undo = WidgetAction(kind: .lessonUndone(plan.id, of: press.id), at: h("13:01"))
        #expect(names(made(0).courses[0]) == [nil, "Sembrar", "Sembrar"])
        #expect(!String(decoding: try JSONEncoder().encode(made(0)), as: UTF8.self).contains("Regar"), "solo los de al lado")
        // Sin salto de paso.
        #expect(made(0).counting([press]).courses[0].next == "Sembrar")
        // Con salto, y deshecho.
        #expect(made(1).counting([press]).courses[0].next == "Regar")
        #expect(made(1).counting([press, undo]).courses[0] == made(1).courses[0])
        // La última: queda terminado, y al deshacer vuelve a ser ella.
        let done = made(4).counting([press]).courses[0]
        #expect(done.done == 5 && done.next == nil && done.previous == "Podar")
        #expect(made(4).counting([press, undo]).courses[0].next == "Podar")
        // Ya apuntada por la app, con el deck guardado sin rehacer: igual, también al deshacer.
        var saved = made(1)
        saved.courses[0] = saved.courses[0].moved(to: 2)
        saved.applied = [press.id]
        #expect(saved.courses[0].next == "Regar" && saved.counting([press]).courses[0].next == "Regar")
        #expect(saved.counting([press, undo]).courses[0].next == "Sembrar")
        // A dos sesiones ya no se sabe.
        #expect(names(made(1).courses[0].moved(to: 3)) == [nil, nil, nil])
    }

    @Test func unCursoGuardadoAntesDeHaberPlanesSeLee() throws {
        let old = #"{"id":"00000000-0000-4000-8000-000000000001","name":"Álgebra","done":1,"total":3,"tone":"paper","isPaused":false}"#
        let piece = try JSONDecoder().decode(CoursePiece.self, from: Data(old.utf8))
        #expect(piece.name == "Álgebra" && piece.done == 1 && !piece.isPlan && piece.next == nil && piece.previous == nil && piece.following == nil)
    }

    @Test func conMuchoNoSeInventaLoQueNoCabe() {
        let events = (0..<300).map { n in ev("\(n)", h("00:00").addingTimeInterval(Double(n) * 480 + 600), h("00:00").addingTimeInterval(Double(n) * 480 + 900), title: "Cosa \(n)") }
        let d = deck(snap(events: events), h("00:00"))
        #expect(d.next.until < at("2026-12-25 00:00") && d.next.until > h("04:00"))
        #expect(d.next.beats.count <= 120)
    }

    @Test func cuantoCuesta() {
        var settings = AppSettings()
        settings.courses = SampleData.courses(now: h("08:00"), calendar: madrid)
        var day = SampleData.snapshot(now: h("08:00"), calendar: madrid)
        day.isSample = false
        var heavy = day
        heavy.events = (0..<300).map { n in
            let start = h("08:00").addingTimeInterval(Double(n) * 3600 * 1.2 - 2 * 86400)
            return ev("e\(n)", start, start.addingTimeInterval(5400), title: "Clase \(n % 9)")
        }
        heavy.assignments = (0..<100).map { work("t\($0)", h("08:00").addingTimeInterval(Double($0) * 5000 - 86400)) }
        heavy.mails = (0..<20).map { letter("m\($0)", "¿Quedamos mañana a las \(10 + $0 % 9):00?", h("07:00")) }
        func cost(_ s: Snapshot) -> Double {
            (0..<3).map { _ in
                let start = Date()
                _ = deck(s, h("08:00"), settings: settings)
                return Date().timeIntervalSince(start) * 1000
            }.min()!
        }
        let normal = cost(day), big = cost(heavy)
        print("COSTE día normal \(Int(normal)) ms, 300 eventos \(Int(big)) ms")
        // Lo pedido es para la app compilada en serio; sin optimizar y con las demás pruebas a la vez, solo que no se dispare.
        #if DEBUG
        #expect(normal < 500 && big < 2500)
        #else
        #expect(normal < 60 && big < 250)
        #endif
    }
}

@Suite struct WidgetPrivacyTests {
    func written(_ d: WidgetDeck) throws -> String {
        let e = JSONEncoder()
        e.outputFormatting = .withoutEscapingSlashes
        return String(decoding: try e.encode(d), as: UTF8.self)
    }

    @Test func nadaDeFueraLlegaConEnlacesDireccionesNiIdentificadores() throws {
        let hostile = [
            "Clase https://zoom.example/j/99?pwd=SECRETO", "www.example.com/x", "meet.example.com/abc-defg", "sala@example.com", "Ana <ana@example.com>",
            "zoommtg://zoom.us/join", "mailto:yo@example.com", "Ver example.com", "A@B", "\u{202E}moc.elpmaxe 🎓", "Fiesta 👨‍👩‍👧 (docs.google.com/d/ID-DE-GOOGLE)",
            "HTTP://EXAMPLE.ORG", "@todos", "yo＠example.com",
        ]
        for (n, text) in hostile.enumerated() {
            var s = snap(events: [DayEvent(id: "idgoogle-\(n)@example.com", title: text, start: h("15:00"), end: h("16:00"), location: text,
                                           url: URL(string: "https://example.com/evento"), calendarID: "yo@example.com", calendarName: "yo@example.com"),
                                  DayEvent(id: "idgoogle-inv", title: "Examen \(text)", start: h("18:00"), end: h("19:00"), response: .needsAction)])
            s.assignments = [Assignment(id: "idgoogle-a", courseID: "idgoogle-c", courseName: text, title: text, due: h("23:00"), url: URL(string: "https://classroom.google.com/c/1"))]
            s.mails = [MailItem(id: "idgoogle-m", threadID: "idgoogle-h", fromName: text, fromAddress: "remitente@example.com", subject: "\(text) mañana a las 16:00?",
                                snippet: "EXTRACTO https://example.com", date: h("12:00"), url: URL(string: "https://mail.google.com/mail/?authuser=yo@example.com"))]
            var settings = AppSettings()
            settings.courses = [Course(name: text, totalLessons: 3)]
            let weather = Track([Beat(from: h("13:00"), value: WeatherPiece.say(SayPiece(title: text, detail: text)))], until: h("23:00"))
            for now in [h("13:00"), h("15:30"), h("20:00")] {
                var done = WorkBook()
                if now == h("20:00") { done.done = ["idgoogle-a": now] }
                let out = try written(deck(s, now, settings: settings, work: done, notes: ["idgoogle-\(n)@example.com": text], weather: weather))
                for bad in ["://", "www.", "@", "＠", "idgoogle", "ID-DE-GOOGLE", "example.com", "EXAMPLE", "example.org", "SECRETO", "EXTRACTO", "mail.google", "zoom.us", "\u{202E}"] {
                    #expect(!out.contains(bad), "\(bad) con «\(text)»")
                }
            }
        }
    }

    /// Lo que garantizaba `AppModel.forWidgets`.
    @Test func elEnlaceDeUnaReunionNoLlegaALosWidgets() {
        func place(_ text: String) -> String? {
            let s = snap(events: [DayEvent(id: "e", title: "Clase", start: h("16:00"), end: h("17:00"), location: text)])
            return event(deck(s, h("13:00")).next.value(at: h("13:00")))?.place
        }
        #expect(place("https://zoom.example/j/99?pwd=SECRETO") == nil)
        #expect(place("Aula 3, https://zoom.example/j/99?pwd=SECRETO") == nil)
        #expect(place("meet.example.com/abc-defg") == nil && place("sala@example.com") == nil)
        #expect(place("Aula 3") == "Aula 3" && place("Biblioteca, 2.ª planta") == "Biblioteca, 2.ª planta")
    }

    @Test func quienNoTieneNombreEsUnCorreo() throws {
        for name in ["", "m@example.com"] {
            let d = deck(snap(mails: [letter("m", "Jueves", h("12:00"), from: name)]), h("13:00"))
            let p = try #require(person(d.waiting.value(at: h("13:00"))))
            #expect(p.title == "Jueves" && p.detail == "Un correo." && p.short == "Un correo")
            #expect(try !written(d).contains("m@example.com"))
        }
    }

    @Test func lasMaquinasSiguenSinContar() {
        var mail = letter("m", "Aviso", h("12:00"))
        mail.fromAddress = "no-reply@example.com"
        #expect(say(deck(snap(mails: [mail]), h("13:00")).waiting.value(at: h("13:00")))?.title == "Nadie te espera.")
    }

    @Test func loNormalSeQuedaComoEsta() {
        for text in ["¿Quedamos?", "Aula 3 (2.ª planta)", "Entrega: informe.pdf", "Tema 7. Problemas", "Introducción a las ecuaciones diferenciales", "A", "Fiesta 👨‍👩‍👧"] {
            #expect(WidgetPrivacy.clean(text) == text)
        }
        #expect(WidgetPrivacy.clean("García (garcia@example.com)") == "García")
        #expect(WidgetPrivacy.clean(String(repeating: "a", count: 500)).count == 120)
    }
}
