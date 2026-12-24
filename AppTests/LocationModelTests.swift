import Foundation
import NimbusCore
import NimbusGoogle
import NimbusWeather
import Testing

private let madrid = WeatherPlace(name: "Madrid", country: "España", latitude: 40.42, longitude: -3.7, timeZone: "Europe/Madrid")

private struct Disconnected: AuthControlling {
    var hasClientFile: Bool { false }
    func importClientFile(_ url: URL) throws {}
    func state() async throws -> GoogleAuth.State { .notConnected }
    func connect() async throws -> Set<GoogleScope> { [] }
    func disconnect() async throws -> Bool { true }
}
private struct NoReading: GoogleReading {
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot { Snapshot(generatedAt: now) }
}
private struct AnyWeather: WeatherReading {
    func search(_ text: String) async throws -> [WeatherPlace] { [madrid] }
    func forecast(for place: WeatherPlace, now: Date) async throws -> Forecast { Forecast(place: place, fetchedAt: now, hours: [], days: []) }
}
private struct Naming: PlaceNaming {
    func name(for coordinate: Coordinate) async throws -> PlaceName { PlaceName(name: "Cuenca", timeZone: "Europe/Madrid") }
}
/// Contesta lo que diga `answer`; con nil se queda buscando hasta que se cancela.
@MainActor private final class Location: LocationProvider {
    var status = LocationStatus.notAsked
    var answer: Result<Coordinate, LocationError>? = .success(Coordinate(latitude: 40.07, longitude: -2.14)!)
    var isAuthorized = true
    var onPermissionChange: (() -> Void)?
    /// Como si el sistema tardase en cortar: la búsqueda cancelada no acaba hasta `finish`.
    var isSlowToStop = false
    /// Se llama al empezar cada búsqueda.
    var onLocate: () -> Void = {}
    private(set) var asked: [Bool] = []
    private var open: CheckedContinuation<Coordinate, any Error>?

    func locate(askingPermission: Bool) async throws -> Coordinate {
        asked.append(askingPermission)
        onLocate()
        if let answer { return try answer.get() }
        return try await withCheckedThrowingContinuation { open = $0 }
    }
    func cancel() { if !isSlowToStop { finish() } }
    func finish() {
        open?.resume(throwing: CancellationError())
        open = nil
    }
}

/// CoreLocation de mentira, para probar con `DeviceLocation` de verdad.
@MainActor private final class Source: LocationSource {
    var onEvent: ((LocationEvent) -> Void)?
    var permission: LocationPermission
    private(set) var prompts = 0
    private(set) var reads = 0
    init(_ permission: LocationPermission) { self.permission = permission }
    func servicesEnabled() async -> Bool { true }
    func requestPermission() { prompts += 1 }
    func requestLocation() {
        reads += 1
        onEvent?(.located(Coordinate(latitude: 40.07, longitude: -2.14)!))
    }
    func stop() {}
    func change(_ p: LocationPermission) { permission = p; onEvent?(.permissionChanged(p)) }
}

