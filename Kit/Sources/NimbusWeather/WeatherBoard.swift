import Foundation
import NimbusCore

/// Sol y luna calculados: no se le pregunta a nadie.
public enum Astronomy {
    private static let rad = Double.pi / 180
    /// La altura del centro del sol cuando asoma o se esconde el borde.
    static let horizon = -0.833

    /// Declinación (radianes) y ecuación del tiempo (minutos), con la fórmula corta de la NOAA.
    private static func solar(_ date: Date) -> (declination: Double, equation: Double) {
        let n = date.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545.0
        let g = (357.529 + 0.98560028 * n) * rad
        let q = 280.459 + 0.98564736 * n
        let l = (q + 1.915 * sin(g) + 0.020 * sin(2 * g)) * rad
        let e = (23.439 - 0.00000036 * n) * rad
        let declination = asin(sin(e) * sin(l))
        let ascension = atan2(cos(e) * sin(l), cos(l)) / rad
        var equation = (q - ascension).truncatingRemainder(dividingBy: 360)
        if equation > 180 { equation -= 360 }
        if equation < -180 { equation += 360 }
        return (declination, equation * 4)
    }

    /// Grados sobre el horizonte; negativos, bajo él.
    public static func sunAltitude(latitude: Double, longitude: Double, date: Date) -> Double {
        let s = solar(date)
        let utcMinutes = (date.timeIntervalSince1970 / 60).truncatingRemainder(dividingBy: 1440)
        let angle = ((utcMinutes + s.equation + 4 * longitude) / 4 - 180) * rad
        let h = sin(latitude * rad) * sin(s.declination) + cos(latitude * rad) * cos(s.declination) * cos(angle)
        return asin(max(-1, min(1, h))) / rad
    }

    /// Salida y puesta, en minutos desde el comienzo del día. Nil donde ese día el sol no sale o no se pone.
    public static func sunTimes(latitude: Double, longitude: Double, dayStart: Date) -> (rise: Double, set: Double)? {
        func up(_ m: Double) -> Bool { sunAltitude(latitude: latitude, longitude: longitude, date: dayStart.addingTimeInterval(m * 60)) > horizon }
        var rise: Double?, set: Double?
        var was = up(0)
        for m in stride(from: 1.0, through: 1440, by: 1) {
            let now = up(m)
            if now && !was && rise == nil { rise = m }
            if !now && was && rise != nil { set = m; break }
            was = now
        }
        guard let rise, let set else { return nil }
        return (rise, set)
    }

    /// 0 nueva, 0,5 llena. Ciclo medio desde la luna nueva del 6 de enero de 2000: se equivoca en menos de un día.
    public static func moonPhase(_ date: Date) -> Double {
        let cycles = (date.timeIntervalSince1970 - 947_182_440) / (29.530588853 * 86400)
        return cycles - floor(cycles)
    }
}

/// Un plan de hoy, en minutos desde medianoche en la ciudad.
public struct WeatherPlan: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var start: Int
    public var end: Int
    /// Hay que ir a algún sitio: una videollamada o un rato de estudio no mojan a nadie.
    public var goesOut: Bool
    /// Un rato reservado aquí para una tarea, no un evento del calendario.
    public var isReserved: Bool
    public init(id: String, title: String, start: Int, end: Int, goesOut: Bool = true, isReserved: Bool = false) {
        self.id = id; self.title = title; self.start = start; self.end = end; self.goesOut = goesOut; self.isReserved = isReserved
    }
}

/// Hoy en la ciudad, ya deducido: la pantalla solo pinta.
public struct WeatherToday: Sendable, Equatable {
    struct Slot: Sendable, Equatable {
        var temperature: Double?
        /// El cielo de la hora que empieza aquí.
        var sky: Sky?
        var isLikely = false
    }
    /// Un rato seguido de lluvia, nieve, tormenta o niebla, en minutos.
    public struct Spell: Sendable, Equatable {
        public var sky: Sky
        public var start: Int
        public var end: Int
        public var isLikely: Bool
    }

