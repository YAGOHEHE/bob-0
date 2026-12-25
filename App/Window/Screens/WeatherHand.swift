import NimbusWeather
import Observation
import SwiftUI

/// Por dónde va el sol cuando no va con el reloj: arrastrado, con el teclado o camino de un plan.
@MainActor @Observable final class WeatherHand {
    /// El minuto elegido. Nil: el de ahora.
    private(set) var chosen: Double?
    /// En movimiento: el cielo lo sigue sin mezclas.
    private(set) var isMoving = false
    /// El sol está llegando a su sitio, al entrar.
    private(set) var isArriving = false
    /// El panel de elegir ciudad, abierto: girar el iPad no lo cierra. Verdadero: con el cursor en el buscador. Nil: cerrado.
    @ObservationIgnored var panelWriting: Bool?
    /// Ya se ha entrado en Tiempo: al girar el iPad, el sol no vuelve a llegar.
    @ObservationIgnored var isHere = false
    /// A dónde se va. Con varias pulsaciones seguidas, la siguiente cuenta desde aquí y no desde medio camino.
    @ObservationIgnored private var target: Double?
    @ObservationIgnored private var motion: Task<Void, Never>?
    @ObservationIgnored private var day: Date?
    /// Sin movimiento, o al dibujar con `--render`, se llega de golpe.
    @ObservationIgnored var isInstant = false

    /// La hora que se enseña, siempre dentro del día que hay. `bounds`: la talla vertical del iPad llega también a la noche.
    func minute(_ today: WeatherToday, in bounds: ClosedRange<Double>? = nil) -> Double {
        guard let chosen, day == today.dayStart else { return Double(today.now) }
        return Self.clamp(chosen, today, bounds)
    }

    private static func clamp(_ m: Double, _ today: WeatherToday, _ bounds: ClosedRange<Double>?) -> Double {
        let range = bounds ?? Double(today.first)...Double(today.last)
        return min(max(m, range.lowerBound), range.upperBound)
    }

    /// Ha pasado la medianoche, o la ciudad va en otro día: la hora elegida era de otro.
    func dayChanged(to today: WeatherToday) {
        if day != today.dayStart { reset() }
    }

    func reset() {
        stop()
        chosen = nil
    }

    func stop() {
        motion?.cancel()
        motion = nil
        target = nil
        isMoving = false
        isArriving = false
    }

    /// El sol llega a su sitio desde un rato antes.
    func arrive(_ today: WeatherToday) {
        guard !isInstant else { return reset() }
        day = today.dayStart
        chosen = max(Double(today.first), Double(today.now - 170))
        travel(to: Double(today.now), today, duration: 0.64)
        isArriving = true
    }

    func drag(to minute: Double, _ today: WeatherToday, in bounds: ClosedRange<Double>? = nil) {
        motion?.cancel()
        target = nil
        day = today.dayStart
        isMoving = true
        isArriving = false
        chosen = Self.clamp(minute, today, bounds)
    }

    /// Al soltar se queda en los cinco minutos más cercanos, o vuelve al reloj si se deja al lado de ahora.
    func release(_ today: WeatherToday, in bounds: ClosedRange<Double>? = nil) {
        let m = minute(today, in: bounds), now = Double(today.now)
        travel(to: abs(m - now) < 8 ? now : (m / 5).rounded() * 5, today, duration: 0.12, in: bounds)
    }

    func go(to minute: Double, _ today: WeatherToday, duration: Double? = nil, in bounds: ClosedRange<Double>? = nil) {
        let distance = abs(minute - self.minute(today, in: bounds))
        travel(to: minute, today, duration: duration ?? 0.38 + min(0.62, distance * 0.0015), in: bounds)
    }

    /// A los cuartos en punto.
    func step(_ delta: Double, _ today: WeatherToday, in bounds: ClosedRange<Double>? = nil) {
        let from = (target ?? minute(today, in: bounds)).rounded()
        let next = delta > 0 ? floor((from + 0.01) / 15) * 15 + delta : ceil((from - 0.01) / 15) * 15 + delta
        travel(to: next, today, duration: 0.2, in: bounds)
    }

    private func travel(to minute: Double, _ today: WeatherToday, duration: Double, in bounds: ClosedRange<Double>? = nil) {
        motion?.cancel()
        let from = self.minute(today, in: bounds), now = Double(today.now)
        let goal = Self.clamp(minute, today, bounds)
        day = today.dayStart
        // Nil: otra vez con el reloj.
        let end = goal == now ? nil : goal
        guard !isInstant else {
            stop()
            chosen = end
            return
        }
        target = goal
        isMoving = true
        isArriving = false
        chosen = from
        motion = Task { [weak self] in
            let start = ContinuousClock.now
            while !Task.isCancelled {
                let passed = start.duration(to: .now)
                let k = min(1, passed / .seconds(duration))
                let e = k < 0.5 ? 4 * k * k * k : 1 - pow(2 - 2 * k, 3) / 2
                guard let self else { return }
                chosen = from + (goal - from) * e
                if k >= 1 { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
            guard !Task.isCancelled, let self else { return }
            chosen = end
            stop()
        }
    }
}
