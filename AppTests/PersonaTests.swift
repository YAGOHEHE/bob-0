import Foundation
import Testing

/// Los números de las tablas salen de ejecutar `personaje.js` del prototipo con las mismas cajas.
private struct Expected: Sendable, CustomTestStringConvertible {
    var width, height: Double
    var name: String
    /// cx top al ar rt rb px py e sep lid hx1 hx2 hy he
    var values: [Double]
    /// Centro del ojo izquierdo y del derecho.
    var eyes: [Double]
    var testDescription: String { "\(Int(width))x\(Int(height)) \(name)" }

    var pose: Persona.Pose {
        switch name {
        case "peek": .peek(CGRect(x: width - 330, y: 100, width: 286, height: 269))
        case "fill": .fill(eyes: nil, thread: nil)
        case "fillAt": .fill(eyes: CGRect(x: 60, y: 180, width: 200, height: 96), thread: CGRect(x: 40, y: 300, width: width - 100, height: 40))
        case "pill": .pill(CGRect(x: 20, y: height - 88, width: width - 190, height: 68))
        default: .away
        }
    }
}

private let poses: [Expected] = [
    Expected(width: 420, height: 600, name: "peek", values: [233, 100, 143, 143, 142.428, 126.412, 233, 232.418, 66.066, 29.069, -9, 155.78, 310.22, 232.418, 47.568], eyes: [185.693, 237.39, 280.307, 227.446]),
    Expected(width: 420, height: 600, name: "fill", values: [130.2, 50, 344.4, 361.2, 510, 510, 138.48, 149.77, 106, 16.96, -9, 53.68, 247.333, 149.77, 59.36], eyes: [77.173, 154.38, 199.787, 145.16]),
    Expected(width: 420, height: 600, name: "fillAt", values: [130.2, 50, 344.4, 361.2, 510, 510, 163.68, 232.32, 96, 15.36, -9, 60, 340, 320, 40], eyes: [108.157, 236.495, 219.203, 228.145]),
    Expected(width: 420, height: 600, name: "pill", values: [135, 512, 115, 115, 34, 34, 85.62, 546, 40.8, 3.4, -11, 60.12, 149.88, 546, 25.84], eyes: [63.55, 547.157, 107.69, 544.843]),
    Expected(width: 420, height: 600, name: "away", values: [294, 640, 84, 84, 83.664, 74.256, 294, 717.784, 38.808, 17.076, -9, 248.64, 339.36, 717.784, 27.942], eyes: [266.211, 720.705, 321.789, 714.863]),
    Expected(width: 760, height: 600, name: "peek", values: [573, 100, 143, 143, 142.428, 126.412, 573, 232.418, 66.066, 29.069, -9, 495.78, 650.22, 232.418, 47.568], eyes: [525.693, 237.39, 620.307, 227.446]),
    Expected(width: 760, height: 600, name: "fill", values: [228, 48, 501.6, 623.2, 510, 510, 193.04, 169.21, 138, 22.08, -9, 82.64, 471.33, 169.21, 77.28], eyes: [113.225, 175.211, 272.855, 163.209]),
    Expected(width: 760, height: 600, name: "fillAt", values: [228, 48, 501.6, 623.2, 510, 510, 163.68, 232.32, 96, 15.36, -9, 60, 680, 320, 40], eyes: [108.157, 236.495, 219.203, 228.145]),
    Expected(width: 760, height: 600, name: "pill", values: [305, 512, 285, 285, 34, 34, 85.62, 546, 40.8, 3.4, -11, 60.12, 149.88, 546, 25.84], eyes: [63.55, 547.157, 107.69, 544.843]),
    Expected(width: 760, height: 600, name: "away", values: [532, 640, 130, 130, 129.48, 114.92, 532, 760.38, 60.06, 26.426, -9, 461.8, 602.2, 760.38, 43.243], eyes: [488.994, 764.9, 575.006, 755.86]),
    Expected(width: 1240, height: 780, name: "peek", values: [1053, 100, 143, 143, 142.428, 126.412, 1053, 232.418, 66.066, 29.069, -9, 975.78, 1130.22, 232.418, 47.568], eyes: [1005.693, 237.39, 1100.307, 227.446]),
    Expected(width: 1240, height: 780, name: "fill", values: [372, 48, 818.4, 1016.8, 663, 663, 258.4, 192.1, 180, 28.8, -9, 114.4, 751.762, 192.1, 100.8], eyes: [154.294, 199.928, 362.506, 184.272]),
    Expected(width: 1240, height: 780, name: "fillAt", values: [372, 48, 818.4, 1016.8, 663, 663, 163.68, 232.32, 96, 15.36, -9, 60, 1160, 320, 40], eyes: [108.157, 236.495, 219.203, 228.145]),
    Expected(width: 1240, height: 780, name: "pill", values: [545, 692, 525, 525, 34, 34, 85.62, 726, 40.8, 3.4, -11, 60.12, 149.88, 726, 25.84], eyes: [63.55, 727.157, 107.69, 724.843]),
    Expected(width: 1240, height: 780, name: "away", values: [868, 820, 130, 130, 129.48, 114.92, 868, 940.38, 60.06, 26.426, -9, 797.8, 938.2, 940.38, 43.243], eyes: [824.994, 944.9, 911.006, 935.86]),
]

