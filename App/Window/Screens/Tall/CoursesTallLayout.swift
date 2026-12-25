import CoreGraphics
import Foundation
import NimbusCore

// La colocación de Cursos en vertical (`MEDIDAS.md`, apartado 5), sin vistas. Todo en puntos del dibujo de 834×1194;
// las pantallas lo pasan a la ventana con `TallStage`.

enum CoursesTall {
    /// Común a las tres caras.
    static let blockTop: CGFloat = 36, buttonY: CGFloat = 712, buttonX: CGFloat = 425
    static let button = CGSize(width: 363, height: 88)
    /// Donde acaba el curso que manda y empiezan los que esperan.
    static let foot: CGFloat = 826
    static let waitingY: CGFloat = 836

    static func fraction(done: Int, total: Int) -> CGFloat {
        total > 0 ? CGFloat(min(max(done, 0), total)) / CGFloat(total) : 0
    }

    // MARK: Bob-0 que sube

    /// La cima de Bob-0. Terminado, llena la pantalla.
    static func crest(_ f: CGFloat, isLight: Bool = false) -> CGFloat {
        f >= 1 ? (isLight ? -190 : -70) : (752 - 324.6 * f).rounded()
    }

    /// El centro del cuerpo y la esquina del primer ojo. Entre 1 y 14 de 32 se corre a la derecha; después, quieto.
    static func body(_ f: CGFloat) -> (cx: CGFloat, eyes: CGPoint, eye: CGFloat) {
        if f >= 1 { return (370, CGPoint(x: 40, y: 618), 168) }
        let k = min(1, max(0, (f - 1.0 / 32) / (0.4375 - 1.0 / 32)))
        let y = k == 0 ? crest(f) + 20 : 760 + (658 - 760) * k
        return ((262 + 108 * k).rounded(), CGPoint(x: 56, y: y.rounded()), 146)
    }

    /// A dónde mira. Recién empezado asoma poco y mira a lo escrito; después, al botón.
    static func gaze(_ f: CGFloat) -> CGVector {
        f >= 1 ? CGVector(dx: 0.1, dy: -0.3) : f < 0.05 ? CGVector(dx: 0.5, dy: -0.6) : CGVector(dx: 0.6, dy: 0.35)
    }

    /// La línea de base del número enorme.
    static func numberBase(_ f: CGFloat) -> CGFloat { max(575, min(crest(f) - 35, 680)) }

    // MARK: La pila

    static let full: CGFloat = 188
    static let pileHead: CGFloat = 452
    /// La cima del agua. Terminado, por encima del bloque.
    static func level(_ f: CGFloat) -> CGFloat { f >= 1 ? blockTop - 20 : (foot - f * (foot - full)).rounded() }

    struct PileBob: Equatable {
        var x: CGFloat, y: CGFloat
        /// Con el agua por los ojos se le ve entero, por delante de ella.
        var dives: Bool
    }

    static func pileBob(level: CGFloat) -> PileBob {
        var y = max(184, level - 0.66 * pileHead)
        // Con poca agua se sienta en el botón.
        if level > 620 { y = min(y, buttonY + 3 - 0.94 * pileHead) }
        return PileBob(x: 790 - pileHead, y: y, dives: level < 478)
    }

    /// La frase de cuatro renglones: encima del agua; si no cabe, dentro.
    static func pilePhraseY(level: CGFloat) -> CGFloat { level > 356 ? max(186, min(level - 34, 514) - 168) : level + 34 }
    static func pileUndoY(level: CGFloat) -> CGFloat { level > 356 ? max(196, min(level - 34, 514) - 116) : level + 40 }

    /// Dónde van el nombre y la frase de un curso que espera (en su franja de `height`) para que el agua no los corte.
    static func split(level: CGFloat, height: CGFloat) -> (name: CGFloat, note: CGFloat?) {
        if level >= 97 { return (15, 65) }
        if level >= 62 { return (12, level + 9 + 33 <= height ? level + 9 : nil) }
        if level <= height - 91 { return (level + 7, level + 57) }
        return (level + 7, nil)
    }

    // MARK: Los que esperan

    struct Waiting: Equatable {
        var rects: [CGRect]
        /// Con más de cuatro, lo que mide todo y se desliza.
        var contentHeight: CGFloat
        var scrolls: Bool
    }

    /// Uno o dos: `stacked` los pone uno sobre otro (pila y camino); si no, lado a lado (Bob-0).
    /// De tres en adelante, dos por dos; con más de cuatro, filas de 96.
    static func waiting(count: Int, width: CGFloat, height: CGFloat, gap: CGFloat = 16, stacked: Bool) -> Waiting {
        let half = (width - gap) / 2
        var rects: [CGRect] = []
        if count <= 0 { return Waiting(rects: [], contentHeight: 0, scrolls: false) }
        if count == 1 {
            rects = [CGRect(x: 0, y: 0, width: width, height: height)]
        } else if count == 2, stacked {
            let each = (height - gap) / 2
            rects = (0..<2).map { CGRect(x: 0, y: CGFloat($0) * (each + gap), width: width, height: each) }
        } else if count == 2 {
            rects = (0..<2).map { CGRect(x: CGFloat($0) * (half + gap), y: 0, width: half, height: height) }
        } else {
            let each = count <= 4 ? (height - gap) / 2 : 96
            rects = (0..<count).map { CGRect(x: CGFloat($0 % 2) * (half + gap), y: CGFloat($0 / 2) * (each + gap), width: half, height: each) }
        }
        let content = rects.map(\.maxY).max() ?? 0
        return Waiting(rects: rects, contentHeight: content, scrolls: content > height + 0.5)
    }

