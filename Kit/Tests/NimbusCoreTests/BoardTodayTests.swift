import Foundation
import Testing
@testable import NimbusCore

@Suite struct BoardTodayTests {
    @Test func elDiaDelPrototipo() throws {
        let b = maker.today(sample())
        let next = try #require(b.next)
        #expect(next.clock == "15:30" && next.title == "Física" && next.lines == ["Aula 12, en 2 h 25 min"] && !next.isNow)
        let t = try #require(b.task)
        #expect(t.title == "Problemas del tema 7" && t.tone == .orange && t.lines == ["Para hoy a las 23:59.", "Cabe antes de Física."])
        #expect(t.minutes == 90 && t.startSeconds == 90 * 60 && !t.isRunning && t.endsAt == nil)
        let w = try #require(b.waiting)
        #expect(w.title == "¿Tutoría con García mañana a las 16:00?" && w.detail == "Choca con Grupo de estudio.")
        #expect(w.action == .reply(mailID: "sample-mail") && w.actionTitle == "Responder")
        // García, la matrícula y la invitación al grupo.
        #expect(b.moreWaiting == 2 && b.empty == nil)
    }

    @Test func elTiempoVaEnElSegundoRenglon() {
        var i = sample()
        i.weatherNotes = ["sample-fisica-0": "Llueve al salir"]
        #expect(maker.today(i).next?.lines == ["Aula 12, en 2 h 25 min", "Llueve al salir."])
    }

    @Test func loSiguienteYaEmpezado() {
        let s = snap(events: [ev("a", h("12:00"), h("14:00"), title: "Seminario")])
        let n = maker.today(input(s, h("13:20"))).next
        #expect(n?.isNow == true && n?.clock == "14:00" && n?.lines == ["Acaba en 40 min"])
        // Si algo empieza enseguida o por en medio, manda lo que viene.
        let t = snap(events: [ev("a", h("09:00"), h("18:00"), title: "Prácticas"), ev("b", h("16:00"), h("17:00"), title: "Reunión")])
        #expect(maker.today(input(t, h("10:00"))).next?.title == "Reunión")
        let u = snap(events: [ev("a", h("12:00"), h("13:30")), ev("b", h("13:30"), h("14:00"), title: "Después")])
        #expect(maker.today(input(u, h("13:20"))).next?.title == "Después")
        #expect(maker.today(input(u, h("12:20"))).next?.title == "a")
    }

    @Test func loSiguienteDeOtroDiaYLaMedianoche() {
        let s = snap(events: [ev("g", h("23:30"), at("2026-12-24 01:00"), title: "Guardia"), ev("m", at("2026-12-24 09:00"), at("2026-12-24 10:00"))])
        #expect(maker.today(input(s, at("2026-12-24 00:10"))).next?.isNow == true)
        #expect(maker.today(input(s, at("2026-12-24 00:10"))).next?.clock == "1:00")
        let tomorrow = snap(events: [ev("m", at("2026-12-24 09:00"), at("2026-12-24 10:00"), title: "Historia")])
        #expect(maker.today(input(tomorrow, h("20:00"))).next?.lines == ["Mañana"])
        let far = snap(events: [ev("m", at("2027-01-20 09:00"), at("2027-01-20 10:00"))])
        #expect(maker.today(input(far, h("20:00"))).next == nil)
    }

    @Test func niTodoElDiaNiRechazadosNiDisponibles() {
        let s = snap(events: [ev("dia", h("00:00"), at("2026-12-24 00:00"), allDay: true), ev("no", h("15:00"), h("16:00"), response: .declined),
                              ev("libre", h("14:00"), h("15:00"), busy: false), ev("viaje", h("08:00"), at("2026-12-26 08:00"))])
        #expect(maker.today(input(s, h("13:00"))).next == nil)
    }

    @Test func titulosVaciosYLargos() {
        let s = snap(events: [ev("a", h("15:00"), h("16:00"), title: "  \n ")], work: [task("x", h("23:00"), title: "")])
        let b = maker.today(input(s, h("13:00")))
        #expect(b.next?.title == "Sin título" && b.task?.title == "Sin título")
    }

