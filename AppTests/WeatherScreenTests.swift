import CoreGraphics
import Foundation
import NimbusCore
import NimbusWeather
import Testing

private typealias Cases = WeatherScreenRenderCases

/// Una app con sus dobles: ni red, ni ubicación, ni disco.
@MainActor private func window(_ weather: WeatherState = Cases.state(), choice: PlaceChoice? = nil, recents: [SavedPlace] = [], sample: Bool = false) -> WindowModel {
    Cases.model(weather, placeChoice: choice, recents: recents, sample: sample)
}

private func city(_ name: String, _ latitude: Double) -> WeatherPlace {
    WeatherPlace(name: name, latitude: latitude, longitude: -3, timeZone: "Europe/Madrid")
}

@MainActor @Suite struct WeatherScreenModelTests {
    @Test(.timeLimit(.minutes(1))) func choosingACityKeepsTheOneYouLeave() async {
        let model = window()
        await model.chooseCity(city("Sevilla", 37.39))
        #expect(model.app.placeChoice.manual?.name == "Sevilla")
        #expect(model.recentCities.map(\.name) == ["Madrid"])
        await model.chooseCity(city("Bilbao", 43.26))
        #expect(model.recentCities.map(\.name) == ["Sevilla", "Madrid"])
    }

    @Test(.timeLimit(.minutes(1))) func onlySixRecentCitiesPlusTheCurrentOne() async {
        let model = window()
        for i in 0..<10 { await model.chooseCity(city("C\(i)", 36 + Double(i) / 2)) }
        #expect(model.app.settings.recentPlaces.count == WindowModel.recentCitiesLimit + 1)
        #expect(model.recentCities.count == WindowModel.recentCitiesLimit)
    }

    @Test func degreesAreOnlyNotedForTheCityOnScreen() {
        let other = SavedPlace(city("Sevilla", 37.39))
        let model = window(recents: [SavedPlace(SampleWeather.place), other])
        model.rememberWeather()
        #expect(model.app.settings.recentPlaces[0].temperature != nil)
        #expect(model.app.settings.recentPlaces[1] == other)
    }

    @Test func oldDegreesAreNotShown() {
        var saved = SavedPlace(SampleWeather.place)
        saved.temperature = 20
        saved.readAt = Cases.now
        #expect(saved.temperature(at: Cases.now.addingTimeInterval(3600))?.degrees == 20)
        #expect(saved.temperature(at: Cases.now.addingTimeInterval(7 * 3600)) == nil)
    }

    @Test(.timeLimit(.minutes(1))) func theSampleNeverTouchesThePlaceNorTheNetwork() async {
        let model = window(WeatherState(), sample: true)
        await model.chooseCity(city("Sevilla", 37.39))
        await model.useMyLocation()
        #expect(model.app.placeChoice.manual == nil)
        #expect(model.app.placeChoice.mode == .manual)
        #expect(model.app.settings.recentPlaces.isEmpty)
        #expect(model.weatherState.place == SampleWeather.place)
        guard case .ready = model.weatherBoard else { return #expect(Bool(false)) }
    }

    @Test(.timeLimit(.minutes(1))) func usingMyLocationGoesThroughTheApp() async {
        let model = window()
        await model.useMyLocation()
        #expect(model.app.placeChoice.mode == .automatic)
        // Sin ubicación de verdad no se encuentra nada, y se dice.
        #expect(model.app.placeChoice.problem == .unavailable)
        await model.stopUsingLocation()
        #expect(model.app.placeChoice.mode == .manual)
    }

    /// Lo reservado para una tarea va en el arco como en Hoy y en Semana.
    @Test func whatIsReservedTodayIsOnTheArc() {
        guard case .ready(let ready) = Cases.model(Cases.state(), reserved: Cases.reserved()).weatherBoard else { return #expect(Bool(false)) }
        #expect(ready.today.plans.filter(\.isReserved).map(\.start) == [1215])
        #expect(ready.today.plans.count == 4)
    }

    @Test func oldSettingsWithoutRecentCitiesStillLoad() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"agentName":"Sam"}"#.utf8))
        #expect(settings.agentName == "Sam")
        #expect(settings.recentPlaces.isEmpty)
    }
}

