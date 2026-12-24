import Foundation
import NimbusCore
import Testing
@testable import NimbusWeather

/// Contesta cuando la prueba quiere, para poder cruzar respuestas. No hace caso de las cancelaciones, solo las apunta.
final class SlowReader: WeatherReading, @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [Int: CheckedContinuation<Forecast, any Error>] = [:]
    private var asked: [(place: WeatherPlace, now: Date)] = []
    private var stopped: Set<Int> = []
    private var isQuick = false

    /// Desde ahora contesta enseguida, para que una petición que no se esperaba no deje la prueba colgada.
    func hurry() { lock.withLock { isQuick = true } }
    var count: Int { lock.withLock { asked.count } }
    var cancelled: Set<Int> { lock.withLock { stopped } }

    func search(_ text: String) async throws -> [WeatherPlace] { [] }

    func forecast(for place: WeatherPlace, now: Date) async throws -> Forecast {
        let (n, quick) = lock.withLock { asked.append((place, now)); return (asked.count - 1, isQuick) }
        if quick { return Forecast(place: place, fetchedAt: now, hours: [], days: []) }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in lock.withLock { waiting[n] = c } }
        } onCancel: {
            lock.withLock { _ = stopped.insert(n) }
        }
    }
    /// Espera a que se haya hecho la petición número `n`, contando desde cero.
    func arrive(_ n: Int) async {
        for _ in 0..<2000 {
            if lock.withLock({ waiting[n] != nil }) { return }
            try? await Task.sleep(for: .milliseconds(2))
        }
        Issue.record("La petición \(n) no ha llegado")
    }
    func answer(_ n: Int, _ error: WeatherError? = nil) {
        let (c, a) = lock.withLock { (waiting.removeValue(forKey: n), asked[n]) }
        if let error { c?.resume(throwing: error) }
        else { c?.resume(returning: Forecast(place: a.place, fetchedAt: a.now, hours: [HourForecast(time: a.now, temperature: Double(n))], days: [])) }
    }
}

let lugo = WeatherPlace(name: "Lugo", latitude: 43.01, longitude: -7.55, timeZone: "Europe/Madrid")

@Suite struct ReviewPhraseTests {
    /// Filas de una hora desde la medianoche del 23. `wet`: fila → código, probabilidad y mm.
    func forecast(_ wet: [Int: (code: Int, probability: Int?, amount: Double)] = [:], hours: Int = 72, fetched: Date = at(12, 23, 7)) -> Forecast {
        Forecast(place: madrid, fetchedAt: fetched, hours: (0..<hours).map { i in
            HourForecast(time: at(12, 23, 0) + Double(i) * 3600, temperature: Double(i), code: wet[i]?.code ?? 0,
                         rainProbability: wet[i].map(\.probability) ?? 0, precipitation: wet[i]?.amount ?? 0, isDay: true)
        }, days: [])
    }
    func rain(_ rows: Int...) -> Forecast { forecast(Dictionary(uniqueKeysWithValues: rows.map { ($0, (61, 90, 1)) })) }
    func event(_ title: String, _ start: Date, _ end: Date, location: String? = nil) -> DayEvent {
        DayEvent(id: title, title: title, start: start, end: end, response: .accepted, location: location)
    }
    func run(_ events: [DayEvent], _ f: Forecast, now: Date = at(12, 23, 8)) -> [EventWeather] {
        DayWeather.events(events, forecast: f, now: now, calendar: madridCalendar)
    }
    var physics: DayEvent { event("Física", at(12, 23, 12), at(12, 23, 14)) }

    /// La documentación: un código de lluvia a las 14:00 habla de 13:00 a 14:00.
    @Test func rainThatEndedBeforeTheEventIsNotItsSky() {
        #expect(run([physics], rain(12)).first?.sky == .clear)
        #expect(run([physics], rain(12)).first?.temperature == 12)
    }

    @Test func newSpellAfterADryBreakIsTold() {
        let a = event("A", at(12, 23, 9), at(12, 23, 12)), b = event("B", at(12, 23, 12), at(12, 23, 13))
        // Llueve de 9 a 10, para, y vuelve de 12 a 13.
        #expect(run([a, b], rain(10, 13)).map { $0.phrase != nil } == [true, true])
    }