    @Test func sinCalculoSeDiceElHueco() {
        let s = snap(events: [ev("f", h("15:30"), h("17:00"), title: "Física")], work: [task("x", h("23:59"))])
        let t = maker.today(input(s, h("13:05"))).task
        #expect(t?.lines == ["Para hoy a las 23:59.", "Tienes 2 h 25 min antes de Física."] && t?.minutes == nil && t?.startSeconds == 45 * 60)
        // Lo siguiente llega antes de 45 min; y nunca menos de 15.
        #expect(maker.today(input(s, h("15:00"))).task?.startSeconds == 30 * 60)
        #expect(maker.today(input(s, h("15:25"))).task?.startSeconds == 15 * 60)
        #expect(maker.today(input(s, h("15:25"))).task?.lines == ["Para hoy a las 23:59."])
        // Con algo en marcha no hay hueco que anunciar, ni sin más cosas hoy.
        #expect(maker.today(input(s, h("16:00"))).task?.lines == ["Para hoy a las 23:59."])
        #expect(maker.today(input(s, h("18:00"))).task?.startSeconds == 45 * 60)
    }

    @Test func conCalculo() {
        let s = snap(events: [ev("f", h("15:30"), h("17:00"), title: "Física")], work: [task("x", h("23:59"))])
        #expect(maker.today(input(s, h("15:00"), work: minutes(["x": 90]))).task?.lines.last == "Lleva 1 h 30 min.")
        #expect(maker.today(input(s, h("13:00"), work: minutes(["x": 90]))).task?.lines.last == "Cabe antes de Física.")
        var w = minutes(["x": 90]); w.left = ["x": 25 * 60]
        let t = maker.today(input(s, h("15:00"), work: w)).task
        #expect(t?.lines.last == "Te quedan 25 min." && t?.startSeconds == 25 * 60)
        w.left = ["x": 30]
        #expect(maker.today(input(s, h("15:00"), work: w)).task?.lines.last == "Te queda 1 min.")
        // Un cálculo sin sentido es como no tenerlo.
        #expect(maker.today(input(s, h("13:00"), work: minutes(["x": 0]))).task?.minutes == nil)
    }

    @Test func reservado() {
        let s = snap(work: [task("x", at("2026-12-28 23:59"))])
        var w = WorkBook()
        w.reserved = [WorkBlock(id: "r", taskID: "x", title: "x", start: h("16:00"), end: h("17:00"))]
        #expect(maker.today(input(s, h("13:00"), work: w)).task?.lines.last == "Reservado a las 16:00.")
        w.reserved[0] = WorkBlock(id: "r", taskID: "x", title: "x", start: at("2026-12-24 01:00"), end: at("2026-12-24 02:00"))
        #expect(maker.today(input(s, h("13:00"), work: w)).task?.lines.last == "Reservado mañana a la 1:00.")
    }

    @Test func plazosDichosBien() {
        func first(_ due: Date?, _ now: Date = h("13:00")) -> String? { maker.today(input(snap(work: [task("x", due)]), now)).task?.lines.first }
        #expect(first(at("2026-12-24 00:00")) == "Para mañana a las 0:00.")
        #expect(first(at("2026-12-27 23:59")) == "Para el domingo a las 23:59.")
        #expect(first(at("2027-01-04 01:00")) == "Para el 4 de enero a la 1:00.")
        #expect(first(h("01:00")) == "Venció hoy a la 1:00.")
        #expect(first(at("2026-12-22 23:59")) == "Venció ayer a las 23:59.")
        #expect(first(at("2026-12-20 23:59")) == "Venció hace 3 días.")
        #expect(first(nil) == "Sin fecha de entrega.")
        #expect(first(at("2026-12-10 23:59")) == nil, "lo de hace más de una semana ya no toca")
    }

    @Test func primeroLoDeHoy() {
        let s = snap(work: [task("sin", nil), task("lejos", at("2026-12-30 10:00")), task("vencida", at("2026-12-20 10:00")), task("hoy", h("23:00"))])
        #expect(maker.today(input(s, h("13:00"))).task?.id == "hoy")
        var w = WorkBook(); w.done = ["hoy": h("12:00")]
        #expect(maker.today(input(s, h("13:00"), work: w)).task?.id == "vencida")
        w.done["vencida"] = h("12:00")
        #expect(maker.today(input(s, h("13:00"), work: w)).task?.id == "lejos")
    }

