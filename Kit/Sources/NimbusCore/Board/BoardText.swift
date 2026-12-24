import Foundation

/// Nombres: limpios, cortos para una cápsula y como se dicen en voz alta.
public enum BoardText {
    /// Un título de fuera, en un solo renglón.
    static func clean(_ s: String, empty: String = untitled) -> String {
        // Casi todo llega ya limpio, y comprobarlo cuesta mucho menos que rehacerlo: un plan trae cientos de textos.
        if isClean(s) { return s }
        // Lo que no se ve deja un nombre en blanco, y lo que cambia la dirección del texto da la vuelta al resto de la frase.
        let seen = s.unicodeScalars.contains(where: hidden.contains) ? String(String.UnicodeScalarView(s.unicodeScalars.filter { !hidden.contains($0) })) : s
        let one = seen.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return one.isEmpty ? empty : one
    }
    private static func isClean(_ s: String) -> Bool {
        var spaced = true
        for u in s.unicodeScalars {
            switch u.value {
            case 0x20:
                if spaced { return false }
                spaced = true
            // Letras y signos corrientes, con sus acentos.
            case 0x21...0x7E, 0xA1...0xAC, 0xAE...0x24F: spaced = false
            default:
                if u.properties.isWhitespace || hidden.contains(u) { return false }
                spaced = false
            }
        }
        return !spaced
    }
    static let untitled = "Sin título"
    /// Sin el U+200D, que junta los emojis de varias piezas.
    private static let hidden: Set<Unicode.Scalar> = ["\u{AD}", "\u{200B}", "\u{200E}", "\u{200F}", "\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}",
                                                      "\u{2060}", "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}", "\u{FEFF}"]

    /// Un título dentro de una frase: «Cabe antes de algo sin título.». Los larguísimos se cortan por una palabra, para que se lea el final.
    public static func named(_ s: String, to limit: Int = 60) -> String {
        let t = clean(s)
        if t == untitled { return "algo sin título" }
        guard t.count > limit else { return t }
        let head = t.prefix(limit - 1)
        let cut = head.lastIndex(of: " ").map { head[..<$0] } ?? head
        return (cut.count >= limit / 2 ? cut : head).trimmingCharacters(in: CharacterSet(charactersIn: " .,;:")) + "…"
    }
    static func clipped(_ s: String, to limit: Int) -> String {
        s.count <= limit ? s : s.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }
    /// Sin mayúsculas, acentos ni signos, con un espacio a cada lado para buscar palabras enteras.
    static func folded(_ s: String) -> String {
        let plain = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_ES"))
        return " " + plain.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ") + " "
    }

    // MARK: Cortos

    /// Un curso, corto: lo de antes de los dos puntos. «Formación» de «Formación: Huertos y Riego».
    public static func head(_ name: String) -> String {
        guard let cut = name.range(of: ": ") else { return name }
        let head = name[..<cut.lowerBound].trimmingCharacters(in: .whitespaces)
        return head.isEmpty ? name : head
    }

    static let shortLimit = 14
    private static let dangling: Set<String> = ["de", "del", "la", "el", "los", "las", "y", "e", "a", "al", "con", "en", "para", "por", "sobre", "un", "una", "-", "·", ":", "&"]

