import Foundation
import Testing
@testable import NimbusCore

/// Las pruebas de la demo (`avisos --logica`).
@Suite struct GreetingTests {
    static let cases: [(String, String, String, Greeting?)] = [
        ("10 min fuera", "2026-12-23 13:00", "2026-12-23 13:10", nil),
        ("3 h 59 min", "2026-12-23 09:00", "2026-12-23 12:59", nil),
        ("4 h justas", "2026-12-23 09:00", "2026-12-23 13:00", .sameDay),
        ("una noche", "2026-12-22 23:40", "2026-12-23 08:10", .newDay(hour: 8)),
        ("se acostó a la 1:00", "2026-12-23 01:00", "2026-12-23 09:00", .newDay(hour: 9)),
        ("cena fuera y vuelve a las 2:30", "2026-12-22 21:30", "2026-12-23 02:30", .sameDay),
        ("pasa la medianoche trabajando", "2026-12-22 23:50", "2026-12-23 00:20", nil),
        ("de ayer a esta tarde", "2026-12-22 20:00", "2026-12-23 16:00", .newDay(hour: 16)),
        ("de ayer a esta noche", "2026-12-22 20:00", "2026-12-23 22:00", .newDay(hour: 22)),
        ("casi 3 días", "2026-12-20 10:00", "2026-12-23 09:59", .newDay(hour: 9)),
        ("3 días", "2026-12-20 10:00", "2026-12-23 10:00", .longTime),
        ("seis semanas", "2026-11-10 10:00", "2026-12-23 23:00", .longTime),
        ("cambio de hora, 24 h reales", "2026-10-24 10:00", "2026-10-25 09:00", .newDay(hour: 9)),
        ("reloj hacia atrás", "2026-12-23 12:00", "2026-12-23 09:00", nil),
        ("octubre, antes de las 5 sigue siendo ayer", "2026-10-24 22:00", "2026-10-25 04:30", .sameDay),
        ("marzo, a las 5 ya es otro día", "2026-03-28 22:00", "2026-03-29 05:00", .newDay(hour: 5)),
    ]

    @Test(arguments: cases) func saludo(_ c: (String, String, String, Greeting?)) {
        #expect(GreetingRule.greeting(lastSeen: at(c.1), now: at(c.2), calendar: madrid) == c.3, "\(c.0)")
    }

    @MainActor @Test func regreso() {
        var idle = 0.0, locked = false, greetings: [Greeting] = [], disk: Date?
        let t0 = at("2026-12-17 10:00")
        let r = ReturnDetector(lastSeen: t0, minimumAway: 4 * 3600, calendar: madrid, idleSeconds: { idle }, isLocked: { locked },
                               save: { disk = $0 }, greet: { greetings.append($0) })
        func after(_ days: Double, _ seconds: Double) -> Date { t0.addingTimeInterval(days * 86400 + seconds) }
        r.check(now: after(0, 60)); #expect(greetings.isEmpty, "trabajando no saluda")
        locked = true; r.check(now: after(6, 0)); #expect(greetings.isEmpty, "con la pantalla bloqueada no saluda")
        locked = false; r.check(now: after(6, 4)); #expect(greetings == [.longTime], "al desbloquear saluda una vez")
        r.check(now: after(6, 9)); r.check(now: after(6, 60)); #expect(greetings.count == 1, "y no lo repite")
        r.flush(); #expect(disk == after(6, 60), "la última vez queda guardada")
        idle = 5 * 3600; r.check(now: after(6, 60 + 18000)); #expect(greetings.count == 1, "no saluda a una silla vacía")
        for k in 0..<4000 { idle = Double(k) * 5 - Double(k) * 0.000001; r.check(now: after(6, 60 + Double(k) * 5)) }
        #expect(greetings.count == 1, "5 h y media sin tocarlo, con error de milisegundos: nada")
        idle = 300; r.check(now: after(7, 0)); #expect(greetings.count == 1, "se despierta solo de noche: nada")
        idle = 1; r.check(now: after(7, 5)); #expect(greetings.count == 2, "al volver a tocarlo, sí")
    }
}
