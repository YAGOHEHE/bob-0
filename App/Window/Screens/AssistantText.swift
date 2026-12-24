import AppKit
import CoreText
import Foundation
import NimbusCore

// Las frases del asistente y cómo se reparten. Funciones puras.

enum AssistantText {
    /// Cuánto crece la frase según lo larga que es (`data-largo`).
    static func scale(_ phrase: String) -> CGFloat {
        let n = phrase.count
        return n <= 9 ? 1.62 : n <= 17 ? 1.14 : n <= 29 ? 1 : 0.84
    }

    static let longestPhrase = 72

    /// Una respuesta de la IA: la primera frase en grande y el resto debajo. Si la primera ya es larga, todo va en letra de leer.
    static func split(_ answer: String) -> (phrase: String, rest: String) {
        let text = answer.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if text.count <= longestPhrase { return (text, "") }
        var end: String.Index?
        var i = text.startIndex
        while i < text.endIndex {
            let next = text.index(after: i)
            // Un punto entre cifras no acaba la frase («17.30»).
            if ".?!".contains(text[i]), next < text.endIndex, text[next] == " " { end = next; break }
            i = next
        }
        if let end, text.distance(from: text.startIndex, to: end) <= longestPhrase {
            return (String(text[..<end]), String(text[end...]).trimmingCharacters(in: .whitespaces))
        }
        return ("", text)
    }

    static func greeting(_ greeting: Greeting, name: String) -> String {
        var title: String
        switch greeting {
        case .longTime: title = "Cuánto tiempo"
        case .newDay(let h): title = (5..<14).contains(h) ? "Buenos días" : (14..<21).contains(h) ? "Buenas tardes" : "Buenas noches"
        case .sameDay: title = "Hola de nuevo"
        }
        let who = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !who.isEmpty { title += ", \(who)" }
        return title + "."
    }

    private static let weekdays = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"]

