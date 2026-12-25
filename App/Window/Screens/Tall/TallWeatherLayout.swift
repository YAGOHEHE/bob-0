import CoreGraphics
import Foundation

// La colocación de Tiempo en vertical, sin vistas (`MEDIDAS.md`, apartado 6). Todo en puntos del dibujo (834×1194).

/// El borde de la cabeza: recta que sube, cúpula y recta que baja. Por ahí va el día.
enum DayEdge {
    static let centre: CGFloat = 417
    static let shoulder: CGFloat = 584
    static let halfWidth: CGFloat = 322
    static let rise: CGFloat = 372
    static let foot: CGFloat = 942

    private static let points: [CGPoint] = {
        var out = (0..<60).map { CGPoint(x: centre - halfWidth, y: foot - (foot - shoulder) * CGFloat($0) / 60) }
        out += (0...360).map { i -> CGPoint in
            let t = CGFloat.pi * CGFloat(i) / 360
            return CGPoint(x: centre - halfWidth * cos(t), y: shoulder - rise * sin(t))
        }
        out += (1...60).map { CGPoint(x: centre + halfWidth, y: shoulder + (foot - shoulder) * CGFloat($0) / 60) }
        return out
    }()
    /// El largo recorrido hasta cada punto.
    private static let lengths: [CGFloat] = points.indices.reduce(into: []) { out, i in
        out.append(i == 0 ? 0 : out[i - 1] + hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y))
    }
    private static var length: CGFloat { lengths[lengths.count - 1] }

    /// El punto a esa fracción del largo.
    static func point(_ fraction: Double) -> CGPoint {
        let d = CGFloat(min(max(fraction, 0), 1)) * length
        let i = lengths.firstIndex { $0 >= d - 0.001 } ?? lengths.count - 1
        guard i > 0 else { return points[0] }
        let a = points[i - 1], b = points[i], span = lengths[i] - lengths[i - 1]
        let k = span > 0 ? max(0, min(1, (d - lengths[i - 1]) / span)) : 1
        return CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
    }

    /// La fracción del punto del borde más cercano al dedo.
    static func fraction(near p: CGPoint) -> Double {
        var best = (distance: CGFloat.infinity, index: 0)
        for (i, q) in points.enumerated() {
            let d = (q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y)
            if d < best.distance { best = (d, i) }
        }
        return Double(lengths[best.index] / length)
    }

    /// El trozo entre dos fracciones, como línea.
    static func segment(from: Double, to: Double, steps: Int = 160) -> [CGPoint] {
        (0...steps).map { point(from + (to - from) * Double($0) / Double(steps)) }
    }

    /// La altura de la cúpula en esa vertical. Fuera de la cabeza, nil.
    static func domeTop(at x: CGFloat) -> CGFloat? {
        let dx = (x - centre) / halfWidth
        guard abs(dx) <= 1 else { return nil }
        return shoulder - rise * sqrt(1 - dx * dx)
    }
}

/// Las dos mitades que recorre el borde: el día y la noche pegada a él.
struct DayHalves: Equatable {
    enum Half: Equatable { case day, night }

    var sunrise: Double
    var sunset: Double
    /// De la puesta al amanecer siguiente. Antes de amanecer es la de ayer (empieza en negativo). Nil: no se sabe.
    var night: ClosedRange<Double>?

    private var isNightFirst: Bool { (night?.lowerBound ?? 0) < sunrise - 1 }

    func half(at m: Double) -> Half {
        guard let night, m < sunrise || m > sunset else { return .day }
        return night.contains(m) ? .night : .day
    }

    func span(_ half: Half) -> ClosedRange<Double> {
        switch half {
        case .day: sunrise...max(sunset, sunrise + 1)
        case .night: night ?? sunrise...max(sunset, sunrise + 1)
        }
    }

    /// Hasta dónde se puede llevar el sol o la luna. `now` entra siempre.
    func range(now: Double) -> ClosedRange<Double> {
        min(sunrise, night?.lowerBound ?? sunrise, now)...max(sunset, night?.upperBound ?? sunset, now)
    }

    func fraction(_ m: Double, in half: Half) -> Double {
        let s = span(half)
        return min(max((m - s.lowerBound) / (s.upperBound - s.lowerBound), 0), 1)
    }

    /// El amanecer y la puesta son del día: la noche se queda un minuto por dentro.
    func minute(_ fraction: Double, in half: Half) -> Double {
        let s = span(half)
        let m = s.lowerBound + min(max(fraction, 0), 1) * (s.upperBound - s.lowerBound)
        return half == .night ? min(max(m, s.lowerBound + 1), s.upperBound - 1) : m
    }

