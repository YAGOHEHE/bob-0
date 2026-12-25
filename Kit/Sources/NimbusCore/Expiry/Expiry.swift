import Foundation

/// Hasta cuándo vale la app instalada en el iPad: con una cuenta gratuita, 7 días. Se lee del permiso que Xcode mete
/// dentro (`embedded.mobileprovision`). En el simulador y en el Mac no hay archivo y no hay nada que decir.
public struct Expiry: Equatable, Sendable {
    public let date: Date
    public init(_ date: Date) { self.date = date }

    /// La de esta app, la misma vista desde ella o desde sus widgets. El permiso no cambia con la app abierta.
    public static let current: Expiry? = Expiry(bundle: Bundle.main.bundleURL)

    /// La app y cada extensión llevan su permiso: manda el que caduque antes. `bundle` puede ser la app o una extensión suya.
    public init?(bundle: URL) {
        let app = bundle.pathExtension == "appex" ? bundle.deletingLastPathComponent().deletingLastPathComponent() : bundle
        let plugIns = app.appendingPathComponent("PlugIns")
        let extensions = ((try? FileManager.default.contentsOfDirectory(atPath: plugIns.path)) ?? [])
            .filter { $0.hasSuffix(".appex") }.map { plugIns.appendingPathComponent($0) }
        // `bundle` se mira siempre: una extensión puede no tener permiso para listar la app que la lleva.
        let dates = ([app, bundle] + extensions).compactMap {
            (try? Data(contentsOf: $0.appendingPathComponent("embedded.mobileprovision"))).flatMap(Self.date(inProfile:))
        }
        guard let first = dates.min() else { return nil }
        self.init(first)
    }

    /// El archivo va firmado, pero lleva el plist a la vista: se busca ese trozo y se lee `ExpirationDate`.
    public static func date(inProfile data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.upperBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil)
        else { return nil }
        return (plist as? [String: Any])?["ExpirationDate"] as? Date
    }

    /// Días de calendario que faltan: 0 es hoy.
    public func days(from now: Date, _ calendar: Calendar = .current) -> Int {
        SpanishText.days(from: now, to: date, calendar)
    }
    /// Desde dos días antes hay que decirlo en Hoy: el Mac lo intenta desde tres, así que no ha podido.
    public func isNear(now: Date, _ calendar: Calendar = .current) -> Bool { days(from: now, calendar) <= 2 }

    /// "Vale hasta el 31 de diciembre". Para Ajustes, siempre.
    public func validUntil(_ calendar: Calendar = .current) -> String {
        "Vale hasta el \(SpanishText.dayMonth(date, calendar))"
    }
    /// "Caduca el jueves", "Caduca mañana" o, si queda lejos, "Caduca el 31 de diciembre".
    public func onDay(now: Date, _ calendar: Calendar = .current) -> String {
        guard date > now else { return "Ha caducado" }
        return "Caduca \(SpanishText.longDay(date, now: now, calendar))"
    }
    /// "Caduca en 2 días", "Caduca mañana" o "Caduca hoy".
    public func countdown(now: Date, _ calendar: Calendar = .current) -> String {
        guard date > now else { return "Ha caducado" }
        let n = days(from: now, calendar)
        return n >= 2 ? "Caduca en \(n) días" : "Caduca \(n == 1 ? "mañana" : "hoy")"
    }
    /// Lo mismo dicho por Bob-0, para el bloque de Hoy: "Caduco en 2 días".
    public func spoken(now: Date, _ calendar: Calendar = .current) -> String {
        guard date > now else { return "He caducado" }
        return "Caduco" + countdown(now: now, calendar).dropFirst("Caduca".count)
    }
}
