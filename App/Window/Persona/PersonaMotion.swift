import Foundation

/// Lo que se mueve del personaje: posturas, muelles y tiempos. Es un valor, sin relojes propios: el instante se le da desde fuera.
struct PersonaMotion {
    enum Kind { case peek, fill, pill, tall, away }
    enum Ease {
        case smooth, grow
        func callAsFunction(_ t: Double) -> Double {
            switch self {
            case .smooth: t * t * (3 - 2 * t)
            case .grow: 1 - pow(1 - t, 3.2) * (1 - t * 0.15)
            }
        }
    }
    enum Value: CaseIterable { case close, smile, thread, yield, light, worry }
    /// Hacia dónde mirar: un punto de la ventana o una dirección de -1 a 1.
    enum Aim: Equatable { case point(CGPoint), unit(Double, Double) }
    /// Lo que está por pasar. Uno de cada clase como mucho.
    enum Cue: CaseIterable, Hashable { case secondBlink, unfix, smileEnd, think, idle, idleLook, wake }

    static let poseDuration = 0.44, blinkDuration = 0.27, fadeDuration = 0.22, resizeWindow = 0.25
    /// Lo que tarda en despertarse del todo.
    static let wakeDuration = 1.88

    private struct Tween { var from, to, start, duration: Double; var ease: Ease }
    private struct Transit { var from, to: PersonaGeometry; var start: Double; var duration = PersonaMotion.poseDuration }

    private(set) var stage = CGSize.zero
    private(set) var pose = Persona.Pose.away
    /// Nil hasta la primera postura que se pueda medir: entonces no hay nada que dibujar.
    private(set) var geometry: PersonaGeometry?
    var reducedMotion = false { didSet { if reducedMotion != oldValue { reducedMotionChanged() } } }
    private(set) var isAsleep = false
    /// El ojo sigue cerrado por el sueño: dormido, o despertando y aún sin abrirlo. Un parpadeo no cuenta.
    private(set) var isShutBySleep = false
    private(set) var isThinking = false
    private(set) var isThreadOpen = false
    private(set) var progress = 0.0
    /// Mirada con muelle, x e y de -1 a 1.
    private(set) var gaze = (x: 0.0, y: 0.0)

    private var placed = false
    private var transit: Transit?
    private var values: [Value: Double] = [.close: 0, .smile: 0, .thread: 0, .yield: 0, .light: 1, .worry: 0]
    private var tweens: [Value: Tween] = [:]
    private var velocity = (x: 0.0, y: 0.0)
    private var restPoint: CGPoint?
    private var others: [CGPoint] = []
    private(set) var pointerPoint: CGPoint?
    private var fixed: Aim?
    private var fixedUntil = 0.0
    private var cues: [Cue: Double] = [:]
    private var idleTurn = 0
    private var idleTarget: Aim?
    private var thinkStep = 0
    private var wakeStep = 0
    private var blinks = 0
    private(set) var blinkStart: Double?
    private var fadeStart: Double?
    private var smiling = false
    private var smileBase = 0.0
    private var time: Double
    private var resizedAt = -Double.infinity
    private let random: () -> Double

    init(now: Double, random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
        time = now
        self.random = random
        cues[.idle] = now + 2.7 + random() * 2.1
    }

    var kind: Kind { Self.kind(of: pose) }
    static func kind(of pose: Persona.Pose) -> Kind {
        switch pose {
        case .peek: .peek
        case .fill: .fill
        case .pill: .pill
        case .tall: .tall
        case .away: .away
        }
    }
    func value(_ value: Value) -> Double { values[value] ?? 0 }
    var isInTransit: Bool { transit != nil }
    /// La postura a la que va, o en la que está.
    var destination: PersonaGeometry? { transit?.to ?? geometry }

    /// Hay que dibujar fotogramas. Quieto del todo, no.
    var isMoving: Bool {
        if transit != nil || !tweens.isEmpty || blinkStart != nil || fadeStart != nil { return true }
        guard geometry != nil, !reducedMotion else { return false }
        let target = gazeTarget
        return abs(velocity.x) + abs(target.x - gaze.x) > 0.002 || abs(velocity.y) + abs(target.y - gaze.y) > 0.002
    }

