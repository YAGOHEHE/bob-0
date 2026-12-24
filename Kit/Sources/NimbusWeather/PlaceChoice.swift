import Foundation

/// Ubicación automática o ciudad elegida a mano, con la última conocida de cada una. Sin historial.
public struct PlaceChoice: Sendable, Equatable {
    public enum Mode: String, Codable, Sendable { case automatic, manual }

    public static let unknownName = "Tu ubicación"
    public static let minimumInterval: TimeInterval = 30 * 60
    /// Al volver del reposo no se espera la media hora, pero tampoco se repite en cada despertar seguido.
    public static let minimumIntervalAfterWake: TimeInterval = 60
    /// Hasta aquí es el mismo sitio.
    public static let minimumKilometres = 5.0

    public private(set) var mode: Mode
    /// La última elegida a mano.
    public private(set) var manual: WeatherPlace?
    /// La última encontrada por el Mac.
    public private(set) var automatic: WeatherPlace?
    /// Cuándo se intentó leer la ubicación por última vez.
    public private(set) var lastAttempt: Date?
    /// Por qué falló la automática la última vez.
    public private(set) var problem: LocationError?

    public init(manual: WeatherPlace? = nil) {
        mode = .manual
        self.manual = manual
    }

    /// La que hay que enseñar. En automática, hasta tener una, sigue la elegida a mano.
    public var place: WeatherPlace? { mode == .automatic ? automatic ?? manual : manual }

    /// Para decirlo en la pantalla cuando la automática falla.
    public var notice: String? {
        guard mode == .automatic, let text = problem?.errorDescription else { return nil }
        guard let place else { return text }
        let name = place.name == Self.unknownName ? "la última ubicación" : place.name
        return "\(text) Sigo con \(name)."
    }

    // MARK: Reglas

    /// Elegir a mano apaga la automática.
    public mutating func choose(_ place: WeatherPlace) {
        manual = place
        mode = .manual
        problem = nil
    }

    /// Apagar la automática sin elegir: se queda la ciudad elegida antes o, si no hay, la que se estaba viendo.
    /// Sin nombre no: «Tu ubicación» no es una ciudad, y con la ubicación apagada nadie se lo buscaría.
    public mutating func useManual() {
        if let automatic, automatic.name != Self.unknownName { manual = manual ?? automatic }
        mode = .manual
        problem = nil
    }

    /// Quitar la ciudad: no queda ninguna, tampoco la que encontró el Mac.
    public mutating func clear() { self = PlaceChoice() }

    public mutating func useAutomatic() {
        mode = .automatic
        lastAttempt = nil
        problem = nil
    }

    public func isDue(now: Date, afterWake: Bool = false) -> Bool {
        guard mode == .automatic else { return false }
        guard let last = lastAttempt else { return true }
        let interval = afterWake ? Self.minimumIntervalAfterWake : Self.minimumInterval
        // Si el reloj ha ido hacia atrás, no se espera a que alcance la marca.
        return now < last || now.timeIntervalSince(last) >= interval
    }

    /// Solo entonces merece la pena mandar las coordenadas a buscar el nombre.
    public func needsName(_ point: Coordinate) -> Bool {
        automatic?.name == Self.unknownName || isElsewhere(point)
    }

    private func isElsewhere(_ point: Coordinate) -> Bool {
        guard let old = automatic, let from = Coordinate(latitude: old.latitude, longitude: old.longitude) else { return true }
        return from.kilometres(to: point) > Self.minimumKilometres
    }

    /// Una lectura buena. No cambia nada si la automática ya no está puesta.
    public mutating func located(_ point: Coordinate, name: PlaceName?, macTimeZone: String, now: Date) {
        guard mode == .automatic else { return }
        lastAttempt = now
        problem = nil
        let found = name?.name.flatMap { $0.isEmpty ? nil : $0 }
        let zone = name?.timeZone.flatMap { TimeZone(identifier: $0) == nil ? nil : $0 } ?? macTimeZone
        if isElsewhere(point) {
            automatic = WeatherPlace(name: found ?? Self.unknownName, region: name?.region, country: name?.country,
                                     latitude: point.latitude, longitude: point.longitude, timeZone: zone)
        } else if let found, automatic?.name == Self.unknownName {
            // Mismo sitio, que ahora ya tiene nombre: las coordenadas no se mueven.
            automatic?.name = found
            automatic?.region = name?.region
            automatic?.country = name?.country
            automatic?.timeZone = zone
        }
    }

    /// Se conserva la última conocida.
    public mutating func failed(_ error: LocationError, now: Date) {
        guard mode == .automatic else { return }
        problem = error
        // Sin permiso o apagada no se llega a leer nada: en cuanto se arregle, se puede probar.
        lastAttempt = error == .timeout || error == .unavailable ? now : nil
    }

    /// La persona ha cortado la búsqueda: cuenta como un intento, para no empezar otra al minuto.
    public mutating func cancelled(now: Date) {
        guard mode == .automatic else { return }
        lastAttempt = now
    }
}

extension PlaceChoice: Codable {
    private enum Key: String, CodingKey {
        case mode, manual, automatic, lastAttempt, problem
        /// El nombre que usa `weather.json`, de antes de que hubiera ubicación.
        case place
    }

    /// Lo que falte o no se entienda se ignora. Ante la duda, a mano: la ubicación no se enciende sola.
    public init(from decoder: any Decoder) {
        self.init()
        guard let c = try? decoder.container(keyedBy: Key.self) else { return }
        mode = (try? c.decode(Mode.self, forKey: .mode)) ?? .manual
        manual = Self.sound(try? c.decode(WeatherPlace.self, forKey: .manual))
            ?? Self.sound(try? c.decode(WeatherPlace.self, forKey: .place))
        automatic = Self.sound(try? c.decode(WeatherPlace.self, forKey: .automatic))
        lastAttempt = try? c.decode(Date.self, forKey: .lastAttempt)
        problem = try? c.decode(LocationError.self, forKey: .problem)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(mode, forKey: .mode)
        try c.encodeIfPresent(manual, forKey: .manual)
        try c.encodeIfPresent(automatic, forKey: .automatic)
        try c.encodeIfPresent(lastAttempt, forKey: .lastAttempt)
        try c.encodeIfPresent(problem, forKey: .problem)
    }

    /// Un sitio imposible cuenta como que no hay.
    private static func sound(_ p: WeatherPlace?) -> WeatherPlace? {
        guard let p, Coordinate(latitude: p.latitude, longitude: p.longitude) != nil,
              !p.name.isEmpty, TimeZone(identifier: p.timeZone) != nil else { return nil }
        return p
    }
}