    @Test func stormInTheMiddleDoesNotRepeatTheRain() {
        let events = [event("A", at(12, 23, 9), at(12, 23, 10)), event("B", at(12, 23, 10), at(12, 23, 11)), event("C", at(12, 23, 11), at(12, 23, 12))]
        let f = forecast([10: (61, 90, 1), 11: (95, 90, 5), 12: (61, 90, 1)])
        #expect(run(events, f).map(\.phrase) == ["Llueve durante A", "Hay tormenta durante B", nil])
    }

    @Test func stormCoversTheRainThatFollows() {
        let a = event("A", at(12, 23, 9), at(12, 23, 10)), b = event("B", at(12, 23, 10), at(12, 23, 11))
        #expect(run([a, b], forecast([10: (95, 90, 5), 11: (61, 90, 1)])).map(\.phrase) == ["Hay tormenta durante A", nil])
        #expect(run([a, b], forecast([10: (73, 90, 5), 11: (61, 90, 1)])).map(\.phrase) == ["Nieva durante A", "Llueve durante B"])
    }

    @Test func theWorstOfTheEventIsTold() {
        #expect(run([physics], forecast([13: (61, 90, 1), 14: (95, 90, 5)])).first?.phrase == "Hay tormenta durante Física")
        #expect(run([physics], forecast([13: (73, 90, 1), 14: (61, 90, 5)])).first?.sky == .snow)
    }

    @Test func tomorrowsEventsAreOutEvenWithItsForecast() {
        let f = forecast([37: (61, 90, 1)])
        #expect(f.conditions(at: at(12, 24, 12)) != nil)
        #expect(run([event("Mañana", at(12, 24, 12), at(12, 24, 13))], f).isEmpty)
    }

    @Test func eventThatGoesOnTomorrowIsOnlyLookedAtUntilMidnight() {
        let trip = event("Viaje", at(12, 22, 9), at(12, 25, 18))
        // La lluvia es pasado mañana.
        #expect(run([trip], rain(50)).first?.phrase == nil)
        #expect(run([trip], rain(20)).first?.phrase == "Llueve durante Viaje")
        // Ni la de cuando acabe, dentro de dos días.
        #expect(run([trip], rain(67)).first?.phrase == nil)
        // Una cena que acaba de madrugada sí se mira entera.
        #expect(run([event("Cena", at(12, 23, 21), at(12, 24, 1))], rain(26)).first?.phrase == "Llueve al salir de Cena")
    }

    /// Muchas clases acaban a menos diez: la lluvia de la hora siguiente pilla en la puerta.
    @Test func leavingJustBeforeTheHour() {
        let lesson = event("Física", at(12, 23, 12), at(12, 23, 13, 50))
        #expect(run([lesson], rain(15)).first?.phrase == "Llueve al salir de Física")
        #expect(run([event("Física", at(12, 23, 12), at(12, 23, 13, 30))], rain(15)).first?.phrase == nil)
    }

    @Test func readingFromTheFutureIsNotTrusted() {
        // El reloj iba adelantado un mes al leer.
        #expect(run([physics], forecast([13: (61, 90, 1)], fetched: at(12, 23, 8) + 30 * 86400)).isEmpty)
        #expect(!run([physics], forecast([13: (61, 90, 1)], fetched: at(12, 23, 8, 2))).isEmpty)
    }

    @Test(arguments: [(50, 61, "Puede llover"), (69, 61, "Puede llover"), (70, 61, "Llueve"), (nil, 61, "Puede llover"),
                      (50, 73, "Puede nevar"), (90, 73, "Nieva"), (50, 95, "Puede haber tormenta"), (90, 95, "Hay tormenta")] as [(Int?, Int, String)])
    func doubtIsSaid(probability: Int?, code: Int, verb: String) {
        #expect(run([physics], forecast([15: (code, probability, 1)])).first?.phrase == "\(verb) al salir de Física")
        #expect(run([physics], forecast([13: (code, probability, 1)])).first?.phrase == "\(verb) durante Física")
    }

