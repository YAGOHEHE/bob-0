import Foundation
import NimbusCore

/// De la puesta al amanecer siguiente, en minutos desde la medianoche de hoy: negativos, ayer; de 1440 en adelante, mañana.
public struct WeatherNight: Sendable, Equatable {
    public var start: Int
    public var end: Int
    /// La temperatura más baja de la noche y a qué hora. `lowAt` nil: solo se sabe la del día, sin hora.
    public var low: Int?
    public var lowAt: Int?
    var slots: [Int: WeatherToday.Slot]

    public func contains(_ m: Int) -> Bool { m >= start && m <= end }

    private func hour(_ m: Int) -> Int { m >= 0 ? m / 60 : (m - 59) / 60 }

    public func sky(at m: Int) -> Sky? { slots[hour(m)]?.sky }

    public func temperature(at m: Int) -> Int? {
        let h = hour(m)
        let a = slots[h]?.temperature, b = slots[h + 1]?.temperature
        let t: Double? = if let a, let b { a + (b - a) * Double(m - h * 60) / 60 } else { a ?? b }
        return t.map { Int($0.rounded()) }
    }

    /// Lo que se dice al pasar de medianoche. Nil sin el cielo de esa hora.
    public func phrase(at m: Int) -> String? {
        let first = hour(m), last = hour(end - 1)
        guard sky(at: m) != nil else { return nil }
        func wet(_ h: Int) -> Bool { slots[h]?.sky?.isWet == true }
        func verb(_ h: Int) -> String {
            let likely = slots[h]?.isLikely == true
            return switch slots[h]?.sky {
            case .snow: likely ? "Nieva" : "Puede nevar"
            case .storm: likely ? "Tormenta" : "Puede haber tormenta"
            default: likely ? "Llueve" : "Puede llover"
            }
        }
        // «a las 3:00» no se parte.
        func at(_ m: Int) -> String { "\(((m / 60) % 24 + 24) % 24 == 1 ? "la" : "las")\u{a0}\(WeatherToday.clock(m))" }
        if wet(first) {
            guard let dry = (first...max(first, last)).first(where: { !wet($0) }) else { return "\(verb(first)) toda la noche" }
            return slots[dry]?.sky == nil ? verb(first) : "\(verb(first)) hasta \(at(dry * 60))"
        }
        for h in stride(from: first + 1, through: last, by: 1) {
            // Más allá de lo leído no se promete nada.
            guard slots[h]?.sky != nil else { return nil }
            if wet(h) { return "\(verb(h)) a \(at(h * 60))" }
        }
        return "Amanece a \(at(end))"
    }
}

extension WeatherToday {
    /// `today`: ahora, amanecer y puesta de hoy, en minutos.
    static func night(_ forecast: Forecast, now: Date, today: (now: Int, rise: Int, set: Int), minute: (Date) -> Int) -> WeatherNight? {
        let calendar = forecast.place.calendar, midnight = calendar.startOfDay(for: now)
        // De madrugada, la noche es la que empezó ayer.
        let early = today.now < today.rise
        guard let other = calendar.date(byAdding: .day, value: early ? -1 : 1, to: midnight) else { return nil }
        let read = forecast.days.first { $0.date == other }
        var sun = early ? read?.sunset : read?.sunrise
        if sun == nil {
            sun = Astronomy.sunTimes(latitude: forecast.place.latitude, longitude: forecast.place.longitude, dayStart: other)
                .map { other.addingTimeInterval((early ? $0.set : $0.rise) * 60) }
        }
        guard let sun else { return nil }
        let start = early ? minute(sun) : today.set, end = early ? today.rise : minute(sun)
        guard end > start else { return nil }

        var rows: [Int: HourForecast] = [:]
        for h in forecast.hours {
            let m = minute(h.time)
            if m >= start - 60 && m <= end + 60 { rows[m >= 0 ? m / 60 : (m - 59) / 60] = h }
        }
        var slots: [Int: Slot] = [:]
        let from = (start >= 0 ? start : start - 59) / 60
        for h in from...(end / 60) { slots[h] = slot(rows[h], rows[h + 1]) }

        // La mínima, de las horas enteras de la noche; si falta alguna, la que da el día en que amanece.
        let whole = stride(from: from + 1, through: end / 60, by: 1).map { (minute: $0 * 60, value: rows[$0]?.temperature) }
        var low: Int?, lowAt: Int?
        if !whole.isEmpty, whole.allSatisfy({ $0.value != nil }), let least = whole.min(by: { $0.value! < $1.value! }) {
            (low, lowAt) = (Int(least.value!.rounded()), least.minute)
        } else {
            low = forecast.days.first { $0.date == (early ? midnight : other) }?.low.map { Int($0.rounded()) }
        }
        return WeatherNight(start: start, end: end, low: low, lowAt: lowAt, slots: slots)
    }
}