    /// El siguiente momento en que pasa algo aunque ahora esté quieto.
    var nextCue: Double? { cues.values.min() }

    // MARK: El paso del tiempo

    mutating func advance(to now: Double) {
        while let (cue, at) = cues.min(by: { $0.value < $1.value }), at <= now {
            integrate(to: at)
            cues[cue] = nil
            fire(cue, at: at)
        }
        integrate(to: now)
    }

    private mutating func integrate(to now: Double) {
        guard now > time else { return }
        let elapsed = now - time
        let wasMoving = isMoving
        time = now
        if let t = transit {
            let k = min(1, max(0, (now - t.start) / t.duration))
            geometry = k >= 1 ? t.to : t.from.mixed(with: t.to, Ease.grow(k))
            if k >= 1 { transit = nil }
        }
        for (key, tween) in tweens {
            let k = min(1, max(0, (now - tween.start) / tween.duration))
            values[key] = tween.from + (tween.to - tween.from) * tween.ease(k)
            if k >= 1 { values[key] = tween.to; tweens[key] = nil }
        }
        openFromSleep()
        if let start = blinkStart, now - start >= Self.blinkDuration { blinkStart = nil }
        if let start = fadeStart, now - start >= Self.fadeDuration { fadeStart = nil }
        spring(over: elapsed, wasMoving: wasMoving)
    }

    /// El muelle del prototipo, por fotogramas de 1/60 s.
    private mutating func spring(over elapsed: Double, wasMoving: Bool) {
        let target = gazeTarget
        // Quieto o sin pantalla, no hay nada que recorrer.
        if reducedMotion || geometry == nil || !wasMoving || elapsed > 2 {
            if reducedMotion || elapsed > 2 { gaze = target; velocity = (0, 0) }
            return
        }
        var frames = elapsed * 1000 / 16.7
        while frames > 0.001 {
            let dt = min(1, frames)
            frames -= dt
            velocity.x = (velocity.x + (target.x - gaze.x) * 0.08 * dt) * pow(0.68, dt)
            velocity.y = (velocity.y + (target.y - gaze.y) * 0.08 * dt) * pow(0.68, dt)
            gaze.x += velocity.x * dt
            gaze.y += velocity.y * dt
        }
        if abs(velocity.x) + abs(target.x - gaze.x) <= 0.002, abs(velocity.y) + abs(target.y - gaze.y) <= 0.002 {
            gaze = target
            velocity = (0, 0)
        }
    }

    /// Lo que se ve cuando todo ha llegado: para dibujar sin animar.
    func settled() -> PersonaMotion {
        var copy = self
        if let t = copy.transit { copy.geometry = t.to; copy.transit = nil }
        for (key, tween) in copy.tweens { copy.values[key] = tween.to }
        copy.tweens = [:]
        copy.openFromSleep()
        copy.blinkStart = nil
        copy.fadeStart = nil
        copy.gaze = copy.gazeTarget
        copy.velocity = (0, 0)
        return copy
    }

    var fade: Double {
        guard let fadeStart else { return 1 }
        return min(1, max(0, (time - fadeStart) / Self.fadeDuration))
    }

    var blinkClose: Double {
        guard let blinkStart else { return 0 }
        let t = (time - blinkStart) / Self.blinkDuration
        if t >= 1 { return 0 }
        return t < 0.4 ? Ease.smooth(t / 0.4) : t < 0.52 ? 1 : 1 - Ease.smooth((t - 0.52) / 0.48)
    }

    // MARK: Posturas

    private func measure(_ pose: Persona.Pose) -> PersonaGeometry? {
        let hasStage = stage.width > 0 && stage.height > 0
        switch pose {
        case .peek(let box): return .peek(box)
        case .pill(let box): return .pill(box)
        case .fill(let eyes, let thread): return hasStage ? .fill(eyes: eyes, thread: thread, stage: stage) : nil
        case .tall(let tall): return hasStage ? .tall(tall, stage: stage) : nil
        case .away: return hasStage ? .away(stage: stage, near: geometry?.cx) : nil
        }
    }

