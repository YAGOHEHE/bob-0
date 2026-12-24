import NimbusWeather
import Observation
import SwiftUI

/// Por dónde va el sol cuando no va con el reloj: arrastrado, con el teclado o camino de un plan.
@MainActor @Observable final class WeatherHand {
    /// El minuto elegido. Nil: el de ahora.
    private(set) var chosen: Double?
    /// En movimiento: el cielo lo sigue sin mezclas.
    private(set) var isMoving = false
    /// A dónde se va. Con varias pulsaciones seguidas, la siguiente cuenta desde aquí y no desde medio camino.
    @ObservationIgnored private var target: Double?
    @ObservationIgnored private var motion: Task<Void, Never>?
    @ObservationIgnored private var day: Date?
    /// Sin movimiento, o al dibujar con `--render`, se llega de golpe.
    @ObservationIgnored var isInstant = false

    /// La hora que se enseña, siempre dentro del día que hay.
    func minute(_ today: WeatherToday) -> Double {
        guard let chosen, day == today.dayStart else { return Double(today.now) }
        return min(max(chosen, Double(today.first)), Double(today.last))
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
    }

    /// El sol llega a su sitio desde un rato antes.
    func arrive(_ today: WeatherToday) {
        guard !isInstant else { return reset() }
        day = today.dayStart
        chosen = max(Double(today.first), Double(today.now - 170))
        travel(to: Double(today.now), today, duration: 0.64)
    }

    func drag(to minute: Double, _ today: WeatherToday) {
        motion?.cancel()
        target = nil
        day = today.dayStart
        isMoving = true
        chosen = min(max(minute, Double(today.first)), Double(today.last))
    }

    /// Al soltar se queda en los cinco minutos más cercanos, o vuelve al reloj si se deja al lado de ahora.
    func release(_ today: WeatherToday) {
        let m = minute(today), now = Double(today.now)
        travel(to: abs(m - now) < 8 ? now : (m / 5).rounded() * 5, today, duration: 0.12)
    }

    func go(to minute: Double, _ today: WeatherToday, duration: Double? = nil) {
        let distance = abs(minute - self.minute(today))
        travel(to: minute, today, duration: duration ?? 0.38 + min(0.62, distance * 0.0015))
    }

    /// A los cuartos en punto.
    func step(_ delta: Double, _ today: WeatherToday) {
        let from = (target ?? minute(today)).rounded()
        let next = delta > 0 ? floor((from + 0.01) / 15) * 15 + delta : ceil((from - 0.01) / 15) * 15 + delta
        travel(to: next, today, duration: 0.2)
    }

    private func travel(to minute: Double, _ today: WeatherToday, duration: Double) {
        motion?.cancel()
        let from = self.minute(today), now = Double(today.now)
        let goal = min(max(minute, Double(today.first)), Double(today.last))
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