    /// El que manda y los demás. Manda el mismo que en las otras tallas; los demás van siempre en el orden de Ajustes.
    static func order(_ courses: [CourseCard], front: UUID?) -> (big: CourseCard?, others: [CourseCard]) {
        let big = CoursesLayout.order(courses, front: front).big
        return (big, courses.filter { $0.id != big?.id })
    }

    /// El color de cada curso, el mismo toda la vida: terminar el que tiene fecha no cambia el de los demás delante de la persona.
    /// El primero con fecha, `paper`; los empezados, por turno; los demás, `veil`.
    static func tones(_ courses: [Course]) -> [UUID: Tone] {
        let cycle: [Tone] = [.orange, .yellow, .mint]
        let dated = courses.first { $0.suggestedDate != nil && !$0.isPaused && $0.partOf == nil }
        var tones: [UUID: Tone] = [:], turn = 0
        for course in courses where course.id != dated?.id {
            tones[course.id] = course.doneLessons > 0 ? cycle[turn % cycle.count] : .veil
            if course.doneLessons > 0 { turn += 1 }
        }
        if let dated { tones[dated.id] = .paper }
        return tones
    }

    /// El color de un curso que espera: sin empezar o ya dentro de un plan, apagado; el rosa es solo de quien espera
    /// respuesta y el papel, del que manda.
    static func waitingTone(_ c: CourseCard) -> Tone {
        if c.partOf != nil || c.done == 0 { return .veil }
        switch c.tone {
        case .paper: return .mint
        case .pink: return .cream
        default: return c.tone
        }
    }

    // MARK: Lo escrito

    enum PhraseShape { case four, three, two }

    /// «Con tres a la semana llegas al 2 de marzo.», partida como en el dibujo. Nil: otra frase, que parte sola.
    static func paceLines(_ phrase: String, _ shape: PhraseShape) -> [String]? {
        guard phrase.hasPrefix("Con "), let week = phrase.range(of: " a la semana llegas al ") else { return nil }
        let first = String(phrase[..<week.lowerBound]), date = String(phrase[week.upperBound...])
        switch shape {
        case .four: return [first, "a la semana", "llegas al", date]
        case .three: return [first, "a la semana llegas", "al " + date]
        case .two: return [first + " a la semana", "llegas al " + date]
        }
    }

    /// La nota de la tarjeta estrecha: sin «Sin fecha.», que ya se ve.
    static func shortNote(_ phrase: String) -> String {
        phrase.hasPrefix("Sin fecha. ") ? String(phrase.dropFirst("Sin fecha. ".count)) : phrase
    }

    // MARK: Las piedras de un curso

    /// Cuántas piedras y cuántas hechas. Un plan largo, una por semana; un curso con más de 52 lecciones, por grupos iguales.
    static func stones(done: Int, total: Int, weeks: (done: Int, total: Int)?) -> (done: Int, total: Int) {
        if let weeks, total > 40, weeks.total > 1, weeks.total <= 52 { return weeks }
        guard total > 52 else { return (min(max(done, 0), total), total) }
        let group = (total + 51) / 52, stones = (total + group - 1) / group
        return (done >= total ? stones : min(stones - 1, max(0, done) / group), stones)
    }

    /// Las semanas de un plan y cuántas están hechas enteras.
    static func weeks(steps: [StudyStep], done: Int) -> (done: Int, total: Int) {
        var total = 0, finished = 0, sessions = 0
        for (i, step) in steps.enumerated() {
            sessions += max(1, step.sessions)
            let isLast = i == steps.count - 1 || steps[i + 1].section != step.section || steps[i + 1].phase != step.phase
            if isLast {
                total += 1
                if done >= sessions { finished += 1 }
            }
        }
        return (finished, total)
    }
}

/// El camino: filas unidas por medias vueltas. El trazado de `cursos-gen.py`.
struct CoursePath: Equatable {
    var rows: Int
    /// El diámetro de las piedras.
    var stone: CGFloat
    var rowGap: CGFloat
    private var radius: CGFloat, a: CGFloat, b: CGFloat, y0: CGFloat
    var straight: CGFloat { b - a }
    var length: CGFloat { CGFloat(rows) * straight + CGFloat(rows - 1) * .pi * radius }

    static let box = CGRect(x: 419, y: 216, width: 375, height: 439)

    init(rows: Int, stone: CGFloat, box: CGRect = CoursePath.box, lift: CGFloat = 190) {
        self.rows = rows
        self.stone = stone
        rowGap = min(lift, (box.height - stone) / CGFloat(rows - 1))
        radius = rowGap / 2
        a = box.minX + stone / 2 + radius
        b = box.maxX - stone / 2 - radius
        y0 = box.midY - rowGap * CGFloat(rows - 1) / 2
    }