    /// El minuto de ahora y de la lectura que manda sobre él.
    public var now: Int
    public var nowTemperature: Double?
    public var nowSky: Sky?
    /// Salida y puesta del sol.
    public var sunrise: Int
    public var sunset: Int
    /// Falso donde hoy el sol no sale o no se pone: `sunrise` y `sunset` solo colocan el arco, y no se dicen.
    public var hasSunTimes: Bool
    public var plans: [WeatherPlan]
    public var tomorrow: Sky?
    public var latitude: Double
    public var longitude: Double
    public var dayStart: Date
    var timeZone: TimeZone
    /// Una por hora desde medianoche.
    var slots: [Int: Slot]
    /// La noche que toca: la que se está pasando o, de día, la que viene. Nil donde el sol no sale o no se pone.
    public var night: WeatherNight?

    /// Hasta dónde se puede mover el sol.
    public var first: Int { min(Int((Double(sunrise) / 5).rounded(.up)) * 5, now) }
    public var last: Int { max(23 * 60, now) }

    private func slot(_ m: Int) -> Slot? { slots[m / 60] }

    public func sky(at m: Int) -> Sky? { m == now ? nowSky : slot(m)?.sky }

    public func temperature(at m: Int) -> Int? {
        if m == now { return nowTemperature.map { Int($0.rounded()) } }
        let a = slot(m)?.temperature, b = slots[m / 60 + 1]?.temperature
        let t: Double? = if let a, let b { a + (b - a) * Double(m % 60) / 60 } else { a ?? b }
        return t.map { Int($0.rounded()) }
    }

    public func altitude(at m: Double) -> Double {
        Astronomy.sunAltitude(latitude: latitude, longitude: longitude, date: date(at: m))
    }

    /// Si a ese minuto es de día.
    public func isDay(at m: Double) -> Bool {
        hasSunTimes ? m >= Double(sunrise) && m <= Double(sunset) : altitude(at: m) > Astronomy.horizon
    }

    /// El instante de ese minuto del reloj. El día del cambio de hora no se llega sumando desde medianoche.
    public func date(at m: Double) -> Date {
        let straight = dayStart.addingTimeInterval(m * 60)
        return straight.addingTimeInterval(TimeInterval(timeZone.secondsFromGMT(for: dayStart) - timeZone.secondsFromGMT(for: straight)))
    }

    /// Los tramos en los que cae algo: lo que se pinta de azul.
    public var rainSpells: [Spell] { spells.filter(\.sky.isWet) }

    public var spells: [Spell] { Self.spells(slots) }

    private static func spells(_ slots: [Int: Slot]) -> [Spell] {
        var out: [Spell] = []
        for h in slots.keys.sorted() {
            guard let s = slots[h], let sky = s.sky, sky.isWet || sky == .fog else { continue }
            if let last = out.last, last.sky == sky, last.end == h * 60 {
                out[out.count - 1].end += 60
                out[out.count - 1].isLikely = last.isLikely || s.isLikely
            } else {
                out.append(Spell(sky: sky, start: h * 60, end: h * 60 + 60, isLikely: s.isLikely))
            }
        }
        return out
    }

    /// Verdadero solo si se ha leído el cielo de todas las horas del tramo.
    private func isKnown(from: Int, to: Int) -> Bool {
        stride(from: from / 60, through: max(from / 60, (to - 1) / 60), by: 1).allSatisfy { slots[$0]?.sky != nil }
    }

    // MARK: La frase

    public static func clock(_ m: Int) -> String {
        let m = ((m % 1440) + 1440) % 1440
        return "\(m / 60):\(m % 60 < 10 ? "0" : "")\(m % 60)"
    }

    /// «a la 1:00», «a las 13:00», con la hora pegada al artículo para que no se parta.
    private static func at(_ m: Int, _ preposition: String) -> String {
        let article = m / 60 % 24 == 1 ? "la" : "las"
        return "\(preposition) \(article)\u{a0}\(clock(m))"
    }

    private static func verb(_ s: Spell) -> String {
        switch s.sky {
        case .snow: s.isLikely ? "Nieva" : "Puede nevar"
        case .storm: s.isLikely ? "Tormenta" : "Puede haber tormenta"
        case .fog: "Niebla"
        default: s.isLikely ? "Llueve" : "Puede llover"
        }
    }

