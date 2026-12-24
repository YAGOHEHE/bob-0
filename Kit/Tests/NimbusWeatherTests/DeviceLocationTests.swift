import Foundation
import Testing
@testable import NimbusWeather

@MainActor @Suite struct DeviceLocationTests {
    let clock = FakeClock()
    let here = point(40.42, -3.70)

    private func device(_ source: FakeSource) -> DeviceLocation {
        DeviceLocation(source: source, fixTimeout: .seconds(20), permissionTimeout: .seconds(120), sleep: clock.sleep)
    }
    private func search(_ device: DeviceLocation, asking: Bool = true) -> Task<Coordinate, any Error> {
        Task { try await device.locate(askingPermission: asking) }
    }
    private func error(of task: Task<Coordinate, any Error>) async -> LocationError? {
        do { _ = try await task.value; return nil } catch { return error as? LocationError }
    }

    @Test func creatingItAsksNothing() async {
        let source = FakeSource(.notDetermined)
        let device = device(source)
        await settle()
        #expect(device.status == .notAsked)
        #expect(source.asked == 0 && source.reads == 0)
    }

    @Test func asksThenReadsOnce() async throws {
        let source = FakeSource(.notDetermined)
        let device = device(source)
        let task = search(device)
        await until { source.asked == 1 }
        #expect(device.status == .searching && source.reads == 0)
        // CoreLocation avisa del estado actual al crear el gestor: aún sin decidir, se sigue esperando.
        source.send(.permissionChanged(.notDetermined))
        source.grant(.authorized)
        #expect(source.reads == 1)
        source.send(.located(here))
        #expect(try await task.value == here)
        #expect(device.status == .found(here) && source.stops == 1)
    }

    @Test func withoutAskingNeverPrompts() async {
        let source = FakeSource(.notDetermined)
        let device = device(source)
        #expect(await error(of: search(device, asking: false)) == .notAsked)
        #expect(source.asked == 0 && device.status == .notAsked)
    }

    @Test func userCallJoiningASilentOneCanPrompt() async {
        let source = FakeSource(.notDetermined)
        let device = device(source)
        let silent = search(device, asking: false), loud = search(device)
        await until { source.asked == 1 }
        #expect(source.asked == 1)
        source.grant(.denied)
        #expect(await error(of: silent) == .denied)
        #expect(await error(of: loud) == .denied)
        #expect(device.status == .denied)
    }

    @Test func deniedBeforehandAndRevokedLater() async throws {
        let source = FakeSource(.denied)
        let device = device(source)
        #expect(await error(of: search(device)) == .denied)
        #expect(source.asked == 0 && source.reads == 0)

        source.permission = .authorized
        #expect(device.status == .notAsked)
        let task = search(device)
        await until { source.reads == 1 }
        source.send(.located(here))
        _ = try await task.value
        source.permission = .denied
        #expect(device.status == .denied)
    }

    @Test func permissionRemovedWhileReading() async {
        let source = FakeSource()
        let device = device(source)
        let task = search(device)
        await until { source.reads == 1 }
        source.grant(.denied)
        #expect(await error(of: task) == .denied)
        source.send(.located(here))
        #expect(device.status == .denied)
    }

    @Test func servicesOff() async {
        let source = FakeSource(.denied)
        source.enabled = false
        let device = device(source)
        #expect(await error(of: search(device)) == .servicesOff)
        #expect(device.status == .servicesOff && source.asked == 0)
    }

    @Test func failureAndTimeouts() async {
        let source = FakeSource()
        let device = device(source)
        let failing = search(device)
        await until { source.reads == 1 }
        source.send(.failed(.unavailable))
        #expect(await error(of: failing) == .unavailable)
        #expect(device.status == .failed(.unavailable))

        let slow = search(device)
        await until { source.reads == 2 && clock.pending.contains(.seconds(20)) }
        clock.expire(.seconds(20))
        #expect(await error(of: slow) == .timeout)
        #expect(device.status == .failed(.timeout) && source.stops == 2)
        source.send(.located(here))
        #expect(device.status == .failed(.timeout))
    }

    @Test func unansweredPromptHasItsOwnLongerWait() async {
        let source = FakeSource(.notDetermined)
        let device = device(source)
        let task = search(device)
        await until { source.asked == 1 && clock.pending == [.seconds(120)] }
        #expect(clock.pending == [.seconds(120)])
        clock.expire(.seconds(120))
        #expect(await error(of: task) == .notAsked)
        #expect(device.status == .notAsked)
    }

    @Test func cancelling() async {
        let source = FakeSource()
        let device = device(source)
        let first = search(device), second = search(device)
        await until { source.reads == 1 }
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        // Queda otro esperando: la lectura sigue.
        #expect(device.status == .searching && source.stops == 0)
        device.cancel()
        await #expect(throws: CancellationError.self) { try await second.value }
        #expect(device.status == .notAsked && source.stops == 1)

        let third = search(device)
        await until { source.reads == 2 }
        third.cancel()
        await #expect(throws: CancellationError.self) { try await third.value }
        #expect(source.stops == 2)
    }

    /// Quien pulsó el botón ya se ha ido: lo que queda es del temporizador, y no puede sacar el aviso.
    @Test func thePromptGoesAwayWithWhoAskedForIt() async {
        let source = FakeSource(.notDetermined)
        source.holdsServices = true
        let device = device(source)
        let silent = search(device, asking: false), loud = search(device)
        await until { source.isHeld }
        loud.cancel()
        await #expect(throws: CancellationError.self) { try await loud.value }
        source.releaseServices()
        await until { source.asked > 0 || device.status != .searching }
        #expect(source.asked == 0)
        // Si el aviso ha salido, nadie va a contestarlo: que la prueba no se quede colgada.
        device.cancel()
        #expect(await error(of: silent) == .notAsked)
    }

    @Test func servicesBackOnIsNoLongerOff() async {
        let source = FakeSource(.denied)
        source.enabled = false
        let device = device(source)
        #expect(await error(of: search(device)) == .servicesOff)
        source.enabled = true
        source.grant(.authorized)
        #expect(device.status == .notAsked)
    }

    @Test func whatArrivesWithoutASearchDoesNotCount() async throws {
        let source = FakeSource()
        let device = device(source)
        let task = search(device)
        await until { source.reads == 1 }
        source.send(.located(here))
        _ = try await task.value
        source.send(.failed(.unavailable))
        source.send(.located(point(10, 10)))
        #expect(device.status == .found(here))
    }

    /// Solo los cambios hechos fuera: ni el aviso que da CoreLocation al crear el gestor ni la respuesta que ya espera una búsqueda.
    @Test func permissionChangesOutsideASearchAreTold() async {
        let source = FakeSource(.notDetermined)
        let device = device(source)
        var told = 0
        device.onPermissionChange = { told += 1 }
        source.send(.permissionChanged(.notDetermined))
        #expect(told == 0)
        let task = search(device)
        await until { source.asked == 1 }
        source.grant(.denied)
        #expect(await error(of: task) == .denied)
        #expect(told == 0)
        source.grant(.authorized)
        #expect(told == 1 && device.isAuthorized)
    }
}
