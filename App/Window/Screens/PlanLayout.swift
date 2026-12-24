import CoreGraphics
import Foundation
import NimbusCore

/// Dónde va cada cosa al abrir un plan. En Pequeña, una columna: el paso arriba y el plan debajo; si no, lado a lado.
struct PlanLayout: Equatable {
    var window: CGSize
    var size: StageSize
    /// «Volver».
    var back: CGRect
    /// El nombre del plan y por dónde va.
    var title: CGRect
    var head: CGRect
    /// El paso puesto en grande.
    var card: CGRect
    /// El plan entero. Llega hasta el borde de abajo: lo que sigue se asoma.
    var list: CGRect
    var pad: CGFloat
    var button: CGFloat, buttonFont: CGFloat
    /// La letra del paso.
    var type: PlanType
    /// El nombre del plan.
    var titleSize: CGFloat

    /// La letra de por dónde va, debajo del nombre.
    var countSize: CGFloat { size == .large ? 18 : 15 }

    /// El nombre en un renglón; si ahí queda cortado o menor que lo de debajo, en dos cuando hay alto y sitio al lado.
    func nameFit(_ name: String, weight: Double) -> TextFit.Result {
        func fitted(_ text: String, min: CGFloat, lines: Int, height: CGFloat = .infinity) -> TextFit.Result {
            TextFit.fit(text, size: titleSize, min: min, lines: lines, extraLines: lines, weight: weight, width: title.width, height: height,
                        tracking: -0.026, lineHeight: 1.1)
        }
        var shown = name, fit = fitted(name, min: 17, lines: 1)
        // Un nombre que no cabe se queda en lo de antes de los dos puntos; la voz lo lee entero.
        if fit.lines != [name] {
            shown = PlanText.head(name)
            fit = fitted(shown, min: 17, lines: 1)
        }
        guard size != .small else { return fit }
        let least: CGFloat = size == .large ? 22 : 19
        // Lo que deja libre el renglón de debajo.
        let room = title.height - (countSize * 1.2).rounded(.up) - 2
        guard fit.lines != [shown] || fit.size < least, 2 * least * 1.1 <= room + 0.5 else { return fit }
        let two = fitted(shown, min: least, lines: 2, height: room)
        // Una palabra larga no se parte: mejor entera en uno que cortada en dos.
        return fit.lines == [shown] && two.lines.last?.hasSuffix("…") == true ? fit : two
    }

    /// En una columna, lo que se lleva el paso de lo que queda bajo la cabeza: lo normal y, si sus textos no caben, como mucho.
    static let usual: CGFloat = 0.5, most: CGFloat = 0.66

    /// Ajusta el bloque de arriba. Solo en Pequeña. `texts`: lo que no puede faltar. Sin botón, el plan está terminado.
    mutating func fitCard(_ texts: CGFloat, buttons: Bool = true) {
        guard size == .small else { return }
        let room = window.height - card.minY - 10
        let needed = texts + 2 * pad + (buttons ? button + 20 : 0)
        card.size.height = min(buttons ? max(needed, room * Self.usual) : needed, room * Self.most).rounded(.up)
        list = CGRect(x: list.minX, y: card.maxY + 10, width: list.width, height: window.height - card.maxY - 10)
    }

