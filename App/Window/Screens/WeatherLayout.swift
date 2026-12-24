import CoreGraphics
import NimbusWeather
import SwiftUI

/// Las medidas de la pantalla del tiempo, las de `tiempo.js` y `tiempo.css`. En puntos de la ventana entera.
struct WeatherLayout: Equatable {
    var width, height: CGFloat
    var size: StageSize
    /// Margen de la ventana.
    var air: CGFloat
    /// La lámina de los días.
    var sheet: CGRect
    var sheetRadius: CGFloat
    var placeTop: CGFloat
    var placeLeft: CGFloat
    /// El horizonte del arco: el borde de arriba de la lámina.
    var horizon: CGFloat
    var crown: CGFloat
    var head: CGRect

    /// El arco del día va de `x0` a `x1`; el de la noche, de `x1` a `x2`.
    var x0, x1, x2: CGFloat
    /// El sol sale, se pone, y hasta dónde llega el tramo. En minutos.
    var sunrise, sunset, first, last: Double
    /// Antes de que salga, lo que falta de noche va en un tramo propio a la izquierda.
    var dawnX: CGFloat

    var centre: CGFloat { (dayStartX + x1) / 2 }
    private var dayStartX: CGFloat { first < sunrise - 5 ? dawnX : x0 }
    var radius: CGFloat { (x1 - dayStartX) / 2 }
    var rise: CGFloat { horizon - crown }

    init(width w: CGFloat, height h: CGFloat, gap: CGFloat, themeRadius: CGFloat, shift: CGFloat = 0,
         sunrise: Int, sunset: Int, first: Int, last: Int) {
        width = w; height = h
        size = StageSize(w)
        let inset: CGFloat
        switch size {
        case .small:
            inset = 12
            sheet = CGRect(x: inset, y: h - inset - 100, width: w - 2 * inset, height: 100)
            sheetRadius = min(themeRadius, 36)
            placeTop = shift > 0 ? 54 + shift - 6 : 54
            placeLeft = 12
            crown = 124 + shift
        case .medium:
            inset = gap
            sheet = CGRect(x: inset, y: h - inset - 104, width: w - 2 * inset, height: 104)
            sheetRadius = themeRadius
            placeTop = 58 + shift
            placeLeft = gap
            crown = min(136, max(100, h * 0.17)) + shift
        case .large:
            inset = gap + 4
            sheet = CGRect(x: inset, y: h - inset - 132, width: w - 2 * inset, height: 132)
            sheetRadius = themeRadius
            placeTop = 64 + shift
            placeLeft = gap + 4
            crown = min(136, max(100, h * 0.17)) + shift
        }
        air = gap
        horizon = sheet.minY
        x0 = size == .small ? 14 : size == .large ? w * 0.045 : w * 0.034
        x1 = w * (size == .small ? 0.8 : 0.79)
        x2 = w - (size == .small ? 30 : 48)
        dawnX = x0 + w * 0.14
        self.sunrise = Double(sunrise); self.sunset = Double(sunset); self.first = Double(first); self.last = Double(last)

        let cab: CGFloat = switch size {
        case .small: min(w * 0.37, h * 0.26)
        case .medium: min(w * 0.305, h * 0.385)
        case .large: min(w * 0.27, h * 0.425)
        }
        let right: CGFloat = size == .small ? 8 : size == .large ? 40 : 26
        head = CGRect(x: w - right - cab, y: horizon - 0.675 * cab, width: cab, height: 0.94 * cab)
    }

    // MARK: El arco

    static func curve(_ u: CGFloat) -> CGFloat { pow(max(0, 1 - pow(abs(u), 2.1)), 0.57) }

    /// Dónde está el sol (o la luna, que empieza el arco siguiente) a cada minuto.
    func point(_ m: Double) -> CGPoint {
        if m < sunrise && first < sunrise - 5 {
            let k = CGFloat(min(1, max(0, (m - first) / (sunrise - first))))
            // La cola de la noche anterior, que baja hasta donde sale.
            return CGPoint(x: x0 + (dawnX - x0) * k, y: horizon - rise * 0.22 * Self.curve(k))
        }
        if m <= sunset {
            let middle = (sunrise + sunset) / 2
            let u = CGFloat((m - middle) / (sunset - middle))
            return CGPoint(x: centre + u * radius, y: horizon - rise * Self.curve(u))
        }
        let x = x1 + (x2 - x1) * CGFloat(last > sunset ? (m - sunset) / (last - sunset) : 0)
        return CGPoint(x: x, y: horizon - rise * Self.curve((x - x1 - radius) / max(radius, 1)))
    }