@Suite struct WeatherLayoutTests {
    static let sizes: [(CGFloat, CGFloat)] = [(400, 520), (420, 600), (760, 600), (1240, 780), (760, 520), (1600, 1000)]

    private func layout(_ w: CGFloat, _ h: CGFloat, first: Int = 505) -> WeatherLayout {
        WeatherLayout(width: w, height: h, gap: 14, themeRadius: 30, sunrise: 504, sunset: 1177, first: first, last: 1380)
    }

    @Test(arguments: sizes, [505, 390]) func theSunGoesAndComesBackByItsOwnArc(size: (CGFloat, CGFloat), first: Int) {
        let l = layout(size.0, size.1, first: first)
        for minute in stride(from: Double(first), through: 1380, by: 25) {
            let point = l.point(minute)
            #expect(point.x > 0 && point.x < size.0)
            #expect(point.y <= l.horizon + 0.5 && point.y >= l.crown - 0.5)
            #expect(abs(l.minute(x: point.x) - minute) < 1.5)
        }
        // Más a la derecha es siempre más tarde.
        let xs = stride(from: Double(first), through: 1380, by: 5).map { l.point($0).x }
        #expect(zip(xs, xs.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test(arguments: sizes) func theNumbersFitUnderTheArc(size: (CGFloat, CGFloat)) {
        let l = layout(size.0, size.1)
        let box = l.numbers(ratio: 1.44).box
        #expect(box.minX >= 0 && box.maxX <= size.0)
        #expect(box.minY > l.crown - 1)
        #expect(box.maxY < l.horizon)
        #expect(box.height > 50)
    }

    @Test(arguments: sizes) func aLongPhraseRaisesTheDegreesInsteadOfSinkingTheRest(size: (CGFloat, CGFloat)) {
        let l = layout(size.0, size.1)
        let extra = l.extraHeadline(lines: 2, size: l.headlineSize + 6)
        let chipBottom = { (n: WeatherLayout.Numbers) in n.base + l.diceTopGap + l.headlineLine + extra + l.diceGap + l.chipHeight }
        #expect(chipBottom(l.numbers(ratio: 1.44, extra: extra)) <= l.horizon)
        #expect(l.numbers(ratio: 1.44, extra: extra).box.maxY < l.numbers(ratio: 1.44).box.maxY + 0.5)
    }

    @Test(arguments: sizes) func planLabelsStayInsideAndApart(size: (CGFloat, CGFloat)) {
        let l = layout(size.0, size.1)
        let numbers = l.numbers(ratio: 1.44)
        let plans = (0..<12).map { (id: "\($0)", title: "Laboratorio de Física", detail: "21°", minute: Double(800 + $0 * 25)) }
        let marks = l.marks(plans, now: 785, numbers: numbers)
        #expect(marks.count == 12)
        let labels = marks.compactMap(\.label)
        #expect(!labels.isEmpty)
        for (i, box) in labels.enumerated() {
            #expect(box.minX >= 11.5 && box.maxX <= size.0 - 11.5)
            #expect(!box.intersects(numbers.box.insetBy(dx: 1, dy: 1)))
            #expect(labels.dropFirst(i + 1).allSatisfy { !$0.intersects(box) })
        }
    }

