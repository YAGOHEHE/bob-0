import CoreText
import SwiftUI

// Las piezas del modo reloj, en las medidas de los dibujos aprobados: 1194 × 834 puntos.

enum ClockDesign {
    static let size = CGSize(width: 1194, height: 834)
}

/// Los colores de `reloj/cara/*.html` y `reloj/bloques/*.html`.
struct ClockColors {
    typealias RGB = PersonaPalette.RGB
    var isLight: Bool
    /// La bandeja de noche: en los tonos de la hora, para que un toque no alumbre la habitación.
    var isNight = false
    static let night = ClockColors(isLight: false, isNight: true)

    var ink: RGB { RGB(isNight ? 0xa4552b : isLight ? 0x1d2140 : 0x1b1211) }
    var paper: RGB { RGB(isNight ? 0x1f0e08 : isLight ? 0xffffff : 0xfff5e4) }
    var suavePaper: RGB { RGB(isNight ? 0x3a1b0f : isLight ? 0xe8eefb : 0xe9e0d0) }
    /// Sobre el fondo de la ventana.
    var over: RGB { RGB(isLight ? 0x1d2140 : 0xfff5e4) }
    var eye: RGB { RGB(isLight ? 0xffffff : 0xfff5e4) }
    var body: RGB { RGB(isLight ? 0x1d2140 : 0x1b1211) }
    var task: RGB { RGB(0xff9455) }

    enum Ground { case day, orange, yellow }

    func ground(_ g: Ground) -> [RGB] {
        switch g {
        case .day: isLight ? [RGB(0xe6f0fe), RGB(0xf7faff), RGB(0xeff5fe)] : [RGB(0x00775f), RGB(0x006f59), RGB(0x00604e)]
        case .orange: [RGB(0xffa368), RGB(0xff8c4b), RGB(0xfb7f3c)]
        case .yellow: [RGB(0xffdc85), RGB(0xffcb57), RGB(0xf8ba3c)]
        }
    }

    /// El bloque que sube en Los bloques y en su aviso: el naranja y el amarillo de Hoy (`Theme.paint`), y su tinta.
    func block(_ g: Ground) -> (colors: [RGB], ink: RGB) {
        switch (g, isLight) {
        case (.orange, true): ([RGB(0xffeedb), RGB(0xffc49d), RGB(0xff8b6a)], RGB(0x48150b))
        case (.yellow, true): ([RGB(0xfff8e2), RGB(0xfff0c6), RGB(0xffe6a3)], RGB(0x4d3502))
        default: (ground(g), RGB(0x1b1211))
        }
    }

    func light(_ g: Ground) -> RGB {
        switch g {
        case .day: isLight ? RGB(0xffffff, alpha: 0.9) : RGB(0x1cac88, alpha: 0.36)
        case .orange: RGB(0xffcda0, alpha: 0.5)
        case .yellow: RGB(0xfff5d2, alpha: 0.5)
        }
    }

    /// La materia del personaje, que toma el reflejo del color de detrás.
    func palette(_ g: Ground) -> PersonaPalette {
        var p = PersonaPalette(body: body, eye: eye, isLight: isLight)
        switch g {
        case .day: break
        case .orange:
            p.light = body.mixed(RGB(0xff9a5e), 0.2)
            p.rim = body.mixed(RGB(0xffd0ae), 0.34)
            p.shadow = RGB(0x6e2604, alpha: 0.42)
            p.lidTop = body.mixed(RGB(0xffa368), 0.17)
            p.lidMiddle = body.mixed(RGB(0xffa368), 0.11)
            p.lidBottom = body.mixed(p.lidMiddle, 0.45)
        case .yellow:
            p.light = body.mixed(RGB(0xffcb57), 0.2)
            p.rim = body.mixed(RGB(0xffe6a8), 0.34)
            p.shadow = RGB(0x6e4604, alpha: 0.42)
        }
        return p
    }