    private static func with(_ sky: Sky) -> String {
        switch sky {
        case .clear: "con sol"
        case .partlyCloudy: "con sol y nubes"
        case .cloudy: "con nubes"
        case .rain: "con lluvia"
        case .storm: "con tormenta"
        case .fog: "con niebla"
        case .snow: "con nieve"
        }
    }

    /// Los títulos larguísimos se cortan por una palabra.
    public static func short(_ title: String, limit: Int = 28) -> String {
        let clean = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard clean.count > limit else { return clean }
        var out = ""
        for word in clean.split(separator: " ") {
            if out.isEmpty { out = String(word.prefix(limit)) }
            else if out.count + word.count + 1 <= limit { out += " " + word }
            else { break }
        }
        // Que no acabe en «a las…».
        var words = out.split(separator: " ")
        while words.count > 1, let last = words.last, last.count <= 3, last.allSatisfy(\.isLowercase) { words.removeLast() }
        return words.joined(separator: " ") + "…"
    }

    private static func named(_ title: String) -> String { DayWeather.name(short(title, limit: 24)) ?? "tu plan" }

    /// El cielo unido al día. Nil si falta el dato para decirlo.
    public func phrase(at m: Int) -> String? {
        let spells = spells
        let plans = plans.filter(\.goesOut)
        let current = plans.first { $0.start <= m && m < $0.end }
        let next = spells.first { $0.end > m }
        let end = (slots.keys.max() ?? 0) * 60 + 60
        if let r = next, r.start <= m {
            if let current { return "\(Self.short(current.title)) \(Self.with(r.sky))" }
            let until: String = if r.end < end { "hasta " + Self.at(r.end, "").dropFirst() }
                else if m > sunset - 60 { "toda la noche" } else if r.start > 0 { "hasta la noche" } else { "todo el\u{a0}día" }
            return "\(Self.verb(r)) \(until)"
        }
        // A partir de aquí se habla de lo que viene: hace falta haber leído hasta ahí.
        let limit = next?.start ?? end
        guard isKnown(from: m, to: max(limit, m + 1)) else { return nil }
        // Solo moja la ida o la vuelta: si empieza y acaba con el plan en marcha, se dice la hora.
        func wetsArrival(_ p: WeatherPlan, _ r: Spell) -> Bool { p.start > m && r.start <= p.start && p.start <= r.end }
        func wetsExit(_ p: WeatherPlan, _ r: Spell) -> Bool { p.end > m && r.start <= p.end + Int(DayWeather.exitMargin / 60) && p.end < r.end }
        let touched = next.flatMap { r in plans.first { wetsArrival($0, r) || wetsExit($0, r) } }
        if let current, current != touched, let sky = sky(at: m) { return "\(Self.short(current.title)) \(Self.with(sky))" }
        if let r = next {
            if let plan = touched {
                return "\(Self.verb(r)) al \(wetsArrival(plan, r) ? "ir a" : "salir de") \(Self.named(plan.title))"
            }
            return "\(Self.verb(r)) \(Self.at(r.start, "a"))"
        }
        if let u = spells.last, m < u.end + 90 {
            return switch u.sky {
            case .snow: "Ya no nieva"
            case .storm: "Ya pasó la tormenta"
            case .fog: "Ya no hay niebla"
            default: "Ya no llueve"
            }
        }
        if hasSunTimes && m < sunrise - 10 { return "Amanece \(Self.at(sunrise, "a"))" }
        if m < sunset - 30 {
            let clear = stride(from: m / 60, through: (sunset - 1) / 60, by: 1).allSatisfy { slots[$0]?.sky == .clear }
            if clear && hasSunTimes { return "Sol \(Self.at(sunset, "hasta"))" }
            // Si esta mañana ha llovido, «hoy no llueve» sería mentira.
            return switch spells.last(where: { $0.sky != .fog })?.sky {
            case .snow: "Hoy ya no nieva"
            case nil: "Hoy no llueve"
            default: "Hoy ya no llueve"
            }
        }
        return switch tomorrow {
        case .rain: "Mañana llueve"
        case .storm: "Mañana hay tormenta"
        case .snow: "Mañana nieva"
        case .fog: "Mañana hay niebla"
        case .clear, .partlyCloudy, .cloudy: "Mañana no llueve"
        case nil: nil
        }
    }