    private func neighbour(of half: Half, forward: Bool) -> Half? {
        guard night != nil else { return nil }
        let order: [Half] = isNightFirst ? [.night, .day] : [.day, .night]
        guard let i = order.firstIndex(of: half) else { return nil }
        let j = i + (forward ? 1 : -1)
        return order.indices.contains(j) ? order[j] : nil
    }

    /// Por dónde va el dedo que arrastra.
    struct Grip: Equatable {
        enum Side: Equatable { case left, right }
        var half: Half
        var fraction: Double
        /// El pie por el que se acaba de pasar a la otra mitad, mientras el dedo siga en ese lado: el astro ya está en el otro.
        var crossed: Side?
        /// Se ha pasado por debajo hasta el otro lado: hasta que el dedo no suba, no se vuelve a pasar.
        var isLow = false
    }

    /// Cuánto hay que bajar del final del borde para pasar a la otra mitad.
    static let past: CGFloat = 24

    /// El dedo que arrastra, en el dibujo. Al pasar del pie del borde se cambia de mitad: el astro sale por el otro pie, y el
    /// dedo lo coge yendo hasta allí. Si vuelve a subir por el mismo lado, se vuelve. También se pasa cruzando la cara por abajo.
    func drag(from last: Grip, to p: CGPoint) -> Grip {
        let side: Grip.Side = p.x < DayEdge.centre ? .left : .right
        let fraction = DayEdge.fraction(near: p)
        if let crossed = last.crossed {
            if side == crossed {
                guard p.y < DayEdge.foot else { return last }
                return Grip(half: neighbour(of: last.half, forward: crossed == .left) ?? last.half, fraction: fraction)
            }
            return Grip(half: last.half, fraction: fraction, isLow: p.y > DayEdge.foot)
        }
        let isLow = last.isLow && p.y > DayEdge.foot
        let isAtEnd = side == .right ? last.fraction > 0.75 : last.fraction < 0.25
        if p.y > DayEdge.foot + Self.past, isAtEnd, !isLow {
            let forward = side == .right
            guard let other = neighbour(of: last.half, forward: forward) else { return Grip(half: last.half, fraction: forward ? 1 : 0) }
            return Grip(half: other, fraction: forward ? 0 : 1, crossed: side)
        }
        // De un lado recto al otro, por delante de la cara.
        let forward = last.fraction > 0.75 && fraction < 0.25, back = last.fraction < 0.25 && fraction > 0.75
        guard !isLow, p.y > 700, forward || back else { return Grip(half: last.half, fraction: fraction, isLow: isLow) }
        guard let other = neighbour(of: last.half, forward: forward) else { return Grip(half: last.half, fraction: forward ? 1 : 0) }
        return Grip(half: other, fraction: fraction)
    }

    /// Lo que queda de lluvia en esa mitad desde `m`, en fracciones del borde.
    func rain(_ spells: [ClosedRange<Double>], in half: Half, from m: Double) -> [ClosedRange<Double>] {
        let s = span(half)
        return spells.compactMap { spell in
            let a = max(spell.lowerBound, m, s.lowerBound), b = min(spell.upperBound, s.upperBound)
            return b > a ? fraction(a, in: half)...fraction(b, in: half) : nil
        }
    }

    /// A qué hora empieza la primera lluvia que aún no ha empezado.
    func rainStart(_ spells: [ClosedRange<Double>], in half: Half, after m: Double) -> Double? {
        // Si ya llueve no se anuncia: lo dice la frase.
        guard !spells.contains(where: { $0.lowerBound <= m && m < $0.upperBound }) else { return nil }
        let s = span(half)
        return spells.map(\.lowerBound).filter { $0 > m && $0 >= s.lowerBound && $0 < s.upperBound }.min()
    }
}

extension DayEdge {
    /// Los ojos se corren un poco hacia el sol cuando está a un lado (dibujos 31 y 32).
    static func eyes(lookingAt p: CGPoint) -> CGPoint {
        CGPoint(x: p.x < 150 ? 246 : p.x > 684 ? 262 : 254, y: 316)
    }
}

/// Dónde va cada letrero junto a su punto.
struct DayLabels {
    static let height: CGFloat = 50
    /// Lo que tiene que quedar libre hasta el margen para salir fuera.
    static let outside: CGFloat = 140
    static let gap: CGFloat = 20
    /// Por dentro, con menos de esto no se dice nada.
    static let narrowest: CGFloat = 150

    /// Los márgenes de la ventana y hasta dónde se puede subir y bajar.
    var margins: ClosedRange<CGFloat>
    var heights: ClosedRange<CGFloat>
    /// Lo que no se tapa: las cifras, la frase, los ojos y lo ya puesto.
    var taken: [CGRect]

