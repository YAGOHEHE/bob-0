import Foundation
import Testing
@testable import NimbusCore

/// Lo que traen las cuentas de verdad y el ejemplo no.
@Suite struct RealDataTests {
    /// Un plazo de Coursera se ve con su hora, pero ni choca, ni corta el rato, ni se está «en» él.
    @Test func losPlazosDeCourseraNoOcupan() {
        let quiz = ev("q", h("15:00"), h("16:00"), title: "Week 3 Quiz due", source: .coursera)
        let physics = ev("f", h("17:00"), h("18:00"), title: "Física")
        let mail = letter("m", "Tutoría", h("09:00"), text: "¿Te viene bien hoy a las 15:00?")
        let i = input(snap(events: [quiz, physics], work: [task("x", h("23:59"))], mails: [mail]), h("13:00"))
        let board = maker.today(i)
        #expect(board.next?.title == "Week 3 Quiz due" && board.next?.lines == ["En 2 h"])
        #expect(board.waiting?.detail == "No choca con tu calendario.")
        #expect(board.task?.lines.last == "Tienes 4 h antes de Física.")
        #expect(maker.today(input(snap(events: [quiz]), h("15:30"))).next == nil)
        #expect(plan(snap(events: [quiz]), h("15:30")).detail == "Libre el resto del día.")
        // Sin duración, como los manda Coursera, también se ve.
        let bare = ev("b", h("20:59"), h("20:59"), title: "Assignment due", source: .coursera)
        #expect(maker.today(input(snap(events: [bare]), h("13:00"))).next?.clock == "20:59")
    }

    @Test func primeroLoQueLlegaATiempo() {
        let now = h("13:00")
        let all = [task("nunca", nil), task("lejos", at("2026-12-30 10:00")), task("hace5", at("2026-12-18 10:00")), task("ayer", at("2026-12-22 10:00")),
                   task("manana", at("2026-12-24 08:30")), task("hoyvencida", h("08:00")), task("hoy", h("23:59"))]
        #expect(BoardFacts(input(snap(work: all), now)).pending.map(\.id) == ["hoy", "manana", "hoyvencida", "ayer", "hace5", "lejos", "nunca"])
    }

    @Test func nombresDentroDeUnaFrase() {
        #expect(BoardText.named("  ") == "algo sin título" && BoardText.named("\u{200B}") == "algo sin título" && BoardText.named("Física") == "Física")
        #expect(BoardText.clean("\u{202E}abc\u{202C} \n d") == "abc d" && BoardText.clean("👩‍🔬") == "👩‍🔬", "el que junta emojis se queda")
        let long = BoardText.named(String(repeating: "Matemáticas aplicadas ", count: 10))
        #expect(long.count <= 60 && long.hasSuffix("Matemáticas…"))
        #expect(BoardText.named(String(repeating: "数", count: 200)).count == 60)
    }

    @Test func elSaludoConTitulosRaros() {
        func say(_ title: String) -> String { BoardMaker.dueSentence(task("x", h("23:59"), title: title), now: h("13:00"), calendar: madrid) }
        #expect(say(" ") == "Algo sin título se entrega hoy.")
        #expect(say(String(repeating: "Matemáticas aplicadas ", count: 10)).count < 85)
        #expect(say("Informe de laboratorio") == "El informe se entrega hoy.")
    }

    @Test func unEnlaceNoEsUnSitio() {
        func place(_ s: String?) -> String { var e = ev("a", h("10:00"), h("11:00")); e.location = s; return BoardFacts.place(e) }
        #expect(place("https://meet.google.com/abc") == "en línea" && place("www.zoom.us/j/1") == "en línea")
        #expect(place("Aula 3 (https://maps.example/x)") == "Aula 3" && place("Zoom: https://us02web.zoom.us/j/8") == "Zoom")
        #expect(place("Aula 204, planta 2.") == "Aula 204, planta 2" && place(nil) == "" && place(" ") == "")
    }