    @Test(arguments: [
        ("Física", "de Física"),
        ("TFG", "de TFG"),
        ("El club de lectura", "de «El club de lectura»"),
        ("Clase de Cálculo", "de «Clase de Cálculo»"),
        ("Estudiar", "de «Estudiar»"),
        ("dentista", "de «dentista»"),
        ("  Cena \n con Ana ", "de «Cena con Ana»"),
        ("Leer «Platero y yo»", "de «Leer “Platero y yo”»"),
        ("", "del evento"),
        ("Sin título", "del evento"),
    ]) func titlesReadWell(title: String, ending: String) {
        #expect(run([event(title, at(12, 23, 12), at(12, 23, 14))], rain(15)).first?.phrase == "Llueve al salir \(ending)")
    }

    @Test func onlineEventsHaveNoPhrase() {
        let r = run([event("Tutoría", at(12, 23, 12), at(12, 23, 13), location: "https://meet.google.com/abc")], rain(13))
        #expect(r.first?.sky == .rain)
        #expect(r.first?.phrase == nil)
        #expect(run([event("Tutoría", at(12, 23, 12), at(12, 23, 13), location: "Aula 3")], rain(13)).first?.phrase != nil)
    }

    @Test func rainToldOnTheWayOutIsNotRepeated() {
        let next = event("Química", at(12, 23, 14), at(12, 23, 15))
        #expect(run([physics, next], rain(15, 16)).map(\.phrase) == ["Llueve al salir de Física", nil])
        // Sigue lloviendo dos horas más tarde: es el mismo rato.
        #expect(run([physics, event("Coro", at(12, 23, 16), at(12, 23, 17))], rain(15, 16, 17)).map(\.phrase) == ["Llueve al salir de Física", nil])
    }

    @Test func fromPossibleToLikelyIsNews() {
        let a = event("A", at(12, 23, 9), at(12, 23, 10)), b = event("B", at(12, 23, 10), at(12, 23, 11))
        #expect(run([a, b], forecast([10: (61, 55, 1), 11: (61, 90, 1)])).map(\.phrase) == ["Puede llover durante A", "Llueve durante B"])
        #expect(run([a, b], forecast([10: (61, 90, 1), 11: (61, 55, 1)])).map(\.phrase) == ["Llueve durante A", nil])
    }

    @Test func aPhraseNobodyHeardDoesNotCount() {
        var free = event("Libre", at(12, 23, 9), at(12, 23, 10))
        free.isBusy = false
        #expect(run([free, event("B", at(12, 23, 10), at(12, 23, 11))], rain(10, 11)).map(\.phrase) == [nil, "Llueve durante B"])
    }

    @Test func noteLeavesTheTitleOut() {
        #expect(run([physics], rain(15)).first?.note == "Llueve al salir")
        #expect(run([physics], rain(13)).first?.note == "Llueve")
        #expect(run([physics], forecast()).first?.note == nil)
    }

    @Test func eventWithoutDuration() {
        #expect(run([event("Dentista", at(12, 23, 12), at(12, 23, 12))], rain(13)).first?.phrase == "Llueve durante Dentista")
        #expect(run([event("Dentista", at(12, 23, 12, 30), at(12, 23, 12, 30))], rain(13)).first?.phrase == "Llueve durante Dentista")
    }
}

@Suite struct ReviewReaderTests {
    let now = at(12, 23, 12)

