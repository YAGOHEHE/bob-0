import Foundation
import NimbusCore

public struct EventWeather: Sendable, Hashable, Identifiable {
    /// El id del evento.
    public var id: String
    public var sky: Sky?
    public var temperature: Double?
    /// Solo si llueve, nieva o hay tormenta: «Llueve al salir de Física».
    public var phrase: String?
    /// Lo mismo sin el título, para ponerlo en la fila del propio evento: «Llueve al salir».
    public var note: String?
    public init(id: String, sky: Sky? = nil, temperature: Double? = nil, phrase: String? = nil, note: String? = nil) {
        self.id = id; self.sky = sky; self.temperature = temperature; self.phrase = phrase; self.note = note
    }
}

/// El tiempo de cada evento de hoy. Función pura: la hora y el calendario llegan de fuera.
public enum DayWeather {
    /// Los dos hacen falta para decir que llueve. Sin probabilidad, decide la cantidad.
    public static let minimumProbability = 50
    public static let minimumPrecipitation = 0.2
    /// Por debajo, o sin probabilidad, se dice «puede llover».
    public static let likelyProbability = 70
    /// Lo que se tarda en salir: una clase que acaba a menos diez se moja con la lluvia de la hora siguiente.
    static let exitMargin: TimeInterval = 15 * 60
    /// Lo que acaba de madrugada es de hoy; lo que acaba más tarde sigue mañana.
    static let nightEnd: TimeInterval = 6 * 3600

    public static func events(_ events: [DayEvent], forecast: Forecast, now: Date, calendar: Calendar) -> [EventWeather] {
        guard forecast.isFresh(now: now) else { return [] }
        let day = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: day) else { return [] }
        let today = events
            .filter { !$0.isAllDay && $0.response != .declined && $0.start < tomorrow && $0.end > now && $0.end >= $0.start }
            .sorted { ($0.start, $0.end, $0.id) < ($1.start, $1.end, $1.id) }

        let wet = wetHours(forecast.hours)
        // Lo ya avisado de cada rato, y si se dio por seguro.
        var told: [Told: Bool] = [:]
        return today.compactMap { event in
            let from = max(event.start, now)
            let endsToday = event.end <= tomorrow.addingTimeInterval(nightEnd)
            // Sin duración, cuenta la hora en la que cae.
            let until = max(endsToday ? event.end : tomorrow, from.addingTimeInterval(1))

            let during = wet.filter { $0.time > from && $0.time.addingTimeInterval(-3600) < until }
            var exit: WetHour?
            if endsToday, hour(containing: from, in: wet) == nil {
                exit = hour(containing: event.end, in: wet) ?? hour(containing: event.end.addingTimeInterval(exitMargin), in: wet)
            }

            let conditions = forecast.conditions(at: from)
            var result = EventWeather(id: event.id, sky: conditions?.sky, temperature: conditions?.temperature)
            let heard = exit.map { [$0] } ?? during
            if let sky = [Sky.storm, .snow, .rain].first(where: { s in heard.contains { $0.sky == s } }) {
                result.sky = sky
                let main = heard.filter { $0.sky == sky }
                let isLikely = main.contains(where: \.isLikely)
                // Se vuelve a decir si es otro rato, si empeora o si antes solo era posible.
                let isNew = main.contains { h in told[Told(spell: h.spell, sky: sky)].map { !$0 && h.isLikely } ?? true }
                if speaks(event) {
                    if isNew {
                        let verb = verb(sky, isLikely)
                        result.note = exit == nil ? verb : "\(verb) al salir"
                        result.phrase = "\(verb) \(place(event.title, isExit: exit != nil))"
                    }
                    for h in heard {
                        // Tras avisar de tormenta, que siga lloviendo no es noticia.
                        for s in h.sky == .storm ? [Sky.storm, .rain] : [h.sky] {
                            told[Told(spell: h.spell, sky: s), default: false] = told[Told(spell: h.spell, sky: s)] == true || h.isLikely
                        }
                    }
                }
            }
            return result.sky == nil && result.temperature == nil ? nil : result
        }
    }

    // MARK: Horas con lluvia

    private struct WetHour {
        /// Acaba aquí, como en `HourForecast`.
        var time: Date
        var sky: Sky
        var isLikely: Bool
        /// Las horas seguidas sin parar comparten número.
        var spell: Int
    }
    private struct Told: Hashable { var spell: Int; var sky: Sky }

    private static func wetHours(_ hours: [HourForecast]) -> [WetHour] {
        var out: [WetHour] = []
        for h in hours {
            guard let sky = wetSky(h) else { continue }
            let last = out.last
            let goesOn = last.map { h.time.timeIntervalSince($0.time) <= 3600 } ?? false
            out.append(WetHour(time: h.time, sky: sky, isLikely: (h.rainProbability ?? 0) >= likelyProbability,
                               spell: (last?.spell ?? 0) + (goesOn ? 0 : 1)))
        }
        return out
    }

    /// Lluvia, nieve o tormenta si la hora pasa los umbrales.
    static func wetSky(_ h: HourForecast) -> Sky? {
        guard let amount = h.precipitation, amount >= minimumPrecipitation,
              h.rainProbability.map({ $0 >= minimumProbability }) ?? true else { return nil }
        return h.sky == .snow || h.sky == .storm ? h.sky : .rain
    }

    private static func hour(containing t: Date, in hours: [WetHour]) -> WetHour? {
        hours.first { $0.time > t && $0.time.timeIntervalSince(t) <= 3600 }
    }

    // MARK: Frases

    /// Ni lo que está marcado como disponible, ni un plazo de Coursera, ni una videollamada hacen salir a la calle.
    private static func speaks(_ e: DayEvent) -> Bool {
        e.isBusy && e.source != .coursera && !isOnline(e)
    }

    static func isOnline(_ e: DayEvent) -> Bool {
        let place = e.location?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        return place.hasPrefix("https://") || place.hasPrefix("http://")
    }

    private static func verb(_ sky: Sky, _ isLikely: Bool) -> String {
        switch sky {
        case .snow: isLikely ? "Nieva" : "Puede nevar"
        case .storm: isLikely ? "Hay tormenta" : "Puede haber tormenta"
        default: isLikely ? "Llueve" : "Puede llover"
        }
    }

    private static func place(_ title: String, isExit: Bool) -> String {
        guard let name = name(title) else { return isExit ? "al salir del evento" : "durante el evento" }
        return (isExit ? "al salir de " : "durante ") + name
    }

    /// Una palabra suelta hace de nombre: «de Física». Lo demás va entre comillas, para no escribir «de El club» ni «durante Estudiar».
    static func name(_ title: String) -> String? {
        let clean = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // Lo que pone CalendarReader cuando el evento no tiene título.
        guard !clean.isEmpty, clean != "Sin título" else { return nil }
        let isName = clean.first?.isUppercase == true && clean.allSatisfy { $0.isLetter || $0.isNumber }
            && !["ar", "er", "ir"].contains { clean.hasSuffix($0) }
        if isName { return clean }
        return "«" + clean.replacingOccurrences(of: "«", with: "“").replacingOccurrences(of: "»", with: "”") + "»"
    }
}
