import Foundation
import Testing
@testable import NimbusWeather

@Suite struct StoreTests {
    let start = at(12, 23, 12)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    @Test func noPlaceNoRequest() async {
        let server = FakeServer(.fixture("madrid"))
        let store = WeatherStore(directory: directory, reader: server.reader)
        let state = await store.refresh(now: start)
        #expect(state == WeatherState(place: nil, forecast: nil, problem: nil))
        #expect(server.requests.isEmpty)
    }

    @Test func atMostEveryThirtyMinutesAlsoAfterRelaunch() async throws {
        let server = FakeServer(.fixture("madrid"))
        let store = WeatherStore(directory: directory, reader: server.reader)
        await store.choose(madrid)
        #expect(await store.refresh(now: start).forecast?.fetchedAt == start)
        await store.refresh(now: start + 29 * 60)
        #expect(server.requests.count == 1)

        let again = WeatherStore(directory: directory, reader: server.reader)
        #expect(await again.state.forecast?.fetchedAt == start)
        await again.refresh(now: start + 29 * 60)
        #expect(server.requests.count == 1)
        #expect(await again.refresh(now: start + 30 * 60).forecast?.fetchedAt == start + 30 * 60)
        #expect(server.requests.count == 2)

        let attributes = try FileManager.default.attributesOfItem(atPath: directory.appendingPathComponent("weather.json").path)
        #expect((attributes[.posixPermissions] as? Int) == 0o600)
    }

    @Test func simultaneousCallsMakeOneRequest() async {
        let server = FakeServer(.fixture("madrid"))
        let store = WeatherStore(directory: nil, reader: server.reader)
        await store.choose(madrid)
        async let a = store.refresh(now: start)
        async let b = store.refresh(now: start)
        let (first, second) = await (a, b)
        #expect(first.forecast != nil && first == second)
        #expect(server.requests.count == 1)
    }

    @Test func failureKeepsLastReadingAndWaits() async {
        let server = FakeServer(.fixture("madrid"))
        let store = WeatherStore(directory: directory, reader: server.reader)
        await store.choose(madrid)
        await store.refresh(now: start)
        server.answer(Reply(status: 500))
        let failed = await store.refresh(now: start + 3600)
        #expect(failed.problem == .server(status: 500))
        #expect(failed.forecast?.fetchedAt == start)
        await store.refresh(now: start + 3700)
        #expect(server.requests.count == 2)
        #expect(await WeatherStore(directory: directory, reader: server.reader).state.problem == .server(status: 500))
    }

    @Test func offlineDoesNotCountAsAnAttempt() async {
        let server = FakeServer(Reply(error: .notConnectedToInternet))
        let store = WeatherStore(directory: nil, reader: server.reader)
        await store.choose(madrid)
        #expect(await store.refresh(now: start).problem == .offline)
        server.answer(.fixture("madrid"))
        let state = await store.refresh(now: start + 60)
        #expect(state.problem == nil && state.forecast != nil)
    }

    @Test func rateLimitIsObeyedEvenAfterChangingCity() async {
        let server = FakeServer(Reply(status: 429, headers: ["Retry-After": "7200"]))
        let store = WeatherStore(directory: nil, reader: server.reader)
        await store.choose(madrid)
        await store.refresh(now: start)
        await store.choose(WeatherPlace(name: "Lugo", latitude: 43, longitude: -7.5, timeZone: "Europe/Madrid"))
        await store.refresh(now: start + 3600)
        #expect(server.requests.count == 1)
        await store.refresh(now: start + 7200)
        #expect(server.requests.count == 2)
    }

    @Test func samePointWithANewNameKeepsTheReading() async {
        let server = FakeServer(.fixture("madrid"))
        let store = WeatherStore(directory: directory, reader: server.reader)
        await store.choose(madrid)
        await store.refresh(now: start)
        var renamed = madrid
        renamed.name = "Otro nombre"
        await store.choose(renamed)
        let state = await store.refresh(now: start + 60)
        #expect(state.place == renamed && state.forecast?.place == renamed && state.forecast?.fetchedAt == start)
        #expect(server.requests.count == 1)
        #expect(await WeatherStore(directory: directory, reader: server.reader).state.place == renamed)
    }

    @Test func changingOrRemovingCity() async {
        let server = FakeServer(.fixture("madrid"))
        let store = WeatherStore(directory: directory, reader: server.reader)
        await store.choose(madrid)
        await store.refresh(now: start)
        await store.choose(madrid)
        #expect(await store.state.forecast != nil)
        let lugo = WeatherPlace(name: "Lugo", latitude: 43.01, longitude: -7.55, timeZone: "Europe/Madrid")
        await store.choose(lugo)
        #expect(await store.state.forecast == nil)
        #expect(await store.refresh(now: start + 60).forecast?.place == lugo)
        await store.choose(nil)
        await store.refresh(now: start + 7200)
        #expect(server.requests.count == 2)
        #expect(await WeatherStore(directory: directory, reader: server.reader).state.place == nil)
    }

    @Test func corruptFileCountsAsMissing() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: directory.appendingPathComponent("weather.json"))
        #expect(await WeatherStore(directory: directory, reader: FakeServer(Reply()).reader).state.place == nil)
    }

    /// Lo que haya en el disco con más decimales no se queda así ni pasa a `location.json`.
    @Test func placesReadFromDiskAreRounded() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(#"{"place":{"name":"Lugo","latitude":43.012345,"longitude":-7.555678,"timeZone":"Europe/Madrid"}}"#.utf8)
            .write(to: directory.appendingPathComponent("weather.json"))
        let place = await WeatherStore(directory: directory, reader: FakeServer(Reply()).reader).state.place
        #expect(place?.latitude == 43.01 && place?.longitude == -7.56)
    }
}