    mutating func move(to new: Persona.Pose, animated: Bool) {
        if placed, new == pose, geometry != nil { return }
        let same = placed && Self.kind(of: new) == kind && geometry != nil
        let first = geometry == nil
        let barelyMoves = Self.barelyMoves(from: pose, to: new)
        pose = new
        placed = true
        set(.light, to: Self.kind(of: new) == .pill ? 0.22 : 1, over: first || !animated ? 0 : 0.4)
        guard let target = measure(new) else { geometry = nil; transit = nil; return }
        if same, time - resizedAt < Self.resizeWindow {
            // La ventana está cambiando de tamaño: se recoloca, o se corrige el destino si iba de camino.
            if transit != nil { transit?.to = target } else { geometry = target }
        } else if let current = geometry, animated, !reducedMotion {
            transit = Transit(from: current, to: target, start: time)
            if case .tall(let tall) = new { transit?.duration = tall.seconds }
        } else {
            if geometry != nil, animated, !barelyMoves { fadeStart = time }
            geometry = target
            transit = nil
        }
    }

    /// Casi en el mismo sitio: en Tiempo los ojos siguen al sol, en Cursos sube una lección. Con movimiento reducido se
    /// coloca sin fundir; apagarlo entero por unos puntos sería un parpadeo.
    private static func barelyMoves(from old: Persona.Pose, to new: Persona.Pose) -> Bool {
        switch (old, new) {
        case (.tall(let a), .tall(let b)):
            return [a.cx - b.cx, a.top - b.top, a.left - b.left, a.right - b.right, a.curve - b.curve, a.eyes.x - b.eyes.x, a.eyes.y - b.eyes.y]
                .allSatisfy { abs($0) < b.eye / 2 }
        #if os(iOS)
        case (.peek(let a), .peek(let b)):
            return [a.midX - b.midX, a.midY - b.midY, a.width - b.width].allSatisfy { abs($0) < b.width / 2 }
        #endif
        default: return false
        }
    }

    mutating func resize(to size: CGSize) {
        guard size != stage else { return }
        if stage != .zero { resizedAt = time }
        stage = size
        guard placed, let target = measure(pose) else { return }
        if transit != nil { transit?.to = target } else { geometry = target }
    }

    // MARK: Mirada

    var gazeTarget: (x: Double, y: Double) {
        guard let q = destination else { return (0, 0) }
        if isThinking { return (thinkStep % 2 == 1 ? 0.6 : -0.5, -0.95) }
        if value(.thread) > 0.5 { return (-0.7 + 1.4 * progress, 0.25) }
        let aim = fixed ?? pointerPoint.map(Aim.point) ?? restPoint.map(Aim.point)
        switch aim {
        case nil: return (0, 0)
        case .unit(let x, let y): return (x, y)
        case .point(let p):
            let R = max(q.e * 2.2, 130), x = (p.x - q.px) / R, y = (p.y - q.py) / (R * 0.8), d = max(1, hypot(x, y))
            return (x / d, y / d)
        }
    }

    mutating func rest(on point: CGPoint?, others: [CGPoint]) {
        restPoint = point
        self.others = others
    }

    mutating func look(at aim: Aim?, for seconds: Double) {
        fixed = aim
        fixedUntil = aim == nil ? 0 : time + seconds
        cues[.unfix] = aim != nil && seconds < 100_000 ? time + seconds : nil
    }

    mutating func pointer(_ point: CGPoint?) {
        pointerPoint = point
        if time > fixedUntil { fixed = nil }
    }

    // MARK: Lo que sabe hacer

    private mutating func set(_ key: Value, to target: Double, over duration: Double, _ ease: Ease = .smooth) {
        if reducedMotion || duration <= 0 {
            values[key] = target
            tweens[key] = nil
        } else {
            tweens[key] = Tween(from: value(key), to: target, start: time, duration: duration, ease: ease)
        }
    }

    mutating func blink(_ times: Int) {
        guard !reducedMotion, !isAsleep, !smiling, value(.close) <= 0.5 else { return }
        blinkStart = time
        blinks = times - 1
        cues[.secondBlink] = times > 1 ? time + 0.33 : nil
    }

