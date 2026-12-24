import Foundation
import NimbusCore

/// Ciudad elegida a mano en el buscador o encontrada con la ubicación del Mac.
public struct WeatherPlace: Codable, Sendable, Hashable {
    public var name: String
    public var region: String?
    public var country: String?
    public private(set) var latitude: Double
    public private(set) var longitude: Double
    /// Nombre de la base de datos de zonas, como «Europe/Madrid».
    public var timeZone: String

    /// Las coordenadas se redondean a 2 decimales (cerca de 1 km): no hace falta mandar más.
    public init(name: String, region: String? = nil, country: String? = nil, latitude: Double, longitude: Double, timeZone: String) {
        self.name = name; self.region = region; self.country = country; self.timeZone = timeZone
        self.latitude = (latitude * 100).rounded() / 100
        self.longitude = (longitude * 100).rounded() / 100
    }

    /// Lo leído del disco también pasa por el redondeo.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try c.decode(String.self, forKey: .name), region: try c.decodeIfPresent(String.self, forKey: .region),
                  country: try c.decodeIfPresent(String.self, forKey: .country), latitude: try c.decode(Double.self, forKey: .latitude),
                  longitude: try c.decode(Double.self, forKey: .longitude), timeZone: try c.decode(String.self, forKey: .timeZone))
    }

    /// «Comunidad de Madrid, España», para distinguir las que se llaman igual.
    public var detail: String {
        [region, country].compactMap { $0 }.filter { !$0.isEmpty && $0 != name }.joined(separator: ", ")
    }

    /// Para escribir los días de la previsión: con otra zona, el lunes de la ciudad puede salir como domingo.
    public var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        if let zone = TimeZone(identifier: timeZone) { c.timeZone = zone }
        return c
    }
}

/// Los pocos cielos que se enseñan.
public enum Sky: String, Codable, Sendable, CaseIterable {
    case clear, partlyCloudy, cloudy, fog, rain, snow, storm

    /// Código WMO de Open-Meteo. Uno desconocido no se adivina.
    public init?(code: Int) {
        switch code {
        case 0, 1: self = .clear
        case 2: self = .partlyCloudy
        case 3: self = .cloudy
        case 45, 48: self = .fog
        case 51...67, 80...82: self = .rain
        case 71...77, 85, 86: self = .snow
        case 95...99: self = .storm
        default: return nil
        }
    }

    /// El código habla entonces de lo caído en la hora anterior, no de ese instante.
    var isWet: Bool { self == .rain || self == .snow || self == .storm }

    public var label: String {
        switch self {
        case .clear: "Despejado"
        case .partlyCloudy: "Nubes y claros"
        case .cloudy: "Nublado"
        case .fog: "Niebla"
        case .rain: "Lluvia"
        case .snow: "Nieve"
        case .storm: "Tormenta"
        }
    }
}

public struct HourForecast: Codable, Sendable, Hashable {
    /// Temperatura, nubes, niebla y «es de día» son de este instante. Lluvia, probabilidad y un código de lluvia, de la hora que acaba en él.
    public var time: Date
    /// En grados Celsius.
    public var temperature: Double?
    public var code: Int?
    /// De 0 a 100.
    public var rainProbability: Int?
    /// En mm, contando lluvia, chubascos y nieve.
    public var precipitation: Double?
    public var isDay: Bool?
    public var sky: Sky? { code.flatMap(Sky.init(code:)) }

    public init(time: Date, temperature: Double? = nil, code: Int? = nil, rainProbability: Int? = nil, precipitation: Double? = nil, isDay: Bool? = nil) {
        self.time = time; self.temperature = temperature; self.code = code
        self.rainProbability = rainProbability; self.precipitation = precipitation; self.isDay = isDay
    }
}

public struct DayForecast: Codable, Sendable, Hashable {
    /// Comienzo del día en la zona de la ciudad.
    public var date: Date
    public var high: Double?
    public var low: Double?
    public var code: Int?
    public var sunrise: Date?
    public var sunset: Date?
    public var sky: Sky? { code.flatMap(Sky.init(code:)) }

    public init(date: Date, high: Double? = nil, low: Double? = nil, code: Int? = nil, sunrise: Date? = nil, sunset: Date? = nil) {
        self.date = date; self.high = high; self.low = low; self.code = code; self.sunrise = sunrise; self.sunset = sunset
    }
}

/// Cielo y grados en un momento. Con el código ya puesto en su hora.
public struct Conditions: Sendable, Hashable {
    public var sky: Sky?
    public var temperature: Double?
    public var isDay: Bool?
    public init(sky: Sky? = nil, temperature: Double? = nil, isDay: Bool? = nil) { self.sky = sky; self.temperature = temperature; self.isDay = isDay }
}