    func minute(x: CGFloat) -> Double {
        let m: Double
        if x < dayStartX && first < sunrise - 5 {
            m = first + Double((x - x0) / (dawnX - x0)) * (sunrise - first)
        } else if x <= x1 {
            let middle = (sunrise + sunset) / 2
            m = middle + Double((x - centre) / radius) * (sunset - middle)
        } else {
            m = sunset + Double((x - x1) / (x2 - x1)) * (last - sunset)
        }
        return min(max(m, first), last)
    }

    /// El arco del día y el de la noche, como líneas.
    func arcs() -> (day: [CGPoint], night: [CGPoint]) {
        let start = first < sunrise - 5 ? first : sunrise
        let day = (0...120).map { i -> CGPoint in
            let k = Double(i) / 120
            if start < sunrise && k < 0.15 { return point(start + (sunrise - start) * k / 0.15) }
            let t = start < sunrise ? (k - 0.15) / 0.85 : k
            return point((sunrise + sunset) / 2 - cos(t * .pi) * (sunset - (sunrise + sunset) / 2))
        }
        let night = last > sunset ? (0...80).map { i -> CGPoint in
            let k = Double(i) / 80
            return point(sunset + max(0.001, (last - sunset) * k * k))
        } : []
        return (day, night)
    }

    // MARK: Los grados y la frase

    struct Numbers: Equatable {
        /// El tamaño de las cifras, su borde izquierdo y la línea desde la que se cuelga lo de abajo.
        var size: CGFloat
        var x: CGFloat
        var base: CGFloat
        /// El ancho de las más largas del día, en veces su tamaño.
        var ratio: CGFloat = 1.44
        /// Lo que ocupan, para que los letreros no las pisen.
        var box: CGRect { CGRect(x: x, y: base - 0.75 * size, width: ratio * size, height: 0.75 * size) }
    }

    var diceTopGap: CGFloat { size == .small ? 12 : size == .large ? 24 : 16 }
    var headlineSize: CGFloat { size == .small ? 27 : size == .large ? 52 : 34 }
    var headlineLine: CGFloat { size == .small ? 30 : size == .large ? 58 : 38 }
    var chipHeight: CGFloat { size == .small ? 32 : size == .large ? 42 : 34 }
    var diceGap: CGFloat { size == .small ? 8 : size == .large ? 14 : 10 }
    private var diceHeight: CGFloat { (size == .small ? 60 : headlineLine) + diceGap + chipHeight }

    /// Lo que la frase pide de más cuando no cabe en su sitio.
    func extraHeadline(lines: Int, size fontSize: CGFloat) -> CGFloat {
        size == .small ? max(0, CGFloat(lines) * fontSize * 1.11 - 60) : CGFloat(max(0, lines - 1)) * headlineLine
    }

    /// Las cifras, tan grandes como quepan bajo el arco. `ratio`: el ancho de las más largas del día, en veces su tamaño.
    /// `extra`: lo que hay que dejar de más debajo para una frase larga.
    func numbers(ratio: CGFloat, extra: CGFloat = 0) -> Numbers {
        let base = horizon - diceHeight - extra - (size == .small ? 28 : size == .large ? 56 : 36)
        // El arco que se ve: antes de amanecer es más estrecho, con la cola de la noche a su izquierda.
        let cx = centre, r = radius
        func half(_ y: CGFloat) -> CGFloat { r * pow(1 - pow(min(1, max(0, (horizon - y) / rise)), 1 / 0.57), 1 / 2.1) }
        // 1,44 es la cuenta del prototipo para dos cifras; solo se aprieta con las que de verdad son más anchas («−12°»).
        let wide = ratio > 1.6 ? ratio : 1.44
        var n: CGFloat = size == .small ? 180 : size == .large ? 400 : 270
        var left: CGFloat = 0, right: CGFloat = 0
        while true {
            let top = base - 0.75 * n
            left = cx - half(top + 0.2 * n) + 10
            right = cx + half(top + 0.13 * n) - 20
            let x = max(left, (left + right) / 2 - wide / 2 * n)
            if n <= 80 || (right - left >= wide * n && top > horizon - rise * Self.curve((x + 0.16 * n - cx) / r) + 10) { break }
            n -= 2
        }
        return Numbers(size: n, x: max(left, min((left + right) / 2 - 0.72 * n, right - wide * n)).rounded(), base: base, ratio: wide)
    }

