import CoreText
import NimbusWeather
import SwiftUI

// Lo que se pinta a mano en el tiempo: la tinta según el cielo, los dibujos de cada clima y las letras con sombra.

/// Con qué colores se escribe encima del cielo.
struct WeatherInk: Equatable {
    /// Letra oscura: solo con niebla y nieve de día.
    var isDark: Bool
    var isLightLook: Bool
    /// Con el cielo azul, el cristal también tira a azul: el del prototipo lo desenfoca y lo satura.
    var isBlue = false

    private static func hex(_ rgb: UInt32, _ alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double(rgb >> 16 & 0xff) / 255, green: Double(rgb >> 8 & 0xff) / 255, blue: Double(rgb & 0xff) / 255, opacity: alpha)
    }
    static let cream = hex(0xfff5e4)
    static let navy = hex(0x1d2140)

    /// La letra puesta directamente sobre el cielo, el arco y los puntos.
    var sky: Color { isDark ? Self.navy : Self.cream }
    /// Las láminas de cristal: claras en Claro y siempre que la letra vaya oscura.
    var isPale: Bool { isLightLook || isDark }
    var glass: Color { isPale ? Color.white.opacity(isLightLook ? 0.69 : 0.58) : isBlue ? Self.hex(0x12203a, 0.61) : Self.hex(0x161f2c, 0.61) }
    /// Con «Reducir transparencia».
    var solidGlass: Color { isPale ? Self.hex(0xf3f6fb) : Self.hex(0x22303f) }
    var glassEdge: Color { Color.white.opacity(isPale ? 0.8 : 0.16) }
    var glassText: Color { isPale ? Self.navy : Self.cream }
    var onGlassText: Color { isPale ? .white : Self.hex(0x14202e) }
    var navVeil: Color { isPale ? Self.hex(0x1d2140, 0.11) : Color.white.opacity(0.1) }
    var navGlass: Color { isPale ? glass : isBlue ? Self.hex(0x0a2048, 0.52) : Self.hex(0x182432, 0.5) }
    var cloud: Color { isPale ? Self.hex(0x6a81ab) : Self.cream }
    var sun: Color { isPale ? Self.hex(0xe8971c) : Self.hex(0xffd07a) }
    var water: Color { isPale ? Self.hex(0x3c7fd6) : Self.hex(0xa9d4f2) }
}

/// El dibujo de un cielo, en una caja de 32: relleno liso y puntas redondas, como la letra.
struct SkyGlyph: View {
    var sky: Sky
    var size: CGFloat
    var cloud: Color
    var sun: Color
    var water: Color
    /// En el iPad en vertical, la nube y los cuatro rayos de sus fotos: con ocho, el de detrás asomaba por un lado.
    var isTall = false

    var body: some View {
        Canvas { context, canvas in
            // Los rayos se salen de la caja de 32: el lienzo lleva 4 de sobra por lado.
            context.scaleBy(x: canvas.width / 40, y: canvas.height / 40)
            context.translateBy(x: 4, y: 4)
            draw(&context)
        }
        .frame(width: size * 1.25, height: size * 1.25)
        .padding(-size / 8)
        .accessibilityHidden(true)
    }

    private static func cloudPath(_ y: CGFloat) -> Path {
        var p = Path(ellipseIn: CGRect(x: 3.3, y: 10.05 + y, width: 11.5, height: 11.5))
        p = p.union(Path(ellipseIn: CGRect(x: 8.35, y: 3.8 + y, width: 16, height: 16)))
        p = p.union(Path(ellipseIn: CGRect(x: 16.95, y: 9.2 + y, width: 12.3, height: 12.3)))
        return p.union(Path(CGRect(x: 9.2, y: 12 + y, width: 14, height: 9.5)))
    }

    /// `M9.5 21.5a5.75 5.75 0 0 1-.9-11.43A8 8 0 0 1 24 9.3a6.15 6.15 0 0 1-.5 12.2Z`
    private static func drawnCloud(_ y: CGFloat) -> Path {
        var p = Path()
        let stops = [CGPoint(x: 9.5, y: 21.5 + y), CGPoint(x: 8.6, y: 10.07 + y), CGPoint(x: 24, y: 9.3 + y), CGPoint(x: 23.5, y: 21.5 + y)]
        p.move(to: stops[0])
        for (i, r) in [5.75, 8, 6.15].enumerated() {
            let a = stops[i], b = stops[i + 1]
            let half = CGPoint(x: (a.x - b.x) / 2, y: (a.y - b.y) / 2), d = hypot(half.x, half.y)
            let h = max(0, r * r - d * d).squareRoot() / d
            let c = CGPoint(x: (a.x + b.x) / 2 + h * half.y, y: (a.y + b.y) / 2 - h * half.x)
            p.addArc(center: c, radius: r, startAngle: .radians(atan2(a.y - c.y, a.x - c.x)), endAngle: .radians(atan2(b.y - c.y, b.x - c.x)), clockwise: false)
        }
        p.closeSubpath()
        return p
    }

    private func shape(_ y: CGFloat) -> Path { isTall ? Self.drawnCloud(y) : Self.cloudPath(y) }

    private func line(_ context: inout GraphicsContext, _ color: Color, _ points: [(CGFloat, CGFloat, CGFloat, CGFloat)]) {
        var p = Path()
        for (x0, y0, x1, y1) in points {
            p.move(to: CGPoint(x: x0, y: y0))
            p.addLine(to: CGPoint(x: x1, y: y1))
        }
        context.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
    }

