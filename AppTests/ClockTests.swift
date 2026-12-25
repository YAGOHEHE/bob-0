import Foundation
import NimbusCore
import Testing

private var madrid: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    return c
}()

private func at(_ hour: Int, _ minute: Int = 0, second: Int = 0) -> Date {
    madrid.date(from: DateComponents(year: 2027, month: 1, day: 13, hour: hour, minute: minute, second: second))!
}

private let ready = ClockConditions(isPluggedIn: true, isLandscape: true)

@Suite struct ClockGateTests {
    @Test func entersByItselfOnlyWithEverything() {
        for change in [\ClockConditions.isPluggedIn, \.isLandscape, \.isFullScreen, \.isInFront] {
            var c = ready, gate = ClockGate()
            c[keyPath: change] = false
            gate.update(c)
            #expect(!gate.isOn)
        }
        var gate = ClockGate(), typing = ready
        typing.isBusy = true
        gate.update(typing)
        #expect(!gate.isOn)
        gate.update(ready)
        #expect(gate.entry == .charger)
        // Una vez dentro, lo que se escriba por debajo no lo echa, ni el perder el primer plano.
        var away = typing
        away.isInFront = false
        gate.update(away)
        #expect(gate.entry == .charger)
    }

    /// Al pasar a segundo plano, iPadOS mide la app girada para sus fotos: ni saca del reloj ni hace olvidar «Salir».
    @Test func behindOtherAppsNothingChanges() {
        var away = ready
        away.isInFront = false
        away.isLandscape = false
        var button = ClockGate()
        button.pressButton(ready)
        button.update(away)
        #expect(button.entry == .button)
        var held = ClockGate()
        held.update(ready)
        held.leave()
        held.update(away)
        held.update(ready)
        #expect(!held.isOn)
    }

    /// Un enlace pide otra pantalla antes de que el reloj haya llegado a salir.
    @Test func leavingBeforeEnteringAlsoHolds() {
        var gate = ClockGate()
        gate.leave()
        gate.update(ready)
        #expect(!gate.isOn)
    }

    @Test func buttonNeedsTheWholeScreen() {
        var gate = ClockGate(), c = ready
        c.isFullScreen = false
        gate.pressButton(c)
        #expect(!gate.isOn)
    }

    @Test func leavesOnUnplugRotationOrSplit() {
        for change in [\ClockConditions.isPluggedIn, \.isLandscape, \.isFullScreen] {
            var c = ready, gate = ClockGate()
            gate.update(ready)
            c[keyPath: change] = false
            gate.update(c)
            #expect(!gate.isOn)
        }
    }

    @Test func buttonWorksWithoutChargerAndIgnoresUnplugging() {
        var gate = ClockGate(), c = ready
        c.isPluggedIn = false
        gate.pressButton(c)
        #expect(gate.entry == .button)
        gate.update(c)
        #expect(gate.isOn)
        c.isLandscape = false
        gate.update(c)
        #expect(!gate.isOn)
        gate.pressButton(c)
        #expect(!gate.isOn)
    }

    @Test func afterLeavingWaitsForUnplugOrRotation() {
        for change in [\ClockConditions.isPluggedIn, \.isLandscape] {
            var gate = ClockGate(), c = ready
            gate.update(ready)
            gate.leave()
            gate.update(ready)
            #expect(!gate.isOn)
            c[keyPath: change] = false
            gate.update(c)
            gate.update(ready)
            #expect(gate.entry == .charger)
        }
    }
}

@Suite struct ClockFaceTests {
    @Test func turnsAlternateAndTasksKeepTheirs() {
        #expect(FocusFace.choose(kept: nil, last: nil) == .blocks)
        #expect(FocusFace.choose(kept: nil, last: "blocks") == .face)
        #expect(FocusFace.choose(kept: nil, last: "face") == .blocks)
        #expect(FocusFace.choose(kept: "face", last: "face") == .face)
    }

    @Test func focusWinsOverNight() {
        #expect(ClockScreen.choose(hasSession: false, isQuiet: false) == .day)
        #expect(ClockScreen.choose(hasSession: false, isQuiet: true) == .night)
        #expect(ClockScreen.choose(hasSession: true, isQuiet: true) == .focus)
    }

    @Test func quietHoursWrapMidnight() {
        func quiet(_ h: Int, _ m: Int) -> Bool { ClockRules.isQuiet(from: 22 * 60 + 30, to: 7 * 60 + 30, now: at(h, m), calendar: madrid) }
        #expect(!quiet(22, 29))
        #expect(quiet(22, 30))
        #expect(quiet(7, 29))
        #expect(!quiet(7, 30))
        #expect(!ClockRules.isQuiet(from: 60, to: 60, now: at(1), calendar: madrid))
    }

    @Test func orangeEdgeNeverCutsSmallText() {
        #expect(ClockRules.level(fractionLeft: 1) == 0)
        #expect(ClockRules.level(fractionLeft: 0) == 834)
        #expect(abs(ClockRules.level(fractionLeft: 0.6) - 333.6) < 0.001)
        for i in 0...1000 {
            let n = ClockRules.level(fractionLeft: Double(i) / 1000)
            #expect(!(n > 512 && n < 636) && !(n > 636 && n < 768))
        }
        #expect(ClockRules.headTop(level: 0) == -100)
        #expect(ClockRules.headTop(level: 334) == 66)
        #expect(ClockRules.headTop(level: 834) == 400)
    }

    @Test func minutesAndFraction() {
        #expect(ClockRules.minutes(0) == 0)
        #expect(ClockRules.minutes(1) == 1)
        #expect(ClockRules.minutes(1080) == 18)
        #expect(ClockRules.fractionLeft(left: 1080, total: 1800) == 0.6)
        #expect(ClockRules.fractionLeft(left: 99, total: 0) == 0)
    }