    /// De una materia a otra, para el paso.
    static func mix(_ a: PersonaPalette, _ b: PersonaPalette, _ k: Double) -> PersonaPalette {
        var p = a
        for field: WritableKeyPath<PersonaPalette, RGB> in [\.light, \.rim, \.shadow, \.lidTop, \.lidMiddle, \.lidBottom] {
            let x = a[keyPath: field], y = b[keyPath: field]
            var m = x.mixed(y, k)
            m.a = x.a + (y.a - x.a) * k
            p[keyPath: field] = m
        }
        return p
    }
}

/// Un degradado de 170 grados como el de CSS: el ángulo es el de la pantalla, así que depende de la forma de la caja.
func cssGradient(_ colors: [PersonaPalette.RGB], in size: CGSize, middle: Double = 0.5) -> LinearGradient {
    let a: Double = 170 * .pi / 180, w = max(1, Double(size.width)), h = max(1, Double(size.height))
    let length = abs(w * sin(a)) + abs(h * cos(a))
    let x = sin(a) * length / 2 / w, y = -cos(a) * length / 2 / h
    return LinearGradient(stops: [.init(color: colors[0].color, location: 0), .init(color: colors[1].color, location: middle), .init(color: colors[2].color, location: 1)],
                          startPoint: UnitPoint(x: 0.5 - x, y: 0.5 - y), endPoint: UnitPoint(x: 0.5 + x, y: 0.5 + y))
}

// MARK: - Letra

enum ClockType {
    static func font(_ size: CGFloat, _ weight: Double, width: Double = 100) -> CTFont { AppFont.ctFont(size, weight, width: width, contextual: false) }

    static func width(_ text: String, _ font: CTFont, tracking: CGFloat) -> CGFloat {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font, .kern: tracking]))
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }

    private static func wrap(_ text: String, _ font: CTFont, tracking: CGFloat, width: CGFloat) -> [String] {
        var lines: [String] = [], line = ""
        for word in text.split(separator: " ").map(String.init) {
            let longer = line.isEmpty ? word : line + " " + word
            if line.isEmpty || self.width(longer, font, tracking: tracking) <= width {
                line = longer
            } else {
                lines.append(line)
                line = word
            }
        }
        if !line.isEmpty { lines.append(line) }
        return lines
    }

    /// Como en el dibujo: de 70 baja hasta 48 para caber en 164 de alto, con los renglones equilibrados; si ni así, puntos.
    static func fit(_ text: String, width: CGFloat) -> (size: CGFloat, lines: [String]) {
        var size: CGFloat = 70, text = text
        while true {
            let font = font(size, 660), tracking = -0.026 * size
            var lines = wrap(text, font, tracking: tracking, width: width)
            let fits = CGFloat(lines.count) * size * 1.086 <= 164 && lines.allSatisfy { self.width($0, font, tracking: tracking) <= width }
            if fits || (size <= 48 && text.count <= 4) {
                var low: CGFloat = 0, high = width
                while high - low > 2 {
                    let middle = (low + high) / 2
                    let narrower = wrap(text, font, tracking: tracking, width: middle)
                    if narrower.count == lines.count && narrower.allSatisfy({ self.width($0, font, tracking: tracking) <= middle }) { high = middle } else { low = middle }
                }
                lines = wrap(text, font, tracking: tracking, width: high)
                return (size, lines)
            }
            if size > 48 {
                size -= 2
            } else if let space = text.lastIndex(of: " ") {
                text = text[..<space].trimmingCharacters(in: CharacterSet(charactersIn: " ,…")) + "…"
            } else {
                text = String(text.dropLast(2)) + "…"
            }
        }
    }
}

/// Un renglón puesto por su línea base, que es como se mide en los dibujos. Los dos puntos de una hora van subidos.
struct ClockLine: View {
    enum Align { case leading, center }
    var text: String
    var size: CGFloat
    var weight: Double
    var width: Double = 100
    var tracking: CGFloat
    var color: Color
    var x: CGFloat
    var baseline: CGFloat
    var align = Align.leading

    var body: some View {
        let font = ClockType.font(size, weight, width: width)
        pieces
            .font(Font(font))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
            .frame(width: 0, alignment: align == .leading ? .leading : .center)
            // Subidos, los dos puntos hacen el renglón más alto por arriba.
            .offset(x: align == .center ? x - tracking * size / 2 : x, y: baseline - CTFontGetAscent(font) - (text.contains(":") ? size * 0.085 : 0))
    }

