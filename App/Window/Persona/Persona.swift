import NimbusCore
import Observation
import QuartzCore
import SwiftUI

/// El personaje: un cuerpo y dos ojos. Hay uno solo, entre el fondo y las pantallas, y pasa de una postura a otra creciendo.
/// Las medidas son puntos dentro de la ventana, con el origen arriba a la izquierda.
@MainActor @Observable final class Persona {
    enum Pose: Equatable {
        /// Una cabeza redonda en esa caja (alto = 0,94 × ancho). Un bloque le tapa la parte baja.
        case peek(CGRect)
        /// El canto rodado que llena la ventana. `eyes`: esquina superior izquierda del primer ojo y su diámetro en el alto. `thread`: dónde va la línea.
        case fill(eyes: CGRect?, thread: CGRect?)
        /// La cápsula oscura de Semana, con los ojos al principio.
        case pill(CGRect)
        /// De cuerpo entero, solo en la talla vertical del iPad: media elipse arriba y recto hasta el borde de abajo.
        case tall(TallPose)
        /// Escondido bajo el borde.
        case away
    }
    private(set) var pose: Pose = .away
    private(set) var isAsleep = false
    /// El tamaño de la ventana, que hace falta para `fill` y `away`.
    var stage: CGSize = .zero { didSet { if stage != oldValue { command { $0.resize(to: stage) } } } }

    /// Con algo en marcha se piden fotogramas; quieto, ninguno.
    private(set) var isAnimating = false
    /// Cambia con cada orden, para que la vista se vuelva a dibujar aunque no haya animación.
    private(set) var revision = 0
    /// El reflejo del cielo sobre el cuerpo, en la pantalla del Tiempo. Nil: el de la apariencia.
    var tint: Color?
    /// Los párpados, más apagados. Solo el curso terminado del iPad.
    var hasSoftLids = false

    @ObservationIgnored private(set) var motion: PersonaMotion
    @ObservationIgnored private let clock: () -> Double
    /// Para las pruebas.
    @ObservationIgnored private(set) var framesDrawn = 0
    @ObservationIgnored private var timer: Task<Void, Never>?
    /// Sin ventana a la vista no hay parpadeos ni relojes.
    @ObservationIgnored var isOnScreen = false { didSet { if isOnScreen != oldValue { arm() } } }
    @ObservationIgnored var reducedMotion = false { didSet { if reducedMotion != oldValue { command { $0.reducedMotion = reducedMotion } } } }

    init(clock: @escaping () -> Double = { CACurrentMediaTime() }, random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
        self.clock = clock
        motion = PersonaMotion(now: clock(), random: random)
    }

    /// Cambia de postura. Con `animated: false`, o si ya estaba en esa clase de postura y solo cambia el tamaño de la ventana, se recoloca sin animar.
    func move(to pose: Pose, animated: Bool = true) {
        command { $0.move(to: pose, animated: animated) }
        if self.pose != pose { self.pose = pose }
    }

    /// A dónde mira cuando nadie mueve el ratón, y qué más hay en la pantalla que le interese.
    func rest(on point: CGPoint?, others: [CGPoint] = []) { command { $0.rest(on: point, others: others) } }
    /// Mirada pasajera. Manda sobre el ratón mientras dura.
    func look(at point: CGPoint?, for seconds: Double = 1.8) { command { $0.look(at: point.map(PersonaMotion.Aim.point), for: seconds) } }
    /// Dónde está el ratón. Nil: ha salido de la ventana.
    func pointer(_ point: CGPoint?) { command { $0.pointer(point) } }
    func blink(_ times: Int = 1) { command { $0.blink(times) } }
    func smile(for seconds: Double = 1.7) { command { $0.smile(for: seconds) } }
    /// Media sonrisa mientras se señala un botón que cierra algo.
    func content(_ on: Bool) { command { $0.content(on) } }
    /// Cara de preocupación, solo mientras se enseña un fallo.
    func worry(_ on: Bool) { command { $0.worry(on) } }
    func sleep() { fallAsleep(over: 0.9) }
    /// Como `sleep()`, tardando lo que se diga. Con 0, ya dormido.
    func fallAsleep(over seconds: Double) {
        command { $0.sleep(over: seconds) }
        isAsleep = true
    }
    func wake() async {
        guard isAsleep else { return }
        command { $0.wake() }
        isAsleep = false
        if !reducedMotion { try? await Task.sleep(for: .seconds(PersonaMotion.wakeDuration)) }
    }
    func think(_ on: Bool) { command { $0.think(on) } }
    /// Separa los ojos y llena la línea entre ellos, de 0 a 1. Nil: se vuelven a juntar.
    func thread(_ progress: Double?) { command { $0.thread(progress) } }

    // MARK: Para la vista

    /// El fotograma de ahora. Al quedarse quieto, deja de pedirlos.
    func frame() -> PersonaFrame {
        framesDrawn += 1
        motion.advance(to: clock())
        if isAnimating, !motion.isMoving { Task { @MainActor [weak self] in self?.refresh() } }
        return PersonaFrame(motion)
    }

    /// El fotograma al que se va a llegar, sin animar.
    func settledFrame() -> PersonaFrame {
        _ = revision
        return PersonaFrame(motion.settled())
    }

    private func command(_ change: (inout PersonaMotion) -> Void) {
        motion.advance(to: clock())
        change(&motion)
        refresh()
    }

    private func refresh() {
        revision &+= 1
        let moving = motion.isMoving
        if moving != isAnimating { isAnimating = moving }
        arm()
    }

    /// Un solo reloj dormido hasta lo siguiente que toque: el parpadeo, el fin de una sonrisa...
    private func arm() {
        timer?.cancel()
        timer = nil
        guard isOnScreen, let next = motion.nextCue else { return }
        let wait = max(0, next - clock())
        timer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            motion.advance(to: clock())
            refresh()
        }
    }
}
