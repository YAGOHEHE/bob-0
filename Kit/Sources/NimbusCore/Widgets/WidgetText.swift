import Foundation

/// Textos que dependen del reloj. Puro.
public enum WidgetText {
    /// «En 2 h 25 min», «En 8 min», «Acaba en 40 min», o el día si no es hoy: «Mañana». Minuto a minuto si falta 1 h o menos; si no, de 5 en 5 hacia abajo. Nunca «En 0 min»: «Ahora».
    public static func when(_ e: HourEvent, now: Date) -> String {
        if let day = e.day { return day }
        let left = shown(until: e.at, now: now)
        if left == 0 { return "Ahora" }
        return "\(e.isNow ? "Acaba en" : "En") \(SpanishText.duration(left))"
    }

    /// Lo mismo para leer en voz alta: «en 2 horas y 25 minutos».
    public static func spokenWhen(_ e: HourEvent, now: Date) -> String {
        if let day = e.day { return SpanishText.uncapitalized(day) }
        let left = shown(until: e.at, now: now)
        if left == 0 { return "ahora" }
        let h = left / 60, m = left % 60
        let parts = [h == 0 ? nil : h == 1 ? "1 hora" : "\(h) horas", m == 0 ? nil : m == 1 ? "1 minuto" : "\(m) minutos"]
        return "\(e.isNow ? "acaba en" : "en") \(SpanishText.and(parts.compactMap { $0 }))"
    }

    /// El hueco, en número grande y unidad: («45», «min»), («2», «h»), («2», «h 25»).
    public static func span(until: Date, now: Date) -> (number: String, unit: String) {
        let left = max(1, shown(until: until, now: now))
        if left < 60 { return ("\(left)", "min") }
        return ("\(left / 60)", left % 60 == 0 ? "h" : "h \(left % 60)")
    }

    /// («Hoy», nil), («Mañana», nil), («12», «días»), y pasada: («Ya fue», nil).
    public static func days(until: Date, now: Date, calendar: Calendar) -> (number: String, unit: String?) {
        switch SpanishText.days(from: now, to: until, calendar) {
        case ..<0: ("Ya fue", nil)
        case 0: ("Hoy", nil)
        case 1: ("Mañana", nil)
        case let n: ("\(n)", "días")
        }
    }

    /// Lo mismo para una entrega: además («Vencida», nil) y, sin fecha, («Sin fecha», nil).
    public static func due(_ due: Date?, now: Date, calendar: Calendar) -> (number: String, unit: String?) {
        guard let due else { return ("Sin fecha", nil) }
        return due < now ? ("Vencida", nil) : days(until: due, now: now, calendar: calendar)
    }

    /// «Hoy a las 23:59», «Mañana a las 9:00», «El viernes a las 12:00».
    public static func deadline(_ due: Date, now: Date, calendar: Calendar) -> String {
        let day = SpanishText.capitalized(SpanishText.longDay(due, now: now, calendar))
        // «Hace 3 días a las 12:00» no se dice.
        return SpanishText.days(from: now, to: due, calendar) < -1 ? day : "\(day) a \(SpanishText.theClock(due, calendar))"
    }

    /// «Leído a las 8:10», «Leído ayer a las 23:10», «Leído el 12 ene». Nil si hace menos de 2 h o no se sabe.
    public static func read(_ readAt: Date?, now: Date, calendar: Calendar) -> String? {
        guard let readAt, now.timeIntervalSince(readAt) > Snapshot.staleAfter else { return nil }
        switch SpanishText.days(from: readAt, to: now, calendar) {
        case 0: return "Leído a \(SpanishText.theClock(readAt, calendar))"
        case 1: return "Leído ayer a \(SpanishText.theClock(readAt, calendar))"
        default:
            let month = SpanishText.monthNames[(calendar.component(.month, from: readAt) - 1) % 12].prefix(3)
            return "Leído el \(calendar.component(.day, from: readAt)) \(month)"
        }
    }

    /// El minuto del reloj en que cae un instante.
    static func minute(_ d: Date) -> Int { Int((d.timeIntervalSinceReferenceDate / 60).rounded(.down)) }

    /// Los minutos que se dicen. `WidgetTicks` cuenta con este redondeo.
    private static func shown(until: Date, now: Date) -> Int {
        let left = max(0, minute(until) - minute(now))
        return left <= 60 ? left : left / 5 * 5
    }
}
