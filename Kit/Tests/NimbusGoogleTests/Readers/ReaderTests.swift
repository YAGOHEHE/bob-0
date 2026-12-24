import Foundation
import NimbusCore
import Testing
@testable import NimbusGoogle

private let madrid: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    return c
}()
private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
private let now = date("2026-12-23T12:00:00Z")
private let later = date("2026-12-23T13:00:00Z")

private func read(_ google: ReaderServer, previous: Snapshot? = nil, at: Date = now) async -> Snapshot {
    await google.reader.refresh(previous: previous, now: at, calendar: madrid)
}
/// Una lectura buena, para comprobar después qué se conserva.
private func good() async -> Snapshot { await read(ReaderServer()) }

private func state(_ s: Snapshot, _ source: Source) -> SourceStatus.State? { s.statuses[source]?.state }

struct LecturaTests {
    @Test func lecturaCompleta() async {
        let google = ReaderServer()
        let s = await read(google)
        for source in [Source.calendar, .classroom, .gmail] {
            #expect(s.statuses[source] == SourceStatus(state: .ok, lastSuccess: now))
        }
        #expect(!s.isSample && s.generatedAt == now)
        #expect(s.events.count == 7)
        #expect(s.assignments.count == 6)
        #expect(s.mails.count == 3)
        #expect(google.requests.allSatisfy { $0.httpMethod == "GET" })
        #expect(google.slept.isEmpty)
    }

