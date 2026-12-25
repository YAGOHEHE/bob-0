import NimbusCore
import SwiftUI
import Testing

// Hoy y Preguntar en el iPad: qué va dónde, sin abrir nada.

private func layout(_ kind: TodayDrawing.Kind, task: Bool = true, waiting: Bool = true, later: Bool = true, tomorrow: Bool = true,
                    hour: Bool = true, running: Bool = false, expiring: Bool = false) -> TallTodayLayout {
    TallTodayLayout(drawing: TodayDrawing(kind: kind, hasHour: hour, isRunning: running), hasTask: task, hasWaiting: waiting, hasLater: later,
                    hasTomorrow: tomorrow, expiring: expiring)
}

@Test func todayDrawingsUseTheMeasuresOfTheirPhotos() {
    let normal = layout(.normal)
    #expect(normal.task == .init(y: 636, height: 286) && normal.waiting == .init(y: 938, height: 146))
    #expect(normal.pillY == 314)
    let single = layout(.single, waiting: false)
    #expect(single.task == .init(y: 798, height: 286) && single.waiting == nil)
    let night = layout(.night)
    #expect(night.task == .init(y: 442, height: 286) && night.waiting == .init(y: 744, height: 146))
    let free = layout(.free, task: false, waiting: false)
    #expect(free.nothingY == 816 && free.tomorrow == .init(y: 914, height: 170))
}

@Test func theBlocksOfTodayNeverOverlapNorGoUnderTheBar() {
    for kind in [TodayDrawing.Kind.due, .night, .nightFree, .normal, .full, .single, .free] {
        for task in [true, false] {
            for waiting in [true, false] {
                for (running, expiring) in [(false, false), (true, false), (false, true)] where task || !running {
                    let drawn = layout(kind, task: task, waiting: waiting, running: running, expiring: expiring)
                    let blocks = [drawn.expiry, drawn.task, drawn.waiting].compactMap { $0 }.sorted { $0.y < $1.y }
                    #expect(blocks.allSatisfy { $0.end <= TallStage.designFloor })
                    for (above, below) in zip(blocks, blocks.dropFirst()) { #expect(above.end <= below.y) }
                }
            }
        }
    }
}

@Test func aRunningTaskTakesTheWholeBlockAndHidesWhoIsWaiting() {
    for kind in [TodayDrawing.Kind.due, .night, .normal, .single] {
        let drawn = layout(kind, running: true)
        #expect(drawn.taskStyle == .running && drawn.waiting == nil && drawn.tomorrow == nil)
        #expect(drawn.task?.end == 1084)
    }
}

@Test func withNothingWithATimeThereIsNoNameNorPill() {
    let drawn = layout(.normal, hour: false)
    #expect(drawn.saysNoHour && drawn.pillY == nil)
}

@Test func aLineThatDoesNotFitBreaksAtItsComma() {
    #expect(TallWrap.lines(["Aula 12, en 2 h 25 min"], size: 27, width: 2000) == ["Aula 12, en 2 h 25 min"])
    #expect(TallWrap.lines(["Edificio de Ciencias, en 2 h 25 min"], size: 27, width: 270) == ["Edificio de Ciencias,", "en 2 h 25 min"])
}

@Test func eachStoneOfAskingGoesToItsPlace() {
    let day = Date(timeIntervalSince1970: 0), id = UUID()
    #expect(TallAskStone.places([.now, .clash(day: day), .plan, .course(id)]) == [0, 2, 3, 1])
    #expect(TallAskStone.places([.now, .study(id), .plan, .course(id)]) == [0, 1, 3, 2])
    // Con tres se queda libre el de arriba a la derecha.
    #expect(TallAskStone.places([.now, .plan, .course(id)]) == [0, 3, 2])
    #expect(TallAskStone.places([.now, .plan]) == [0, 2])
    #expect(TallAskStone.places([.now]) == [0])
}

@Test func theExpiryNoticeComesTwoDaysBeforeAndCanBeMutedForADay() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
    let now = calendar.date(from: DateComponents(year: 2026, month: 1, day: 14, hour: 13))!
    let soon = Expiry(now.addingTimeInterval(2 * 86_400)), far = Expiry(now.addingTimeInterval(4 * 86_400))
    #expect(PadExpiry.notice(soon, mutedDay: nil, now: now, calendar: calendar) == soon)
    #expect(PadExpiry.notice(far, mutedDay: nil, now: now, calendar: calendar) == nil)
    #expect(PadExpiry.notice(nil, mutedDay: nil, now: now, calendar: calendar) == nil)
    let today = PadExpiry.day(now, calendar)
    #expect(PadExpiry.notice(soon, mutedDay: today, now: now, calendar: calendar) == nil)
    // Al día siguiente vuelve.
    #expect(PadExpiry.notice(soon, mutedDay: today, now: now.addingTimeInterval(86_400), calendar: calendar) == soon)
}