    // MARK: Construir

    /// El tramo de una hora, con su fila y la siguiente.
    static func slot(_ here: HourForecast?, _ after: HourForecast?) -> Slot? {
        guard here != nil || after != nil else { return nil }
        // Lluvia, nieve y tormenta hablan de la hora que acaba: la que empieza aquí la cuenta la fila siguiente.
        var sky = here?.sky
        var likely = false
        if let after, after.sky?.isWet == true {
            sky = DayWeather.wetSky(after) ?? .cloudy
            likely = (after.rainProbability ?? 0) >= DayWeather.likelyProbability
        } else if sky?.isWet == true {
            sky = after?.sky ?? (here.flatMap(DayWeather.wetSky) == nil ? .cloudy : sky)
        }
        return Slot(temperature: here?.temperature, sky: sky, isLikely: likely)
    }

    /// `reserved`: los ratos guardados hoy para las tareas.
    public init(forecast: Forecast, events: [DayEvent], reserved: [WeatherPlan] = [], now: Date) {
        let calendar = forecast.place.calendar
        let start = calendar.startOfDay(for: now)
        /// Lo que marca el reloj de la ciudad, y no lo que ha pasado desde medianoche: el día del cambio de hora no es lo mismo.
        func minute(_ d: Date) -> Int {
            let c = calendar.dateComponents([.hour, .minute], from: d)
            let days = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: d)).day ?? 0
            return days * 1440 + (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
        var rows: [Int: HourForecast] = [:]
        var before: HourForecast?
        for h in forecast.hours.sorted(by: { $0.time < $1.time }) {
            let m = minute(h.time)
            defer { before = h }
            guard m >= 0 && m <= 24 * 60 else { continue }
            rows[m / 60] = h
            // La hora que se salta el reloj: de la una y media a las tres solo hay un paso.
            if m >= 120, let before, h.time.timeIntervalSince(before.time) == 3600, m - minute(before.time) == 120 { rows[m / 60 - 1] = h }
        }
        var slots: [Int: Slot] = [:]
        for hour in 0..<24 { slots[hour] = Self.slot(rows[hour], rows[hour + 1]) }
        self.slots = slots
        self.dayStart = start
        timeZone = calendar.timeZone
        self.now = min(max(minute(now), 0), 24 * 60 - 1)
        let conditions = forecast.conditions(at: now)
        self.nowTemperature = conditions?.temperature
        // Ahora no puede decir otra cosa que la hora en la que estamos, salvo la lectura de ese instante.
        self.nowSky = slots[self.now / 60]?.sky ?? conditions?.sky
        latitude = forecast.place.latitude
        longitude = forecast.place.longitude
        let today = forecast.today(now: now)
        // Solo si el servicio no lo da: es un recorrido minuto a minuto.
        let computed = today?.sunrise == nil || today?.sunset == nil ? Astronomy.sunTimes(latitude: latitude, longitude: longitude, dayStart: start) : nil
        let rise = today?.sunrise ?? computed.map { start.addingTimeInterval($0.rise * 60) }
        let set = today?.sunset ?? computed.map { start.addingTimeInterval($0.set * 60) }
        hasSunTimes = rise != nil && set != nil
        sunrise = rise.map(minute) ?? 7 * 60
        sunset = set.map(minute) ?? 19 * 60
        sunrise = min(max(sunrise, 0), 22 * 60)
        sunset = min(max(sunset, sunrise + 60), 23 * 60 + 30)
        tomorrow = forecast.comingDays(now: now).dropFirst().first?.sky
        plans = events
            .filter { !$0.isAllDay && $0.isBusy && $0.response != .declined && $0.source != .coursera && $0.end > $0.start }
            .map { WeatherPlan(id: $0.id, title: $0.title, start: minute($0.start), end: minute($0.end), goesOut: !DayWeather.isOnline($0)) }
            .filter { $0.end > 0 && $0.start < 24 * 60 }
            .map { var p = $0; p.start = max(p.start, 0); p.end = min(p.end, 24 * 60); return p }
        plans = (plans + reserved.filter { $0.end > $0.start }).sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        night = hasSunTimes ? Self.night(forecast, now: now, today: (self.now, sunrise, sunset), minute: minute) : nil
    }
}

