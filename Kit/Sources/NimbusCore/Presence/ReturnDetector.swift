import Foundation

/// Guarda la última vez que tocaste el Mac y avisa cuando vuelves. No mira qué haces: solo los segundos desde la última tecla o movimiento.
@MainActor public final class ReturnDetector {
    public private(set) var lastSeen: Date
    /// Cuánto hay que estar fuera para que salude. Se cambia desde Ajustes.
    public var minimumAway: TimeInterval
    private let calendar: Calendar
    private let idleSeconds: () -> TimeInterval
    private let isLocked: () -> Bool
    private let save: (Date) -> Void
    private let greet: (Greeting) -> Void
    /// Lo último escrito en disco: se escribe como mucho una vez por minuto.
    private var saved: Date

    public init(lastSeen: Date, minimumAway: TimeInterval, calendar: Calendar, idleSeconds: @escaping () -> TimeInterval,
                isLocked: @escaping () -> Bool, save: @escaping (Date) -> Void, greet: @escaping (Greeting) -> Void) {
        self.lastSeen = lastSeen; self.minimumAway = minimumAway; self.calendar = calendar
        self.idleSeconds = idleSeconds; self.isLocked = isLocked; self.save = save; self.greet = greet
        saved = lastSeen
    }

    /// Escribe lo pendiente: al bloquear, al dormir y al salir.
    public func flush() {
        guard saved != lastSeen else { return }
        saved = lastSeen
        save(lastSeen)
    }

    /// Se llama cada pocos segundos y al despertar o desbloquear. Con la pantalla bloqueada no cuenta: escribir la contraseña no es haber entrado.
    public func check(now: Date) {
        guard !isLocked() else { return flush() }
        // Solo cuenta un toque de los últimos 30 s, y se mide de toque a toque. Así no engañan ni los milisegundos de la medida ni un despertar sin nadie delante.
        let idle = idleSeconds(), touch = now.addingTimeInterval(-idle)
        // El reloj se ha corregido hacia atrás: la marca quedaría en el futuro y no se volvería a saludar.
        if lastSeen > now {
            lastSeen = now
            return flush()
        }
        guard idle < 30, touch > lastSeen else { return }
        let greeting = GreetingRule.greeting(lastSeen: lastSeen, now: touch, minimumAway: minimumAway, calendar: calendar)
        lastSeen = touch
        if greeting != nil || abs(touch.timeIntervalSince(saved)) >= 60 { flush() }
        if let greeting { greet(greeting) }
    }
}
