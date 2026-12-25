import NimbusCore
import SwiftUI
import Testing

// La colocación del iPad: talla vertical, barra, gestos y el cuerpo entero.

private let ipad = CGSize(width: 834, height: 1194)

@Test func tallSizeOnlyForTallWindows() {
    #expect(TallStage(full: ipad) != nil)
    #expect(TallStage(full: CGSize(width: 1194, height: 834)) == nil)
    #expect(TallStage(full: CGSize(width: 679, height: 1194)) == nil)
    #expect(TallStage(full: CGSize(width: 680, height: 899)) == nil)
    #expect(TallStage(full: CGSize(width: 900, height: 900)) == nil)
}

@Test func tallMeasuresAreTheDrawingOnAnElevenInch() throws {
    let stage = try #require(TallStage(full: ipad))
    #expect(stage.k == 1 && stage.floor == 1084)
    #expect(stage.y(15) == 15 && stage.up(636) == 636 && stage.mid(392) == 392 && stage.right(814) == 814)
    #expect(stage.block(938, 146) == CGRect(x: 20, y: 938, width: 794, height: 146))
}

@Test func statusPillTakes48FromAboveTheBar() throws {
    let stage = try #require(TallStage(full: ipad, hasStatus: true))
    #expect(abs(stage.k - 1036.0 / 1084) < 0.0001)
    #expect(stage.base == 1 && stage.bar.y == 1100)
    // La cima de Hoy baja de 361 a 393, como en `hoy-prueba-estado`.
    #expect(abs(stage.up(361) - 393) < 0.5)
    #expect(stage.blockWidth == 794)
}

@Test func textAndTouchNeverShrinkPastTheirFloor() throws {
    let stage = try #require(TallStage(full: CGSize(width: 680, height: 900)))
    #expect(stage.k < 0.76)
    #expect(stage.font(17) == 17 && stage.touch(44) == 44 && stage.bar.nav.height >= 44 && stage.bar.fontSize == 17)
}

@Test func theKeyboardShortensTheStageButDoesNotChangeItsScale() throws {
    let stage = try #require(TallStage(full: ipad, free: CGSize(width: 834, height: 854)))
    #expect(stage.k == 1 && stage.isKeyboardUp && stage.floor == 744)
}

@Test func barIsWhereTheDrawingsPutIt() {
    let tall = BarLayout(window: ipad, tallScale: 1)
    #expect(tall.nav == CGRect(x: 20, y: 1100, width: 436, height: 68))
    #expect(tall.ask == CGRect(x: 472, y: 1100, width: 342, height: 68))
    let wide = BarLayout(window: CGSize(width: 1194, height: 834))
    #expect(wide.nav == CGRect(x: 20, y: 742, width: 436, height: 68))
    #expect(wide.ask == CGRect(x: 700, y: 742, width: 474, height: 68))
    #expect(wide.rest == CGRect(x: 472, y: 742, width: 702, height: 68))
    let split = BarLayout(window: CGSize(width: 375, height: 834))
    #expect(split.nav == CGRect(x: 12, y: 748, width: 273, height: 60))
    #expect(split.isRoundAsk && split.ask == CGRect(x: 297, y: 748, width: 66, height: 60))
    #expect(split.inset == 5 && wide.inset == 6 && split.markerHeight == 50 && wide.markerHeight == 56)
    let third = BarLayout(window: CGSize(width: 320, height: 1210))
    #expect(third.nav.minX == 8 && third.ask.maxX == 312 && third.nav.maxX < third.ask.minX)
    // Entre medias nada se sale ni se pisa.
    for width in stride(from: CGFloat(375), through: 1366, by: 7) {
        let bar = BarLayout(window: CGSize(width: width, height: 700))
        #expect(bar.nav.maxX < bar.ask.minX && bar.ask.maxX <= width && bar.ask.width >= 44)
    }
}

@Test func swipesFollowTheRules() {
    func swipe(_ screen: Screen, _ x: CGFloat, _ y: CGFloat, eyes: Bool = false, asking: Bool = false) -> PadSwipe? {
        PadSwipe.action(on: screen, translation: CGSize(width: x, height: y), onEyes: eyes, isAsking: asking)
    }
    #expect(swipe(.today, -120, 10) == .screen(.week))
    #expect(swipe(.courses, 120, 10) == .screen(.week))
    #expect(swipe(.today, 120, 0) == nil && swipe(.weather, 120, 0) == nil && swipe(.assistant, -120, 0) == nil)
    #expect(swipe(.today, 0, -120, eyes: true) == .ask)
    #expect(swipe(.today, 0, -120) == nil && swipe(.week, 0, -120, eyes: true) == nil && swipe(.weather, 0, -120, eyes: true) == nil)
    #expect(swipe(.today, 0, 120) == .refresh && swipe(.week, 0, 120) == nil)
    #expect(swipe(.assistant, 0, 120, asking: true) == .close && swipe(.assistant, 0, 120) == nil)
    // En diagonal, o casi sin moverse, nada.
    #expect(swipe(.today, 90, 80) == nil && swipe(.today, 30, 0) == nil)
}

