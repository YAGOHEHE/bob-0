import CoreGraphics
import Foundation
import NimbusCore

/// Dónde va cada cosa en Cursos. Las medidas son las de `cursos.css`.
struct CoursesLayout: Equatable {
    /// Cuántos cursos hay cambia el reparto: con más de tres, los que esperan van en una lista que se desplaza.
    enum Arrangement: Equatable {
        case none, one, two, three, many
        init(_ count: Int) { self = count <= 0 ? .none : count == 1 ? .one : count == 2 ? .two : count == 3 ? .three : .many }
    }

    /// El curso que manda.
    struct Big: Equatable {
        var pad: CGFloat
        /// Diámetro de los puntos del hilo y aire por encima y por debajo.
        var dot: CGFloat, above: CGFloat, below: CGFloat
        /// Tope del número, por alto y en absoluto, y lo que mide «de 32» en veces el número.
        var tall: CGFloat, top: CGFloat, ratio: CGFloat
        var columnGap: CGFloat
        var phrase: CGFloat, phraseLine: CGFloat
        var button: CGFloat, buttonFont: CGFloat, buttonPadding: CGFloat
        var title: CGFloat
    }

    /// Los que esperan.
    struct Small: Equatable {
        var padX: CGFloat, padY: CGFloat
        var title: CGFloat, count: CGFloat
        /// El número grande de la tarjeta alta.
        var figure: CGFloat
        var dot: CGFloat
    }

    var window: CGSize
    var size: StageSize
    var isLow: Bool
    var arrangement: Arrangement
    var big: CGRect
    var head: CGRect
    /// En Pequeña el nombre sale del bloque y queda al lado de la cabeza.
    var outsideTitle: CGRect?
    var second: CGRect?
    var third: CGRect?
    /// Llega hasta el borde de la ventana: lo que sigue se asoma por abajo.
    var list: CGRect?
    /// No caben todos los que esperan.
    var listOverflows = false
    /// El sitio de la propuesta de curso cuando hay cursos. Nil si no la hay o va la primera de la lista.
    var proposal: CGRect?
    /// Lo que ocupa dentro de la lista.
    var proposalHeight: CGFloat = 0
    var rowHeight: CGFloat
    var rowGap: CGFloat
    var rowRadius: CGFloat
    var bigMetrics: Big
    var secondMetrics: Small
    var thirdMetrics: Small