/// Uno de los días que vienen.
public struct WeatherDay: Sendable, Equatable, Identifiable {
    public var id: Date
    /// «jueves».
    public var name: String
    public var high: Int?
    public var sky: Sky?
}

/// Lo que la pantalla del tiempo sabe: sin sitio, leyendo, sin datos o con datos.
public enum WeatherBoard: Sendable, Equatable {
    public struct Ready: Sendable, Equatable {
        public var place: WeatherPlace
        public var today: WeatherToday
        public var days: [WeatherDay]
        /// «De las 9:10», solo si la última lectura ha fallado.
        public var readAt: String?
    }
    case noPlace
    case loading(WeatherPlace)
    /// `canRetry`: pedirlo otra vez sirve de algo (sin conexión no cuenta como intento).
    case failed(WeatherPlace, message: String, canRetry: Bool)
    case ready(Ready)

    public static func make(_ state: WeatherState, events: [DayEvent], reserved: [WeatherPlan] = [], now: Date) -> WeatherBoard {
        guard let place = state.place else { return .noPlace }
        guard let forecast = state.forecast else {
            guard let problem = state.problem else { return .loading(place) }
            return .failed(place, message: problem.errorDescription ?? "No he podido leer el tiempo.", canRetry: problem == .offline)
        }
        let calendar = place.calendar
        guard forecast.isFresh(now: now) else {
            let why = state.problem?.errorDescription ?? "El tiempo de \(place.name) está sin actualizar."
            return .failed(place, message: "\(why) \(forecast.readAt(now: now, calendar: calendar)).", canRetry: state.problem == .offline || state.problem == nil)
        }
        let names = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"]
        let days = forecast.comingDays(now: now).dropFirst().prefix(4).map {
            WeatherDay(id: $0.date, name: names[calendar.component(.weekday, from: $0.date) - 1], high: $0.high.map { Int($0.rounded()) }, sky: $0.sky)
        }
        var readAt: String?
        if state.problem != nil {
            let c = calendar.dateComponents([.hour, .minute], from: forecast.fetchedAt)
            let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            let isToday = calendar.isDate(forecast.fetchedAt, inSameDayAs: now)
            readAt = "De \(isToday ? "" : "ayer a ")\(c.hour == 1 ? "la" : "las") \(WeatherToday.clock(m))"
        }
        return .ready(Ready(place: place, today: WeatherToday(forecast: forecast, events: events, reserved: reserved, now: now), days: days, readAt: readAt))
    }
}

/// El tiempo del ejemplo: inventado, sin red y siempre del día que sea.
public enum SampleWeather {
    public static let place = WeatherPlace(name: "Madrid", region: "Comunidad de Madrid", country: "España",
                                           latitude: 40.42, longitude: -3.70, timeZone: "Europe/Madrid")

    public static func state(now: Date) -> WeatherState {
        let calendar = place.calendar
        let start = calendar.startOfDay(for: now)
        // Grados y código de cada hora, de 0 a 24.
        let temps: [Double] = [12, 12, 11, 11, 11, 10, 10, 10, 11, 12, 14, 16, 18, 19, 20, 21, 20, 18, 16, 15, 14, 14, 13, 12, 12]
        let codes = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 2, 2, 2, 3, 3, 61, 63, 61, 3, 3, 2, 0]
        let hours = temps.indices.map { i in
            let wet = codes[i] >= 51
            return HourForecast(time: start.addingTimeInterval(Double(i) * 3600), temperature: temps[i], code: codes[i],
                                rainProbability: wet ? 85 : 10, precipitation: wet ? 1.4 : 0)
        }
        let days = [(21.0, 61), (18, 2), (20, 0), (22, 0), (19, 61), (19, 2)].enumerated().map { i, d in
            DayForecast(date: calendar.date(byAdding: .day, value: i, to: start) ?? start, high: d.0, low: d.0 - 10, code: d.1)
        }
        return WeatherState(place: place, forecast: Forecast(place: place, fetchedAt: now, hours: hours, days: days))
    }
}