    /// Respuestas reales del 23-12-2026: en Longyearbyen (noche polar) y McMurdo (sol de medianoche) el sol «sale» a las 0:00.
    @Test(arguments: [(3600, 1_797_980_400, 1_797_980_400, 1_797_980_400), (46800, 1_798_023_600, 1_798_023_600, 1_798_110_000)])
    func sunThatNeitherRisesNorSets(offset: Int, day: Int, sunrise: Int, sunset: Int) async throws {
        let server = FakeServer(.text(#"{"utc_offset_seconds":\#(offset),"daily":{"time":[\#(day)],"weather_code":[3],"sunrise":[\#(sunrise)],"sunset":[\#(sunset)]}}"#))
        let f = try await server.reader.forecast(for: madrid, now: now)
        #expect(f.days.count == 1)
        #expect(f.days.first?.sunrise == nil)
        #expect(f.days.first?.sunset == nil)
    }

    /// Santiago de Chile adelanta la hora la medianoche del 6 de septiembre: ese día empieza a la 1:00, y el servicio sigue contando con el desfase viejo.
    @Test func daysInACityThatChangesAtMidnight() async throws {
        let santiago = WeatherPlace(name: "Santiago", latitude: -33.45, longitude: -70.67, timeZone: "America/Santiago")
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let times = [5, 6, 7].map { Int(utc.date(from: DateComponents(year: 2026, month: 9, day: $0, hour: 4))!.timeIntervalSince1970) }
        let f = try await FakeServer(.text(#"{"utc_offset_seconds":-14400,"daily":{"time":\#(times),"weather_code":[0,1,2]}}"#)).reader.forecast(for: santiago, now: now)
        #expect(f.days.map { santiago.calendar.component(.day, from: $0.date) } == [5, 6, 7])
        #expect(f.days.allSatisfy { $0.date == santiago.calendar.startOfDay(for: $0.date) })
    }

    /// Un wifi que pide entrar por una página propia corta el cifrado: no es que el servicio conteste mal.
    @Test(arguments: [URLError.Code.serverCertificateUntrusted, .secureConnectionFailed, .serverCertificateHasUnknownRoot, .serverCertificateHasBadDate, .serverCertificateNotYetValid])
    func interceptedConnectionIsNoConnection(code: URLError.Code) async {
        await #expect(throws: WeatherError.offline) { try await FakeServer(Reply(error: code)).reader.forecast(for: madrid, now: now) }
    }

    /// Respuesta real del 23-12-2026: ocho de las diez son «Vilanova, Galicia, España», y tres de la misma provincia.
    @Test func placesWithTheSameNameCanBeToldApart() async throws {
        let found = try await FakeServer(.fixture("vilanova")).reader.search("Vilanova")
        #expect(found.count == 10)
        #expect(Set(found.map(\.detail)).count == 10)
        #expect(found.map(\.detail).contains("Celanova, Provincia de Ourense, España"))
        #expect(found[1].detail == "Provincia de Tete, Mozambique")
    }

    @Test func realCitySample() async throws {
        let found = try await FakeServer(.fixture("leon")).reader.search("León")
        #expect(found.map(\.name) == ["León", "León", "Leon", "León de los Aldama"])
        #expect(found[1] == WeatherPlace(name: "León", region: "Comunidad Autónoma de Castilla y León", country: "España",
                                         latitude: 42.6, longitude: -5.57, timeZone: "Europe/Madrid"))
        // Lo que contesta de verdad cuando no hay nada.
        #expect(try await FakeServer(.text(#"{"generationtime_ms":0.137192}"#)).reader.search("zzxxqqvv") == [])
    }

    @Test func rowsComeOutInOrderAndOnce() async throws {
        let t = 1_797_980_400
        let f = try await FakeServer(.text("""
        {"utc_offset_seconds":3600,"hourly":{"time":[\(t + 3600),\(t),\(t)],"temperature_2m":[2,1,9]},
         "daily":{"time":[\(t + 86400),\(t)],"weather_code":[2,1]}}
        """)).reader.forecast(for: madrid, now: now)
        #expect(f.hours.map(\.temperature) == [1, 2])
        #expect(f.days.map(\.code) == [1, 2])
    }

    @Test(arguments: [("-5", 0), ("nan", nil), ("inf", nil), ("Wed, 23 Dec 2026 12:00:00 GMT", nil), (" 60 ", 60)] as [(String, TimeInterval?)])
    func strangeWaits(header: String, expected: TimeInterval?) async {
        let server = FakeServer(Reply(status: 429, headers: ["Retry-After": header]))
        await #expect(throws: WeatherError.rateLimited(retryAfter: expected)) { try await server.reader.forecast(for: madrid, now: now) }
    }

    @Test func cancellingIsNotAFailure() async {
        await #expect(throws: CancellationError.self) { try await FakeServer(Reply(error: .cancelled)).reader.forecast(for: madrid, now: now) }
    }

    @Test func impossiblePlacesAreDropped() async throws {
        let bad = #"{"name":"A","latitude":91,"longitude":0,"timezone":"UTC"},{"name":"B","latitude":0,"longitude":181,"timezone":"UTC"},{"name":"C","latitude":0,"longitude":0,"timezone":"Marte/Base"}"#
        #expect(try await FakeServer(.text(#"{"results":[\#(bad)]}"#)).reader.search("Lugo") == [])
    }

    @Test func repeatedPlacesAppearOnce() async throws {
        let one = #"{"name":"Lugo","latitude":43.009,"longitude":-7.56,"timezone":"Europe/Madrid"}"#
        let near = #"{"name":"Lugo","latitude":43.011,"longitude":-7.56,"timezone":"Europe/Madrid"}"#
        #expect(try await FakeServer(.text(#"{"results":[\#(one),\#(near)]}"#)).reader.search("Lugo").count == 1)
    }

    /// Un nombre copiado de otro sitio puede traer la tilde suelta.
    @Test func looseAccentsAreJoined() async throws {
        let server = FakeServer(.text(#"{"generationtime_ms":0.2}"#))
        _ = try await server.reader.search("Leo\u{301}n")
        #expect(server.requests.first?.url?.query(percentEncoded: true)?.hasPrefix("name=Le%C3%B3n&") == true)
    }

    @Test func onlyGenericHeaders() async throws {
        let server = FakeServer(.fixture("madrid"))
        _ = try await server.reader.forecast(for: madrid, now: now)
        _ = try? await server.reader.search("Lugo")
        #expect(server.requests.count == 2)
        for r in server.requests {
            var headers = r.allHTTPHeaderFields ?? [:]
            headers["X-Test"] = nil
            #expect(headers == ["User-Agent": "weather-client/1.0", "Accept-Language": "es", "Accept": "application/json"])
            #expect(r.httpBody == nil && r.httpBodyStream == nil)
        }
    }
}

@Suite(.timeLimit(.minutes(1))) struct ReviewStoreTests {
    let start = at(12, 23, 12)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    @Test func lateAnswerOfTheOldCityIsDropped() async {
        let reader = SlowReader(), store = WeatherStore(directory: directory, reader: reader)
        await store.choose(madrid)
        async let old = store.refresh(now: start)
        await reader.arrive(0)
        await store.choose(lugo)
        #expect(reader.cancelled == [0], "Lo de la ciudad vieja ya no hace falta")
        async let new = store.refresh(now: start + 10)
        await reader.arrive(1)
        reader.answer(1)
        _ = await new
        reader.answer(0)
        _ = await old
        #expect(await store.state.forecast?.place == lugo)
        #expect(await WeatherStore(directory: directory, reader: reader).state.forecast?.place == lugo)
    }

    /// Madrid, Lugo y otra vez Madrid: la primera respuesta es de la misma ciudad, pero más vieja.
    @Test(arguments: [nil, WeatherError.server(status: 500), .offline]) func goingBackToACityDoesNotReviveItsOldAnswer(late: WeatherError?) async {
        let reader = SlowReader(), store = WeatherStore(directory: nil, reader: reader)
        await store.choose(madrid)
        async let first = store.refresh(now: start)
        await reader.arrive(0)
        await store.choose(lugo)
        async let second = store.refresh(now: start + 10)
        await reader.arrive(1)
        await store.choose(madrid)
        async let third = store.refresh(now: start + 20)
        await reader.arrive(2)
        reader.answer(2)
        #expect(await third.forecast?.fetchedAt == start + 20)
        reader.answer(0, late)
        reader.answer(1)
        _ = await (first, second)
        let state = await store.state
        #expect(state.forecast?.fetchedAt == start + 20)
        #expect(state.problem == nil)
        // Y sigue contando la media hora desde la lectura buena.
        reader.hurry()
        await store.refresh(now: start + 60)
        #expect(reader.count == 3)
    }

    @Test func waitingCallersShareTheSameReading() async {
        let reader = SlowReader(), store = WeatherStore(directory: nil, reader: reader)
        await store.choose(madrid)
        async let a = store.refresh(now: start)
        await reader.arrive(0)
        reader.hurry()
        async let b = store.refresh(now: start + 3600)
        try? await Task.sleep(for: .milliseconds(30))
        reader.answer(0)
        let (x, y) = await (a, b)
        #expect(x.forecast?.fetchedAt == start && x == y)
        #expect(reader.count == 1)
    }

    /// El servicio no siempre dice cuánto esperar. Cambiar de ciudad no puede ser la forma de saltárselo.
    @Test func rateLimitWithoutATimeAlsoHoldsAfterChangingCity() async {
        let server = FakeServer(Reply(status: 429))
        let store = WeatherStore(directory: nil, reader: server.reader)
        await store.choose(madrid)
        await store.refresh(now: start)
        await store.choose(lugo)
        let state = await store.refresh(now: start + 60)
        #expect(server.requests.count == 1)
        #expect(state.problem == .rateLimited(retryAfter: nil), "Hay que poder explicar por qué no hay datos")
        server.answer(.fixture("madrid"))
        #expect(await store.refresh(now: start + 1800).problem == nil)
        #expect(server.requests.count == 2)
    }

    @Test func lateRateLimitOfTheOldCityAlsoCounts() async {
        let reader = SlowReader(), store = WeatherStore(directory: directory, reader: reader)
        await store.choose(madrid)
        async let old = store.refresh(now: start)
        await reader.arrive(0)
        await store.choose(lugo)
        reader.answer(0, .rateLimited(retryAfter: 7200))
        _ = await old
        reader.hurry()
        await store.refresh(now: start + 60)
        await WeatherStore(directory: directory, reader: reader).refresh(now: start + 120)
        #expect(reader.count == 1)
        #expect(await store.refresh(now: start + 7200).forecast?.place == lugo)
    }

    @Test func absurdWaitsHaveALimit() async {
        let server = FakeServer(Reply(status: 429, headers: ["Retry-After": "999999999"]))
        let store = WeatherStore(directory: nil, reader: server.reader)
        await store.choose(madrid)
        await store.refresh(now: start)
        await store.refresh(now: start + 86399)
        #expect(server.requests.count == 1)
        await store.refresh(now: start + 86400)
        #expect(server.requests.count == 2)
        // Con el reloj devuelto a su sitio, la espera apuntada en el futuro no vale.
        await store.refresh(now: start - 86400)
        #expect(server.requests.count == 3)
    }

    @Test func cancelledReadingLeavesNoTrace() async {
        let server = FakeServer(Reply(error: .cancelled))
        let store = WeatherStore(directory: nil, reader: server.reader)
        await store.choose(madrid)
        #expect(await store.refresh(now: start).problem == nil)
        server.answer(.fixture("madrid"))
        #expect(await store.refresh(now: start + 1).forecast != nil)
    }

    /// La app se cierra con la primera lectura a medias.
    @Test func interruptedFirstReadingIsTriedAgain() async {
        let reader = SlowReader(), store = WeatherStore(directory: directory, reader: reader)
        await store.choose(madrid)
        async let lost = store.refresh(now: start)
        await reader.arrive(0)

        let server = FakeServer(.fixture("madrid"))
        let reopened = WeatherStore(directory: directory, reader: server.reader)
        #expect(await reopened.refresh(now: start + 60).forecast != nil)
        reader.answer(0, .timeout)
        _ = await lost
    }

    @Test func clockSetBackReadsAgain() async {
        let server = FakeServer(.fixture("madrid"))
        let store = WeatherStore(directory: nil, reader: server.reader)
        await store.choose(madrid)
        await store.refresh(now: start + 30 * 86400)
        #expect(await store.refresh(now: start).forecast?.fetchedAt == start)
        await store.refresh(now: start + 60)
        #expect(server.requests.count == 2)
    }

    @Test func removingTheCityLeavesNothingBehind() async throws {
        let store = WeatherStore(directory: directory, reader: FakeServer(.fixture("madrid")).reader)
        await store.choose(madrid)
        await store.refresh(now: start)
        await store.choose(nil)
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        for file in files {
            let text = try String(contentsOf: directory.appendingPathComponent(file), encoding: .utf8)
            #expect(!text.contains("Madrid") && !text.contains("40.42"))
        }
        #expect(files.allSatisfy { $0 == "weather.json" })
    }

    /// El nombre llega con la lectura a medias: lo leído no puede quedarse con el de antes.
    @Test func newNameDuringAReading() async {
        let reader = SlowReader(), store = WeatherStore(directory: nil, reader: reader)
        await store.choose(madrid)
        async let old = store.refresh(now: start)
        await reader.arrive(0)
        var renamed = madrid
        renamed.name = "Otro nombre"
        await store.choose(renamed)
        async let new = store.refresh(now: start + 1)
        await reader.arrive(1)
        reader.answer(1)
        reader.answer(0)
        _ = await (old, new)
        #expect(await store.state.forecast?.place == renamed)
    }
}