    /// El punto a `s` de largo desde el principio, que está arriba a la derecha.
    func point(_ s: CGFloat) -> CGPoint {
        var s = max(0, min(length, s)), k = 0
        while true {
            let odd = k % 2 == 1, y = y0 + CGFloat(k) * rowGap
            if s <= straight + 1e-9 { return CGPoint(x: odd ? a + s : b - s, y: y) }
            s -= straight
            if k == rows - 1 { return CGPoint(x: odd ? b : a, y: y) }
            if s <= .pi * radius {
                let t = s / radius
                return CGPoint(x: odd ? b + radius * sin(t) : a - radius * sin(t), y: y + radius * (1 - cos(t)))
            }
            s -= .pi * radius
            k += 1
        }
    }

    /// El ancho de la cabeza que cabe entre dos filas.
    var headWidth: CGFloat { min(188, (rowGap + 0.1 * stone) / 0.47) }

    /// Cuántas filas (de 2 a 6) y qué piedra: la más grande que deja aire; a igualdad, menos filas.
    static func fitting(_ total: Int) -> CoursePath {
        var best: CoursePath?
        for rows in 2...6 {
            for d in stride(from: 56, through: 20, by: -1) {
                let path = CoursePath(rows: rows, stone: CGFloat(d))
                guard path.straight >= 60 else { continue }
                let step = (path.length - 1.08 * path.headWidth - 0.36 * CGFloat(d)) / CGFloat(max(1, total - 3))
                guard CGFloat(d) <= 0.79 * step, CGFloat(d) <= path.rowGap - 26 else { continue }
                if best.map({ CGFloat(d) > $0.stone }) ?? true { best = path }
                break
            }
        }
        return best ?? CoursePath(rows: 6, stone: 20)
    }

    struct Placement: Equatable {
        var done: [CGPoint]
        /// El centro de la cabeza: la lección que toca no lleva piedra.
        var head: CGPoint
        var left: [CGPoint]
        var step: CGFloat
    }

    /// Las hechas, a paso igual desde el principio; las que faltan, a ese paso desde la meta hacia atrás, y la cabeza en
    /// medio. El paso es el mayor con el que no tapa el centro de ninguna.
    func place(done n: Int, of total: Int, headX: ClosedRange<CGFloat> = 398...802) -> Placement {
        let w = headWidth, h = 0.94 * w, length = length
        let n = max(0, min(n, total)), made = min(n, total - 1), rest = max(0, total - 1 - n)
        func spot(_ s: CGFloat) -> CGPoint {
            let p = point(s)
            return CGPoint(x: max(headX.lowerBound + w / 2, min(headX.upperBound - w / 2, p.x)), y: p.y)
        }
        func isFree(_ p: CGPoint, _ c: CGPoint) -> Bool { hypot((p.x - c.x) / (w / 2), (p.y - c.y) / (h / 2)) >= 0.93 }
        var step = length / CGFloat(max(1, total - 1))
        while step > 8 {
            let before = (0..<max(0, made)).map { point(CGFloat($0) * step) }
            let after = (0..<rest).map { point(length - CGFloat($0) * step) }.reversed()
            let first = made > 0 ? CGFloat(made - 1) * step : 0
            let last = rest > 0 ? length - CGFloat(rest - 1) * step : length
            if last >= first {
                let middle = n == 0 ? 0 : rest <= 0 ? length : (first + last) / 2
                let reach = 0 < n && n < total - 1 ? Int((last - first) / 2) + 1 : 1
                for k in stride(from: 0, to: reach, by: 2) {
                    for s in [middle - CGFloat(k), middle + CGFloat(k)] {
                        let head = spot(s)
                        if before.allSatisfy({ isFree($0, head) }), after.allSatisfy({ isFree($0, head) }) {
                            return Placement(done: before, head: head, left: Array(after), step: step)
                        }
                    }
                }
            }
            step -= 0.5
        }
        return Placement(done: [], head: spot(length / 2), left: [], step: step)
    }
}

/// Las semanas de un plan como piedras: el mismo camino, en cuatro filas y al revés (empieza arriba a la izquierda).
enum PlanStones {
    static let box = CGRect(x: 58, y: 872, width: 718, height: 188)

    static func points(_ count: Int) -> (stone: CGFloat, points: [CGPoint]) {
        guard count > 1 else { return (36, count == 1 ? [CGPoint(x: 76, y: 966)] : []) }
        let rows = max(2, min(4, (count + 12) / 13))
        var stone: CGFloat = 36
        var path = CoursePath(rows: rows, stone: stone, box: box)
        // Con muchísimas semanas, las piedras encogen.
        while stone > 12, path.length / CGFloat(count - 1) < stone * 1.25 {
            stone -= 1
            path = CoursePath(rows: rows, stone: stone, box: box)
        }
        return (stone, (0..<count).map { i in
            let p = path.point(path.length * CGFloat(i) / CGFloat(count - 1))
            return CGPoint(x: 834 - p.x, y: p.y)
        })
    }
}