    /// El arco baja por detrás de la cabeza: ni puntos ni letreros encima de la cara, ni letreros sobre la frase o sobre otro punto.
    @Test(arguments: sizes) func nothingIsPaintedOnTheFace(size: (CGFloat, CGFloat)) {
        let l = layout(size.0, size.1), numbers = l.numbers(ratio: 1.44)
        let phrase = CGRect(x: numbers.x, y: numbers.base + l.diceTopGap, width: 160, height: 60)
        let plans = (0..<12).map { (id: "\($0)", title: "Reunión con el grupo", detail: $0 % 2 == 0 ? "" : "14°", minute: Double(800 + $0 * 48)) }
        let marks = l.marks(plans, now: 785, numbers: numbers, avoiding: [phrase])
        func isOnHead(_ p: CGPoint) -> Bool {
            pow((p.x - l.head.midX) / (l.head.width / 2), 2) + pow((p.y - l.head.midY) / (l.head.height / 2), 2) < 1
        }
        #expect(marks.contains { isOnHead($0.point) })
        #expect(marks.allSatisfy { !isOnHead($0.point) || $0.isCovered })
        for box in marks.compactMap(\.label) {
            #expect(!box.intersects(phrase))
            #expect(stride(from: box.minX, through: box.maxX, by: 3).allSatisfy { !isOnHead(CGPoint(x: $0, y: box.maxY)) })
        }
        for mark in marks {
            #expect(marks.allSatisfy { $0.id == mark.id || $0.label?.contains(mark.point) != true })
        }
    }

    /// De madrugada el arco es más estrecho, y «−12°» más ancho: las cifras caben igual debajo, sin que la línea las cruce.
    @Test(arguments: sizes, [(505, 1.44), (390, 1.44), (20, 1.44), (505, 2.0), (20, 2.0)]) func theArcNeverCrossesTheNumbers(size: (CGFloat, CGFloat), day: (Int, Double)) {
        let l = layout(size.0, size.1, first: day.0)
        let box = l.numbers(ratio: day.1).box
        #expect(box.width / box.height > day.1 / 0.75 - 0.01)
        for p in l.arcs().day where p.y > box.minY + box.height * 0.3 && p.y < box.maxY {
            #expect(!box.contains(p))
        }
    }

    @Test func pastPlansKeepOnlyTheirDot() {
        let l = layout(760, 600)
        let marks = l.marks([(id: "c", title: "Cálculo", detail: "14°", minute: 540)], now: 785, numbers: l.numbers(ratio: 1.44))
        #expect(marks[0].isPast)
        #expect(marks[0].label == nil)
    }
}

@MainActor @Suite struct WeatherHandTests {
    private func today(_ model: WindowModel? = nil) -> WeatherToday {
        guard case .ready(let ready) = (model ?? window()).weatherBoard else { fatalError("sin tiempo") }
        return ready.today
    }
    private func still() -> WeatherHand {
        let hand = WeatherHand()
        hand.isInstant = true
        return hand
    }

    @Test func withoutTouchingItFollowsTheClock() {
        let day = today(), hand = still()
        #expect(hand.minute(day) == Double(day.now))
        hand.arrive(day)
        #expect(hand.minute(day) == Double(day.now))
        #expect(!hand.isMoving)
    }

    /// Al entrar, el sol viene de camino a ahora; en cuanto se arrastra, ya no.
    @Test func draggingEndsTheArrival() {
        let day = today(), hand = WeatherHand()
        hand.arrive(day)
        #expect(hand.isArriving && hand.isMoving)
        hand.drag(to: 840, day)
        #expect(!hand.isArriving && hand.isMoving)
        hand.arrive(day)
        hand.go(to: 900, day)
        #expect(!hand.isArriving)
        hand.reset()
    }

    /// Con movimiento, cada pulsación contaba desde medio camino y cuatro flechas no llegaban a la hora.
    @Test func quickKeysCountFromWhereTheSunIsGoing() async throws {
        let day = today(), hand = WeatherHand()
        hand.drag(to: 840, day)
        for _ in 0..<4 { hand.step(15, day) }
        for _ in 0..<100 where hand.isMoving { try await Task.sleep(for: .milliseconds(20)) }
        #expect(hand.minute(day) == 900)
    }

    @Test func theKeysGoToTheQuarters() {
        let day = today(), hand = still()
        hand.drag(to: 847, day)
        hand.step(15, day)
        #expect(hand.minute(day) == 855)
        hand.drag(to: 847, day)
        hand.step(-15, day)
        #expect(hand.minute(day) == 840)
    }

