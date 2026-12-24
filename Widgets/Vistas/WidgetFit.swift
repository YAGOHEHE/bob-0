import CoreText
import Foundation

/// Partir y encoger texto midiendo con la letra de la app. Todo en puntos.
enum WidgetFit {
    struct Result: Equatable {
        var size: CGFloat
        var lines: [String]
        var isCut = false
    }

    /// El signo menos no se aprieta contra la cifra: pegado, parece un guion.
    static let untracked: Character = "−"
    /// Con estas no se deja un corte.
    private static let weak: Set<String> = ["a", "la", "las", "de", "del", "el", "y", "en", "con", "para", "por"]

    /// `tracking`: en em. Con él, la letra va sin alternativas contextuales, como se dibuja.
    static func width(_ text: String, size: CGFloat, weight: Double, tracking: CGFloat = 0) -> CGFloat {
        let attributed = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): AppFont.ctFont(size, weight, contextual: tracking == 0)])
        return CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed), nil, nil, nil)) + tracking * size * CGFloat(text.count { $0 != untracked })
    }

    /// Un renglón que encoge lo que haga falta: horas y cifras, que nunca se cortan.
    static func whole(_ text: String, size: CGFloat, weight: Double, width limit: CGFloat, tracking: CGFloat = 0) -> CGFloat {
        let full = width(text, size: size, weight: weight, tracking: tracking)
        return full <= limit ? size : (size * limit / full * 100).rounded(.down) / 100
    }

    /// Hasta `lines` renglones parejos. Encoge hasta `floor` antes de cortar con puntos suspensivos.
    static func fit(_ text: String, size: CGFloat, floor: CGFloat? = nil, lines: Int = 2, weight: Double, width limit: CGFloat, tracking: CGFloat = 0) -> Result {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty, limit > 0 else { return Result(size: size, lines: []) }
        let smallest = min(size, floor ?? max(12, size * 0.8))
        var s = size
        while true {
            func measure(_ t: String) -> CGFloat { width(t, size: s, weight: weight, tracking: tracking) }
            if words.allSatisfy({ measure($0) <= limit }) {
                let count = wrap(words, limit, measure).count
                if count <= lines { return Result(size: s, lines: balance(words, limit, count, measure)) }
            }
            if s <= smallest { break }
            s = max(smallest, s - 0.5)
        }
        func measure(_ t: String) -> CGFloat { width(t, size: smallest, weight: weight, tracking: tracking) }
        var cut = wrap(words, limit, measure)
        let overflows = cut.count > lines
        cut = Array(cut.prefix(lines))
        // Un renglón que se quedaría en «las…» sobra: los puntos van al de arriba.
        func isWeak(_ line: String) -> Bool { line.split(separator: " ").allSatisfy { weak.contains($0.lowercased()) } }
        /// El renglón sin las palabras flojas del final.
        func strong(_ line: String) -> String {
            var words = line.split(separator: " ")
            while words.count > 1, weak.contains(words[words.count - 1].lowercased()) { words.removeLast() }
            return words.joined(separator: " ")
        }
        while overflows, cut.count > 1, isWeak(cut[cut.count - 1]), measure(strong(cut[cut.count - 2]) + "…") <= limit { cut.removeLast() }
        for i in cut.indices where measure(cut[i]) > limit || (overflows && i == cut.count - 1) {
            // Por palabras enteras; a media palabra solo si en el renglón no hay más que una.
            var kept = cut[i].split(separator: " ").map(String.init)
            while kept.count > 1, measure(kept.joined(separator: " ") + "…") > limit || (isWeak(kept[kept.count - 1]) && !isWeak(kept.joined(separator: " "))) {
                kept.removeLast()
            }
            var line = kept.joined(separator: " ")
            while !line.isEmpty && measure(line + "…") > limit { line.removeLast() }
            // Sin coma ni dos puntos colgando delante de los puntos suspensivos.
            cut[i] = line.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:")) + "…"
        }
        return Result(size: smallest, lines: cut, isCut: true)
    }

    private static func wrap(_ words: [String], _ limit: CGFloat, _ measure: (String) -> CGFloat) -> [String] {
        var lines: [String] = []
        for word in words {
            if let last = lines.last, measure(last + " " + word) <= limit { lines[lines.count - 1] = last + " " + word } else { lines.append(word) }
        }
        return lines
    }

    /// El ancho más estrecho que mantiene el número de renglones los deja parejos.
    private static func balance(_ words: [String], _ limit: CGFloat, _ count: Int, _ measure: (String) -> CGFloat) -> [String] {
        guard count > 1 else { return [words.joined(separator: " ")] }
        var low = words.map(measure).max() ?? 0, high = limit
        while high - low > 0.5 {
            let middle = (low + high) / 2
            if wrap(words, middle, measure).count > count { low = middle } else { high = middle }
        }
        let even = wrap(words, high, measure)
        // Una palabra suelta y corta debajo: se le baja la anterior.
        if count == 2, even.count == 2, !even[1].contains(" "), measure(even[1]) < measure(even[0]) * 0.65, let last = even[0].split(separator: " ").last, even[0].contains(" ") {
            let paired = [String(even[0].dropLast(last.count + 1)), "\(last) \(even[1])"]
            if paired.map(measure).max()! <= min(limit, measure(even[0]) * 1.15) { return paired }
        }
        // Si apenas cambia el ancho, mejor el primer renglón largo: «Examen de / Historia», como en el catálogo.
        guard count == 2, even.count == 2, let moved = even[1].split(separator: " ").first, even[1].contains(" ") else { return even }
        let longer = [even[0] + " " + moved, String(even[1].dropFirst(moved.count + 1))]
        // Y nunca dejando abajo una palabra suelta y corta.
        if !longer[1].contains(" "), measure(longer[1]) < measure(longer[0]) * 0.65 { return even }
        let widest = longer.map(measure).max() ?? 0
        return widest <= limit && widest <= (even.map(measure).max() ?? 0) * 1.08 ? longer : even
    }
}
