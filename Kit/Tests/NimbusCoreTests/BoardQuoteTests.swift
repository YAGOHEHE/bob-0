import Foundation
import Testing
@testable import NimbusCore

/// El correo se escribe el miércoles 23 de diciembre de 2026 a las 11:00.
@Suite struct BoardQuoteTests {
    private func find(_ text: String, sent: Date = h("11:00"), now: Date = h("12:00")) -> String? {
        MailQuote.find(subject: "", snippet: text, sent: sent, now: now, calendar: madrid).map {
            let c = madrid.dateComponents([.year, .month, .day], from: $0.date)
            return String(format: "%04d-%02d-%02d ", c.year!, c.month!, c.day!) + SpanishText.clock($0.date, madrid)
        }
    }

    @Test(arguments: [
        ("¿Te viene bien el jueves a las 16:00 para la tutoría?", "2026-12-24 16:00"),
        ("¿Quedamos mañana a las 5 de la tarde?", "2026-12-24 17:00"),
        ("¿Puedes el 28 a las 10?", "2026-12-28 10:00"),
        ("¿Nos vemos el día 28 a las 10:30?", "2026-12-28 10:30"),
        ("¿Nos vemos el 2 de enero a las 12?", "2027-01-02 12:00"),
        ("¿Te va bien el 4/1 a las 09:15?", "2027-01-04 9:15"),
        ("¿Te va el jueves 24 a las 16 h?", "2026-12-24 16:00"),
        ("Podemos vernos hoy a las 17:30", "2026-12-23 17:30"),
        ("¿Pasado mañana a la 1 de la tarde?", "2026-12-25 13:00"),
        ("¿Te parece el viernes a las cinco y media de la tarde?", "2026-12-25 17:30"),
        ("¿Quedamos el próximo lunes a las 10 menos cuarto?", "2026-12-28 9:45"),
        ("¿El lunes por la tarde a las 5 te viene bien?", "2026-12-28 17:00"),
        ("Buenos días. ¿Te viene bien el jueves a las 16:00? Hasta mañana.", "2026-12-24 16:00"),
        ("¿Quedamos el jueves por la mañana a las 9?", "2026-12-24 9:00"),
        ("¿Te viene bien el domingo a las 8 de la tarde?", "2026-12-27 20:00"),
        ("¿Este miércoles a las 18:00?", "2026-12-23 18:00"),
        ("¿El miércoles que viene a las 18:00?", "2026-12-30 18:00"),
        ("¿Te viene bien el jueves a las 16:00? Tema 7, aula 12.", "2026-12-24 16:00"),
    ])
    func claras(text: String, expected: String) {
        #expect(find(text) == expected, "\(text)")
    }

    @Test(arguments: [
        "¿Quedamos el jueves?",                                   // sin hora
        "¿Quedamos a las 16:00?",                                 // sin día
        "¿Te viene bien el jueves a las 16:00 o a las 17:00?",    // dos horas
        "¿Te viene el jueves a las 4 o 5 de la tarde?",
        "¿Puedes mañana de 16:00 a 17:00?",
        "¿El jueves o el viernes a las 16:00?",                   // dos días
        "¿Mañana a las 5?",                                       // ¿de la mañana o de la tarde?
        "¿El jueves a las 8?",
        "No puedo el jueves a las 16:00, ¿otro día?",
        "¿Cambiamos la tutoría del jueves a las 16:00?",
        "¿Te va sobre las 17:00 el jueves?",
        "¿Puedes antes de las 17:00 mañana?",
        "¿Quedamos a partir de las 16:00 el jueves?",
        "El laboratorio del jueves empieza a las 16:00.",         // no pregunta
        "¿Viste lo de ayer a las 16:00?",
        "¿El jueves pasado a las 16:00?",
        "¿Los jueves a las 16:00 te vienen bien?",
        "La entrega vence el jueves a las 23:59, ¿vale?",
        "¿El miércoles a las 18:00?",                             // dicho un miércoles
        "¿El viernes 24 a las 16:00?",                            // el 24 es jueves
        "¿Quedamos el 31 de febrero a las 16:00?",
        "¿Quedamos el jueves a las 25:00?",
        "¿Quedamos el jueves a las 16:75?",
        "¿Tienes las dos cosas para el jueves?",
        "¿Comemos el jueves a mediodía?",
        "¿Nos vemos el 2 de marzo del año pasado a las 10?",
        "",
    ])
    func dudosas(text: String) {
        #expect(find(text) == nil, "\(text)")
    }

    @Test func lasPasadasNo() {
        #expect(find("¿Quedamos hoy a las 10:00?") == nil)
        #expect(find("¿Quedamos mañana a las 16:00?", now: at("2026-12-24 16:00")) == nil)
    }

    @Test func mananaCuentaDesdeQueSeEscribio() {
        #expect(find("¿Quedamos mañana a las 16:00?", sent: at("2026-12-22 23:00"), now: h("09:00")) == "2026-12-23 16:00")
        #expect(find("¿Quedamos el jueves a las 16:00?", sent: at("2026-12-14 10:00")) == nil, "aquel jueves ya pasó")
    }

    @Test func asuntoYTextoRepetidosValen() {
        let q = MailQuote.find(subject: "Tutoría del jueves a las 16:00", snippet: "¿Te viene bien el jueves a las 16:00?", sent: h("11:00"), now: h("12:00"), calendar: madrid)
        #expect(q?.date == at("2026-12-24 16:00") && q?.end == at("2026-12-24 17:00"))
    }

    @Test func meDiaNocheYCambioDeAno() {
        #expect(find("¿Quedamos mañana a las 00:30?") == "2026-12-24 0:30")
        #expect(find("¿Quedamos el 3 a las 10:00?", sent: at("2026-12-30 10:00"), now: at("2026-12-30 10:00")) == "2027-01-03 10:00")
    }
}
