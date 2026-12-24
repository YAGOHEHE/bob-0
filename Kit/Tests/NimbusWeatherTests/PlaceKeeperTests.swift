import Foundation
import Testing
@testable import NimbusWeather

@MainActor @Suite struct PlaceKeeperTests {
    let start = at(12, 23, 12)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let location = FakeLocation()
    let naming = FakeNaming()
    let clock = FakeClock()

    private func keeper(previous: WeatherPlace? = madrid) -> PlaceKeeper {
        PlaceKeeper(directory: directory, previous: previous, location: location, naming: naming,
                    macTimeZone: { "Europe/Madrid" }, nameTimeout: .seconds(10), sleep: clock.sleep)
    }
    private func turnOn(_ k: PlaceKeeper, _ result: Result<Coordinate, LocationError>) async {
        let task = Task { await k.useAutomatic(now: start) }
        await until { location.waiting == 1 }
        location.answer(result)
        await task.value
    }

    @Test func startingUpInManualDoesNothing() async {
        let k = keeper()
        await k.refresh(now: start)
        await k.wake(now: start)
        #expect(location.calls.isEmpty && naming.asked.isEmpty)
        #expect(k.choice.place == madrid)
    }

    @Test func onlyThePersonCanCauseAPrompt() async {
        let k = keeper()
        await turnOn(k, .success(point(40.0712, -2.1364)))
        #expect(location.calls == [true])
        #expect(k.choice.place?.name == "Cuenca")
        #expect(naming.asked == [point(40.07, -2.14)])

        let tick = Task { await k.refresh(now: start + 1800) }
        await until { location.waiting == 1 }
        location.answer(.success(point(40.07, -2.14)))
        await tick.value
        #expect(location.calls == [true, false])
        // Mismo sitio: no se vuelve a preguntar el nombre.
        #expect(naming.asked.count == 1)
    }

    @Test func savedWithPrivatePermissionsAndReadBack() async throws {
        let k = keeper()
        await turnOn(k, .success(point(40.0712, -2.1364)))
        let file = directory.appendingPathComponent("location.json")
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        #expect((attributes[.posixPermissions] as? Int) == 0o600)
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(!text.contains("40.0712") && !text.contains("2.1364"))

        let again = keeper(previous: nil)
        #expect(again.choice == k.choice)
        await again.refresh(now: start + 60)
        #expect(location.calls.count == 1)
    }