    @Test func eventos() async throws {
        let google = ReaderServer()
        let events = await read(google).events
        func event(_ suffix: String) throws -> DayEvent { try #require(events.first { $0.id.hasSuffix("/" + suffix) }) }

        let clase = try event("clase")
        #expect(clase.title == "Física" && clase.calendarName == "Personal", "se queda la copia del calendario principal")
        #expect(clase.start == date("2026-12-23T14:30:00Z") && clase.response == .needsAction && clase.isBusy)
        #expect(clase.location == "Aula 3" && clase.colorHex == "#9fe1e7" && clase.source == .calendar)

        let viaje = try event("viaje")
        #expect(viaje.isAllDay && !viaje.isBusy)
        #expect(viaje.start == date("2026-12-23T23:00:00Z"), "medianoche de Madrid")
        #expect(viaje.end == date("2026-12-25T23:00:00Z"), "fin exclusivo")

        let llamada = try event("llamada")
        #expect(llamada.title == "Sin título" && llamada.response == .declined)
        #expect(llamada.start == date("2026-12-23T17:00:00Z"))

        #expect(try event("repaso").start == date("2026-12-28T15:00:00Z"))
        #expect(try event("repaso").source == .coursera, "enlace en la descripción")
        #expect(try event("entrega").source == .coursera, "calendario de coursera.org")
        #expect(try event("falso").source == .calendar)
        #expect(try event("navidad").response == .none)
        #expect(!events.contains { $0.id.hasSuffix("/oficina") || $0.id.hasSuffix("/borrado") })
        #expect(events.map(\.start) == events.map(\.start).sorted())

        let urls = google.requests.compactMap { $0.url?.absoluteString }
        #expect(!urls.contains { $0.contains("oculto") || $0.contains("escondido") })
        let first = try #require(urls.first { $0.contains("/events?") })
        #expect(first.contains("singleEvents=true"))
        #expect(first.contains("timeMin=2026-12-21T00:00:00%2B01:00"), "el lunes de esta semana")
        #expect(first.contains("timeMax=2027-01-07T00:00:00%2B01:00"))
        #expect(urls.contains { $0.contains("/events?") && $0.contains("pageToken=ev-p2") })
    }

    @Test func tareas() async throws {
        let list = await read(ReaderServer()).assignments
        func work(_ id: String) throws -> Assignment { try #require(list.first { $0.id == id }) }

        #expect(try work("101/a").due == date("2026-12-23T22:59:00Z"))
        #expect(try work("101/a").state == .pending)
        #expect(try work("101/a").url?.absoluteString == "https://classroom.google.com/c/101/a/a")
        #expect(try work("101/b").due == date("2026-12-24T00:00:00Z"), "dueTime vacío es medianoche UTC")
        #expect(try work("101/b").state == .turnedIn)
        #expect(try work("101/c").due == nil)
        #expect(try work("101/c").state == .pending)
        #expect(try work("101/d").due == date("2026-12-28T23:59:00Z"), "sin dueTime, 23:59 UTC")
        #expect(try work("101/e").due == date("2026-12-20T11:00:00Z"))
        #expect(try work("101/e").state == .returned)
        #expect(try work("202/h").courseName == "Historia")
        #expect(list.last?.due == nil, "sin fecha al final")
    }

    @Test func correos() async throws {
        let google = ReaderServer()
        let mails = await read(google).mails
        #expect(mails.map(\.threadID) == ["t1", "t2", "t3"])

        let tutor = mails[0]
        #expect(tutor.id == "m1", "el borrador no cuenta")
        #expect(tutor.fromName == "José Pérez, tutor" && tutor.fromAddress == "tutor@example.com")
        #expect(tutor.subject == "Reunión mañana")
        #expect(tutor.snippet.hasPrefix("¡Hola! 'mañana' & pasado <ok> \u{1F600}"), "con las entidades descodificadas")
        #expect(tutor.isUnread && tutor.isImportant && tutor.isDirect && !tutor.isBulk && !tutor.isLastFromMe)
        #expect(tutor.url?.absoluteString == "https://mail.google.com/mail/?authuser=yo@example.com#inbox/t1")

        let boletin = mails[1]
        #expect(boletin.isBulk && !boletin.isDirect && !boletin.isUnread)
        #expect(boletin.subject == "Rebajas de otoño" && boletin.fromName == "Boletín")

        let mio = mails[2]
        #expect(mio.isLastFromMe && mio.id == "m4" && mio.subject == "Sin asunto")

        let urls = google.requests.compactMap { $0.url?.absoluteString }
        let list = try #require(urls.first { $0.contains("/threads?") })
        #expect(list.contains("labelIds=INBOX") && list.contains("q=newer_than:14d%20-category:promotions%20-category:social%20-category:forums%20-from:classroom.google.com") && list.contains("maxResults=40"))
        #expect(urls.contains { $0.contains("pageToken=th-p2") && $0.contains("maxResults=38") })
        let get = try #require(urls.first { $0.contains("/threads/t1?") })
        #expect(get.contains("format=metadata") && get.contains("metadataHeaders=From") && !get.contains("format=full"))
    }

    @Test func maximoCuarentaHilos() async {
        let google = ReaderServer()
        let ids = (0..<45).map { "{\"id\":\"x\($0)\"}" }.joined(separator: ",")
        google.on("/threads?", ReaderReply(body: Data("{\"threads\":[\(ids)],\"nextPageToken\":\"mas\"}".utf8)))
        google.on("/threads/x", .json("thread-t1"))
        _ = await read(google)
        #expect(google.requests.filter { $0.url!.path.contains("/threads/x") }.count == 40)
        #expect(google.requests.filter { $0.url!.path.hasSuffix("/threads") }.count == 1)
    }

    @Test func reintentaUnaVezTras401() async {
        let google = ReaderServer()
        google.on("/gmail/v1/users/me/profile", .json("error-401", status: 401), .json("profile"))
        let s = await read(google)
        #expect(state(s, .gmail) == .ok)
        #expect(google.tokenGeneration == 2)
        #expect(google.requests.filter { $0.url!.path.hasSuffix("/profile") }.count == 2)
    }

    @Test func dos401PidenReconectar() async {
        let previous = await good()
        let google = ReaderServer()
        google.on("/gmail/", .json("error-401", status: 401))
        let s = await read(google, previous: previous, at: later)
        #expect(s.statuses[.gmail] == SourceStatus(state: .needsReconnect, lastSuccess: now))
        #expect(s.mails == previous.mails)
        #expect(s.statuses[.calendar] == SourceStatus(state: .ok, lastSuccess: later))
        #expect(google.requests.filter { $0.url!.host == "gmail.googleapis.com" }.count == 2)
    }

    @Test func permisoNoConcedido() async {
        let google = ReaderServer()
        google.scopes = [.calendarList, .calendarEvents, .classroomCourses]
        let s = await read(google)
        #expect(state(s, .calendar) == .ok)
        #expect(state(s, .classroom) == .missingPermission)
        #expect(state(s, .gmail) == .missingPermission)
        #expect(s.assignments.isEmpty && s.mails.isEmpty)
    }

    @Test func permisoRechazadoPorGoogle() async {
        let google = ReaderServer()
        google.on("/gmail/", .json("error-403-scope", status: 403))
        #expect(state(await read(google), .gmail) == .missingPermission)
    }

    @Test(arguments: ["error-403-disabled", "error-403-disabled-old"])
    func apiSinActivar(body: String) async {
        let google = ReaderServer()
        google.on("classroom.googleapis.com", .json(body, status: 403))
        let s = await read(google)
        #expect(state(s, .classroom) == .failed("Falta activar Classroom en tu proyecto de Google."))
        #expect(s.statuses[.classroom]?.lastSuccess == nil)
        #expect(state(s, .gmail) == .ok)
        #expect(google.slept.isEmpty)
    }

    @Test func cuentaSinAccesoAClassroom() async {
        let google = ReaderServer()
        google.on("/v1/courses?", .json("error-403-denied", status: 403))
        #expect(state(await read(google), .classroom) == .failed("Google no deja leer Classroom con esta cuenta."))
    }

    @Test func esperaLoQueDiceRetryAfter() async {
        let google = ReaderServer()
        google.on("/calendarList", .json("error-429", status: 429, headers: ["Retry-After": "7"]), .json("calendar-list-2"))
        let s = await read(google)
        #expect(state(s, .calendar) == .ok)
        #expect(google.slept == [7])
    }

    @Test func limiteCon403TambienReintenta() async {
        let google = ReaderServer()
        google.on("/calendarList", .json("error-403-rate", status: 403), .json("calendar-list-2"))
        #expect(state(await read(google), .calendar) == .ok)
        #expect(google.slept == [1])
    }

    @Test func unaEsperaLargaNoBloquea() async {
        let google = ReaderServer()
        google.on("/calendarList", .json("error-429", status: 429, headers: ["Retry-After": "600"]))
        let s = await read(google)
        #expect(state(s, .calendar) == .failed("Google pide esperar antes de volver a leer Calendar."))
        #expect(google.slept.isEmpty)
    }

    @Test func errores5xx() async {
        let previous = await good()
        let google = ReaderServer()
        google.on("/gmail/v1/users/me/threads?", .status(503))
        let s = await read(google, previous: previous, at: later)
        #expect(google.slept == [1, 2, 4])
        #expect(s.statuses[.gmail] == SourceStatus(state: .failed("Google ha fallado al leer Gmail (error 503)."), lastSuccess: now))
        #expect(s.mails == previous.mails)
    }

    @Test func unFalloPasajero() async {
        let google = ReaderServer()
        google.on("/threads/t2", .status(500), .json("thread-t2"))
        let s = await read(google)
        #expect(state(s, .gmail) == .ok && s.mails.count == 3)
        #expect(google.slept == [1])
    }

    @Test func sinConexionSeConservaTodo() async {
        let previous = await good()
        let google = ReaderServer()
        google.on("https://", .offline)
        let s = await read(google, previous: previous, at: later)
        for source in [Source.calendar, .classroom, .gmail] {
            #expect(s.statuses[source] == SourceStatus(state: .offline, lastSuccess: now))
        }
        #expect(s.events == previous.events && s.assignments == previous.assignments && s.mails == previous.mails)
        #expect(s.generatedAt == later)
    }

    @Test(arguments: [(GoogleError.notConnected, SourceStatus.State.notConnected),
                      (.needsReconnect, .needsReconnect), (.offline, .offline)])
    func fallosDelToken(error: GoogleError, expected: SourceStatus.State) async {
        let google = ReaderServer()
        google.tokenError = error
        google.scopes = []
        let s = await read(google)
        #expect(state(s, .calendar) == expected && state(s, .gmail) == expected)
        #expect(google.requests.isEmpty)
    }

    @Test func losDatosDeEjemploNoSeConservan() async {
        var sample = await good()
        sample.isSample = true
        let google = ReaderServer()
        google.on("https://", .offline)
        let s = await read(google, previous: sample)
        #expect(s.events.isEmpty && s.assignments.isEmpty && s.mails.isEmpty && !s.isSample)
        #expect(s.statuses[.gmail]?.lastSuccess == nil)
    }

    @Test func respuestaQueNoEsDeGoogle() async {
        let google = ReaderServer()
        google.on("/calendarList", ReaderReply(body: Data("<html>Portal del wifi</html>".utf8)))
        #expect(state(await read(google), .calendar) == .failed("No he entendido la respuesta de Calendar."))
    }

    @Test func unCalendarioRotoNoVaciaElResto() async {
        let previous = await good()
        let google = ReaderServer()
        google.on("holiday@group", .json("error-403-denied", status: 403))
        let s = await read(google, previous: previous, at: later)
        #expect(s.statuses[.calendar] == SourceStatus(state: .partial("No he podido leer uno de tus calendarios."), lastSuccess: later))
        #expect(Set(s.events.map(\.id)) == Set(previous.events.map(\.id)))
    }

    @Test func unCalendarioBorradoSeQuita() async {
        let previous = await good()
        let google = ReaderServer()
        google.on("holiday@group", .status(404))
        let s = await read(google, previous: previous, at: later)
        #expect(state(s, .calendar) == .ok)
        #expect(!s.events.contains { $0.id.hasSuffix("/navidad") })
    }

    @Test func unaClaseRotaConservaLoSuyo() async {
        let previous = await good()
        let google = ReaderServer()
        google.on("/v1/courses/202/courseWork", .json("error-403-denied", status: 403))
        let s = await read(google, previous: previous, at: later)
        #expect(s.statuses[.classroom] == SourceStatus(state: .partial("No he podido leer una de tus clases."), lastSuccess: later))
        #expect(Set(s.assignments.map(\.id)) == Set(previous.assignments.map(\.id)))
    }

    @Test func paginacionSinFinEsUnFallo() async {
        let google = ReaderServer()
        google.on("/v1/courses?", ReaderReply(body: Data(#"{"nextPageToken":"otra"}"#.utf8)))
        #expect(state(await read(google), .classroom) == .failed("No he entendido la respuesta de Classroom."))
    }

    @Test func unaLecturaCanceladaNoCambiaElEstado() async {
        let previous = await good()
        let google = ReaderServer()
        google.on("https://", ReaderReply(error: .cancelled))
        let s = await read(google, previous: previous, at: later)
        #expect(s.statuses == previous.statuses && s.mails == previous.mails)
    }

    @Test func retryAfterComoFecha() {
        let response = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 429, httpVersion: nil,
                                       headerFields: ["Retry-After": "Wed, 23 Dec 2026 12:00:10 GMT"])!
        #expect(GoogleHTTP.retryAfter(response, now: { now }) == 10)
    }

    @Test func cabecerasYDirecciones() {
        #expect(MailText.decodeHeader("Re: =?utf-8*es?q?Ex=C3=A1men?= final") == "Re: Exámen final")
        #expect(MailText.decodeHeader("Asunto normal =?roto?B?###?=") == "Asunto normal =?roto?B?###?=")
        let list = MailText.addresses("\"Uno, \\\"el primero\\\"\" <uno@example.com>, dos@example.com (Dos), sin-arroba")
        #expect(list.map(\.address) == ["uno@example.com", "dos@example.com"])
        #expect(list.map(\.name) == ["Uno, \"el primero\"", "Dos"])
        #expect(CalendarReader.pointsToCoursera("https://www.coursera.org/learn/x."))
        #expect(!CalendarReader.pointsToCoursera("coursera.organization"))
    }
}