    static func clock(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.hour, .minute], from: d)
        return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    static func theClock(_ d: Date, _ cal: Calendar) -> String { "\(cal.component(.hour, from: d) == 1 ? "la" : "las") \(clock(d, cal))" }
    static func weekday(_ d: Date, _ cal: Calendar) -> String { weekdays[cal.component(.weekday, from: d) - 1] }
    /// «hoy», «mañana», «el jueves» o «el 30/11».
    static func day(_ d: Date, now: Date, _ cal: Calendar) -> String {
        switch cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day ?? 0 {
        case 0: "hoy"
        case 1: "mañana"
        case -1: "ayer"
        case 2...6: "el " + weekday(d, cal)
        default: "el \(cal.component(.day, from: d))/\(cal.component(.month, from: d))"
        }
    }

    /// El espacio duro que evita que «¿Te viene bien» se parta. Al guardar y enviar se quita.
    static func tied(_ text: String) -> String {
        // Un número suelto no se queda solo al empezar un renglón («tema 7»).
        text.replacingOccurrences(of: "¿Te viene bien", with: "¿Te\u{a0}viene\u{a0}bien")
            .replacingOccurrences(of: #"(\p{L}) (\d{1,2})(?=[:.,?])(?!:\d)"#, with: "$1\u{a0}$2", options: .regularExpression)
    }
    /// En la frase grande tampoco se separan la cifra y lo que cuenta: «18 lecciones», «las 17:30».
    static func tiedPhrase(_ text: String) -> String {
        text.replacingOccurrences(of: #"\b(las?) (\d)"#, with: "$1\u{a0}$2", options: .regularExpression)
            .replacingOccurrences(of: #"(?<![:.,\d])(\d+) (\p{L})"#, with: "$1\u{a0}$2", options: .regularExpression)
            .replacingOccurrences(of: #"^(Buen[oa]s) |\b(de) (?=nuevo\b)"#, with: "$1$2\u{a0}", options: .regularExpression)
    }
    static func untied(_ text: String) -> String { text.replacingOccurrences(of: "\u{a0}", with: " ") }

    /// Renglones de un texto escrito, con sus saltos.
    static func lines(_ text: String, size: CGFloat, weight: Double, tracking: CGFloat, width: CGFloat) -> [String] {
        let font = AppFont.ctFont(size, weight)
        func measure(_ t: String) -> CGFloat { TextFit.width(t, font: font, tracking: tracking * size) }
        var lines: [String] = []
        for paragraph in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = ""
            for word in paragraph.split(separator: " ", omittingEmptySubsequences: false).map(String.init) {
                let candidate = line.isEmpty ? word : line + " " + word
                if line.isEmpty || measure(candidate) <= width {
                    line = candidate
                } else {
                    lines.append(line)
                    line = word
                }
                // Una palabra más larga que el renglón se corta donde quepa.
                while measure(line) > width, line.count > 1 {
                    var cut = line
                    while cut.count > 1 && measure(cut) > width { cut.removeLast() }
                    lines.append(cut)
                    line.removeFirst(cut.count)
                }
            }
            lines.append(line)
        }
        return lines
    }

    /// Como `lines`, pero una dirección se parte tras la arroba y antes de un punto: con el punto al final del renglón
    /// parecería que la dirección acaba ahí. Los renglones quedan parejos, sin una palabra sola al final.
    static func addressLines(_ text: String, size: CGFloat, weight: Double, tracking: CGFloat, width: CGFloat) -> [String] {
        let font = AppFont.ctFont(size, weight)
        func measure(_ t: String) -> CGFloat { TextFit.width(t, font: font, tracking: tracking * size) }
        let words = text.split(separator: " ").map { word in
            guard measure(String(word)) > width else { return [String(word)] }
            func split(_ text: String, _ rule: String) -> [String] {
                text.replacingOccurrences(of: rule, with: "\n", options: .regularExpression).split(separator: "\n").map(String.init)
            }
            // Por un guion, solo si no hay otra: al final del renglón parecería que se ha partido una palabra.
            return split(String(word), #"(?<=@)(?=.)|(?<=.)(?=\.[^.,])"#).flatMap { measure($0) > width ? split($0, #"(?<=-)(?=.)"#) : [$0] }
        }
        // Lo que ocupa el renglón más ancho que acaba a media dirección: por debajo de eso se partiría más.
        var broken: CGFloat = 0
        func wrap(_ width: CGFloat) -> [String] {
            var result: [String] = [], line = ""
            broken = 0
            for pieces in words {
                for (i, piece) in pieces.enumerated() {
                    let candidate = line.isEmpty ? piece : line + (i == 0 ? " " : "") + piece
                    if measure(candidate) <= width {
                        line = candidate
                    } else {
                        if !line.isEmpty { result.append(line) }
                        if i > 0 { broken = max(broken, measure(line)) }
                        line = piece
                        // Un trozo que ni solo cabe se corta donde quepa.
                        while measure(line) > width, line.count > 1 {
                            var cut = line
                            while cut.count > 1 && measure(cut) > width { cut.removeLast() }
                            result.append(cut)
                            line.removeFirst(cut.count)
                        }
                    }
                }
            }
            return line.isEmpty ? result : result + [line]
        }
        let full = wrap(width)
        var low = max(words.joined().map(measure).max() ?? width, broken), high = width
        while high - low > 1 {
            let middle = (low + high) / 2
            if wrap(middle).count > full.count { low = middle } else { high = middle }
        }
        return high < width ? wrap(high) : full
    }

    /// La frase grande, lo más grande que quepa sin pisar los ojos ni las piedras (`ajusta`).
    static func phrase(_ text: String, size: CGFloat, width: CGFloat, maxX: CGFloat, left: CGFloat, bottomY: CGFloat, ceiling: CGFloat,
                       stones: [CGRect]) -> TextFit.Result {
        guard !text.isEmpty, width > 0 else { return TextFit.Result(size: size, lines: []) }
        let lineHeight: CGFloat = 0.98, tracking: CGFloat = -0.036, weight = 570.0
        var best = TextFit.Result(size: size, lines: [text])
        var k: CGFloat = 1
        while k >= 0.4 {
            let s = size * k
            let font = AppFont.ctFont(s, weight)
            func measure(_ t: String) -> CGFloat { TextFit.width(t, font: font, tracking: tracking * s) }
            let words = text.split(separator: " ").map(String.init)
            let fitsWords = words.allSatisfy { measure($0) <= width }
            best = TextFit.fit(text, size: s, min: s, lines: 12, extraLines: 12, weight: weight, width: width, tracking: tracking, lineHeight: lineHeight)
            let top = bottomY - CGFloat(best.lines.count) * s * lineHeight
            var clash = !fitsWords || top < ceiling
            if !clash {
                for (i, line) in best.lines.enumerated() {
                    let y = top + CGFloat(i) * s * lineHeight
                    var x = left - 0.04 * s
                    for word in line.split(separator: " ").map(String.init) {
                        let box = CGRect(x: x, y: y, width: measure(word), height: s * lineHeight)
                        if box.maxX > maxX - 12 { clash = true }
                        for stone in stones {
                            let r = stone.width / 2
                            let nx = max(box.minX, min(stone.midX, box.maxX))
                            let ny = max(box.minY + box.height * 0.16, min(stone.midY, box.maxY))
                            if hypot(nx - stone.midX, ny - stone.midY) < r + 14 { clash = true }
                        }
                        x += measure(word + " ")
                    }
                }
            }
            if !clash { break }
            k -= 0.04
        }
        return best
    }
}

/// Lo que ha cambiado desde la última vez que se miró: las piedras del saludo. Como mucho tres.
struct GreetingNews: Equatable {
    struct Item: Equatable {
        var id: String
        var top: String
        var bottom: String
        var tone: Tone
    }
    /// Lo que había al cerrar la ventana. Nil: no se sabe, y solo cuentan los correos con fecha.
    struct Memory: Equatable {
        var tasks: Set<String>
        var invitations: Set<String>
    }

    static func memory(_ s: Snapshot) -> Memory {
        Memory(tasks: Set(s.assignments.filter { $0.state == .pending }.map(\.id)),
               invitations: Set(s.events.filter { $0.response == .needsAction }.map(\.id)))
    }

    static func items(snapshot: Snapshot, attention: [AttentionItem], memory: Memory?, lastSeen: Date?, now: Date) -> [Item] {
        var items: [Item] = []
        if let lastSeen {
            let waiting = Set(attention.filter { $0.kind == .mail }.map { String($0.id.dropFirst("mail:".count)) })
            for mail in snapshot.mails.sorted(by: { $0.date > $1.date }) where waiting.contains(mail.id) && mail.date > lastSeen {
                let name = mail.fromName.split(separator: " ").first.map(String.init) ?? ""
                items.append(Item(id: "mail:" + mail.id, top: name.isEmpty || name.contains("@") ? "Correo" : String(name.prefix(12)), bottom: "escribe", tone: .pink))
            }
        }
        if let memory {
            let tasks = snapshot.assignments.filter { $0.state == .pending && !memory.tasks.contains($0.id) && ($0.due.map { $0 > now } ?? true) }
            let invitations = snapshot.events.filter { $0.response == .needsAction && $0.end > now && !memory.invitations.contains($0.id) }
            // Varias del mismo tipo, en una sola piedra con la cuenta.
            if let first = tasks.first {
                items.append(Item(id: "task:" + first.id, top: tasks.count == 1 ? "Nueva" : "\(tasks.count)", bottom: tasks.count == 1 ? "entrega" : "entregas", tone: .yellow))
            }
            if let first = invitations.first {
                items.append(Item(id: "event:" + first.id, top: invitations.count == 1 ? "Nueva" : "\(invitations.count)",
                                  bottom: invitations.count == 1 ? "invitación" : "invitaciones", tone: .mint))
            }
        }
        return Array(items.prefix(3))
    }

    /// Lo más importante de ahora, en una frase.
    static func important(today: TodayBoard, assignments: [Assignment], events: [DayEvent], now: Date, calendar: Calendar) -> String {
        if let waiting = today.waiting, today.task == nil { return sentence(waiting.title) }
        if let task = today.task {
            if !task.isRunning, let a = assignments.first(where: { $0.id == task.id }) { return BoardMaker.dueSentence(a, now: now, calendar: calendar) }
            guard let first = task.lines.first else { return sentence(task.title) }
            let low = first.prefix(1).lowercased() + first.dropFirst()
            return sentence("\(task.title): \(low)")
        }
        if let next = today.next, let e = events.first(where: { $0.id == next.id }) {
            return BoardMaker.eventSentence(e, title: next.title, now: now, calendar: calendar)
        }
        if let next = today.next { return sentence("\(next.title), \(next.isNow ? "ahora" : "a las \(next.clock)")") }
        return today.empty ?? ""
    }

    private static func sentence(_ s: String) -> String {
        guard let last = s.last else { return s }
        return ".?!…".contains(last) ? s : s + "."
    }
}