private let medium = CGSize(width: 760, height: 600)
private let box = CGRect(x: 453, y: 107, width: 286, height: 269)

/// Un personaje quieto en una postura, con el reloj en cero y sin azar.
private func motion(_ pose: Persona.Pose = .peek(box), stage: CGSize = medium) -> PersonaMotion {
    var m = PersonaMotion(now: 0, random: { 0 })
    m.resize(to: stage)
    m.move(to: pose, animated: false)
    return m
}

private func close(_ a: Double, _ b: Double, _ margin: Double = 0.01) -> Bool { abs(a - b) <= margin }

struct PersonaPoseTests {
    @Test(arguments: poses) fileprivate func matchesThePrototype(_ expected: Expected) throws {
        let m = motion(expected.pose, stage: CGSize(width: expected.width, height: expected.height))
        let p = try #require(m.geometry)
        let got = [p.cx, p.top, p.al, p.ar, p.rt, p.rb, p.px, p.py, p.e, p.sep, p.lid, p.hx1, p.hx2, p.hy, p.he]
        for (a, b) in zip(got, expected.values) { #expect(close(a, b), "\(got)") }
        let eyes = PersonaFrame(m).eyes.flatMap { [Double($0.center.x), Double($0.center.y)] }
        #expect(eyes.count == 4)
        for (a, b) in zip(eyes, expected.eyes) { #expect(close(a, b), "\(eyes)") }
    }

    @Test(arguments: [
        (420.0, 600.0, 59.36, 53.68, 193.6526, 120.09 + 59.36 / 2),
        (760.0, 600.0, 77.28, 82.64, 388.6903, 130.57 + 77.28 / 2),
        (1240.0, 780.0, 100.8, 114.4, 637.3622, 141.7 + 100.8 / 2),
    ]) func theThreadSeparatesTheEyes(width: Double, height: Double, size: Double, left: Double, length: Double, y: Double) throws {
        var m = motion(.fill(eyes: nil, thread: nil), stage: CGSize(width: width, height: height))
        m.thread(0.6)
        #expect(m.isMoving)
        m.advance(to: 2)
        let frame = PersonaFrame(m)
        let line = try #require(frame.line)
        #expect(close(frame.eyes[0].size, size) && close(frame.eyes[1].size, size))
        #expect(close(line.rect.minX, left) && close(line.rect.width, length))
        #expect(close(frame.eyes[0].center.y, y) && close(frame.eyes[1].center.y, y))
        #expect(line.progress == 0.6 && line.opacity == 1)
        m.thread(nil)
        m.advance(to: 4)
        #expect(PersonaFrame(m).line == nil)
        #expect(!m.isThreadOpen)
    }

    @Test func growsFromOnePoseToAnother() throws {
        var m = motion()
        let from = try #require(m.geometry)
        m.move(to: .fill(eyes: nil, thread: nil), animated: true)
        m.advance(to: 0.22)
        let half = try #require(m.geometry), to = try #require(m.destination)
        // La curva de crecer: a mitad de tiempo va por 1 - 0,5^3,2 × 0,925.
        let k = 1 - pow(0.5, 3.2) * 0.925
        #expect(close(half.e, from.e + (to.e - from.e) * k))
        #expect(close(half.al, from.al + (to.al - from.al) * k))
        m.advance(to: 0.45)
        #expect(m.geometry == to && !m.isInTransit)
    }

    @Test func aResizeHalfwayCorrectsTheDestination() throws {
        var m = motion()
        m.move(to: .fill(eyes: nil, thread: nil), animated: true)
        m.advance(to: 0.2)
        let halfway = try #require(m.geometry)
        m.resize(to: CGSize(width: 1240, height: 780))
        #expect(m.isInTransit && m.geometry == halfway)
        #expect(m.destination?.e == 180)
        m.advance(to: 0.45)
        #expect(m.geometry?.e == 180)
    }

    @Test func aResizeRepositionsWithoutAnimating() throws {
        var m = motion()
        m.resize(to: CGSize(width: 900, height: 600))
        let moved = CGRect(x: 590, y: 107, width: 286, height: 269)
        m.move(to: .peek(moved), animated: true)
        #expect(!m.isInTransit)
        #expect(m.geometry == .peek(moved))
    }

    @Test func theSameKindElsewhereStillGrowsWithoutAResize() {
        var m = motion()
        m.move(to: .peek(box.offsetBy(dx: 0, dy: 28)), animated: true)
        #expect(m.isInTransit)
    }

    @Test func fillWaitsForTheStage() {
        var m = PersonaMotion(now: 0, random: { 0 })
        m.move(to: .fill(eyes: nil, thread: nil), animated: true)
        #expect(m.geometry == nil && PersonaFrame(m).body == nil)
        m.resize(to: medium)
        #expect(m.geometry?.e == 138 && !m.isInTransit)
    }
}

struct PersonaGazeTests {
    private let left = CGPoint(x: 0, y: 232), right = CGPoint(x: 760, y: 232)

    @Test func aLookBeatsThePointerAndExpires() {
        var m = motion()
        m.pointer(left)
        #expect(m.gazeTarget.x < -0.9)
        m.look(at: .point(right), for: 1.8)
        #expect(m.gazeTarget.x > 0.9)
        m.advance(to: 1)
        m.pointer(left)
        #expect(m.gazeTarget.x > 0.9)
        m.advance(to: 1.9)
        #expect(m.gazeTarget.x < -0.9)
    }

    @Test func thePointerBeatsTheRestingPoint() {
        var m = motion()
        m.rest(on: right, others: [])
        #expect(m.gazeTarget.x > 0.9)
        m.pointer(left)
        #expect(m.gazeTarget.x < -0.9)
        m.pointer(nil)
        #expect(m.gazeTarget.x > 0.9)
    }

    @Test func theSpringArrivesAndThenStops() {
        var m = motion()
        m.look(at: .point(left), for: 60)
        #expect(m.isMoving)
        m.advance(to: 0.05)
        #expect(m.gaze.x < 0 && m.gaze.x > m.gazeTarget.x)
        for frame in 4...90 { m.advance(to: Double(frame) / 60) }
        #expect(!m.isMoving)
        #expect(m.gaze.x == m.gazeTarget.x)
    }
}

struct PersonaGestureTests {
    /// En reposo, ojos redondos en todas las posturas: el párpado bajo se lee como preocupación. Solo baja si algo falla.
    @Test func theLidStaysUpUnlessSomethingFails() {
        var m = motion(.fill(eyes: nil, thread: nil), stage: CGSize(width: 760, height: 600))
        let calm = PersonaFrame(m).eyes[0].lid
        #expect(calm < -0.6)
        m.worry(true)
        m.advance(to: 1)
        #expect(PersonaFrame(m).eyes[0].lid > calm + 0.2)
        m.worry(false)
        m.advance(to: 2)
        #expect(abs(PersonaFrame(m).eyes[0].lid - calm) < 0.001)
        #expect(!m.isMoving)
    }

    /// En «Empezar» y en Cursos mira hacia abajo todo el rato: tampoco ahí asoma el párpado.
    @Test func lookingDownKeepsTheEyesOpen() {
        for pose in [Persona.Pose.peek(CGRect(x: 500, y: 100, width: 200, height: 188)), .fill(eyes: nil, thread: nil), .pill(CGRect(x: 14, y: 520, width: 500, height: 66))] {
            var m = motion(pose, stage: CGSize(width: 760, height: 600))
            let calm = PersonaFrame(m).eyes[0].lid
            m.look(at: .point(CGPoint(x: 300, y: 1200)), for: 60)
            for frame in 1...120 { m.advance(to: Double(frame) / 60) }
            #expect(m.gaze.y > 0.5)
            #expect(PersonaFrame(m).eyes[0].lid <= calm + 0.001)
        }
    }

    @Test func blinksAndReopens() {
        var m = motion()
        m.blink(1)
        m.advance(to: 0.12)
        #expect(m.blinkClose == 1)
        #expect(PersonaFrame(m).eyes[0].lid > 0.3)
        m.advance(to: 0.28)
        #expect(m.blinkClose == 0 && !m.isMoving)
    }

    @Test func smilesForAWhileAndGoesBackToContent() {
        var m = motion()
        m.content(true)
        m.advance(to: 1)
        #expect(close(m.value(.smile), 0.34))
        m.smile(for: 1.7)
        m.advance(to: 1.5)
        #expect(m.value(.smile) == 1)
        m.advance(to: 3.2)
        #expect(close(m.value(.smile), 0.34))
    }

    @Test func sleepsAndWakesInSteps() {
        var m = motion()
        m.sleep(over: 0.9)
        m.advance(to: 1)
        #expect(m.value(.close) == 1 && m.value(.yield) == 1 && !m.isMoving)
        m.wake()
        m.advance(to: 1.5)
        #expect(close(m.value(.close), 0.62))
        m.advance(to: 1.879)
        #expect(close(m.value(.close), 0.86) && m.value(.yield) == 1)
        m.advance(to: 2.4)
        #expect(m.value(.close) == 0)
        m.advance(to: 2.65)
        #expect(m.blinkStart != nil)
    }

    @Test func fallingAsleepAgainCancelsTheWaking() {
        var m = motion()
        m.sleep(over: 0)
        m.wake()
        m.advance(to: 0.5)
        m.sleep(over: 0)
        m.advance(to: 4)
        #expect(m.value(.close) == 1 && m.isAsleep)
    }

    @Test func thinkingLooksUpFromSideToSide() {
        var m = motion()
        m.think(true)
        #expect(m.gazeTarget == (-0.5, -0.95))
        m.advance(to: 0.63)
        #expect(m.gazeTarget == (0.6, -0.95))
        m.think(false)
        #expect(m.gazeTarget == (0, 0))
    }

    @Test func onItsOwnItBlinksAndLooksAtSomething() {
        var m = motion()
        m.rest(on: nil, others: [CGPoint(x: 0, y: 232)])
        m.advance(to: 2.75)
        #expect(m.blinkStart != nil)
        m.advance(to: 3)
        #expect(m.gazeTarget.x < -0.9)
    }

    @Test func reducedMotionHasNoSpringNoGrowingAndNothingOnItsOwn() {
        var m = motion()
        m.reducedMotion = true
        #expect(m.nextCue == nil)
        m.look(at: .unit(1, 0), for: 1_000_000)
        m.advance(to: 0.1)
        #expect(m.gaze.x == 1 && !m.isMoving)
        m.move(to: .fill(eyes: nil, thread: nil), animated: true)
        #expect(!m.isInTransit && m.fade == 0)
        m.advance(to: 0.4)
        #expect(m.fade == 1 && !m.isMoving)
        m.blink(1)
        m.smile(for: 1)
        #expect(m.value(.smile) == 1 && m.blinkStart == nil)
    }

    /// En Tiempo los ojos siguen al sol: con movimiento reducido, el cuerpo no se apaga por eso.
    @Test func reducedMotionDoesNotFadeATallBodyThatBarelyMoves() {
        var m = motion()
        m.reducedMotion = true
        var pose = TallPose(cx: 417, top: 212, left: 322, right: 322, curve: 368, eyes: CGPoint(x: 254, y: 316), eye: 146)
        m.move(to: .tall(pose), animated: true)
        m.advance(to: 0.4)
        pose.eyes.x = 262
        m.move(to: .tall(pose), animated: true)
        #expect(m.fade == 1 && !m.isInTransit)
        #expect(m.settled().geometry == m.geometry)
        // Si de verdad cambia de sitio, sí se funde.
        pose.top = 640
        m.move(to: .tall(pose), animated: true)
        #expect(m.fade == 0)
    }
}

@MainActor struct PersonaTests {
    private final class Clock { var now = 0.0 }

    @Test func asksForFramesOnlyWhileSomethingMoves() {
        let clock = Clock()
        let persona = Persona(clock: { clock.now }, random: { 0 })
        persona.stage = medium
        persona.move(to: .peek(box))
        #expect(!persona.isAnimating)
        persona.move(to: .fill(eyes: nil, thread: nil))
        #expect(persona.isAnimating)
        clock.now = 0.5
        _ = persona.frame()
        #expect(!persona.motion.isMoving)
        #expect(persona.pose == .fill(eyes: nil, thread: nil))
    }

    @Test func remembersSleep() {
        let persona = Persona(clock: { 0 }, random: { 0 })
        persona.sleep()
        #expect(persona.isAsleep)
    }
}