    /// Para una cápsula: sin «de …» y, si aún no cabe, las primeras palabras que quepan en 14 letras.
    static func short(_ title: String) -> String {
        var t = clean(title)
        if let cut = t.range(of: #" (de|del) "#, options: [.regularExpression, .caseInsensitive]) {
            let head = String(t[..<cut.lowerBound])
            if head.count >= 3 { t = head }
        }
        return fit(t)
    }
    private static func fit(_ t: String) -> String {
        var words = t.split(separator: " ").map(String.init)
        var kept: [String] = []
        for w in words {
            if (kept + [w]).joined(separator: " ").count > shortLimit { break }
            kept.append(w)
        }
        words = kept
        while let last = words.last, dangling.contains(last.lowercased()) { words.removeLast() }
        let joined = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;:.-–(¿¡"))
        return joined.isEmpty ? clipped(t, to: shortLimit) : joined
    }

    /// Una entrega: «Tema 7», «Informe», «Ensayo» cuando sale claro.
    static func shortWork(_ title: String) -> String {
        let t = clean(title)
        if let r = t.range(of: #"(?<![\p{L}])tema\s+\d{1,3}(?![\p{L}\d])"#, options: [.regularExpression, .caseInsensitive]),
           let n = t[r].split(separator: " ").last {
            return "Tema \(n)"
        }
        let first = folded(t).split(separator: " ").first.map(String.init) ?? ""
        for known in ["Informe", "Ensayo"] where first == known.lowercased() { return known }
        return short(t)
    }

    static let stepLimit = 50
    private static let joints = [" · ", " + ", " — ", " | ", "; "]

    /// Un paso de un plan, corto: su primera parte y, si aún no cabe, sin el paréntesis. Llega ya limpio.
    static func step(_ title: String, to limit: Int = stepLimit) -> String {
        var t = title
        var depth = 0, count = 0
        for i in title.indices {
            let c = title[i]
            if c == "(" { depth += 1 } else if c == ")" { depth -= 1 }
            // Una primera parte muy corta no dice nada, y menos si el título entero cabe.
            else if depth <= 0, count >= (title.count <= limit ? 15 : 8), c == " " || c == ";", joints.contains(where: { title[i...].hasPrefix($0) }),
                    !isLabel(title[..<i]) {
                t = String(title[..<i])
                break
            }
            count += 1
        }
        if t.count > limit, t.contains("(") {
            var bare = "", open = 0
            for c in t {
                if c == "(" {
                    // Con el espacio de delante, o quedarían dos seguidos.
                    if open == 0, bare.last == " " { bare.removeLast() }
                    open += 1
                } else if c == ")", open > 0 { open -= 1 } else if open == 0 { bare.append(c) }
            }
            bare = clean(bare, empty: "")
            // Un paréntesis sin cerrar se llevaría el resto del título.
            if open == 0, !bare.isEmpty { t = bare }
        }
        return t.count > limit ? named(t, to: limit) : t
    }

    /// «Semana 3», «Capítulo 4»: dice dónde, no qué.
    private static func isLabel(_ s: Substring) -> Bool {
        let words = s.split(separator: " ")
        return words.count == 2 && words[1].allSatisfy { $0.isNumber || $0 == "." }
    }

    // MARK: En voz alta

    private static let articles: [String: String] = {
        var r: [String: String] = [:]
        for w in ["tema", "informe", "ensayo", "trabajo", "proyecto", "examen", "cuestionario", "comentario", "resumen", "control", "parcial", "mapa", "texto", "grupo", "entrenamiento", "laboratorio", "ejercicio"] { r[w] = "el" }
        for w in ["practica", "redaccion", "presentacion", "tarea", "lectura", "hoja", "ficha", "memoria", "resena", "exposicion", "actividad", "entrega", "tutoria", "reunion", "clase"] { r[w] = "la" }
        for w in ["ejercicios", "problemas", "apuntes"] { r[w] = "los" }
        for w in ["lecturas", "preguntas", "practicas"] { r[w] = "las" }
        return r
    }()
    static func article(_ s: String) -> String? {
        folded(s).split(separator: " ").first.flatMap { articles[String($0)] }
    }
    /// «el grupo de estudio», o el nombre tal cual si no se sabe el artículo.
    static func spoken(_ title: String) -> String {
        article(title).map { "\($0) \(SpanishText.uncapitalized(title))" } ?? title
    }
    /// «el informe», para referirse a una entrega ya nombrada.
    static func spokenShort(_ title: String) -> String {
        let s = shortWork(title)
        return article(s).map { "\($0) \(SpanishText.uncapitalized(s))" } ?? title
    }

    /// Cómo se le llama: «García», «Ana», «Secretaría». Vacío si solo hay una dirección.
    static func person(_ name: String) -> String {
        var n = clean(name, empty: "")
        if n.contains("@") { return "" }
        n = n.replacingOccurrences(of: #"\s*[\(\[<].*$"#, with: "", options: .regularExpression)
        // «García López, Ana»: en las listas de clase el apellido va delante.
        if let comma = n.firstIndex(of: ",") { n = String(n[n.index(after: comma)...]).trimmingCharacters(in: .whitespaces) }
        let titles: Set<String> = ["prof", "profe", "profesor", "profesora", "dr", "dra", "d", "da", "don", "dona", "sr", "sra"]
        var words = n.split(separator: " ").map(String.init)
        while words.count > 1, titles.contains(folded(words[0]).trimmingCharacters(in: .whitespaces)) { words.removeFirst() }
        guard let first = words.first else { return "" }
        let name = first.count <= 2 || first.hasSuffix(".") ? words.joined(separator: " ") : first
        return clipped(name.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")), to: 20)
    }
}