    /// `asks`: con propuesta de curso, lo que mide su tarjeta en Pequeña. Nil: no la hay.
    init(width w: CGFloat, height h: CGFloat, gap: CGFloat, count: Int, asks: CGFloat? = nil) {
        let size = StageSize(w)
        let isLow = h <= (size == .large ? 690 : 575)
        // La propuesta cuenta como uno más de los que esperan. En Pequeña, con alguno ya esperando, no hay sitios fijos para dos.
        let joins = asks != nil && count > 0
        let arrangement: Arrangement = !joins ? Arrangement(count) : size == .small && count > 1 ? .many : Arrangement(count + 1)
        window = CGSize(width: w, height: h)
        self.size = size
        self.isLow = isLow
        self.arrangement = arrangement

        switch size {
        case .small:
            let m: CGFloat = 10, side: CGFloat = 12, top: CGFloat = 56
            let cabeza = isLow ? 0.144 * h : min(0.152 * h, 100)
            let cab = cabeza * 1.485
            let dos: CGFloat = isLow ? 58 : 66, tres: CGFloat = isLow ? 46 : 54
            let inner = w - 2 * side
            let thirdRect = CGRect(x: side, y: h - side - tres, width: inner, height: tres)
            let secondRect = CGRect(x: side, y: thirdRect.minY - m - dos, width: inner, height: dos)
            let asks = asks ?? 0
            proposalHeight = asks
            let bigTop = top + cabeza + m
            // Con propuesta, la lista la enseña entera y deja asomar lo siguiente: menos si el que manda se quedara muy bajo.
            // De lo siguiente asoman 12 puntos como poco, tras los 8 de separación.
            let listTop = joins ? h - asks - min(32, max(h - asks - 0.74 * h, 8 + 12)) : secondRect.minY
            let rows = CGRect(x: side, y: listTop, width: inner, height: h - listTop)
            // Con dos, el que espera se queda abajo del todo y el que manda crece.
            let alone = joins ? asks : dos
            let lone = CGRect(x: side, y: h - side - alone, width: inner, height: alone)
            let bottom = arrangement == .none || arrangement == .one ? h - side : arrangement == .two ? lone.minY - m : rows.minY - m
            big = CGRect(x: side, y: bigTop, width: inner, height: max(bottom - bigTop, 0))
            head = CGRect(x: w - side - 14 - cab, y: top + cabeza + 0.27 * cab - 0.94 * cab, width: cab, height: 0.94 * cab)
            let x = side + 14, titleBottom = bigTop - (isLow ? 10 : 14)
            outsideTitle = CGRect(x: x, y: 48, width: max(min(max(205, inner - 2 * 18 - 160), head.minX - x - 6), 140), height: max(titleBottom - 48, 0))
            second = arrangement == .three ? secondRect : arrangement == .two ? lone : nil
            third = arrangement == .three ? thirdRect : nil
            list = arrangement == .many ? rows : nil
            if joins && arrangement == .two { proposal = lone; second = nil }
            rowGap = 8
            (rowHeight, listOverflows) = Self.rows(count - 1, height: 52, least: 42, gap: 8, room: rows.height - (joins ? asks + 8 : 0), margin: side)
            rowRadius = isLow ? 23 : 26
            // Lo que dejan libre los que faltan lo gana el número.
            let spare = bottom - secondRect.minY + m
            bigMetrics = Big(pad: isLow ? 16 : 18, dot: isLow ? 22 : 26, above: 0.72, below: 0.62, tall: (h - (isLow ? 344 : 384) - cabeza + spare) * 1.36, top: 244, ratio: 0.17,
                             columnGap: 14, phrase: 16, phraseLine: 20, button: 50, buttonFont: 17, buttonPadding: 20, title: isLow ? 33 : 36)
            secondMetrics = Small(padX: 22, padY: isLow ? 10 : 14, title: 18, count: 16, figure: 48, dot: 14)
            thirdMetrics = Small(padX: 22, padY: 0, title: 17, count: 16, figure: 16, dot: 14)

        case .medium, .large:
            let large = size == .large
            let m = large ? gap + 4 : gap
            let top: CGFloat = large ? 62 : isLow ? 56 : 60
            var dos: CGFloat = large ? min(0.33 * h, 262) : isLow ? 164 : 174
            var tres: CGFloat = large ? min(0.15 * h, 118) : isLow ? 82 : 80
            if large && isLow { dos = 190; tres = 92 }
            let inner = w - 3 * m
            let left = inner * (large ? 1.4 / 2.4 : 420.0 / 718)
            let right = inner - left
            let x = 2 * m + left
            big = CGRect(x: m, y: top, width: left, height: h - top - m)
            let thirdRect = CGRect(x: x, y: h - m - tres, width: right, height: tres)
            let secondRect = CGRect(x: x, y: thirdRect.minY - m - dos, width: right, height: dos)
            var cab = max(min(min(large ? 0.36 * w : 0.376 * w, large ? .greatestFiniteMagnitude : 286), (h - top - 3 * m - dos - tres) * 1.5), 80)
            var headBottom = secondRect.minY - m + 0.27 * cab
            var headTop = headBottom - 0.94 * cab
            rowHeight = large ? (isLow ? 92 : 104) : 80
            rowGap = m
            rowRadius = 30
            second = nil
            third = nil
            list = nil
            proposalHeight = large ? 210 : 176
            switch arrangement {
            case .none, .one:
                // Sin nadie debajo, la cabeza baja, como en Hoy.
                cab = large ? min(0.38 * w, 0.62 * h) : min(0.39 * w, 310)
                cab = min(cab, right + 2 * m)
                headBottom = h - m - (large ? 66 : 58) - m + (large ? 0.14 : 0.17) * cab
                headTop = headBottom - 0.94 * cab
            case .two:
                second = CGRect(x: x, y: secondRect.minY, width: right, height: dos + m + tres)
            case .three:
                second = secondRect
                third = thirdRect
            case .many:
                cab = min(cab, large ? 270 : 200)
                headTop = top - 2
                headBottom = headTop + 0.94 * cab
                let listTop = headBottom - 0.27 * cab
                let rows = CGRect(x: x, y: listTop, width: right, height: h - listTop)
                list = rows
                (rowHeight, listOverflows) = Self.rows(count - 1, height: rowHeight, least: 78, gap: rowGap, room: rows.height - (joins ? proposalHeight + rowGap : 0), margin: m)
            }
            if joins && arrangement != .many { proposal = second; second = nil }
            head = CGRect(x: x + (right - cab) / 2, y: headTop, width: cab, height: 0.94 * cab)
            outsideTitle = nil
            let narrow = !large && w < 740
            if large {
                bigMetrics = Big(pad: isLow ? 30 : 40, dot: isLow ? 38 : 44, above: 0.78, below: 0.72, tall: (h - (isLow ? 366 : 454) - gap) * 1.36, top: 330, ratio: 0.105,
                                 columnGap: 30, phrase: isLow ? 18 : 21, phraseLine: isLow ? 23 : 28, button: isLow ? 58 : 66, buttonFont: isLow ? 19 : 22,
                                 buttonPadding: isLow ? 28 : 36, title: isLow ? 52 : 66)
                secondMetrics = isLow ? Small(padX: 28, padY: 22, title: 27, count: 18, figure: 52, dot: 16) : Small(padX: 34, padY: 32, title: 35, count: 22, figure: 70, dot: 20)
                thirdMetrics = isLow ? Small(padX: 28, padY: 20, title: 21, count: 18, figure: 18, dot: 16) : Small(padX: 34, padY: 26, title: 25, count: 20, figure: 20, dot: 20)
            } else {
                bigMetrics = Big(pad: 28, dot: 34, above: 0.78, below: 0.72, tall: (h - 338 - gap) * 1.36, top: 244, ratio: 0.105,
                                 columnGap: narrow ? 12 : 18, phrase: narrow ? 16 : 17, phraseLine: narrow ? 21 : 22, button: narrow ? 50 : 58,
                                 buttonFont: narrow ? 17 : 19, buttonPadding: narrow ? 20 : 28, title: 46)
                secondMetrics = Small(padX: 24, padY: isLow ? 18 : 20, title: min(24, 0.033 * w), count: 17, figure: 48, dot: 14)
                thirdMetrics = Small(padX: 24, padY: 16, title: 19, count: 17, figure: 17, dot: 14)
            }
        }
    }