@Test func aSwipingFingerDoesNotPress() {
    // Al arrancar: hacia dónde va el dedo dice si es del escenario, que suelta lo que hubiera debajo, o de lo de debajo.
    func begins(_ x: CGFloat, _ y: CGFloat, on screen: Screen, eyes: Bool = false, asking: Bool = false) -> Bool {
        PadSwipe.begins(on: screen, translation: CGSize(width: x, height: y), onEyes: eyes, isAsking: asking)
    }
    #expect(begins(-11, 2, on: .courses) && begins(11, 2, on: .today))
    // En Tiempo se arrastra el sol, y en la conversación mandan sus listas.
    #expect(!begins(11, 0, on: .weather) && !begins(11, 0, on: .assistant))
    #expect(begins(0, 11, on: .today) && !begins(0, 11, on: .courses) && !begins(2, -11, on: .courses))
    // En Semana se desliza lo de debajo, también desde los ojos.
    #expect(!begins(0, 12, on: .week) && !begins(0, -12, on: .week, eyes: true) && begins(-12, 2, on: .week))
    // Tirar de los ojos, y bajar en Preguntar.
    #expect(begins(0, -11, on: .courses, eyes: true) && begins(0, 11, on: .assistant, asking: true) && !begins(0, 11, on: .assistant))
}

@Test @MainActor func theBarMarkerFollowsTheFinger() {
    func shift(_ x: CGFloat, _ y: CGFloat = 0, on screen: Screen = .week) -> CGFloat { PadSwipeTrack.progress(CGSize(width: x, height: y), on: screen) }
    // A medio camino justo donde, al soltar, se cambia; y nunca más allá de la de al lado.
    #expect(shift(-30) == 0 && shift(-70) == 0.5 && shift(70) == -0.5 && shift(-400) == 1)
    // En los extremos cede un poco; en Tiempo y en diagonal no se mueve.
    #expect(shift(400, on: .today) == -0.08 && shift(-90, on: .weather) == 0 && shift(-90, 80) == 0 && shift(-90, on: .assistant) == 0)
    #expect(shift(-500, on: .today) == 1 && shift(70, on: .courses) == -0.5)
    let track = PadSwipeTrack()
    track.move(CGSize(width: -70, height: 0), on: .week)
    #expect(track.isSwiping && track.progress == 0.5)
    track.end()
    #expect(!track.isSwiping && track.progress == 0)
}

@Test func lookingPointGivesTheGazeOfTheDrawing() {
    let stage = TallStage(full: CGSize(width: 834, height: 1194))!
    // La cuenta de `PersonaMotion`, hecha del derecho.
    let gaze = CGVector(dx: 0.6, dy: 0.35), p = stage.target(gaze, eyes: CGPoint(x: 56, y: 658))
    let reach: CGFloat = 146 * 2.2
    #expect(abs((p.x - (56 + 146 * 1.08)) / reach - gaze.dx) < 0.001 && abs((p.y - (658 + 146 * 0.545)) / (reach * 0.8) - gaze.dy) < 0.001)
}

@Test @MainActor func wholeBodyPoseReachesTheBottomAndKeepsItsTop() {
    var now = 0.0
    let persona = Persona(clock: { now }, random: { 0.5 })
    persona.stage = ipad
    let stage = TallStage(full: ipad)!
    persona.move(to: .tall(stage.bob(top: 361, cx: 392, left: 640, curve: 470, eyes: CGPoint(x: 462, y: 430))))
    var body = persona.settledFrame().body!
    #expect(body.rect.minY == 361 && body.rect.maxY == 1194 && body.rect.width == 1280 && body.yb == 0)
    let eyes = persona.settledFrame().eyes
    #expect(eyes.count == 2 && eyes[0].size == 146)
    // De una pantalla a otra va con el muelle: a medio camino está entre las dos.
    persona.move(to: .tall(stage.bob(top: 918, cx: 417, left: 560, curve: 234, eyes: CGPoint(x: 292, y: 942), eye: 112)))
    now = 0.15
    body = persona.frame().body!
    #expect(body.rect.minY > 361 && body.rect.minY < 918)
    now = 1
    #expect(persona.frame().body!.rect.minY == 918)
}

@Test @MainActor func eyesAskWithoutKeyboardAndThePillWithIt() {
    let model = TallRenderCases.model()
    model.askResting()
    #expect(model.screen == .assistant && model.isAskResting)
    model.ask()
    #expect(!model.isAskResting)
}