    @Test func itNeverLeavesTheDay() {
        let day = today(), hand = still()
        hand.go(to: -500, day)
        #expect(hand.minute(day) == Double(day.first))
        hand.step(-60, day)
        #expect(hand.minute(day) == Double(day.first))
        hand.drag(to: 9000, day)
        #expect(hand.minute(day) == Double(day.last))
    }

    @Test func releasedNextToNowItGoesBackToTheClock() {
        let day = today(), hand = still()
        hand.drag(to: Double(day.now) + 6, day)
        hand.release(day)
        #expect(hand.chosen == nil)
        hand.drag(to: 1003, day)
        hand.release(day)
        #expect(hand.chosen == 1005)
        #expect(!hand.isMoving)
    }

    /// Con la ventana abierta a medianoche, la hora de ayer se quedaba puesta.
    @Test func theHourOfAnotherDayIsForgotten() {
        let day = today(), hand = still()
        hand.go(to: 1000, day)
        var tomorrow = day
        tomorrow.dayStart = day.dayStart.addingTimeInterval(86400)
        #expect(hand.minute(tomorrow) == Double(tomorrow.now))
        hand.dayChanged(to: day)
        #expect(hand.chosen == 1000)
        hand.dayChanged(to: tomorrow)
        #expect(hand.chosen == nil)
    }

    /// Soltarla a media carrera no deja la tarea en marcha ni el cielo sin mezclas.
    @Test func leavingStopsTheMovement() async throws {
        let day = today(), hand = WeatherHand()
        hand.go(to: 1200, day)
        #expect(hand.isMoving)
        hand.stop()
        let chosen = hand.chosen
        try await Task.sleep(for: .milliseconds(60))
        #expect(!hand.isMoving)
        #expect(hand.chosen == chosen)
    }
}

@MainActor @Suite struct WeatherEscapeTests {
    @Test func escapeClosesThePanelBeforeLeaving() {
        let model = window()
        model.go(.weather)
        var isOpen = true
        model.escape = { [weak model] in isOpen = false; model?.escape = nil; return true }
        model.back()
        #expect(!isOpen)
        #expect(model.screen == .weather)
        model.back()
        #expect(model.screen == .today)
    }

    @Test(.timeLimit(.minutes(1))) func removingTheCityLeavesNoRecentOnes() async {
        let model = window(recents: Cases.recents())
        #expect(!model.app.settings.recentPlaces.isEmpty)
        await model.app.chooseCity(nil)
        #expect(model.app.settings.recentPlaces.isEmpty)
        #expect(model.app.placeChoice.manual == nil)
    }

    @Test func theArrowIsOnlyForWhereTheMacIs() {
        var choice = PlaceChoice(manual: SampleWeather.place)
        #expect(!window(choice: choice).isShowingMyLocation)
        // Búsqueda sin acabar o cancelada: se sigue viendo la ciudad de antes.
        choice.useAutomatic()
        #expect(!window(choice: choice).isShowingMyLocation)
        choice.located(Coordinate(latitude: 40.07, longitude: -2.14)!, name: PlaceName(name: "Cuenca", region: "", country: "España"),
                       macTimeZone: "Europe/Madrid", now: Cases.now)
        #expect(!window(choice: choice).isShowingMyLocation)
        var weather = Cases.state()
        weather.place = choice.automatic
        #expect(window(weather, choice: choice).isShowingMyLocation)
        #expect(!window(weather, choice: choice, sample: true).isShowingMyLocation)
    }
}

/// Media sonrisa con sol y con nieve. Con el resto, la cara tranquila de siempre.
@MainActor @Test func laMediaSonrisaDelCielo() {
    func content(_ sky: Sky, _ minute: Double) -> Bool { WeatherMood.isContent(sky, minute, sunrise: 480, sunset: 1080) }
    let smiling: [Sky] = [Sky.clear, .partlyCloudy, .cloudy, .rain, .storm, .fog, .snow].filter { content($0, 780) }
    #expect(smiling == [.clear, .snow])
    #expect(!content(.clear, 1070))
}