    /// El fundido del pie de la lista sin desplazar. Con la propuesta, deja sin fundir 12 puntos de la tarjeta siguiente.
    func footFade(_ full: CGFloat) -> CGFloat {
        guard let list, proposalHeight > 0 else { return full }
        return min(full, max(list.height - proposalHeight - rowGap - 12, 0))
    }

    /// El alto de cada fila, con `least` para que quepa un nombre en dos renglones. Si no caben todas se retoca para que la última que se ve salga a medias: así se sabe que hay más.
    static func rows(_ count: Int, height: CGFloat, least: CGFloat, gap: CGFloat, room: CGFloat, margin: CGFloat) -> (height: CGFloat, overflows: Bool) {
        if CGFloat(count) * (height + gap) - gap <= room - margin { return (height, false) }
        var best: CGFloat?
        for whole in 1..<max(count, 2) {
            let k = CGFloat(whole)
            let candidate = (room - k * gap) / (k + 0.55)
            if candidate >= least, abs(candidate - height) < abs((best ?? .infinity) - height) { best = candidate }
        }
        return (best ?? height, true)
    }

    /// Un nombre en un renglón encoge un poco si con eso cabe entero. Si ni así, se queda como está y se corta.
    static func nameSize(_ size: CGFloat, natural: CGFloat, room: CGFloat, least: CGFloat) -> CGFloat {
        natural <= room || natural * least > room ? size : size * room / natural
    }