    private var pieces: Text {
        var line = Text("")
        for (i, part) in text.dropLast().split(separator: ":", omittingEmptySubsequences: false).enumerated() {
            if i > 0 { line = line + Text(":").baselineOffset(size * 0.085) }
            line = line + Text(part)
        }
        // El último signo, sin apretar: el renglón acabaría antes que su dibujo y saldría cortado por la derecha.
        return line.kerning(tracking * size) + Text(text.suffix(1))
    }
}

/// El nombre de la tarea, centrado en un hueco de 160 de alto que empieza en `y`.
struct ClockTitle: View {
    var text: String
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var color: Color

    var body: some View {
        let (size, lines) = ClockType.fit(text, width: width)
        let height = size * 1.086, top = y + (160 - height * CGFloat(lines.count)) / 2
        ZStack(alignment: .topLeading) {
            ForEach(lines.indices, id: \.self) { i in
                ClockLine(text: lines[i], size: size, weight: 660, tracking: -0.026, color: color, x: x, baseline: top + CGFloat(i) * height + (1.086 / 2 + 0.342) * size)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// «Hecho» y «Vale», siempre en el mismo sitio.
struct ClockBigButton: View {
    var title: String
    var fill: Color
    var ink: Color
    var shadow: Color = .clear
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(Font(ClockType.font(54, 620))).kerning(-0.54).foregroundStyle(ink)
                .frame(width: 348, height: 118)
                .background(Capsule(style: .circular).fill(fill).shadow(color: shadow, radius: 8, y: 10))
                .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(.plain)
        .offset(x: 790, y: 656)
    }
}

/// El hilo de la app, en grande: dos bolas y una línea que se llena entre ellas.
struct ClockThread: View {
    var progress: Double
    var width: CGFloat
    var color: Color

    var body: some View {
        let b: CGFloat = 52
        let start = b / 2 + 10, end = width - b - b / 2 - 3
        let filled = progress >= 1 ? width - b : start + progress * (end - start)
        ZStack(alignment: .topLeading) {
            Rectangle().fill(color.opacity(0.24)).frame(width: max(0, width - b), height: b * 0.36).offset(x: b / 2, y: b * 0.32)
            Capsule().fill(color).frame(width: max(0, min(filled, width - b)), height: b * 0.36).offset(x: b / 2, y: b * 0.32)
            Circle().fill(color).frame(width: b, height: b)
            Circle().fill(color).frame(width: b, height: b).offset(x: max(0, width - b))
        }
        .frame(width: width, height: b, alignment: .topLeading)
    }
}

// MARK: - Bob-0

/// Las medidas de `piezas.js`: el cuerpo, los ojos y a dónde mira.
struct ClockBob: Equatable {
    var cx, top, al, ar, rt, rb: Double
    var turn = 0.0
    /// El centro entre los dos ojos, su diámetro, la junta y el giro.
    var px, py, e, sep, tilt: Double
    var lookX = 0.0, lookY = 0.0
    var jx = 0.0, jy = 0.0, narrow = 0.07, lid = 0.0

    static let day = ClockBob(cx: 600, top: 8, al: 680, ar: 800, rt: 700, rb: 700, px: 597, py: 188, e: 262, sep: 262 * 0.2, tilt: -4.3, lid: -12)

    /// La cara concentrada, mirando la punta de la barra.
    static func focused(progress: Double) -> ClockBob {
        let y = 0.9
        return ClockBob(cx: 640, top: 34, al: 760, ar: 720, rt: 700, rb: 700, px: 640, py: 214, e: 248, sep: 248 * 0.2, tilt: 2.5,
                        lookX: (56 + progress * 1082 - 640) / 540 * 0.9, lookY: y, lid: 11 + y * 8)
    }
    /// Al acabar el tiempo: de frente y con los ojos del todo abiertos.
    static let over: ClockBob = {
        var bob = focused(progress: 1)
        (bob.py, bob.lookX, bob.lookY, bob.lid) = (200, 0, 0, -12)
        return bob
    }()

    /// La cabeza redonda de Los bloques.
    static func head(top: Double, look: Bool = true) -> ClockBob {
        let w = 384.0, e = 0.231 * w, x = look ? -0.6 : 0, y = look ? 0.35 : 0
        return ClockBob(cx: 772 + w / 2, top: top, al: w / 2, ar: w / 2, rt: 0.498 * w, rb: 0.442 * w, turn: -6, px: 772 + w / 2, py: top + 0.463 * w, e: e, sep: e * 0.44, tilt: -6,
                        lookX: x, lookY: y, jx: 0.36, jy: 0.28, narrow: 0.09, lid: -9 + y * 15)
    }

    func mixed(_ o: ClockBob, _ k: Double) -> ClockBob {
        var r = self
        for f: WritableKeyPath<ClockBob, Double> in [\.cx, \.top, \.al, \.ar, \.rt, \.rb, \.turn, \.px, \.py, \.e, \.sep, \.tilt, \.lookX, \.lookY, \.jx, \.jy, \.narrow, \.lid] {
            r[keyPath: f] += (o[keyPath: f] - self[keyPath: f]) * k
        }
        return r
    }

    var rect: CGRect { CGRect(x: cx - al, y: top, width: al + ar, height: rt + rb) }

    /// El cuerpo sin su materia, para la noche: cada lado con su radio, como en `PersonaCanvas`.
    var outline: Path {
        let k = 0.5522847498, r = rect, middle = top + rt
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: middle))
        p.addCurve(to: CGPoint(x: cx, y: r.minY), control1: CGPoint(x: r.minX, y: middle - rt * k), control2: CGPoint(x: cx - al * k, y: r.minY))
        p.addCurve(to: CGPoint(x: r.maxX, y: middle), control1: CGPoint(x: cx + ar * k, y: r.minY), control2: CGPoint(x: r.maxX, y: middle - rt * k))
        p.addCurve(to: CGPoint(x: cx, y: r.maxY), control1: CGPoint(x: r.maxX, y: middle + rb * k), control2: CGPoint(x: cx + ar * k, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.minX, y: middle), control1: CGPoint(x: cx - al * k, y: r.maxY), control2: CGPoint(x: r.minX, y: middle + rb * k))
        return p
    }

    func frame(blink: Double?) -> PersonaFrame {
        var frame = PersonaFrame()
        // Como en CSS: si los radios no caben, se encogen todos.
        let width = al + ar, height = rt + rb, k = min(1, width / max(0.001, al + ar), height / max(0.001, rt + rb))
        frame.body = .init(rect: rect, rotation: turn, xl: al * k, xr: ar * k, yt: rt * k, yb: rb * k, light: 1)
        for (center, scale) in eyes {
            frame.eyes.append(.init(center: center, size: e, angle: tilt * .pi / 180, scaleX: scale, lid: ((blink ?? lid) - 60) / 100, smile: 1.62,
                                    glint: CGPoint(x: 0.5 + lookX * 0.16, y: 0.5 + lookY * 0.16), shut: 0))
        }
        return frame
    }

    var eyes: [(CGPoint, Double)] {
        let a: Double = tilt * .pi / 180
        let half: Double = (e + sep) / 2
        let sides: [Double] = [-1, 1]
        return sides.map { (side: Double) -> (CGPoint, Double) in
            let x: Double = px + side * half * cos(a) + lookX * jx * e
            let y: Double = py + side * half * sin(a) + lookY * jy * e
            let scale: Double = 1 - max(0, side * lookX) * narrow
            return (CGPoint(x: x, y: y), scale)
        }
    }
}

/// El personaje sobre un lienzo que llega hasta los bordes de la pantalla, aunque sea más grande que el dibujo.
struct ClockBobView: View {
    var bob: ClockBob
    var palette: PersonaPalette
    var margin: CGSize
    var blink: Double?

    var body: some View {
        var moved = bob
        moved.cx += margin.width; moved.px += margin.width
        moved.top += margin.height; moved.py += margin.height
        return PersonaCanvas(frame: moved.frame(blink: blink), palette: palette)
            .frame(width: ClockDesign.size.width + 2 * margin.width, height: ClockDesign.size.height + 2 * margin.height)
            .offset(x: -margin.width, y: -margin.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