public struct Forecast: Codable, Sendable, Hashable {
    public var place: WeatherPlace
    public var fetchedAt: Date
    public var hours: [HourForecast]
    public var days: [DayForecast]

    public init(place: WeatherPlace, fetchedAt: Date, hours: [HourForecast], days: [DayForecast]) {
        self.place = place; self.fetchedAt = fetchedAt; self.hours = hours; self.days = days
    }

    /// Con una lectura más vieja no se afirma nada del momento ni de los eventos.
    public static let maximumAge: TimeInterval = 6 * 3600

    /// Una lectura de dentro de más de una hora se hizo con el reloj mal: no se sabe qué edad tiene.
    public func isFresh(now: Date) -> Bool { (-3600...Self.maximumAge).contains(now.timeIntervalSince(fetchedAt)) }

    /// Sin una hora leída a menos de 60 min no se dice nada. No mira la edad de la lectura.
    public func conditions(at t: Date) -> Conditions? {
        guard let near = hours.min(by: { abs($0.time.timeIntervalSince(t)) < abs($1.time.timeIntervalSince(t)) }),
              abs(near.time.timeIntervalSince(t)) <= 3600 else { return nil }
        // Si llovió antes de `t`, el cielo de `t` es el de la hora que lo contiene.
        let sky = near.time <= t && near.sky?.isWet == true ? hour(containing: t)?.sky : near.sky
        guard sky != nil || near.temperature != nil else { return nil }
        return Conditions(sky: sky, temperature: near.temperature, isDay: near.isDay)
    }

    /// Hoy en la ciudad. No vale coger el primero de `days`: pasada la medianoche es el de ayer.
    public func today(now: Date) -> DayForecast? {
        let start = place.calendar.startOfDay(for: now)
        return days.first { $0.date == start }
    }

    /// De hoy en adelante, en la ciudad.
    public func comingDays(now: Date) -> [DayForecast] {
        let start = place.calendar.startOfDay(for: now)
        return days.filter { $0.date >= start }
    }

    /// La fila que cubre un instante es la primera que acaba después de él.
    func hour(containing t: Date) -> HourForecast? {
        hours.first { $0.time > t }.flatMap { $0.time.timeIntervalSince(t) <= 3600 ? $0 : nil }
    }

    /// «Leído a las 15:30», con el día si no es de hoy.
    public func readAt(now: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.day, .month, .hour, .minute], from: fetchedAt)
        let hour = c.hour ?? 0, minute = c.minute ?? 0
        let clock = "\(hour == 1 ? "a la" : "a las") \(hour):\(minute < 10 ? "0" : "")\(minute)"
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: fetchedAt), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case 0: return "Leído \(clock)"
        case 1: return "Leído ayer \(clock)"
        default: return "Leído el \(c.day ?? 0)/\(c.month ?? 0) \(clock)"
        }
    }
}

/// La licencia pide, junto a los datos: un enlace a Open-Meteo, otro a la licencia y decir que se han cambiado.
public enum WeatherCredit {
    /// Va enlazado a `url`.
    public static let text = "Datos del tiempo de Open-Meteo.com"
    public static let url = URL(string: "https://open-meteo.com/")!
    /// Va enlazado a `licenceURL`.
    public static let licence = "CC BY 4.0"
    public static let licenceURL = URL(string: "https://creativecommons.org/licenses/by/4.0/")!
    public static let changes = "Datos resumidos por \(AppName.text)."
    /// Para la pantalla de elegir ciudad. Va enlazado a `placesURL`, con la misma licencia, y detrás `source`, enlazado a `url`.
    public static let places = "Ciudades de GeoNames"
    public static let source = "Open-Meteo.com"
    public static let placesURL = URL(string: "https://www.geonames.org/")!
}

public enum WeatherError: Error, Codable, Equatable, Sendable, LocalizedError {
    case offline
    case timeout
    case rateLimited(retryAfter: TimeInterval?)
    case server(status: Int)
    case tooLarge
    case badResponse

    public var errorDescription: String? {
        switch self {
        case .offline: "No hay conexión para leer el tiempo."
        case .timeout: "El servicio del tiempo tarda demasiado en responder."
        case .rateLimited: "El servicio del tiempo pide esperar. Lo intentaré más tarde."
        case .server: "El servicio del tiempo ha fallado. Lo intentaré más tarde."
        case .tooLarge: "La respuesta del tiempo es demasiado grande y no la he leído."
        case .badResponse: "No entiendo la respuesta del servicio del tiempo."
        }
    }
}
