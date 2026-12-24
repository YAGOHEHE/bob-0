import Foundation

/// Frases y fechas en español. Se escriben a mano para no depender del idioma del Mac ni del calendario que se inyecte.
enum SpanishText {
    static func clock(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.hour, .minute], from: d), m = c.minute ?? 0
        return "\(c.hour ?? 0):\(m < 10 ? "0" : "")\(m)"
    }
    /// "la 1:30" pero "las 15:30".
    static func theClock(_ d: Date, _ cal: Calendar) -> String {
        "\(cal.component(.hour, from: d) == 1 ? "la" : "las") \(clock(d, cal))"
    }
    /// Con la cuenta a mano: se pide miles de veces al hacer los widgets y preguntárselo al calendario cuesta.
    static func days(from a: Date, to b: Date, _ cal: Calendar) -> Int {
        let zone = cal.timeZone
        func number(_ d: Date) -> Int { Int(((d.timeIntervalSinceReferenceDate + Double(zone.secondsFromGMT(for: d))) / 86400).rounded(.down)) }
        return number(b) - number(a)
    }
    /// "hoy", "mañana", "ayer", "hace 3 días", "el viernes" o "el 4/2".
    static func day(_ d: Date, now: Date, _ cal: Calendar) -> String {
        let n = days(from: now, to: d, cal)
        switch n {
        case 0: return "hoy"
        case 1: return "mañana"
        case -1: return "ayer"
        case ..<(-1): return "hace \(-n) días"
        case 2...6: return "el " + ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"][cal.component(.weekday, from: d) - 1]
        default: return "el \(cal.component(.day, from: d))/\(cal.component(.month, from: d))"
        }
    }
    private static let weekdayNames = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"]
    static let monthNames = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]
    /// "jueves".
    static func weekday(_ d: Date, _ cal: Calendar) -> String { weekdayNames[cal.component(.weekday, from: d) - 1] }
    /// "30 de noviembre".
    static func dayMonth(_ d: Date, _ cal: Calendar) -> String {
        "\(cal.component(.day, from: d)) de \(monthNames[(cal.component(.month, from: d) - 1) % 12])"
    }
    /// Como `day`, pero lo que queda lejos se escribe entero: "el 4 de enero".
    static func longDay(_ d: Date, now: Date, _ cal: Calendar) -> String {
        let n = days(from: now, to: d, cal)
        return (-1...6).contains(n) || n < -1 ? day(d, now: now, cal) : "el " + dayMonth(d, cal)
    }
    /// Para lo que cae en la semana a la vista: "hoy", "mañana", "ayer" o "el lunes".
    static func weekDayName(_ d: Date, now: Date, _ cal: Calendar) -> String {
        switch days(from: now, to: d, cal) {
        case 0: "hoy"
        case 1: "mañana"
        case -1: "ayer"
        default: "el " + weekday(d, cal)
        }
    }
    /// "2 h 25 min", "45 min", "2 h".
    static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return [h > 0 ? "\(h) h" : nil, m > 0 || h == 0 ? "\(m) min" : nil].compactMap { $0 }.joined(separator: " ")
    }
    /// "A", "A y B", "A, B y C".
    static func and(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.joined() }
        let low = last.lowercased()
        let joint = (low.hasPrefix("i") || (low.hasPrefix("hi") && !low.hasPrefix("hie"))) ? " e " : " y "
        return names.dropLast().joined(separator: ", ") + joint + last
    }
    /// "una", "dos"... y la cifra a partir de diez.
    static func count(_ n: Int) -> String {
        let words = ["cero", "una", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho", "nueve"]
        return words.indices.contains(n) ? words[n] : "\(n)"
    }
    static func capitalized(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    static func uncapitalized(_ s: String) -> String { s.prefix(1).lowercased() + s.dropFirst() }

    /// «grupo de estudio» dentro de una frase, pero «Física» o «Sam» como están.
    static func uncapitalizedIfNoun(_ s: String) -> String { BoardText.article(s) == nil ? s : uncapitalized(s) }

    /// "A", "A ni B", "A, B ni C".
    static func nor(_ names: [String]) -> String {
        names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " ni " + names[names.count - 1]
    }
    static func things(_ n: Int) -> String {
        n == 0 ? "Nada te necesita" : n == 1 ? "1 cosa te necesita" : "\(n) cosas te necesitan"
    }
    static func sourceName(_ s: Source) -> String {
        switch s {
        case .calendar: "Calendar"
        case .classroom: "Classroom"
        case .gmail: "Gmail"
        case .coursera: "Coursera"
        }
    }
    /// Frase con un nombre que puede traer ya su punto final.
    static func sentence(_ s: String) -> String {
        guard let last = s.last else { return s }
        return ".?!…".contains(last) ? s : s + "."
    }
}

extension Snapshot {
    /// Las que se leen de verdad. Coursera llega dentro de Calendar.
    static let readSources: [Source] = [.calendar, .classroom, .gmail]
    func isRead(_ s: Source) -> Bool { statuses[s]?.state == .ok }
    /// Lo que falta de las fuentes leídas en parte.
    var partialProblems: [String] {
        Self.readSources.compactMap { if case .partial(let why) = statuses[$0]?.state { why } else { nil } }
    }
    /// Entera o en parte: hay algo de ella que enseñar.
    func hasData(_ s: Source) -> Bool {
        if case .partial = statuses[s]?.state { return true }
        return isRead(s)
    }
    /// Las que no han dado nada.
    var unreadSources: [Source] { Self.readSources.filter { !hasData($0) } }
}