@Test func theWideDrawingKeepsItsTwoColumnsAboveTheBar() {
    #expect(!PadWideTodayLayout.fits(CGSize(width: 999, height: 742)))
    #expect(!PadWideTodayLayout.fits(CGSize(width: 1194, height: 406)))
    let drawn = PadWideTodayLayout(size: CGSize(width: 1194, height: 742))
    #expect(drawn.k == 1 && drawn.left == CGRect(x: 20, y: 406, width: 664, height: 320) && drawn.right == CGRect(x: 700, y: 406, width: 474, height: 320))
    #expect(drawn.head.minX == 723 && drawn.head.minY == 104)
    for size in [CGSize(width: 1000, height: 650), CGSize(width: 1366, height: 932), CGSize(width: 1194, height: 560)] {
        let drawn = PadWideTodayLayout(size: size)
        #expect(drawn.left.maxX < drawn.right.minX && drawn.right.maxX == size.width - 20)
        #expect(drawn.both.maxY <= size.height && drawn.head.maxX <= size.width)
    }
}

@MainActor @Test func theYellowRisesBeforeBobTucksInAndLeavesAfterHeComesOut() async throws {
    let normal = TodayDrawing(kind: .normal), due = TodayDrawing(kind: .due)
    let state = TallTodayState()
    state.go(to: normal, animated: false, reduceMotion: false)
    #expect(state.shown(normal) == normal && !state.amberUp)
    // De 01 a 02: primero el amarillo, y el dibujo cambia después.
    state.go(to: due, animated: true, reduceMotion: false)
    #expect(state.amberUp && state.drawing == normal)
    try await Task.sleep(for: .milliseconds(700))
    #expect(state.drawing == due)
    // Al revés: el dibujo ya, y el amarillo al final.
    state.go(to: normal, animated: true, reduceMotion: false)
    #expect(state.drawing == normal && state.amberUp)
    try await Task.sleep(for: .milliseconds(800))
    #expect(!state.amberUp)
    // Con «Reducir movimiento», las dos cosas a la vez.
    state.go(to: due, animated: true, reduceMotion: true)
    #expect(state.drawing == due && state.amberUp)
}

private func todayLayout(_ kind: TodayDrawing.Kind, task: Bool = true, waiting: Bool = true, tomorrow: Bool = true) -> TallTodayLayout {
    TallTodayLayout(drawing: TodayDrawing(kind: kind), hasTask: task, hasWaiting: waiting, hasLater: true, hasTomorrow: tomorrow)
}

@Test func withASingleBlockOrNoneBobFillsWhatIsLeft() {
    // Con la clase encima y un solo bloque, el bloque se queda donde estaba en 04b.
    let one = todayLayout(.due, waiting: false)
    #expect(one.task == .init(y: 798, height: 286) && one.amber?.end == 798)
    // Sin ninguno, el amarillo llega hasta abajo y la cápsula baja con la cabeza, sin pisar el nombre.
    let none = todayLayout(.due, task: false, waiting: false)
    #expect(none.amber?.end == 1084 && (none.pillY ?? 0) > 500)
    // Nada para hoy ni para mañana: la frase baja a donde iría el bloque.
    #expect(todayLayout(.free, task: false, waiting: false, tomorrow: false).nothingY == 946)
}