    struct Spot: Equatable {
        var rect: CGRect
        var isOutside: Bool
    }

    /// `dot`: el punto del borde. `width`: lo que pide el letrero entero. `canLeave`: la lluvia va siempre dentro.
    mutating func place(dot: CGPoint, width: CGFloat, canLeave: Bool = true, others: [CGPoint] = []) -> Spot? {
        let spot = (canLeave ? outsideSpot(dot, width, others) : nil) ?? insideSpot(dot, width, others)
        if let spot { taken.append(spot.rect) }
        return spot
    }

    private func isFree(_ r: CGRect, _ others: [CGPoint]) -> Bool {
        r.minY >= heights.lowerBound && r.maxY <= heights.upperBound
            && !taken.contains { $0.insetBy(dx: -6, dy: -4).intersects(r) }
            && !others.contains { r.insetBy(dx: -12, dy: -12).contains($0) }
    }

    private func outsideSpot(_ dot: CGPoint, _ width: CGFloat, _ others: [CGPoint]) -> Spot? {
        let right = dot.x >= DayEdge.centre
        let need = max(Self.outside, width)
        // Hasta dónde llega la cabeza para que quepa al lado.
        let limit = right ? margins.upperBound - need : margins.lowerBound + need
        var y = dot.y - Self.height / 2
        // Pegado al límite, el letrero pisaría su propio punto: también sube.
        if right ? dot.x > limit - 16 : dot.x < limit + 16 {
            // Sube por la cúpula hasta donde haya sitio, sin alejarse de su punto.
            guard dot.y <= DayEdge.shoulder, let top = DayEdge.domeTop(at: limit), dot.y - top <= 150 else { return nil }
            y = top - Self.height
        }
        let r = CGRect(x: right ? margins.upperBound - width : margins.lowerBound, y: y, width: width, height: Self.height)
        return isFree(r, others) ? Spot(rect: r, isOutside: true) : nil
    }

    private func insideSpot(_ dot: CGPoint, _ width: CGFloat, _ others: [CGPoint]) -> Spot? {
        let right = dot.x >= DayEdge.centre
        let y = min(max(dot.y - Self.height / 2, heights.lowerBound), heights.upperBound - Self.height)
        // En la cúpula, el borde de arriba del letrero es el que primero toca.
        var edge = dot.x
        if y < DayEdge.shoulder {
            let dy = min(1, (DayEdge.shoulder - y) / DayEdge.rise)
            let half = DayEdge.halfWidth * sqrt(1 - dy * dy)
            edge = right ? min(dot.x, DayEdge.centre + half) : max(dot.x, DayEdge.centre - half)
        }
        let anchor = right ? edge - Self.gap : edge + Self.gap
        var w = width
        // Si pisa algo por el lado de dentro, se acorta.
        for block in taken where block.minY < y + Self.height + 4 && block.maxY > y - 4 {
            if right, block.maxX + 6 > anchor - w, block.maxX < anchor { w = anchor - block.maxX - 6 }
            if !right, block.minX - 6 < anchor + w, block.minX > anchor { w = block.minX - 6 - anchor }
        }
        guard w >= min(width, Self.narrowest) else { return nil }
        let r = CGRect(x: right ? anchor - w : anchor, y: y, width: w, height: Self.height)
        return isFree(r, others) ? Spot(rect: r, isOutside: false) : nil
    }
}

enum TallHeadline {
    /// La frase en dos renglones parejos, sin dejar un artículo colgando. Nil: no cabe en dos.
    static func split(_ phrase: String, width: CGFloat, measure: (String) -> CGFloat) -> [String]? {
        // Los espacios de no partir («las 20:00») no cuentan como corte.
        let words = phrase.split(separator: " ").map(String.init)
        if words.count < 2 || measure(phrase) <= width * 0.55 { return measure(phrase) <= width ? [phrase] : nil }
        let weak: Set<String> = ["a", "al", "de", "del", "el", "la", "las", "los", "en", "con", "no", "ya", "y"]
        var best: (cost: CGFloat, lines: [String])?
        for i in 1..<words.count {
            let lines = [words[..<i].joined(separator: " "), words[i...].joined(separator: " ")]
            let widths = lines.map(measure)
            guard widths.allSatisfy({ $0 <= width }) else { continue }
            let cost = widths.max()! + (weak.contains(words[i - 1].lowercased()) ? width : 0)
            if cost < best?.cost ?? .infinity { best = (cost, lines) }
        }
        return best?.lines
    }
}
