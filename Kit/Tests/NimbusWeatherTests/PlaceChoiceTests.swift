import Foundation
import Testing
@testable import NimbusWeather

@Suite struct PlaceChoiceTests {
    let start = at(12, 23, 12)

    private func located(_ choice: inout PlaceChoice, _ p: Coordinate, _ name: PlaceName?, now: Date) {
        choice.located(p, name: name, macTimeZone: "Atlantic/Canary", now: now)
    }

    @Test func coordinatesAreRounded() {
        let c = point(40.416775, -3.703790)
        #expect(c.latitude == 40.42 && c.longitude == -3.7)
        #expect(Coordinate(latitude: 91, longitude: 0) == nil)
        #expect(Coordinate(latitude: 0, longitude: .nan) == nil)
        #expect(Coordinate(latitude: .infinity, longitude: 0) == nil)
    }

    @Test func distance() {
        #expect(abs(point(40, -3).kilometres(to: point(41, -3)) - 111.2) < 0.5)
        #expect(point(40, -3).kilometres(to: point(40, -3)) == 0)
        #expect(point(0, 179.99).kilometres(to: point(0, -179.99)) < 3)
    }

    @Test func onlyMoreThanFiveKilometresIsAnotherPlace() {
        var c = PlaceChoice()
        c.useAutomatic()
        located(&c, point(40.00, -3), PlaceName(name: "A"), now: start)
        // 0,04° son 4,4 km; 0,05° son 5,6 km.
        #expect(!c.needsName(point(40.04, -3)))
        located(&c, point(40.04, -3), PlaceName(name: "B"), now: start + 1800)
        #expect(c.automatic?.name == "A" && c.automatic?.latitude == 40)
        #expect(c.needsName(point(40.05, -3)))
        located(&c, point(40.05, -3), PlaceName(name: "B"), now: start + 3600)
        #expect(c.automatic?.name == "B" && c.automatic?.latitude == 40.05)
    }

    @Test func nameAndTimeZoneFallbacks() {
        var c = PlaceChoice()
        c.useAutomatic()
        located(&c, point(28.1, -15.4), nil, now: start)
        #expect(c.automatic?.name == "Tu ubicación" && c.automatic?.timeZone == "Atlantic/Canary")
        #expect(c.needsName(point(28.11, -15.4)))
        located(&c, point(28.11, -15.4), PlaceName(name: "Telde", timeZone: "Europe/Madrid"), now: start + 1800)
        #expect(c.automatic?.name == "Telde" && c.automatic?.timeZone == "Europe/Madrid")
        #expect(c.automatic?.latitude == 28.1)
        located(&c, point(41, 2), PlaceName(name: "", timeZone: "Marte/Olimpo"), now: start + 3600)
        #expect(c.automatic?.name == "Tu ubicación" && c.automatic?.timeZone == "Atlantic/Canary")
    }

    @Test func manualAndAutomatic() {
        var c = PlaceChoice(manual: madrid)
        #expect(c.mode == .manual && !c.isDue(now: start))
        c.useAutomatic()
        #expect(c.place == madrid && c.isDue(now: start))
        c.failed(.denied, now: start)
        #expect(c.place == madrid)
        #expect(c.notice == "Bob-0 no tiene permiso para usar la ubicación. Sigo con Madrid.")
        located(&c, point(41.39, 2.17), PlaceName(name: "Barcelona"), now: start)
        #expect(c.place?.name == "Barcelona" && c.notice == nil)
        c.failed(.timeout, now: start + 1800)
        #expect(c.place?.name == "Barcelona" && c.notice?.hasSuffix("Sigo con Barcelona.") == true)

        c.choose(madrid)
        #expect(c.mode == .manual && c.place == madrid && c.notice == nil)
        // Una lectura que llega ya en manual no toca nada.
        let before = c
        located(&c, point(10, 10), nil, now: start + 3600)
        c.failed(.timeout, now: start + 3600)
        #expect(c == before)
    }