    /// Hasta dónde puede llegar la frase: el borde redondo de la cabeza, a su altura.
    func headlineWidth(_ numbers: Numbers, lines: Int) -> CGFloat {
        let x = numbers.x
        if size == .small { return width - x - head.width - (width - head.maxX) - 4 }
        let r = head.width / 2, bottom = numbers.base + diceTopGap + CGFloat(lines) * headlineLine
        let dy = max(0, head.minY + r - bottom)
        return head.maxX - r - sqrt(max(0, r * r - dy * dy)) - 16 - x
    }

    // MARK: Los planes

    struct PlanMark: Equatable, Identifiable {
        var id: String
        var title: String
        var detail: String
        var minute: Double
        var point: CGPoint
        /// Nil: solo queda el punto.
        var label: CGRect?
        var isPast: Bool
        /// Con el sol encima, el punto sobra; y por detrás de la cabeza no se ve.
        var isCovered: Bool
    }

    var planLabelHeight: CGFloat { size == .large ? 36 : 30 }
    var planLabelSize: CGFloat { size == .large ? 18 : 15 }
    var planLabelPadding: CGFloat { size == .large ? 16 : 13 }

    /// Cada letrero encima de su punto, hacia fuera del arco, sin salirse, sin pisar las cifras ni a otro.
    func marks(_ plans: [(id: String, title: String, detail: String, minute: Double)], now m: Double, numbers: Numbers, avoiding: [CGRect] = []) -> [PlanMark] {
        var taken = avoiding
        let gap: CGFloat = size == .large ? 16 : 13
        let points = plans.map { point($0.minute) }
        return plans.enumerated().map { i, plan in
            let c = points[i]
            let isBehindHead = edgeOfHead(at: c.x).map { c.y > $0 - 3 } ?? false
            var mark = PlanMark(id: plan.id, title: plan.title, detail: plan.detail, minute: plan.minute, point: c,
                                isPast: plan.minute <= m + 20, isCovered: isBehindHead || abs(plan.minute - m) < 25)
            guard !mark.isPast else { return mark }
            let h = planLabelHeight
            let w = TextFit.width(plan.title, font: AppFont.ctFont(planLabelSize, 660)) + (plan.detail.isEmpty ? 0 : 3
                + TextFit.width(" " + plan.detail, font: AppFont.ctFont(planLabelSize, 520))) + 2 * planLabelPadding
            let x = min(max(c.x < centre - radius * 0.3 ? c.x + 9 - w : c.x - 9, 12), width - 12 - w)
            var box = CGRect(x: x, y: c.y - gap - h, width: w, height: h)
            // La cara no se tapa: el letrero se apoya encima de la cabeza.
            let edge = stride(from: box.minX, through: box.maxX, by: 4).compactMap { edgeOfHead(at: $0) }.min()
            if let edge { box.origin.y = min(box.minY, edge - 6 - h) }
            let n = numbers.box
            if box.maxX > n.minX - 4 && box.minX < n.maxX && box.minY < n.maxY {
                let up = max(0, c.y - gap + 8 - n.minY)
                guard up < 36 else { return mark }
                box.origin.y -= up
            }
            let hidesOther = points.enumerated().contains { j, p in j != i && box.insetBy(dx: -4, dy: -4).contains(p) }
            guard !hidesOther, !taken.contains(where: { $0.insetBy(dx: -4, dy: -3).intersects(box) }), box.minY > 46 else { return mark }
            taken.append(box)
            mark.label = box
            return mark
        }
    }

    /// La altura del borde de arriba de la cabeza en esa vertical. Nil: no pasa por ahí.
    private func edgeOfHead(at x: CGFloat) -> CGFloat? {
        let r = head.width / 2, dx = (x - head.midX) / r
        guard abs(dx) < 1 else { return nil }
        return head.midY - head.height / 2 * sqrt(1 - dx * dx)
    }
}
