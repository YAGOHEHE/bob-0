import Foundation
import NimbusCore

/// Lo que enseña el widget del tiempo hora a hora, mientras la previsión valga. Puro.
public enum WeatherDeck {
    /// El cielo ya revelado. Lo pone la app, que es quien dibuja.
    public struct Look: Sendable {
        public var image: String?
        public var darkInk: Bool
        public var top: [Double]
        public var bottom: [Double]
        public init(image: String? = nil, darkInk: Bool = false, top: [Double], bottom: [Double]) {
            self.image = image; self.darkInk = darkInk; self.top = top; self.bottom = bottom
        }
    }

    /// Lo que cabe en dos renglones del widget pequeño.
    static let longestLine = 34
    /// Sin ciudad o sin datos no caduca solo: se rehace cuando cambie algo.
    static let idle: TimeInterval = 30 * 86400

    public static func track(_ state: WeatherState, events: [DayEvent], now: Date, calendar: Calendar, look: (WeatherToday, Date) -> Look) -> Track<WeatherPiece> {
        func only(_ title: String, _ detail: String?) -> Track<WeatherPiece> {
            // Contado desde el día: desde ahora, cada vez parecería otra línea y se recargaría el widget.
            Track([Beat(from: now, value: .say(SayPiece(title: title, detail: detail)))], until: calendar.startOfDay(for: now).addingTimeInterval(idle))
        }
        let events = events.map {
            var e = $0
            e.title = WidgetPrivacy.clean(e.title)
            if e.title.isEmpty { e.title = "Sin título" }
            return e
        }
        switch WeatherBoard.make(state, events: events, now: now) {
        case .noPlace: return only("Elige tu ciudad", "Se elige en Tiempo.")
        case .loading(let place): return only("Leyendo el tiempo", WidgetPrivacy.clean(place.name))
        case .failed(_, let message, _):
            // Solo la primera frase.
            return only("Sin datos", message.range(of: ". ").map { String(message[..<$0.lowerBound]) + "." } ?? message)
        case .ready: break
        }
        guard let forecast = state.forecast else { return only("Sin datos", nil) }
        // A la hora en punto, y hacia abajo: con cada lectura no parece otra línea, y nada dura más que la previsión.
        func hour(_ d: Date) -> Date { forecast.place.calendar.dateInterval(of: .hour, for: d)?.start ?? d }
        let until = hour(forecast.fetchedAt.addingTimeInterval(Forecast.maximumAge))
        var beats: [Beat<WeatherPiece>] = []
        var t = now
        while t < until {
            let today = WeatherToday(forecast: forecast, events: events, now: t)
            // Los grados y la foto, los del comienzo de la hora: si no, cambiarían a media hora y el widget se recargaría con ellos.
            let start = hour(t), onTheHour = WeatherToday(forecast: forecast, events: events, now: start)
            if let degrees = onTheHour.temperature(at: onTheHour.now) {
                let sky = look(onTheHour, start)
                beats.append(Beat(from: t, value: .sky(SkyPiece(degrees: degrees, line: line(today, forecast, events, t, calendar), place: WidgetPrivacy.clean(forecast.place.name),
                                                                image: sky.image, darkInk: sky.darkInk, top: sky.top, bottom: sky.bottom))))
            } else {
                beats.append(Beat(from: t, value: .say(SayPiece(title: "Sin datos", detail: "Falta la hora de ahora."))))
            }
            guard let next = forecast.place.calendar.nextDate(after: t, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) else { break }
            t = next
        }
        return Track(beats, until: until)
    }

    private static func line(_ today: WeatherToday, _ forecast: Forecast, _ events: [DayEvent], _ t: Date, _ calendar: Calendar) -> String {
        let affected = DayWeather.events(events, forecast: forecast, now: t, calendar: calendar).first { $0.phrase != nil }
        if let phrase = affected?.phrase { return phrase.count <= longestLine ? phrase : affected?.note ?? phrase }
        if let phrase = today.phrase(at: today.now), phrase.count <= longestLine { return phrase }
        return today.nowSky?.label ?? ""
    }
}