    init(width w: CGFloat, height h: CGFloat, gap: CGFloat) {
        let size = StageSize(w)
        window = CGSize(width: w, height: h)
        self.size = size
        switch size {
        case .small:
            let side: CGFloat = 12, low = h <= 575
            let cab: CGFloat = low ? 90 : 108
            let cardTop: CGFloat = low ? 134 : 150
            back = CGRect(x: side, y: 50, width: 96, height: 32)
            head = CGRect(x: w - side - 14 - cab, y: cardTop + 0.14 * cab - 0.94 * cab, width: cab, height: 0.94 * cab)
            title = CGRect(x: side + 6, y: back.maxY + 4, width: max(head.minX - side - 14, 140), height: cardTop - back.maxY - 10)
            let cardHeight = ((h - cardTop - 10) * Self.usual).rounded()
            card = CGRect(x: side, y: cardTop, width: w - 2 * side, height: cardHeight)
            list = CGRect(x: side, y: card.maxY + 10, width: w - 2 * side, height: h - card.maxY - 10)
            pad = low ? 16 : 20
            button = low ? 40 : 46
            buttonFont = 16
            type = .small
            titleSize = 20
        case .medium, .large:
            let large = size == .large, low = h <= (large ? 690 : 575)
            let m = large ? gap + 4 : gap
            let left = ((w - 3 * m) * (large ? 0.46 : 0.52)).rounded()
            let cab: CGFloat = large ? (low ? 170 : 220) : (low ? 120 : 148)
            let cardTop: CGFloat = large ? (low ? 188 : 232) : (low ? 166 : 196)
            back = CGRect(x: m, y: large ? 62 : 56, width: 104, height: large ? 38 : 34)
            head = CGRect(x: m + left - cab - 12, y: cardTop + 0.14 * cab - 0.94 * cab, width: cab, height: 0.94 * cab)
            title = CGRect(x: m + 6, y: back.maxY + 8, width: head.minX - m - 14, height: cardTop - back.maxY - 16)
            card = CGRect(x: m, y: cardTop, width: left, height: h - cardTop - m)
            list = CGRect(x: card.maxX + m, y: large ? 62 : 58, width: w - card.maxX - 2 * m, height: h - (large ? 62 : 58))
            pad = large ? (low ? 30 : 38) : 26
            button = large ? (low ? 54 : 62) : 50
            buttonFont = large ? (low ? 18 : 20) : 17
            type = large ? .large : .medium
            titleSize = large ? 30 : 24
        }
    }
}

/// Los tamaños de letra del paso puesto en grande.
struct PlanType: Equatable {
    var title: CGFloat, titleMin: CGFloat
    var body: CGFloat, bodyMin: CGFloat
    /// La sección y la nota.
    var small: CGFloat
    /// El número del plan terminado y la frase de debajo.
    var figure: CGFloat, done: CGFloat
    static let large = PlanType(title: 56, titleMin: 36, body: 22, bodyMin: 18, small: 17, figure: 200, done: 46)
    static let medium = PlanType(title: 40, titleMin: 26, body: 18, bodyMin: 16, small: 15, figure: 140, done: 32)
    static let small = PlanType(title: 28, titleMin: 22, body: 16, bodyMin: 15, small: 14, figure: 96, done: 24)
}

/// Los textos del paso puesto en grande, con la letra lo más grande que quepa. Antes de encoger se quita la nota.
/// Si ni con la menor caben, el bloque se desplaza.
struct PlanStepFit: Equatable {
    /// `rest`: lo que del título no sale en grande. Va delante de la práctica, en su mismo bloque.
    enum Role: Equatable { case section, title, rest, practice, note, figure }
    struct Piece: Equatable {
        var role: Role
        var fit: TextFit.Result
        /// El aire por encima.
        var above: CGFloat
        var lineHeight: CGFloat
        var height: CGFloat { above + CGFloat(fit.lines.count) * fit.size * lineHeight }
    }
    var pieces: [Piece]
    var height: CGFloat { pieces.reduce(0) { $0 + $1.height } }

    static func weight(_ role: Role, title: Double) -> Double {
        switch role {
        case .title, .figure: title
        case .section: 640
        default: 520
        }
    }