    @Test func sesionEnMarchaAunTrasDormirElMac() {
        let s = snap(work: [task("x", h("23:59")), task("y", at("2026-12-28 23:59"))])
        var w = WorkBook()
        w.session = WorkSession(taskID: "y", startedAt: h("13:00"), seconds: 45 * 60)
        let t = maker.today(input(s, h("13:30"), work: w)).task
        #expect(t?.id == "y" && t?.isRunning == true && t?.endsAt == h("13:45") && t?.startSeconds == 15 * 60)
        #expect(t?.lines.last == "Te quedan 15 min.")
        // Dos días después sigue ahí, en 0:00, sin darse por hecha.
        let later = maker.today(input(snap(work: [task("y", at("2026-12-28 23:59"))]), at("2026-12-25 09:00"), work: w)).task
        #expect(later?.isRunning == true && later?.startSeconds == 0 && later?.lines.last == "Se ha acabado el tiempo.")
        // Si la tarea ya no está, o se ha entregado, la sesión no cuenta.
        #expect(maker.today(input(snap(work: [task("y", nil, state: .turnedIn), task("x", h("23:59"))]), h("13:30"), work: w)).task?.id == "x")
        #expect(maker.today(input(snap(), h("13:30"), work: w)).task == nil)
    }

    @Test func hechaVuelveSiFaltanTresHoras() {
        var a = task("x", h("23:59"), title: "Problemas del tema 7")
        a.url = URL(string: "https://classroom.google.com/c/1")
        var w = WorkBook(); w.done = ["x": h("12:00")]
        let early = maker.today(input(snap(work: [a]), h("20:00"), work: w))
        #expect(early.task == nil && early.waiting == nil && early.empty == "No queda nada pendiente.")
        let card = maker.today(input(snap(work: [a]), h("21:00"), work: w)).waiting
        #expect(card?.title == "Entrega Problemas del tema 7" && card?.actionTitle == "Abrir")
        #expect(card?.detail == "Classroom aún no la tiene. Vence a las 23:59.")
        #expect(card?.action == .open(a.url!))
        #expect(maker.today(input(snap(work: [a]), at("2026-12-24 09:00"), work: w)).waiting?.detail == "Classroom aún no la tiene. Venció ayer.")
        var turned = a; turned.state = .turnedIn
        #expect(maker.today(input(snap(work: [turned]), h("22:00"), work: w)).waiting == nil)
        w.handled = ["assignment:x": h("22:00")]
        #expect(maker.today(input(snap(work: [a]), h("22:30"), work: w)).waiting == nil)
    }

    @Test func quienEsperaPorOrden() {
        var invite = ev("i", at("2026-12-24 16:00"), at("2026-12-24 17:30"), title: "Grupo", response: .needsAction)
        invite.url = URL(string: "https://calendar.google.com/e")
        let s = snap(events: [invite], work: [task("x", h("14:00"))],
                     mails: [letter("a", "Una pregunta", h("09:00")), letter("b", "Otra cosa", h("10:00"), from: "Ana Ruiz")])
        var w = WorkBook(); w.done = ["x": h("12:00")]
        let cards = maker.waitingCards(BoardFacts(input(s, h("13:00"), work: w)))
        #expect(cards.map(\.id) == ["assignment:x", "mail:b", "mail:a", "event:i"])
        #expect(cards[1].title == "Otra cosa" && cards[1].detail == "Te escribe Ana.")
        #expect(cards[3].title == "Invitación: Grupo" && cards[3].detail == "Mañana a las 16:00, sin responder." && cards[3].action == .open(invite.url!))
        #expect(maker.today(input(s, h("13:00"), work: w)).moreWaiting == 3)
    }

    @Test func fueraLoResueltoLoAplazadoYLoContestado() {
        let s = snap(mails: [letter("a", "Uno", h("09:00"))])
        func waiting(_ change: (inout WorkBook) -> Void, sending: SendingState = .idle) -> TodayBoard {
            var w = WorkBook(); change(&w)
            return maker.today(input(s, h("13:00"), work: w, sending: sending))
        }
        #expect(waiting({ _ in }).waiting?.id == "mail:a")
        #expect(waiting({ $0.answered = ["a": h("12:00")] }).waiting == nil)
        #expect(waiting({ $0.handled = ["a": h("12:00")] }).waiting == nil)
        #expect(waiting({ $0.handled = ["mail:a": h("12:00")] }).waiting == nil)
        #expect(waiting({ $0.snoozed = ["a": h("16:00")] }).waiting == nil)
        #expect(waiting({ $0.snoozed = ["a": h("16:00")] }).empty == "No queda nada para ahora.")
        #expect(waiting({ $0.snoozed = ["a": h("12:00")] }).waiting != nil, "el aplazamiento ya venció")
        #expect(waiting({ _ in }, sending: .sent(mailID: "a")).waiting == nil)
    }

