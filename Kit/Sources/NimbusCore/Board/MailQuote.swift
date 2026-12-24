import Foundation

/// La hora que propone un correo («el jueves a las 16:00»), entendida sin IA.
/// Ante cualquier duda no hay cita: es peor inventar una hora que no verla.
public struct MailQuote: Sendable, Hashable {
    /// La duración no se sabe: esto solo sirve para ver si choca y para dibujarla.
    public static let assumedDuration: TimeInterval = 3600
    public var date: Date
    public var end: Date { date.addingTimeInterval(Self.assumedDuration) }
    public init(date: Date) { self.date = date }

    /// `sent` es cuándo se escribió: «mañana» cuenta desde ahí. Nil si no hay una sola hora futura y clara.
    public static func find(subject: String, snippet: String, sent: Date, now: Date, calendar: Calendar) -> MailQuote? {
        var text = normalized(subject + " . " + snippet)
        // Casi ningún correo trae una hora: se descarta antes de mirar nada más.
        guard text.matches(#"\d|\ba las? "#) else { return nil }
        // Las despedidas nombran días que no son la cita.
        text = text.removing(#"\b(hasta (manana|luego|pronto|el (lunes|martes|miercoles|jueves|viernes|sabado|domingo))|buenos dias|buenas tardes|buenas noches)\b"#)
        guard isAsking(text), !text.matches(doubtPattern), let time = time(in: text), let day = day(in: text, sent: sent, calendar),
              let date = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day),
              date > now, date.timeIntervalSince(now) <= 120 * 86400 else { return nil }
        return MailQuote(date: date)
    }

    private static func normalized(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_ES"))
            .replacingOccurrences(of: "a.m.", with: "am").replacingOccurrences(of: "p.m.", with: "pm")
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static func isAsking(_ t: String) -> Bool {
        t.contains("?") || t.matches(#"\b(te viene|te va|te parece|te cuadra|quedamos|podemos|podriamos|puedes|podrias|nos vemos|te propongo)\b"#)
    }

    private static let doubtPattern = #"\b(no|ni|cancel\w*|anul\w*|aplaz\w*|cambi\w*|en vez de|en lugar de|ayer|anteayer|cada|plazo|vence|se entrega|quizas?|tal vez|o bien|mediados)\b"#
        + #"|\bpasad[oa]s?\b(?! manana)|\b(los|todos los) (lunes|martes|miercoles|jueves|viernes|sabados|domingos)\b"#

    // MARK: La hora

    private static let numberWords = ["una": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7, "ocho": 8, "nueve": 9, "diez": 10, "once": 11, "doce": 12]
    private static let tail = #"(?:\s*(?:h|hs|horas)\b)?( y media| y cuarto| menos cuarto| en punto)?(?: ?(de la manana|de la tarde|de la noche|de la madrugada|del mediodia|am|pm)\b)?"#
    // «a las 5», «las 17:30», «a las cinco»; y las cifras sueltas «16:00» o «16h».
    private static let withArticle = #"\b(a las?|las|la) (\d{1,2}|una|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|once|doce)\b(?:\s?[:.h]\s?(\d{2}))?"# + tail
    private static let bare = #"(?<![\d:./])(\d{1,2})(?::(\d{2})|\s?h\b)(?![\d:])"# + tail

    private static func time(in t: String) -> (hour: Int, minute: Int)? {
        if t.matches(#"\b(de|desde) (las )?\d{1,2}([:.]\d{2})? ?(a|-|–|hasta) (las )?\d"#) { return nil }
        if t.matches(#"(?<!del )\b(mediodia|medianoche)\b"#) { return nil }
        let afternoon = t.matches(#"\bpor la (tarde|noche)\b"#), morning = t.matches(#"\bpor la manana\b"#)
        var found = Set<Int>(), clear = false
        var taken: [Range<String.Index>] = []

        func take(_ m: Match, number: String, minutes: String?, extra: String?, qualifier: String?, anchored: Bool) -> Bool {
            let before = String(t[..<m.range.lowerBound]), after = String(t[m.range.upperBound...])
            // «Antes de las 5», «sobre las 5», «a las 4 o 5»: no es una hora cerrada.
            if before.matches(#"\b(antes de|despues de|a partir de|desde|hasta|sobre|hacia|entre|tipo|cerca de)\s*(las?)?\s*$"#) { return false }
            if after.matches(#"^\s*(o|y|a|u|-|–|/)\s*(las? )?(\d|una\b|dos\b|tres\b|cuatro\b|cinco\b|seis\b|siete\b|ocho\b|nueve\b|diez\b|once\b|doce\b)"#) { return false }
            if after.matches(#"^\s*(mas o menos|aprox)"#) { return false }
            guard var hour = numberWords[number] ?? Int(number), hour < 24 else { return false }
            var minute = minutes.flatMap { Int($0) } ?? 0
            guard minute < 60 else { return false }
            let isTwentyFour = minutes != nil && number.count == 2 && number.hasPrefix("0")
            let pm = qualifier == "de la tarde" || qualifier == "de la noche" || qualifier == "pm" || (qualifier == nil && afternoon)
            let am = qualifier == "de la manana" || qualifier == "de la madrugada" || qualifier == "am" || (qualifier == nil && morning)
            if pm {
                if qualifier == "de la noche" && (hour == 12 || hour < 7) { return false }
                if hour < 12 { hour += 12 }
            } else if am {
                if hour > 12 { return false }
                if hour == 12 && qualifier == "am" { hour = 0 }
            } else if qualifier == "del mediodia" {
                if hour < 3 { hour += 12 }
            } else if hour < 9 && !isTwentyFour {
                return false   // «a las 5» puede ser de la mañana o de la tarde.
            }
            switch extra {
            case " y media": if minute != 0 { return false }; minute = 30
            case " y cuarto": if minute != 0 { return false }; minute = 15
            case " menos cuarto": if minute != 0 || hour == 0 { return false }; minute = 45; hour -= 1
            default: break
            }
            found.insert(hour * 60 + minute)
            if anchored { clear = true }
            return true
        }

        for m in t.all(withArticle) {
            let article = m.group(1) ?? "", number = m.group(2) ?? ""
            // «las dos opciones» no es una hora.
            if numberWords[number] != nil && !article.hasPrefix("a ") { continue }
            guard take(m, number: number, minutes: m.group(3), extra: m.group(4), qualifier: m.group(5), anchored: article.hasPrefix("a ") || m.group(3) != nil) else { return nil }
            taken.append(m.range)
        }
        for m in t.all(bare) where !taken.contains(where: { $0.overlaps(m.range) }) {
            guard take(m, number: m.group(1) ?? "", minutes: m.group(2), extra: m.group(3), qualifier: m.group(4), anchored: true) else { return nil }
        }
        guard clear, found.count == 1, let total = found.first else { return nil }
        return (total / 60, total % 60)
    }

    // MARK: El día

    private static let weekdays = ["domingo", "lunes", "martes", "miercoles", "jueves", "viernes", "sabado"]

    private static func day(in text: String, sent: Date, _ cal: Calendar) -> Date? {
        var t = text.removing(#"\b(de|por|en|esta|toda|a) la manana\b|\besta manana\b|\bla manana\b"#)
        let base = cal.startOfDay(for: sent)
        func plus(_ n: Int) -> Date? { cal.date(byAdding: .day, value: n, to: base) }
        var anchors = Set<Date>()
        if t.matches(#"\bpasado manana\b"#) {
            guard let d = plus(2) else { return nil }
            anchors.insert(d)
            t = t.removing(#"\bpasado manana\b"#)
        }
        if t.matches(#"\bmanana\b"#), let d = plus(1) { anchors.insert(d) }
        if t.matches(#"\bhoy\b"#) { anchors.insert(base) }

        let months = SpanishText.monthNames.joined(separator: "|")
        let names = weekdays.joined(separator: "|")
        /// Día del mes, con mes o sin él. Falso si no existe o ya ha pasado hace mucho.
        func dated(_ day: Int, month: Int?) -> Bool {
            let now = cal.dateComponents([.year, .month], from: base)
            guard let year = now.year, let current = now.month, (1...31).contains(day) else { return false }
            func make(_ y: Int, _ m: Int) -> Date? {
                guard let d = cal.date(from: DateComponents(year: y, month: m, day: day)), cal.component(.day, from: d) == day else { return nil }
                return d
            }
            let date: Date?
            if let month {
                guard let this = make(year, month) else { return false }
                if this >= base { date = this }
                else {
                    guard let next = make(year + 1, month), next.timeIntervalSince(base) <= 180 * 86400 else { return false }
                    date = next
                }
            } else if let this = make(year, current), this >= base {
                date = this
            } else {
                date = current == 12 ? make(year + 1, 1) : make(year, current + 1)
            }
            guard let date else { return false }
            anchors.insert(date)
            return true
        }
        let numbered = #"(?:\bel (?:dia )?|\b(?:"# + names + #") (?:dia )?)(\d{1,2})\b(?![:./h%]\d| h\b)(?: de ("# + months + #"))?"#
        var seen: [Range<String.Index>] = []
        for m in t.all(numbered) {
            guard dated(Int(m.group(1) ?? "") ?? 0, month: m.group(2).flatMap { SpanishText.monthNames.firstIndex(of: $0) }.map { $0 + 1 }) else { return nil }
            seen.append(m.range)
        }
        for m in t.all(#"(?<![\d])(\d{1,2}) de ("# + months + #")\b"#) where !seen.contains(where: { $0.overlaps(m.range) }) {
            guard let month = SpanishText.monthNames.firstIndex(of: m.group(2) ?? ""), dated(Int(m.group(1) ?? "") ?? 0, month: month + 1) else { return nil }
        }
        for m in t.all(#"(?<![\d/])(\d{1,2})/(\d{1,2})(?![\d/])"#) {
            guard let month = Int(m.group(2) ?? ""), (1...12).contains(month), dated(Int(m.group(1) ?? "") ?? 0, month: month) else { return nil }
        }

        let named = Set(t.all(#"\b("# + names + #")\b"#).compactMap { $0.group(1) })
        if named.count > 1 || anchors.count > 1 { return nil }
        guard let name = named.first, let wanted = weekdays.firstIndex(of: name).map({ $0 + 1 }) else { return anchors.first }
        if let anchor = anchors.first { return cal.component(.weekday, from: anchor) == wanted ? anchor : nil }
        var ahead = (wanted - cal.component(.weekday, from: base) + 7) % 7
        if ahead == 0 {
            // Dicho un jueves, «el jueves» puede ser hoy o dentro de una semana.
            if t.matches(#"\beste "# + name) { ahead = 0 }
            else if t.matches(#"\bproximo "# + name + #"|\b"# + name + #" que viene"#) { ahead = 7 }
            else { return nil }
        }
        return plus(ahead)
    }
}

private struct Match {
    let text: String
    let result: NSTextCheckingResult
    let range: Range<String.Index>
    func group(_ n: Int) -> String? { Range(result.range(at: n), in: text).map { String(text[$0]) } }
}

private extension String {
    func matches(_ pattern: String) -> Bool { range(of: pattern, options: .regularExpression) != nil }
    func removing(_ pattern: String) -> String { replacingOccurrences(of: pattern, with: " ", options: .regularExpression) }
    func all(_ pattern: String) -> [Match] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: self, range: NSRange(startIndex..., in: self)).compactMap { r in
            Range(r.range, in: self).map { Match(text: self, result: r, range: $0) }
        }
    }
}