    private func drawSun(_ context: inout GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, rays: [Int] = Array(0..<8)) {
        context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(sun))
        line(&context, sun, rays.map { i in
            let t = CGFloat(i) / 8 * 2 * .pi
            return (x + cos(t) * (r + 4.2), y + sin(t) * (r + 4.2), x + cos(t) * (r + 6), y + sin(t) * (r + 6))
        })
    }

    private func draw(_ context: inout GraphicsContext) {
        switch sky {
        case .clear: drawSun(&context, 16, 16, 6.6)
        case .cloudy: context.fill(shape(2), with: .color(cloud))
        case .partlyCloudy:
            context.drawLayer { layer in
                drawSun(&layer, 21, 10, 5.6, rays: isTall ? [0, 5, 6, 7] : Array(0..<8))
                layer.blendMode = .destinationOut
                layer.fill(shape(6), with: .color(.black))
                layer.stroke(shape(6), with: .color(.black), lineWidth: 4)
            }
            context.fill(shape(6), with: .color(cloud))
        case .rain:
            context.fill(shape(-2.5), with: .color(cloud))
            line(&context, water, [(10.5, 24, 8.9, 28.2), (17, 24, 15.4, 28.2), (23.5, 24, 21.9, 28.2)])
        case .storm:
            context.fill(shape(-2.5), with: .color(cloud))
            var bolt = Path()
            bolt.addLines([CGPoint(x: 17.3, y: 21.5), CGPoint(x: 12.7, y: 26.8), CGPoint(x: 15.8, y: 26.8), CGPoint(x: 14.5, y: 31.2),
                           CGPoint(x: 19.6, y: 25.3), CGPoint(x: 16.3, y: 25.3)])
            bolt.closeSubpath()
            context.fill(bolt, with: .color(sun))
            context.stroke(bolt, with: .color(sun), style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
        case .fog:
            context.fill(shape(-4.5), with: .color(cloud))
            line(&context, cloud, [(6, 22.5, 26, 22.5), (9.5, 28, 22.5, 28)])
        case .snow:
            context.fill(shape(-2.5), with: .color(cloud))
            for (x, y) in [(9.5, 25.0), (16, 28.4), (22.5, 25)] {
                context.fill(Path(ellipseIn: CGRect(x: x - 1.7, y: y - 1.7, width: 3.4, height: 3.4)), with: .color(water))
            }
        }
    }
}

/// La flecha de ubicación y la lupa, dibujadas como en el prototipo.
struct LocationArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addLines([CGPoint(x: 17.5, y: 2.5), CGPoint(x: 2.5, y: 8.8), CGPoint(x: 9.1, y: 10.9), CGPoint(x: 11.2, y: 17.5)])
        p.closeSubpath()
        return p.applying(CGAffineTransform(scaleX: rect.width / 20, y: rect.height / 20))
    }
}

/// Las líneas de una fuente como trazado, con la línea base en el origen.
enum GlyphPath {
    static func make(_ text: String, font: CTFont, tracking: CGFloat) -> Path {
        let string = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTKernAttributeName as String): tracking,
        ])
        let line = CTLineCreateWithAttributedString(string)
        let out = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = attributes[kCTFontAttributeName as String] as! CTFont
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count), positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &positions)
            for (glyph, position) in zip(glyphs, positions) {
                if let path = CTFontCreatePathForGlyph(runFont, glyph, nil) {
                    out.addPath(path, transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: position.x, ty: -position.y))
                }
            }
        }
        return Path(out)
    }
}

/// Un renglón de texto con su sombra suave, por su línea base. Se pinta en un lienzo: `--render` no dibuja bien `.shadow`.
struct SkyText: Equatable {
    var text: String
    var size: CGFloat
    var weight: Double
    var width: Double = 100
    var tracking: CGFloat
    var x: CGFloat
    var baseline: CGFloat

    /// Cifras del mismo ancho, como en el prototipo: al arrastrar el sol no bailan.
    var isTabular = false

    var font: CTFont { isTabular ? Self.tabular(AppFont.ctFont(size, weight, width: width)) : AppFont.ctFont(size, weight, width: width) }

    static func tabular(_ font: CTFont) -> CTFont {
        let feature = [kCTFontOpenTypeFeatureTag: "tnum", kCTFontOpenTypeFeatureValue: 1] as [CFString: Any]
        let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontFeatureSettingsAttribute: [feature]] as CFDictionary)
        return CTFontCreateCopyWithAttributes(font, 0, nil, descriptor)
    }
}

struct SkyTextCanvas: View {
    var lines: [SkyText]
    var ink: Color
    var isDarkInk: Bool

    var body: some View {
        Canvas { context, _ in
            for line in lines {
                let path = GlyphPath.make(line.text, font: line.font, tracking: line.tracking * line.size)
                    .applying(CGAffineTransform(translationX: line.x, y: line.baseline))
                var shaded = context
                // Con la letra oscura, un halo claro; con la crema, una sombra azulada.
                shaded.addFilter(.shadow(color: isDarkInk ? Color.white.opacity(0.55) : Color(.sRGB, red: 0.03, green: 0.08, blue: 0.15, opacity: 0.32),
                                         radius: line.size > 60 ? line.size * 0.06 : 9, x: 0, y: line.size > 60 ? line.size * 0.012 : 1))
                shaded.fill(path, with: .color(ink))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
