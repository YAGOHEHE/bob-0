import Foundation
import NimbusCore
import Testing
@testable import NimbusGoogle

/// Fallos que encontró la revisión, en la lectura.
@Suite struct ReviewReaderTests {
    private let now = ISO8601DateFormatter().date(from: "2026-12-23T12:00:00Z")!
    private var madrid: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return c
    }
    private func body(_ json: String) -> ReaderReply { ReaderReply(body: Data(json.utf8)) }
    private func read(_ google: ReaderServer, _ reader: GoogleReader? = nil, previous: Snapshot? = nil) async -> Snapshot {
        await (reader ?? google.reader).refresh(previous: previous, now: now, calendar: madrid)
    }

    /// La ventana enseña la semana entera: se lee desde el lunes, caiga hoy donde caiga.
    @Test(arguments: [("2026-12-21T12:00:00Z", "2026-12-21T00:00:00%2B01:00"), ("2026-12-27T12:00:00Z", "2026-12-21T00:00:00%2B01:00"),
                      // Domingo por la tarde en UTC, ya lunes en Madrid.
                      ("2026-12-27T23:30:00Z", "2026-12-28T00:00:00%2B01:00"),
                      // Semana que cruza de año y semana con cambio de hora.
                      ("2027-01-02T12:00:00Z", "2026-12-28T00:00:00%2B01:00"), ("2027-03-28T12:00:00Z", "2027-03-22T00:00:00%2B01:00")])
    func elCalendarioSeLeeDesdeElLunes(moment: String, from: String) async {
        let google = ReaderServer()
        _ = await google.reader.refresh(previous: nil, now: ISO8601DateFormatter().date(from: moment)!, calendar: madrid)
        #expect(google.requests.compactMap { $0.url?.absoluteString }.filter { $0.contains("/events?") }.allSatisfy { $0.contains("timeMin=\(from)") })
        #expect(google.requests.contains { $0.url!.absoluteString.contains("/events?") })
    }

    /// `self` en el calendario de otra persona es esa persona.
    @Test func lasInvitacionesAjenasNoSonTuyas() async {
        let google = ReaderServer()
        google.on("/calendarList", body(#"{"items":[{"id":"otra@example.com","accessRole":"reader","selected":true}]}"#))
        google.on("otra@example.com/events", body("""
            {"items":[{"id":"d","summary":"Dentista","start":{"dateTime":"2026-12-23T17:00:00+01:00"},"end":{"dateTime":"2026-12-23T18:00:00+01:00"},
            "attendees":[{"self":true,"responseStatus":"needsAction"}]},
            {"id":"n","summary":"No va","start":{"dateTime":"2026-12-23T19:00:00+01:00"},"end":{"dateTime":"2026-12-23T20:00:00+01:00"},
            "attendees":[{"self":true,"responseStatus":"declined"}]}]}
            """))
        let events = await read(google).events
        #expect(events.map(\.response) == [.none, .none])
    }

    @Test func sinCalendariosMarcadosNoSeAfirmaNada() async {
        let google = ReaderServer()
        google.on("/calendarList", body(#"{"items":[{"id":"a","accessRole":"owner","primary":true}]}"#))
        let s = await read(google)
        #expect(s.statuses[.calendar]?.state == .failed(SourceStatus.noCalendars))
    }

    @Test func elPrincipalRotoNoEsLeerEnParte() async {
        let google = ReaderServer()
        google.on("yo@example.com/events", .status(403))
        let s = await read(google)
        #expect(s.statuses[.calendar]?.state == .failed("No he podido leer tu calendario principal."))
    }

    @Test func soloSePidenLosHilosQueCambian() async {
        let google = ReaderServer(), reader: GoogleReader
        reader = google.reader
        func fetched() -> Int { google.requests.filter { $0.url!.path.contains("/threads/t") }.count }
        let first = await read(google, reader)
        #expect(fetched() == 3)
        let second = await read(google, reader, previous: first)
        #expect(fetched() == 3 && second.mails == first.mails)
        google.on("/threads?", body(#"{"threads":[{"id":"t1","historyId":"9"},{"id":"t2","historyId":"2"}]}"#))
        _ = await read(google, reader, previous: second)
        #expect(fetched() == 4)
        // Al borrar los datos o cambiar de cuenta no se conserva nada.
        await reader.forgetCache()
        _ = await read(google, reader, previous: second)
        #expect(fetched() == 6)
    }

    @Test func novedadesSinImportanciaNoCuentan() throws {
        func item(_ labels: [String]) -> MailItem? {
            GmailReader.item(RawThread(id: "t", messages: [.init(id: "m", labelIds: labels, internalDate: "0", payload: nil)]), me: "yo@example.com")
        }
        #expect(item(["INBOX", "CATEGORY_UPDATES"])?.isBulk == true)
        #expect(item(["INBOX", "CATEGORY_UPDATES", "IMPORTANT"])?.isBulk == false)
    }

    @Test func unFalloDelLlaveroSeLlamaPorSuNombre() {
        #expect(GoogleReader.state(for: KeychainError(status: -1), source: .gmail) == .failed("No he podido usar el llavero."))
    }
}