    /// `trims`: en una columna, si aún no cabe, se quitan también el resto del título y la sección.
    static func make(_ texts: [(Role, String)], width: CGFloat, height: CGFloat, type: PlanType, titleWeight: Double, trims: Bool = false) -> PlanStepFit {
        let isDone = texts.contains { $0.0 == .figure }
        func build(_ title: CGFloat, _ body: CGFloat, without: [Role]) -> PlanStepFit {
            var pieces: [Piece] = []
            for (role, text) in texts where !text.isEmpty && !without.contains(role) {
                let size: CGFloat, least: CGFloat, line: CGFloat, most: Int
                switch role {
                case .title: (size, least, line, most) = isDone ? (type.done, type.done, 1.08, 3) : (title, type.titleMin, 1.08, 3)
                case .figure: (size, least, line, most) = (type.figure, 48, 0.9, 1)
                case .rest, .practice: (size, least, line, most) = (body, body, 1.25, 40)
                case .section, .note: (size, least, line, most) = (type.small, type.small, 1.25, 40)
                }
                let weight = weight(role, title: titleWeight), tracking: CGFloat = role == .title || role == .figure ? -0.022 : 0
                func fit(_ t: String) -> TextFit.Result {
                    TextFit.fit(t, size: size, min: least, lines: most, extraLines: most, weight: weight, width: width, tracking: tracking, lineHeight: line)
                }
                // La nota, una frase en cada renglón.
                var found: TextFit.Result
                if role == .note {
                    let sentences = text.components(separatedBy: ". ")
                    found = TextFit.Result(size: size, lines: sentences.enumerated().flatMap { n, s in fit(n < sentences.count - 1 ? s + "." : s).lines })
                } else {
                    found = fit(text)
                }
                let role = role == .rest ? Role.practice : role
                if role == .practice, pieces.last?.role == .practice {
                    pieces[pieces.count - 1].fit.lines += found.lines
                    continue
                }
                let above: CGFloat = pieces.isEmpty ? 0 : role == .title ? 6 : (size * 0.7).rounded()
                pieces.append(Piece(role: role, fit: found, above: above, lineHeight: line))
            }
            return PlanStepFit(pieces: pieces)
        }
        var title = type.title, body = type.body
        var without: [Role] = []
        var best = build(title, body, without: without)
        if best.height > height {
            without = [.note]
            best = build(title, body, without: without)
        }
        while best.height > height, title > type.titleMin || body > type.bodyMin {
            title = max(type.titleMin, title - 2)
            body = max(type.bodyMin, body - 1)
            best = build(title, body, without: without)
        }
        for role in [Role.rest, .section] where trims && best.height > height {
            without.append(role)
            best = build(title, body, without: without)
        }
        return best
    }
}

extension PlanBoard {
    var sections: [Section] { phases.flatMap(\.sections) }
    var rows: [Row] { sections.flatMap(\.rows) }
    func row(_ id: Int) -> Row? { rows.first { $0.id == id } }
    func section(of row: Int) -> Section? { sections.first { $0.rows.contains { $0.id == row } } }
    var nowSection: Int? { now.flatMap { section(of: $0)?.id } }
    func phase(of row: Int) -> Phase? { phases.first { $0.sections.contains { $0.rows.contains { $0.id == row } } } }
    var nowPhase: Int? { now.flatMap { phase(of: $0)?.id } }
}

/// Las frases del plan abierto.
enum PlanText {
    static let back = "Volver"
    static let goHere = "Voy por aquí"
    static let seeNow = "Ver la de ahora"

    static func progress(_ p: PlanBoard) -> String { "\(p.done) de \(p.total) sesiones" }
    static func count(done: Int, of total: Int) -> String { "\(done) de \(total)" }

    /// «Sesión 5», «Sesiones 40 a 59».
    static func range(_ r: PlanBoard.Row) -> String {
        r.sessions > 1 ? "Sesiones \(r.first + 1) a \(r.first + r.sessions)" : "Sesión \(r.first + 1)"
    }

    static func mark(_ p: PlanBoard) -> String? { p.done < p.total ? "Sesión \(p.done + 1) hecha" : nil }

    static func state(_ s: PlanBoard.State) -> String {
        switch s {
        case .done: "hecho"
        case .partial: "a medias"
        case .now: "toca ahora"
        case .later: "pendiente"
        }
    }