    @Test func aUnaVideollamadaNoSeSale() {
        var call = ev("a", h("15:00"), h("16:00"), title: "Repaso")
        func title() -> String? {
            let s = snap(events: [call])
            return NoticeDecider().next(plan: plan(s, h("14:51")), snapshot: s, settings: AppSettings(), shown: [], lastShown: nil, now: h("14:51"), calendar: madrid)?.title
        }
        #expect(title() == "Sal en 9 minutos")
        call.location = "https://meet.google.com/abc"
        #expect(title() == "Empieza en 9 minutos")
    }

    @Test func loDeTodoElDiaNoCambiaDeFechaAlViajar() {
        var s = snap(events: [ev("n", at("2026-12-25 00:00"), at("2026-12-26 00:00"), title: "Navidad", allDay: true), ev("f", h("10:00"), h("11:00"))])
        var mexico = madrid, tokyo = madrid
        mexico.timeZone = TimeZone(identifier: "America/Mexico_City")!
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        // La guardada por una versión anterior no dice de qué zona es: se deja como está.
        #expect(s.moved(to: mexico).events == s.events)
        s.timeZone = madrid.timeZone.identifier
        let there = s.moved(to: mexico)
        #expect(mexico.dateComponents([.day, .hour], from: there.events[0].start) == DateComponents(day: 25, hour: 0))
        #expect(mexico.dateComponents([.day, .hour], from: there.events[0].end) == DateComponents(day: 26, hour: 0))
        #expect(there.events[1] == s.events[1], "lo que tiene hora no se mueve")
        #expect(there.moved(to: tokyo).moved(to: madrid) == s)
    }

    /// El próximo evento puede ser de otro día: el saludo lo dice.
    @Test func elSaludoDiceElDiaDelEvento() {
        let now = at("2026-12-23 20:00")
        func say(_ from: Date, _ to: Date) -> String { BoardMaker.eventSentence(ev("a", from, to), title: "Examen", now: now, calendar: madrid) }
        #expect(say(at("2026-12-28 09:00"), at("2026-12-28 10:00")) == "Examen, el lunes a las 9:00.")
        #expect(say(at("2026-12-24 01:00"), at("2026-12-24 02:00")) == "Examen, mañana a la 1:00.")
        #expect(say(at("2026-12-23 21:00"), at("2026-12-23 22:00")) == "Examen, a las 21:00.")
        #expect(say(at("2026-12-23 19:30"), at("2026-12-23 21:00")) == "Examen, ahora.")
    }

    /// Ocho materiales sin fecha no llenan la semana de ratos: como mucho completan hasta tres.
    @Test func loSinFechaSoloCompletaElPlan() {
        let loose = (1...8).map { task("l\($0)", nil) }
        let dated = [task("d1", at("2026-12-26 20:00")), task("d2", at("2026-12-27 20:00"))]
        func ids(_ work: [Assignment]) -> [String] { maker.plan(input(snap(work: work), h("13:00"))).blocks.map(\.taskID).sorted() }
        #expect(ids(loose).count == 3)
        #expect(ids(dated + loose) == ["d1", "d2", "l1"])
        #expect(ids(dated + [task("d3", at("2026-12-27 21:00"))] + loose) == ["d1", "d2", "d3"])
    }

    /// El nombre lo pone quien escribe: el papel lleva también la dirección.
    @Test func elPapelLlevaLaDireccion() {
        var mail = letter("m", "Tutoría", h("09:00"), text: "Hola")
        func draft() -> ReplyDraft? { maker.reply(to: "m", input(snap(mails: [mail]), h("13:00"))) }
        #expect(draft()?.address == mail.fromAddress && draft()?.detour == nil && !mail.fromAddress.isEmpty)
        mail.replyTo = ["otra@example.com"]
        #expect(draft()?.address == nil && draft()?.to == "otra@example.com")
    }
}