    @Test func movesFourPointsEveryFewMinutes() {
        var seen: Set<String> = []
        for i in 0..<4 {
            let o = ClockRules.burnInOffset(now: at(13).addingTimeInterval(Double(i) * 180))
            #expect(o.x <= 4 && o.y <= 4)
            seen.insert("\(o.x),\(o.y)")
        }
        #expect(seen.count == 4)
    }

    @Test func lineUnderTheHour() {
        func event(_ title: String, _ hour: Int, _ location: String?) -> DayEvent {
            DayEvent(id: title, title: title, start: at(hour, 30), end: at(hour + 1, 30), location: location)
        }
        #expect(ClockRules.line(events: [event("Física", 15, "Aula 12"), event("Inglés", 17, nil)], now: at(13), calendar: madrid) == "Física a las 15:30 en el aula 12")
        #expect(ClockRules.line(events: [event("Inglés", 17, "https://example.com/x")], now: at(13), calendar: madrid) == "Inglés a las 17:30")
        #expect(ClockRules.line(events: [event("Física", 9, nil)], now: at(13), calendar: madrid) == "Nada más por hoy")
    }
}

@Suite struct ClockAlertTests {
    private let settings = AppSettings()

    private func snapshot(_ location: String?) -> Snapshot {
        var s = Snapshot(generatedAt: at(15))
        s.events = [DayEvent(id: "f", title: "Física", start: at(15, 30), end: at(16, 30), location: location)]
        return s
    }

    private func next(_ current: LeaveAlert?, _ s: Snapshot, _ now: Date, seen: Set<String> = [], settings: AppSettings? = nil) -> LeaveAlert? {
        LeaveAlert.next(current: current, seen: seen, snapshot: s, settings: settings ?? self.settings, now: now, calendar: madrid)
    }

    @Test func comesTenMinutesBeforeAndStaysUntilTheHour() throws {
        let s = snapshot("Aula 12")
        #expect(next(nil, s, at(15, 19)) == nil)
        let alert = try #require(next(nil, s, at(15, 20)))
        #expect(alert.headline(now: at(15, 20)) == "Sal en 10 minutos")
        #expect(alert.detail == "Física a las 15:30")
        // A menos de un minuto ya no sale de nuevo, pero el puesto sigue hasta la hora.
        #expect(next(alert, s, at(15, 29, second: 30)) == alert)
        #expect(alert.headline(now: at(15, 29, second: 30)) == "Sal en 1 minuto")
        #expect(next(alert, s, at(15, 30)) == nil)
    }

    @Test func okSilenceAndCancelRemoveIt() throws {
        let s = snapshot("Aula 12")
        let alert = try #require(next(nil, s, at(15, 20)))
        #expect(next(alert, s, at(15, 21), seen: [alert.id]) == nil)
        #expect(next(alert, Snapshot(generatedAt: at(15, 21)), at(15, 21)) == nil)
        var quiet = settings
        quiet.quietFrom = 15 * 60
        quiet.quietTo = 16 * 60
        #expect(next(alert, s, at(15, 21), settings: quiet) == nil)
    }

    @Test func brightnessIsAlwaysGivenBack() {
        var keeper = BrightnessKeeper()
        #expect(keeper.update(wantsDim: false, current: 0.7) == nil)
        #expect(keeper.update(wantsDim: true, current: 0.7) == 0)
        // Ya bajado: no se guarda el cero encima.
        #expect(keeper.update(wantsDim: true, current: 0) == nil)
        #expect(keeper.update(wantsDim: false, current: 0) == 0.7)
        #expect(keeper.update(wantsDim: false, current: 0.7) == nil)
    }

    @Test func brightnessLeftByADeadApp() {
        // Murió con la pantalla bajada y sigue bajada: se devuelve.
        var low = BrightnessKeeper(saved: 0.7)
        low.recover(current: 0)
        #expect(low.update(wantsDim: false, current: 0) == 0.7)
        // La persona, o el bloqueo, ya la han subido: lo viejo no la pisa, y de noche se baja otra vez.
        var raised = BrightnessKeeper(saved: 0.7)
        raised.recover(current: 0.4)
        #expect(raised.update(wantsDim: false, current: 0.4) == nil)
        #expect(raised.update(wantsDim: true, current: 0.4) == 0)
        #expect(raised.update(wantsDim: false, current: 0) == 0.4)
    }
}

@Suite struct TaskFocusTests {
    @Test func resumingKeepsFaceAndTotalAndStartingOverDoesNot() {
        var book = WorkBook()
        book.noteStart("a", seconds: 1800, resumed: false)
        book.focus["a"]?.face = "face"
        book.noteStart("a", seconds: 600, resumed: true)
        #expect(book.focus["a"] == TaskFocus(total: 1800, face: "face"))
        book.noteStart("a", seconds: 2700, resumed: false)
        #expect(book.focus["a"] == TaskFocus(total: 2700, face: nil))
    }

    @Test func oldBooksStillOpen() throws {
        let old = Data(#"{"drafts":{"m":"hola"}}"#.utf8)
        let book = try JSONDecoder().decode(WorkBook.self, from: old)
        #expect(book.drafts["m"] == "hola" && book.focus.isEmpty && book.lastFace == nil)
        var new = book
        new.lastFace = "blocks"
        new.focus["a"] = TaskFocus(total: 60, face: "blocks")
        #expect(try JSONDecoder().decode(WorkBook.self, from: JSONEncoder().encode(new)) == new)
    }
}