    @Test func corruptFileFallsBackToPrevious() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: directory.appendingPathComponent("location.json"))
        #expect(keeper().choice == PlaceChoice(manual: madrid))
    }

    @Test func failureKeepsTheLastOneAndSaysIt() async {
        let k = keeper()
        await turnOn(k, .success(point(40.07, -2.14)))
        let tick = Task { await k.refresh(now: start + 1800) }
        await until { location.waiting == 1 }
        location.answer(.failure(.denied))
        await tick.value
        #expect(k.choice.place?.name == "Cuenca" && k.choice.problem == .denied)
        #expect(k.choice.notice?.hasSuffix("Sigo con Cuenca.") == true)
    }

    @Test func withoutNameItIsStillUsable() async {
        naming.answer(.failure(.unavailable))
        let k = keeper(previous: nil)
        await turnOn(k, .success(point(40.07, -2.14)))
        #expect(k.choice.place?.name == "Tu ubicación" && k.choice.place?.timeZone == "Europe/Madrid")
        #expect(k.choice.problem == nil)
    }

    @Test func nameThatNeverArrivesTimesOut() async {
        naming.hold()
        let k = keeper()
        let task = Task { await k.useAutomatic(now: start) }
        await until { location.waiting == 1 }
        location.answer(.success(point(40.07, -2.14)))
        await until { naming.isHeld && clock.pending == [.seconds(10)] }
        clock.expire(.seconds(10))
        await task.value
        #expect(k.choice.place?.name == "Tu ubicación")
        naming.release()
    }

    @Test func choosingWhileSearchingWinsOverALateFix() async {
        let k = keeper(previous: nil)
        let task = Task { await k.useAutomatic(now: start) }
        await until { location.waiting == 1 }
        k.choose(madrid)
        #expect(location.cancels >= 1)
        location.answer(.success(point(41.39, 2.17)))
        await task.value
        #expect(k.choice.mode == .manual && k.choice.place == madrid && k.choice.automatic == nil)
        #expect(naming.asked.isEmpty)
        #expect(keeper(previous: nil).choice == k.choice)
    }

    @Test func choosingWhileLookingUpTheNameWinsToo() async {
        naming.hold()
        let k = keeper(previous: nil)
        let task = Task { await k.useAutomatic(now: start) }
        await until { location.waiting == 1 }
        location.answer(.success(point(41.39, 2.17)))
        await until { naming.isHeld }
        k.choose(madrid)
        await task.value
        naming.release()
        await settle()
        #expect(k.choice.mode == .manual && k.choice.place == madrid && k.choice.automatic == nil)
    }

    @Test func lateFailureDoesNotMarkTheManualChoice() async {
        let k = keeper()
        let task = Task { await k.useAutomatic(now: start) }
        await until { location.waiting == 1 }
        k.useManual()
        location.answer(.failure(.denied))
        await task.value
        #expect(k.choice.problem == nil && k.choice.mode == .manual)
    }

    @Test func clearingForgetsBothCities() async {
        let k = keeper()
        await turnOn(k, .success(point(40.07, -2.14)))
        k.clear()
        #expect(k.choice == PlaceChoice())
        #expect(keeper().choice == PlaceChoice())
    }

    @Test func simultaneousRefreshesReadOnce() async {
        let k = keeper()
        await turnOn(k, .success(point(40.07, -2.14)))
        let a = Task { await k.refresh(now: start + 1800) }
        let b = Task { await k.wake(now: start + 1800) }
        await until { location.waiting == 1 }
        await settle()
        #expect(location.calls.count == 2)
        location.answer(.success(point(40.07, -2.14)))
        await a.value
        await b.value
    }

    /// De punta a punta con `DeviceLocation` y la fuente falsa: el permiso se quita a mitad.
    @Test func deniedHalfway() async {
        let source = FakeSource(.notDetermined)
        let device = DeviceLocation(source: source, sleep: clock.sleep)
        let k = PlaceKeeper(directory: nil, previous: madrid, location: device, naming: naming, sleep: clock.sleep)
        await k.refresh(now: start)
        #expect(source.asked == 0)
        let task = Task { await k.useAutomatic(now: start) }
        await until { source.asked == 1 }
        #expect(k.status == .searching)
        source.grant(.authorized)
        source.grant(.denied)
        await task.value
        #expect(k.status == .denied && k.choice.problem == .denied && k.choice.place == madrid)
        await k.refresh(now: start + 1)
        #expect(source.asked == 1 && source.reads == 1)
    }

    @Test func theSameFailureIsNotWrittenEveryMinute() async throws {
        let k = keeper()
        await turnOn(k, .failure(.denied))
        let file = directory.appendingPathComponent("location.json")
        try FileManager.default.removeItem(at: file)
        let tick = Task { await k.refresh(now: start + 60) }
        await until { location.waiting == 1 }
        location.answer(.failure(.denied))
        await tick.value
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    /// Con el permiso quitado se ve al minuto, no a la media hora, y diciendo por qué.
    @Test func permissionRemovedBetweenReadings() async {
        let source = FakeSource()
        let k = PlaceKeeper(directory: nil, location: DeviceLocation(source: source, sleep: clock.sleep), naming: naming, sleep: clock.sleep)
        let task = Task { await k.useAutomatic(now: start) }
        await until { source.reads == 1 }
        source.send(.located(point(40.07, -2.14)))
        await task.value
        source.permission = .denied
        source.enabled = false
        await k.refresh(now: start + 60)
        #expect(k.choice.problem == .servicesOff)
        source.permission = .authorized
        source.enabled = true
        let again = Task { await k.refresh(now: start + 120) }
        await until { source.reads == 2 }
        #expect(source.reads == 2)
        source.send(.located(point(40.07, -2.14)))
        await again.value
        #expect(k.choice.problem == nil && k.choice.place?.name == "Cuenca")
    }

    @Test func wakingUpNeverPrompts() async {
        let k = keeper()
        await turnOn(k, .success(point(40.07, -2.14)))
        let wake = Task { await k.wake(now: start + 60) }
        await until { location.waiting == 1 }
        location.answer(.success(point(40.07, -2.14)))
        await wake.value
        #expect(location.calls == [true, false])
    }

    /// Cancelada en cualquier momento, lo que llegue después no cuenta; y se recuerda al volver a abrir.
    @Test(arguments: [Result<Coordinate, LocationError>.success(point(41.39, 2.17)), .failure(.timeout)])
    func nothingCountsAfterCancelling(late: Result<Coordinate, LocationError>) async {
        let k = keeper()
        let task = Task { await k.useAutomatic(now: start) }
        await until { location.waiting == 1 }
        k.cancel(now: start + 5)
        #expect(location.cancels >= 1)
        location.answer(late)
        await task.value
        #expect(k.choice.mode == .automatic && k.choice.automatic == nil && k.choice.problem == nil)
        let again = keeper()
        #expect(again.choice == k.choice && !again.isDue(now: start + 60) && again.isDue(now: start + 1805))
    }

    @Test func cancellingTheNameLeavesNoPlace() async {
        naming.hold()
        let k = keeper()
        let task = Task { await k.useAutomatic(now: start) }
        await until { location.waiting == 1 }
        location.answer(.success(point(41.39, 2.17)))
        await until { naming.isHeld }
        k.cancel(now: start + 5)
        await task.value
        naming.release()
        await settle()
        #expect(k.choice.automatic == nil && k.choice.place == madrid)
    }

    @Test func cancellingNothingChangesNothing() async {
        let k = keeper()
        await turnOn(k, .success(point(40.07, -2.14)))
        let before = k.choice
        k.cancel(now: start + 600)
        #expect(k.choice == before)
    }

    @Test func turningItOffOrClearingStopsTheSearch() async {
        for stop in [PlaceKeeper.useManual, PlaceKeeper.clear] {
            let k = keeper(), before = location.cancels
            let task = Task { await k.useAutomatic(now: start) }
            await until { location.waiting == 1 }
            let started = location.cancels
            stop(k)()
            #expect(location.cancels == started + 1 && started >= before)
            location.answer(.success(point(41.39, 2.17)))
            await task.value
            #expect(k.choice.mode == .manual && k.choice.automatic == nil)
        }
    }
}