@MainActor @Test func theWeatherCreditAlwaysHasItsRowAndNeverTouchesBob() throws {
    // Todas las frases posibles, en los tres tamaños y donde puede ir el nombre.
    for size in [CGSize(width: 834, height: 1194), CGSize(width: 834, height: 1210), TallTodayRenderCases.mini, TallTodayRenderCases.big] {
        let stage = try #require(TallStage(full: size))
        for kind in [TodayDrawing.Kind.normal, .due, .single] {
            for place in ["Aula 12", "Edificio de Ciencias, planta 3, aula magna Emmy Noether"] {
                for note in ["Llueve al salir.", "Puede llover al salir.", "Hay tormenta al salir.", "Puede haber tormenta al salir."] {
                    let layout = todayLayout(kind, waiting: kind != .single), next = TallTodayRenderCases.next(place: place, note: note)
                    let detail = try #require(TallNext.detail(next, layout, stage, hasCredit: true))
                    let ends = detail.lines.map { detail.origin.x + TextFit.width($0, font: AppFont.ctFont(detail.size, 520)) }
                    let where_ = TallNext.creditPlace(ends: ends, layout, stage)
                    let rows = detail.lines.count + (where_ == .below ? 1 : 0)
                    let limit = kind == .single ? stage.y(432) : stage.up(layout.task!.y)
                    let what = "\(Int(size.height)) \(kind) \(place.count) \(note) \(where_) \(rows)"
                    #expect(rows <= 3, "\(what)")
                    #expect(detail.lines.last?.hasSuffix("salir.") == true, "\(what)")
                    #expect(detail.origin.y + CGFloat(rows) * detail.size * detail.height <= limit + 1, "\(what)")
                    // Ni el renglón ni el enlace llegan a su cabeza.
                    if case let .head(head) = layout.bob { #expect(ends.allSatisfy { $0 + 8 < stage.mid(head.minX) }, "\(what)") }
                }
            }
        }
    }
}

@MainActor @Test func whoIsWaitingIsRememberedByNameAndNotByTurn() {
    typealias F = TallTodayRenderCases
    let a = F.waiting(id: "a"), b = F.waiting(id: "b"), c = F.waiting(id: "c")
    let state = TallTodayState()
    #expect(state.waiting(a, [a, b]).id == "a")
    state.pass([a, b])
    #expect(state.waiting(a, [a, b]).id == "b")
    // Llega otro por delante: no cambia bajo el dedo.
    #expect(state.waiting(c, [c, a, b]).id == "b")
    // Contestado: vuelve al primero.
    #expect(state.waiting(c, [c, a]).id == "c")
}

@MainActor @Test func theColourOfTheClassLeavesWithIt() {
    let physics = TallTodayRenderCases.next()
    var history = physics
    history.tone = .mint
    let state = TallTodayState()
    state.go(to: TodayDrawing(kind: .due), tone: .yellow, animated: false, reduceMotion: false)
    #expect(state.amberTone(physics) == .yellow)
    // Acaba la clase y lo siguiente es de otro color: el bloque baja con el suyo.
    state.go(to: TodayDrawing(kind: .normal), tone: .mint, animated: true, reduceMotion: false)
    #expect(state.amberUp && state.amberTone(history) == .yellow)
    state.go(to: TodayDrawing(kind: .normal), tone: .mint, animated: false, reduceMotion: false)
    #expect(state.amberTone(history) == .mint)
}

@Test func theNarrowDrawingKeepsItsBlocksInsideAndApart() {
    #expect(PadNarrowTodayLayout.fits(CGSize(width: 375, height: 736)) && !PadNarrowTodayLayout.fits(CGSize(width: 597, height: 748)))
    for size in [CGSize(width: 375, height: 736), CGSize(width: 320, height: 1112), CGSize(width: 507, height: 1112), CGSize(width: 375, height: 646), CGSize(width: 440, height: 934)] {
        for lines in 1...4 {
            for (credit, expiring) in [(false, false), (true, false), (false, true)] {
                let l = PadNarrowTodayLayout(size: size, lines: lines, credit: credit, waitingLines: 2, isExpiring: expiring)
                #expect(l.task.maxY < l.waiting.minY && l.waiting.maxY <= size.height && l.task.height >= 80 * l.k)
                #expect(l.task.minX >= 0 && l.task.maxX <= size.width && l.head.maxX <= size.width && l.lineWidth > 100)
                if expiring { #expect(l.expiry.maxY < l.task.minY) }
            }
        }
    }
}

@Test func askingWithTheKeyboardUsesItsDrawings() {
    // 06: 834×1194 con el teclado de 336. 26: 1194×834 con el de 428.
    let tall = AssistantLayout(window: CGSize(width: 834, height: 858), gap: 14, kind: .plain, hasPie: false, isPad: true, isAsk: true, tallShift: 0, tallScale: 1)
    #expect(tall.isPadTall && tall.padScale == 1 && tall.eyeSize == 176)
    let wide = AssistantLayout(window: CGSize(width: 1194, height: 406), gap: 14, kind: .plain, hasPie: false, isPad: true, isAsk: true)
    #expect(wide.isPadKeyboard && wide.padScale == 1 && wide.phraseSize == 77)
    // Con propuestas y el teclado, la frase va al lado de los ojos, también en un tercio.
    func list(_ width: CGFloat) -> AssistantLayout { AssistantLayout(window: CGSize(width: width, height: 406), gap: 14, kind: .list, hasPie: true, isPad: true) }
    #expect(list(1064).phraseIsBeside && list(1064).beside([]).width > 600 && list(375).beside([]).width >= 100)
    // El Mac, con la misma ventana, sigue con las suyas.
    let mac = AssistantLayout(window: CGSize(width: 1194, height: 406), gap: 14, kind: .plain, hasPie: false)
    #expect(!mac.isPadKeyboard && !mac.isTight && !mac.isPadTall && !mac.isTallTalk)
}

@Test func whatIsCutEndsInAWholeWordWithWeight() {
    let name = "Introducción al procesamiento de señales"
    func cut(_ line: String) -> String { TextFit.Result(size: 20, lines: [line]).tidy(name).lines[0] }
    #expect(cut("Introducción al procesamiento de…") == "Introducción al procesamiento…")
    #expect(cut("Introducción al proces…") == "Introducción…")
    // Lo que no se ha cortado, tal cual.
    #expect(cut(name) == name)
}

@Test func aDetailShrinksThenTakesTwoLinesBeforeBeingCut() {
    let short = "Choca con Grupo de estudio.", long = "Ese correo pide la respuesta en otra dirección. Contesta desde Gmail. El texto está guardado."
    #expect(TextFit.detail(short, size: 21, width: 530) == TextFit.Result(size: 21, lines: [short]))
    let clash = TextFit.detail("Mañana a las 16:00, sin responder. Choca con Grupo de estudio.", size: 21, width: 530)
    #expect(clash.lines.count == 1 && clash.size >= 17 && clash.size < 21)
    let told = TextFit.detail(long, size: 21, width: 530)
    #expect(told.lines.count == 2 && told.lines.joined(separator: " ") == long)
    #expect(TextFit.detail("", size: 21, width: 530).lines.isEmpty)
}

@Test func whenLinesDoNotFitTheLongestGivesWay() {
    let lines = ["Edificio de Ciencias, planta 3, aula magna Emmy Noether, en 2 h 25 min", "Llueve al salir."]
    let shown = TallWrap.lines(lines, size: 19, width: 150, most: 4)
    #expect(shown.count == 4 && shown.last == "Llueve al salir." && shown[2].hasSuffix("…"))
    #expect(TallWrap.lines(["Aula 12, en 2 h 25 min", "Llueve al salir."], size: 19, width: 150, most: 4) == ["Aula 12,", "en 2 h 25 min", "Llueve al salir."])
}
