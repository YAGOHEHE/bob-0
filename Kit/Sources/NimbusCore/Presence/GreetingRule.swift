import Foundation

/// Cuándo saludar. Una sola pregunta: cuánto hace que no estabas.
public enum GreetingRule {
    public static func greeting(lastSeen: Date, now: Date, minimumAway: TimeInterval = 4 * 3600, calendar: Calendar) -> Greeting? {
        let away = now.timeIntervalSince(lastSeen)
        guard away >= minimumAway else { return nil }
        if away >= 3 * 86400 { return .longTime }
        if dayKey(lastSeen, calendar) == dayKey(now, calendar) { return .sameDay }
        return .newDay(hour: calendar.component(.hour, from: now))
    }

    /// El día empieza a las 5:00: quien se acuesta a la 1:00 y vuelve a las 9:00 estrena día.
    /// Se mira la hora del reloj y no se restan 5 h, que fallaría la noche del cambio de hora.
    private static func dayKey(_ d: Date, _ cal: Calendar) -> Date {
        let start = cal.startOfDay(for: d)
        return cal.component(.hour, from: d) >= 5 ? start : cal.date(byAdding: .day, value: -1, to: start) ?? start
    }
}