    /// Lo que se lee de una fila en VoiceOver.
    static func spoken(_ r: PlanBoard.Row) -> String {
        var parts = [r.title, range(r)]
        if r.sessions > 1 { parts.append("\(r.done) de \(r.sessions) sesiones hechas") }
        parts.append(state(r.state))
        return parts.joined(separator: ", ")
    }

    /// «Semana 1» de «Semana 1: Curvas de nivel».
    static func head(_ title: String) -> String { title.range(of: ": ").map { String(title[..<$0.lowerBound]) } ?? title }
    /// Y lo que va detrás.
    static func theme(_ title: String) -> String {
        guard let cut = title.range(of: ": ") else { return "" }
        let t = String(title[cut.upperBound...])
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    /// «+» y «·» no abren renglón: van pegados a la palabra de delante.
    static func glued(_ s: String) -> String {
        s.replacingOccurrences(of: " + ", with: "\u{00A0}+ ").replacingOccurrences(of: " · ", with: "\u{00A0}· ")
    }

    /// Lo que del título no cabe en el corto. Si el corto no es su principio (sin paréntesis, o recortado), el título entero.
    static func rest(_ r: PlanBoard.Row) -> String {
        guard r.short != r.title else { return "" }
        guard r.title.hasPrefix(r.short) else { return r.title }
        let t = String(r.title.dropFirst(r.short.count).drop { " ·+—|;".contains($0) })
        // Va en su propia frase: la práctica sigue debajo.
        return t.isEmpty ? "" : t.prefix(1).uppercased() + t.dropFirst() + (".…!?".contains(t.last!) ? "" : ".")
    }

    /// «Fase 2 · 72 de 260 sesiones».
    static func subtitle(_ p: PlanBoard) -> String {
        let phase = p.nowPhase.map { head(p.phases[$0].title) } ?? ""
        return (phase.isEmpty ? "" : "\(phase) · ") + progress(p) + (p.isPaused ? ", en pausa" : "")
    }

    /// Las semanas hechas de la fase de ahora, juntas: «Semanas 1 a 3, hechas».
    static func doneGroup(_ sections: [PlanBoard.Section]) -> String {
        let heads = sections.map { head($0.title) }
        func numbers(_ s: String) -> [Int] { s.split { !$0.isNumber }.compactMap { Int($0) } }
        if heads.allSatisfy({ $0.hasPrefix("Semana") }), let a = heads.first.flatMap({ numbers($0).first }), let b = heads.last.flatMap({ numbers($0).last }) {
            return a == b ? "Semana \(a), hecha" : "Semanas \(a) a \(b), hechas"
        }
        return sections.count == 1 ? "Una parte hecha" : "\(sections.count) partes hechas"
    }

    /// La nota de un paso que no es el de ahora.
    static func note(_ r: PlanBoard.Row) -> String {
        var note = range(r)
        if let planned = r.planned { note += r.sessions > 1 ? ", desde el \(planned)" : ", prevista para el \(planned)" }
        note += "."
        if r.state == .done { note += " Ya está hecho." }
        return note
    }

    /// Los textos del bloque grande. `row` nil: el plan está terminado. En una columna no hay notas.
    static func texts(_ p: PlanBoard, row: PlanBoard.Row?, isSmall: Bool = false) -> [(PlanStepFit.Role, String)] {
        guard let row else { return [(.figure, "\(p.total)"), (.title, "Plan terminado.")] }
        let title = p.section(of: row.id)?.title ?? ""
        var section = head(title.isEmpty ? p.phase(of: row.id)?.title ?? "" : title)
        if row.id == p.now && row.sessions > 1 { section += (section.isEmpty ? "Sesión " : " · sesión ") + "\(row.done + 1) de \(row.sessions)" }
        var out: [(PlanStepFit.Role, String)] = [(.section, section), (.title, glued(row.short)), (.rest, glued(rest(row))), (.practice, glued(row.practice))]
        if !isSmall { out.append((.note, row.deliverable.map { "Al acabar: \($0)" } ?? (row.id == p.now ? p.phrase : note(row)))) }
        return out
    }
}