    @Test func elEnvioVaPrimero() {
        let s = snap(work: [task("x", h("14:00"))], mails: [letter("a", "Uno", h("09:00"))])
        var w = WorkBook(); w.done = ["x": h("12:00")]
        func card(_ state: SendingState) -> WaitingCard? { maker.today(input(s, h("13:00"), work: w, sending: state)).waiting }
        #expect(card(.holding(mailID: "a"))?.title == "Enviando la respuesta a García")
        #expect(card(.holding(mailID: "a"))?.action == .undoSend && card(.holding(mailID: "a"))?.canDismiss == false)
        #expect(card(.sending(mailID: "a"))?.detail == "Ya no se puede deshacer.")
        #expect(card(.failed(mailID: "a", reason: "Sin conexión"))?.detail == "Sin conexión. El texto está guardado.")
        #expect(card(.failed(mailID: "a", reason: ""))?.action == .retrySend)
        #expect(card(.unsure(mailID: "a"))?.detail == "Míralo en Gmail antes de repetir.")
        #expect(card(.needsPermission(mailID: "a"))?.action == .givePermission)
        #expect(card(.sent(mailID: "a"))?.id == "assignment:x")
    }

    @Test func fuentesCaidasUnaAUna() {
        func empty(_ down: [Source: SourceStatus.State]) -> String? { maker.today(input(snap(down: down), h("13:00"))).empty }
        #expect(empty([:]) == "No queda nada pendiente.")
        #expect(empty([.calendar: .offline]) == "No he podido leer Calendar.")
        #expect(empty([.classroom: .needsReconnect]) == "No he podido leer Classroom.")
        #expect(empty([.gmail: .missingPermission]) == "No he podido leer Gmail.")
        #expect(empty([.classroom: .offline, .gmail: .offline]) == "No he podido leer Classroom ni Gmail.")
        #expect(empty([.calendar: .partial("No he podido leer uno de tus calendarios.")]) == "No he podido leer uno de tus calendarios.")
        #expect(empty([.calendar: .failed(SourceStatus.noCalendars)]) == SourceStatus.noCalendars)
        #expect(empty([.calendar: .notConnected, .classroom: .notConnected, .gmail: .notConnected]) == "Conecta Google para ver tu día.")
    }

    @Test func unaLeccionSoloSiNoHayEntregasDeClase() {
        let c = Course(name: "Lógica", totalLessons: 10, doneLessons: 3, minutesPerLesson: 30)
        let alone = maker.today(input(snap(), h("13:00"), courses: [c])).task
        #expect(alone?.id == "course:\(c.id.uuidString)" && alone?.lines.first == "Lección 4 de 10." && alone?.startSeconds == 30 * 60)
        // Con entregas hechas aquí no se cuela un curso: no queda nada pendiente.
        var w = WorkBook(); w.done = ["x": h("12:00")]
        #expect(maker.today(input(snap(work: [task("x", at("2026-12-28 10:00"))]), h("13:00"), work: w, courses: [c])).task == nil)
        // En marcha sí, haya lo que haya.
        w.session = WorkSession(taskID: "course:\(c.id.uuidString)", startedAt: h("13:00"), seconds: 600)
        #expect(maker.today(input(snap(work: [task("y", h("20:00"))]), h("13:01"), work: w, courses: [c])).task?.title == "Lógica")
    }

    @Test func tonosEstables() {
        let work = [task("a", h("20:00"), course: "3", name: "Historia"), task("b", at("2026-12-24 20:00"), course: "1", name: "Cálculo"),
                    task("c", at("2026-12-25 20:00"), course: "2", name: "Física"), task("d", at("2026-12-26 20:00"), course: "4", name: "Latín")]
        let f = BoardFacts(input(snap(work: work), h("13:00")))
        #expect(["1", "2", "3", "4"].map { f.tone(courseID: $0) } == [.orange, .yellow, .mint, .orange])
        #expect(f.tone(title: "Laboratorio de FISICA") == .yellow && f.tone(title: "calculo") == .orange)
        #expect(f.tone(title: "Historia del Arte") == .mint && f.tone(title: "Grupo de estudio") == .cream && f.tone(title: "") == .cream)
        #expect(f.tone(title: "Prehistoria") == .cream, "una palabra dentro de otra no es la clase")
        let later = BoardFacts(input(snap(work: work), at("2027-01-05 13:00")))
        #expect(later.tone(courseID: "2") == .yellow)
    }
}