    mutating func smile(for seconds: Double) {
        smiling = true
        set(.smile, to: 1, over: 0.26)
        cues[.smileEnd] = time + seconds
    }

    mutating func content(_ on: Bool) {
        smileBase = on ? 0.34 : 0
        if !smiling { set(.smile, to: smileBase, over: 0.24) }
    }

    /// Algo ha fallado: baja un poco el párpado. En reposo los ojos van abiertos, que si no parece que pasa algo.
    mutating func worry(_ on: Bool) { set(.worry, to: on ? 1 : 0, over: 0.3) }

    mutating func sleep(over seconds: Double) {
        guard !isAsleep else { return }
        isAsleep = true
        isShutBySleep = true
        cues[.wake] = nil
        set(.yield, to: 1, over: seconds)
        set(.close, to: 1, over: seconds)
    }

    mutating func wake() {
        guard isAsleep else { return }
        isAsleep = false
        if reducedMotion {
            set(.close, to: 0, over: 0)
            set(.yield, to: 0, over: 0)
            openFromSleep()
            return
        }
        set(.close, to: 0.62, over: 0.42)
        wakeStep = 1
        cues[.wake] = time + 0.68
    }

    mutating func think(_ on: Bool) {
        guard on != isThinking else { return }
        isThinking = on
        thinkStep = 0
        cues[.think] = on && !reducedMotion ? time + 0.62 : nil
    }

    mutating func thread(_ amount: Double?) {
        guard let amount else {
            guard isThreadOpen else { return }
            isThreadOpen = false
            set(.thread, to: 0, over: 0.42, .grow)
            return
        }
        progress = min(1, max(0, amount))
        if !isThreadOpen {
            isThreadOpen = true
            set(.thread, to: 1, over: 0.44, .grow)
        }
    }

    /// La raya se funde también al abrir; pasado el 0,8 ya no vuelve, aunque el ojo rebote al despertar.
    private mutating func openFromSleep() {
        if !isAsleep, value(.close) <= 0.8 { isShutBySleep = false }
    }

    private mutating func reducedMotionChanged() {
        if reducedMotion {
            for cue in [Cue.idle, .idleLook, .think, .secondBlink] { cues[cue] = nil }
            if cues[.wake] != nil { cues[.wake] = nil; values[.close] = 0; values[.yield] = 0 }
            for (key, tween) in tweens { values[key] = tween.to }
            tweens = [:]
            openFromSleep()
            if let t = transit { geometry = t.to; transit = nil }
            blinkStart = nil
        } else {
            cues[.idle] = time + 2.7 + random() * 2.1
            if isThinking { cues[.think] = time + 0.62 }
        }
    }

    private mutating func fire(_ cue: Cue, at: Double) {
        switch cue {
        case .secondBlink: blink(blinks)
        case .unfix: fixed = nil; fixedUntil = 0
        case .smileEnd: smiling = false; set(.smile, to: smileBase, over: 0.38)
        case .think:
            thinkStep += 1
            if thinkStep % 3 == 0 { blink(1) }
            cues[.think] = at + 0.62
        case .wake:
            switch wakeStep {
            case 1: set(.close, to: 0.86, over: 0.2); cues[.wake] = at + 0.2
            case 2: set(.yield, to: 0, over: 0.42); set(.close, to: 0, over: 0.38); cues[.wake] = at + 0.38
            case 3: cues[.wake] = at + 0.12
            default: blink(2)
            }
            wakeStep += 1
        case .idle:
            // A su aire: parpadea, mira algo de la pantalla, te mira y vuelve.
            cues[.idle] = at + 2.7 + random() * 2.1
            guard !isAsleep, !isThinking, !isThreadOpen, geometry != nil else { return }
            blink(1)
            guard pointerPoint == nil, fixed == nil else { return }
            let things: [Aim?] = others.map { .point($0) } + [.unit(0, -0.1), nil]
            idleTarget = things[idleTurn % things.count]
            idleTurn += 1
            if idleTarget != nil { cues[.idleLook] = at + 0.11 }
        case .idleLook:
            guard pointerPoint == nil, fixed == nil, !isThinking, !isThreadOpen else { return }
            look(at: idleTarget, for: 1.5)
        }
    }
}