    /// El que manda y los demás, en el orden de Ajustes. Manda el elegido; si no, el que tiene fecha (`paper`),
    /// y si no, el primero que se pueda seguir.
    static func order(_ courses: [CourseCard], front: UUID?) -> (big: CourseCard?, others: [CourseCard]) {
        let big = courses.first { $0.id == front }
            ?? courses.first { $0.tone == .paper }
            // Lo que ya va dentro de un plan no se pone delante por su cuenta.
            ?? courses.first { !$0.isPaused && !$0.isFinished && $0.total > 0 && $0.partOf == nil }
            ?? courses.first
        var others = courses.filter { $0.id != big?.id }
        // De dos que esperan, el del nombre largo va al sitio mayor, que tiene dos renglones.
        if others.count == 2, others[1].name.count > 18, others[1].name.count > others[0].name.count { others.swapAt(0, 1) }
        return (big, others)
    }
}

/// Los dos botones de la tarjeta grande de un plan: en un renglón si caben, aunque sea con la letra algo menor.
struct PlanButtons: Equatable {
    var rows: Int
    var height: CGFloat, fontSize: CGFloat, padding: CGFloat

    init(mark: String?, metrics m: CoursesLayout.Big, width: CGFloat) {
        rows = 1
        height = m.button; fontSize = m.buttonFont; padding = m.buttonPadding
        guard let mark else { return }
        func fits() -> Bool {
            [mark, CourseText.seePlan].reduce(8) { $0 + PillButtonStyle.width($1, height: height, fontSize: fontSize, padding: padding) } <= width
        }
        if fits() { return }
        fontSize = max(15, m.buttonFont - 2); padding = 16
        if fits() { return }
        rows = 2
        height = min(m.button, 44)
    }
}

/// Las frases de Cursos que no vienen en la tarjeta.
enum CourseText {
    static let addLessons = "Poner las lecciones"
    /// Lo que asoma el hilo de un curso que espera: en un renglón es tan corto que lo hecho quedaría bajo la primera bola.
    static let waitingLead: CGFloat = 5

    static func name(_ c: CourseCard) -> String { c.name.trimmingCharacters(in: .whitespaces).isEmpty ? "Curso sin nombre" : c.name }

    /// Lo que se lee a la derecha de un curso que espera.
    static func count(_ c: CourseCard) -> String {
        if c.total == 0 { return "Sin lecciones" }
        if c.isFinished { return "Terminado" }
        let count = "\(c.done) de \(c.total)"
        return c.isPaused ? "En pausa, \(count)" : count
    }

    /// Dos frases que ya ocupan dos renglones, cada una en el suyo: «Sin fecha. / Quedan 12 h 40 min.».
    static func bySentence(_ text: String, _ fit: TextFit.Result, weight: Double, width: CGFloat) -> TextFit.Result {
        guard fit.lines.count == 2, let end = text.range(of: ". ") else { return fit }
        let lines = [String(text[..<end.lowerBound]) + ".", String(text[end.upperBound...])]
        let font = AppFont.ctFont(fit.size, weight)
        return lines.allSatisfy { TextFit.width($0, font: font) <= width } ? TextFit.Result(size: fit.size, lines: lines) : fit
    }

    /// Debajo del número de la tarjeta alta.
    static func note(_ c: CourseCard) -> String? { c.total > 0 && c.isPaused && !c.isFinished ? "en pausa" : nil }

    static func spoken(_ c: CourseCard) -> String {
        if c.total == 0 { return "\(name(c)), sin lecciones" }
        let state = c.isFinished ? ", terminado" : c.isPaused ? ", en pausa" : ""
        let inside = c.partOf.map { ", dentro de \($0)" } ?? ""
        return "\(name(c)), \(progress(c))\(state)\(inside)"
    }

    static func progress(_ c: CourseCard) -> String {
        if c.total == 0 { return c.isPlan ? "Sin sesiones" : "Sin lecciones" }
        return "\(c.done) de \(c.total) \(c.isPlan ? "sesiones" : "lecciones") hechas"
    }

    static func canMark(_ c: CourseCard) -> Bool { c.done < c.total }
    static func button(_ c: CourseCard) -> String { "\(c.isPlan ? "Sesión" : "Lección") \(c.done + 1) hecha" }
    static let seePlan = "Ver el plan"
    static let inside = "Dentro del plan"
}