    @Test func turningItOffKeepsWhatWasShown() {
        var c = PlaceChoice()
        c.useAutomatic()
        located(&c, point(41.39, 2.17), PlaceName(name: "Barcelona"), now: start)
        c.useManual()
        #expect(c.place?.name == "Barcelona" && c.automatic?.name == "Barcelona")
    }

    @Test func howOften() {
        var c = PlaceChoice()
        c.useAutomatic()
        located(&c, point(40, -3), nil, now: start)
        #expect(!c.isDue(now: start + 29 * 60))
        #expect(c.isDue(now: start + 30 * 60))
        #expect(c.isDue(now: start - 60))
        #expect(!c.isDue(now: start + 59, afterWake: true))
        #expect(c.isDue(now: start + 60, afterWake: true))
        // Sin lectura de por medio, no hay que esperar.
        c.useAutomatic()
        c.failed(.denied, now: start)
        #expect(c.isDue(now: start + 1))
        c.failed(.unavailable, now: start)
        #expect(!c.isDue(now: start + 1))
    }

    @Test func savedAndReadBack() throws {
        var c = PlaceChoice(manual: madrid)
        c.useAutomatic()
        located(&c, point(41.39, 2.17), PlaceName(name: "Barcelona"), now: start)
        c.failed(.timeout, now: start + 1800)
        #expect(try JSONDecoder().decode(PlaceChoice.self, from: JSONEncoder().encode(c)) == c)
    }

    private func decode(_ json: String) throws -> PlaceChoice {
        try JSONDecoder().decode(PlaceChoice.self, from: Data(json.utf8))
    }

    @Test func oldData() throws {
        let c = try decode(#"{"place":{"name":"Lugo","latitude":43.012345,"longitude":-7.555,"timeZone":"Europe/Madrid"},"lastAttempt":0}"#)
        #expect(c.mode == .manual && c.place?.name == "Lugo" && c.place?.latitude == 43.01)
    }

    @Test(arguments: ["{}", "[]", "3", "null", #"{"mode":"satelite"}"#, #"{"mode":7,"manual":"x","automatic":[1],"problem":"raro","lastAttempt":"ayer"}"#])
    func brokenDataIsManualAndEmpty(json: String) throws {
        #expect(try decode(json) == PlaceChoice())
    }

    @Test func oneBrokenPlaceDoesNotSpoilTheRest() throws {
        let c = try decode(#"""
        {"mode":"automatic",
         "manual":{"name":"Lugo","latitude":430,"longitude":0,"timeZone":"Europe/Madrid"},
         "automatic":{"name":"Vigo","latitude":42.2406,"longitude":-8.7207,"timeZone":"Europe/Madrid"}}
        """#)
        #expect(c.mode == .automatic && c.manual == nil)
        #expect(c.place?.latitude == 42.24 && c.place?.longitude == -8.72)
    }

    /// Leída a las 12:00; al volver del reposo, sin permiso; y enseguida lo vuelven a dar.
    @Test func permissionLostSoonAfterAReadingDoesNotHaveToWait() {
        var c = PlaceChoice()
        c.useAutomatic()
        for error in [LocationError.denied, .servicesOff, .notAsked] {
            located(&c, point(40, -3), PlaceName(name: "A"), now: start)
            c.failed(error, now: start + 120)
            #expect(c.isDue(now: start + 180), "\(error)")
        }
    }

    @Test func turningItOffDoesNotLeaveYourLocationAsACity() {
        var c = PlaceChoice()
        c.useAutomatic()
        located(&c, point(41.39, 2.17), nil, now: start)
        c.useManual()
        #expect(c.place == nil)
        // Con una ciudad de antes, se vuelve a ella.
        c = PlaceChoice(manual: madrid)
        c.useAutomatic()
        located(&c, point(41.39, 2.17), nil, now: start)
        c.useManual()
        #expect(c.place == madrid)
    }
}