@MainActor @Suite struct LocationModelTests {
    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        var isLocked = false
    }

    private func model(_ location: any LocationProvider, clock: Clock = Clock(), front: @escaping () -> Void = {}) -> AppModel {
        var env = AppEnvironment(auth: Disconnected(), reader: NoReading())
        env.weatherReader = AnyWeather()
        env.weatherStore = WeatherStore(directory: nil, reader: AnyWeather())
        env.makePlaceKeeper = { PlaceKeeper(directory: nil, previous: $0, location: location, naming: Naming()) }
        env.now = { clock.now }
        env.isScreenLocked = { clock.isLocked }
        env.bringToFront = front
        return AppModel(environment: env)
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<2_000 where !condition() { try? await Task.sleep(for: .milliseconds(1)) }
    }

    @Test func alArrancarNoSeUbica() async {
        let location = Location(), model = model(location)
        await model.startAndWait()
        await model.tick()
        #expect(location.asked.isEmpty && model.placeChoice.mode == .manual && model.weather.place == nil)
    }

    @Test func soloElBotonPidePermiso() async {
        var fronts = 0
        let location = Location(), clock = Clock(), model = model(location, clock: clock) { fronts += 1 }
        await model.startAndWait()
        await model.useMyLocation()
        #expect(location.asked == [true] && fronts == 1 && !model.isLocating && model.locationNews == "Ubicación encontrada: Cuenca.")
        #expect(model.weather.place?.name == "Cuenca" && model.weather.forecast?.place.name == "Cuenca")
        await model.refreshWeather()
        #expect(location.asked == [true])
        clock.now += 1800
        await model.refreshWeather()
        #expect(location.asked == [true, false])
    }

    @Test func alVolverDelReposoNoSeEsperaLaMediaHora() async {
        let location = Location(), clock = Clock(), model = model(location, clock: clock)
        await model.startAndWait()
        await model.useMyLocation()
        clock.now += 120
        await model.cameBack()
        #expect(location.asked == [true])
        await model.cameBack(woke: true)
        #expect(location.asked == [true, false])
    }

    @Test func sinPermisoSigueLaCiudadElegida() async {
        let location = Location(), model = model(location)
        await model.startAndWait()
        await model.chooseCity(madrid)
        location.answer = .failure(.denied)
        await model.useMyLocation()
        #expect(model.placeChoice.problem == .denied && model.weather.place == madrid)
        #expect(model.locationNews == "Bob-0 no tiene permiso para usar la ubicación. Sigo con Madrid.")
    }

    @Test func seVeBuscandoYSePuedeCancelar() async {
        let location = Location(), model = model(location)
        await model.startAndWait()
        location.answer = nil
        let search = Task { await model.useMyLocation() }
        await waitUntil { !location.asked.isEmpty }
        #expect(model.isLocating && model.placeChoice.mode == .automatic && model.locationNews == nil)
        model.cancelLocating()
        await search.value
        #expect(!model.isLocating && model.placeChoice.mode == .automatic && model.placeChoice.problem == nil)
    }

    @Test func elegirCiudadMientrasBuscaApagaLaUbicacion() async {
        let location = Location(), model = model(location)
        await model.startAndWait()
        location.answer = nil
        let search = Task { await model.useMyLocation() }
        await waitUntil { !location.asked.isEmpty }
        await model.chooseCity(madrid)
        await search.value
        #expect(!model.isLocating && model.placeChoice.mode == .manual && model.weather.place == madrid)
    }

    @Test func apagarElInterruptorConservaLaCiudad() async {
        let location = Location(), model = model(location)
        await model.startAndWait()
        await model.useMyLocation()
        await model.stopUsingLocation()
        #expect(model.placeChoice.mode == .manual && model.weather.place?.name == "Cuenca")
    }

    /// Cancelar es cancelar: el temporizador no vuelve a empezar al minuto.
    @Test func trasCancelarSeEsperaLaMediaHora() async {
        let location = Location(), clock = Clock(), model = model(location, clock: clock)
        await model.startAndWait()
        location.answer = nil
        let search = Task { await model.useMyLocation() }
        await waitUntil { !location.asked.isEmpty }
        model.cancelLocating()
        #expect(!model.isLocating && model.placeChoice.lastAttempt == clock.now)
        await search.value
        location.answer = .success(Coordinate(latitude: 40.07, longitude: -2.14)!)
        clock.now += 60
        await model.tick()
        #expect(location.asked == [true])
        clock.now += 1800
        await model.tick()
        #expect(location.asked == [true, false] && model.weather.place?.name == "Cuenca")
    }

    /// El temporizador comprueba cada minuto si ya hay permiso. «Buscando» parpadearía en Ajustes, y VoiceOver lo leería.
    @Test func sinPermisoNoSeDiceQueSeBusca() async {
        let location = Location(), clock = Clock(), model = model(location, clock: clock)
        await model.startAndWait()
        location.answer = .failure(.denied)
        location.isAuthorized = false
        await model.useMyLocation()
        var shown: [Bool] = []
        location.onLocate = { shown.append(model.isLocating) }
        clock.now += 60
        await model.tick()
        location.isAuthorized = true
        clock.now += 60
        await model.tick()
        #expect(shown == [false, true] && !model.isLocating)
    }

    /// Lo que pide la pantalla: ir a Ajustes del Sistema, dar el permiso y volver.
    @Test func alDarElPermisoFueraSeUbicaSinEsperar() async {
        let source = Source(.denied), model = model(DeviceLocation(source: source))
        await model.startAndWait()
        await model.useMyLocation()
        #expect(model.locationStatus == .denied && source.reads == 0)
        source.change(.authorized)
        await waitUntil { model.weather.place != nil }
        #expect(source.reads == 1 && source.prompts == 0 && model.weather.place?.name == "Cuenca")
        source.change(.denied)
        await waitUntil { model.placeChoice.problem != nil }
        #expect(model.locationStatus == .denied && model.placeChoice.problem == .denied && model.weather.place?.name == "Cuenca")
    }

    @Test func enManualElPermisoNoCambiaNada() async {
        let source = Source(.notDetermined), model = model(DeviceLocation(source: source))
        await model.startAndWait()
        await model.chooseCity(madrid)
        source.change(.authorized)
        try? await Task.sleep(for: .milliseconds(30))
        #expect(source.reads == 0 && model.weather.place == madrid)
    }

    @Test func decidirQuitaBuscandoAlMomento() async {
        for stop in [{ (m: AppModel) in await m.chooseCity(madrid) }, { await $0.stopUsingLocation() }, { $0.cancelLocating() }] as [@MainActor (AppModel) async -> Void] {
            let location = Location(), model = model(location)
            await model.startAndWait()
            location.answer = nil
            location.isSlowToStop = true
            let search = Task { await model.useMyLocation() }
            await waitUntil { !location.asked.isEmpty }
            #expect(model.isLocating)
            await stop(model)
            #expect(!model.isLocating)
            location.finish()
            await search.value
            #expect(!model.isLocating)
        }
    }

    /// Con la pantalla bloqueada no se ubica. Al desbloquear, la vuelta del reposo sigue contando.
    @Test func conLaPantallaBloqueadaSeEspera() async {
        let location = Location(), clock = Clock(), model = model(location, clock: clock)
        await model.startAndWait()
        await model.useMyLocation()
        clock.isLocked = true
        clock.now += 120
        await model.cameBack(woke: true)
        location.onPermissionChange?()
        clock.now += 1800
        await model.tick()
        location.onPermissionChange?()
        try? await Task.sleep(for: .milliseconds(20))
        #expect(location.asked == [true])
        clock.now -= 1700
        clock.isLocked = false
        await model.cameBack()
        #expect(location.asked == [true, false])
    }

    /// Al abrir la app en automática se ve lo guardado mientras se vuelve a ubicar, y no sale el aviso.
    @Test func alAbrirSeVeLoGuardadoMientrasBusca() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let clock = Clock()
        func open(_ location: Location) -> AppModel {
            var env = AppEnvironment(auth: Disconnected(), reader: NoReading())
            env.weatherStore = WeatherStore(directory: folder, reader: AnyWeather())
            env.makePlaceKeeper = { PlaceKeeper(directory: folder, previous: $0, location: location, naming: Naming()) }
            env.now = { clock.now }
            env.isScreenLocked = { clock.isLocked }
            return AppModel(environment: env)
        }
        let first = open(Location())
        await first.startAndWait()
        await first.useMyLocation()
        clock.now += 3600
        // Abierta con la pantalla bloqueada, espera.
        clock.isLocked = true
        let locked = Location()
        await open(locked).startAndWait()
        #expect(locked.asked.isEmpty)
        clock.isLocked = false
        let location = Location()
        location.answer = nil
        let second = open(location)
        let start = Task { await second.startAndWait() }
        await waitUntil { !location.asked.isEmpty }
        #expect(location.asked == [false] && second.isLocating && second.placeChoice.mode == .automatic)
        #expect(second.weather.place?.name == "Cuenca" && second.weather.forecast != nil)
        second.cancelLocating()
        await start.value
    }
}
