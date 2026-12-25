import CoreImage
import CoreImage.CIFilterBuiltins
import NimbusCore
import SwiftUI

// Las pantallas del traspaso, en el Mac y en el iPad. Las medidas son las de los dibujos: se colocan en un lienzo
// de ese tamaño que se encoge o crece hasta caber.

/// El personaje quieto de un dibujo. Las cuentas son las de `piezas.js`.
struct TransferBob: Equatable {
    var geometry: PersonaGeometry
    var look = CGPoint.zero
    var smile = 0.0
    var closed = 0.0

    /// Llena la pantalla: `cima`, `al`, `ar` y `rt` son el cuerpo; `e`, `x`, `y`, los ojos.
    static func full(eyes e: Double, x: Double, y: Double, cx: Double = 250, top: Double = 52, left: Double = 550, right: Double = 700,
                     radius: Double = 1015, look: CGPoint = .zero, smile: Double = 0, lid: Double = -30) -> TransferBob {
        let sep = e * 0.16
        let g = PersonaGeometry(cx: cx, top: top, al: left, ar: right, rt: radius, rb: radius, xl: left, xr: right, yt: radius, yb: radius,
                                giroC: 0, ov: 1, px: x + e + sep / 2, py: y + e / 2 + e * 0.045, e: e, sep: sep, giro: -4.3,
                                jx: 0.07, jy: 0.055, estrecha: 0.07, lid: lid, lidY: 8)
        return TransferBob(geometry: g, look: look, smile: smile)
    }

    static func head(x: Double, y: Double, width: Double, look: CGPoint = .zero, closed: Double = 0) -> TransferBob {
        TransferBob(geometry: .head(x: x, y: y, width: width), look: look, closed: closed)
    }

    /// En la pantalla: el lienzo va encogido y corrido, y el cuerpo llega hasta los bordes de verdad.
    func frame(scale k: Double, origin: CGPoint) -> PersonaFrame {
        let p = geometry
        var frame = PersonaFrame()
        func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: origin.x + x * k, y: origin.y + y * k) }
        let corner = point(p.cx - p.al, p.top)
        frame.body = .init(rect: CGRect(x: corner.x, y: corner.y, width: (p.al + p.ar) * k, height: (p.rt + p.rb) * k),
                           rotation: p.giroC, xl: p.xl * k, xr: p.xr * k, yt: p.yt * k, yb: p.yb * k, light: 1)
        let an = p.giro * .pi / 180, distance = p.e + p.sep
        let lid = p.lid + look.y * p.lidY
        let closedLid = lid + (92 - lid) * closed
        for side in [-1.0, 1.0] {
            let x = p.px + side * distance / 2 * cos(an) + look.x * p.jx * p.e
            let y = p.py + side * distance / 2 * sin(an) + look.y * p.jy * p.e
            frame.eyes.append(.init(center: point(x, y), size: p.e * k, angle: an, scaleX: p.ov * (1 - max(0, side * look.x) * p.estrecha),
                                    lid: (closedLid - 60 - smile * 14) / 100, smile: (162 - smile * 68) / 100,
                                    glint: CGPoint(x: 0.5 + look.x * 0.16, y: 0.5 + look.y * 0.16), shut: 0))
        }
        return frame
    }
}

/// El fondo, Bob-0 y encima, en un lienzo de `design` puntos, lo que diga cada pantalla.
struct TransferScreen<Content: View>: View {
    var design: CGSize
    var bob: TransferBob
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme
    @Environment(\.self) private var environment

    var body: some View {
        let theme = scheme == .dark ? Theme.color : Theme.light
        GeometryReader { proxy in
            let size = proxy.size
            let k = min(size.width / design.width, size.height / design.height)
            let origin = CGPoint(x: (size.width - design.width * k) / 2, y: (size.height - design.height * k) / 2)
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: theme.ground, startPoint: .top, endPoint: .bottom)
                EllipticalGradient(colors: [theme.glow, theme.glow.opacity(0)], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                    .frame(width: size.width * 0.9, height: size.height * 0.9)
                    .offset(x: -size.width * 0.22, y: -size.height * 0.52)
                PersonaCanvas(frame: bob.frame(scale: k, origin: origin), palette: PersonaPalette(theme: theme, tint: nil, environment: environment))
                    .frame(width: size.width, height: size.height)
                    .accessibilityHidden(true)
                ZStack(alignment: .topLeading) { content }
                    .frame(width: design.width, height: design.height, alignment: .topLeading)
                    .scaleEffect(k, anchor: .topLeading)
                    .offset(x: origin.x, y: origin.y)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
        }
        .environment(\.theme, theme)
        .ignoresSafeArea()
    }
}

extension View {
    /// La esquina de arriba a la izquierda, como en el dibujo.
    func at(_ x: CGFloat, _ y: CGFloat) -> some View { offset(x: x, y: y) }
}

/// Renglones con la caja de CSS: cada uno mide `size * line` y la letra cae donde en el dibujo.
struct TransferText: View {
    var text: String
    var size: CGFloat
    var weight: Double = 530
    var line: CGFloat = 1.3
    var color: Color?
    var tracking: CGFloat = -0.006

    var body: some View {
        // Sin color, el de quien lo lleva.
        if let color { rows.foregroundStyle(color) } else { rows }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()), id: \.offset) { _, row in
                Text(spaced(row))
                    .font(.app(size, weight))
                    .lineLimit(1)
                    .fixedSize()
                    .offset(y: AppFont.baselineShift(size, weight, lineHeight: line))
                    .frame(height: size * line)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// La última letra va sin apretar: el hueco negativo de detrás encoge la caja, y el iPad corta la letra por ahí.
    private func spaced(_ row: Substring) -> AttributedString {
        var text = AttributedString(String(row.dropLast()))
        text.tracking = tracking * size
        return text + AttributedString(String(row.suffix(1)))
    }
}

/// Un titular sobre el cuerpo de Bob-0 o, con `isOnGround`, sobre el fondo de la ventana.
struct TransferTitle: View {
    var text: String
    var size: CGFloat
    var line: CGFloat = 0.98
    var isOnGround = false
    @Environment(\.theme) private var theme

    var body: some View {
        TransferText(text: text, size: size, weight: 570, line: line, color: isOnGround ? theme.over : theme.eye, tracking: -0.036)
            .accessibilityAddTraits(.isHeader)
    }
}

/// El texto menor sobre el cuerpo.
struct TransferVoice: View {
    var text: String
    var size: CGFloat
    var line: CGFloat = 1.3
    @Environment(\.theme) private var theme

    var body: some View { TransferText(text: text, size: size, line: line, color: theme.eye.opacity(0.84)) }
}

extension Theme {
    /// Lo apagado sobre el cuerpo de Bob-0: `--vidrio` en los dibujos.
    var stone: Color { isLight ? Color(red: 55 / 255, green: 60 / 255, blue: 89 / 255) : Color(red: 49 / 255, green: 44 / 255, blue: 41 / 255) }
}

struct TransferButton: View {
    enum Kind { case eye, glass, ink, soft }
    var title: String
    var kind = Kind.eye
    var width: CGFloat
    var height: CGFloat
    var size: CGFloat
    var action: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.app(size, 620))
                .tracking(-0.01 * size)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .offset(y: AppFont.baselineShift(size, 620))
                .padding(.horizontal, 8)
                .frame(width: width, height: height)
                .foregroundStyle(ink)
                .background(fill, in: Capsule(style: .circular))
                .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(Press(reduceMotion: reduceMotion))
    }

    private var fill: Color {
        switch kind {
        case .eye: theme.eye
        case .glass: theme.stone
        case .ink: theme.button
        case .soft: theme.isLight ? Color(red: 0.91, green: 0.933, blue: 0.984) : Color(red: 0.914, green: 0.878, blue: 0.816)
        }
    }

    private var ink: Color {
        switch kind {
        case .eye: theme.body
        case .glass: theme.eye
        case .ink: theme.buttonInk
        case .soft: theme.ink
        }
    }

    private struct Press: ButtonStyle {
        var reduceMotion: Bool
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .opacity(configuration.isPressed ? 0.8 : 1)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
                .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
        }
    }
}

/// Uno de los pasos: el número grande arriba y dos renglones abajo.
struct TransferStep: View {
    var number: Int
    var text: String
    var tone: Tone
    var width: CGFloat
    var height: CGFloat
    var radius: CGFloat
    var numberSize: CGFloat
    var textSize: CGFloat
    var textLine: CGFloat
    var inset: CGFloat
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack(alignment: .topLeading) {
            TransferText(text: "\(number)", size: numberSize, weight: 650, line: 0.86, tracking: -0.03).at(inset, inset - 2)
            TransferText(text: text, size: textSize, weight: 570, line: textLine)
                .padding(.leading, inset + 1).padding(.bottom, inset)
                .frame(width: width, height: height, alignment: .bottomLeading)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .foregroundStyle(theme.paint(tone).ink)
        .blockBackground(tone, radius: radius)
        .accessibilityElement(children: .combine)
    }
}

// MARK: El código

/// Los cuadritos de un QR, sacados de CoreImage sin el margen.
struct QRMatrix {
    let count: Int
    private let dark: [Bool]
    subscript(x: Int, y: Int) -> Bool { dark[y * count + x] }

    init?(_ text: String) {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "Q"
        guard let image = filter.outputImage else { return nil }
        let side = Int(image.extent.width)
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        CIContext(options: [.useSoftwareRenderer: true]).render(image, toBitmap: &pixels, rowBytes: side * 4, bounds: image.extent,
                                                              format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        // Trae un cuadrito de margen por cada lado.
        let count = side - 2
        guard count > 20 else { return nil }
        self.count = count
        dark = (0..<count * count).map { pixels[(($0 / count + 1) * side + $0 % count + 1) * 4] < 128 }
    }
}

/// El código con sus tres ojos redondeados y la cara de Bob-0 en medio. `side` es la tarjeta entera, con su margen.
struct QRCard: View {
    var text: String
    var side: CGFloat
    @Environment(\.theme) private var theme

    var body: some View {
        let matrix = QRMatrix(text), ink = theme.ink, paper = theme.paper
        Canvas { context, size in
            guard let matrix else { return }
            let n = matrix.count, m = size.width / CGFloat(n + 8), c = CGFloat(n) / 2
            context.translateBy(x: 4 * m, y: 4 * m)
            context.scaleBy(x: m, y: m)
            func isEye(_ x: Int, _ y: Int) -> Bool { x < 7 && y < 7 || x >= n - 7 && y < 7 || x < 7 && y >= n - 7 }
            var modules = Path()
            for y in 0..<n {
                for x in 0..<n where matrix[x, y] && !isEye(x, y) && pow(CGFloat(x) + 0.5 - c, 2) + pow(CGFloat(y) + 0.5 - c, 2) > 3.9 * 3.9 {
                    modules.addRoundedRect(in: CGRect(x: CGFloat(x) + 0.03, y: CGFloat(y) + 0.03, width: 0.94, height: 0.94), cornerSize: CGSize(width: 0.3, height: 0.3))
                }
            }
            context.fill(modules, with: .color(ink))
            for origin in [CGPoint.zero, CGPoint(x: n - 7, y: 0), CGPoint(x: 0, y: n - 7)] {
                var ring = Path(roundedRect: CGRect(x: origin.x, y: origin.y, width: 7, height: 7), cornerRadius: 2)
                ring.addRoundedRect(in: CGRect(x: origin.x + 1, y: origin.y + 1, width: 5, height: 5), cornerSize: CGSize(width: 1.2, height: 1.2))
                context.fill(ring, with: .color(ink), style: FillStyle(eoFill: true))
                context.fill(Path(roundedRect: CGRect(x: origin.x + 2, y: origin.y + 2, width: 3, height: 3), cornerRadius: 1), with: .color(ink))
            }
            func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
            context.fill(circle(c, c, 3.3), with: .color(ink))
            context.fill(circle(c - 1.1, c - 0.1, 0.8), with: .color(paper))
            context.fill(circle(c + 1.1, c - 0.27, 0.8), with: .color(paper))
        }
        .frame(width: side, height: side)
        .background(paper, in: RoundedRectangle(cornerRadius: side * 0.079, style: .circular))
        .accessibilityElement()
        .accessibilityLabel("Código para el iPad")
        .accessibilityAddTraits(.isImage)
    }
}

/// `0 26px 50px -20px`, la sombra de la tarjeta. En un lienzo, como `DropShadow`: `--render` dibuja `.shadow` al revés.
struct CardShadow: View {
    var radius: CGFloat
    @Environment(\.theme) private var theme

    var body: some View {
        let room: CGFloat = 90, tone = theme.isLight ? Color(red: 0.04, green: 0.055, blue: 0.157) : .black
        Canvas { context, size in
            context.addFilter(.blur(radius: 25))
            let box = CGRect(origin: .zero, size: size).insetBy(dx: room + 20, dy: room + 20).offsetBy(dx: 0, dy: 26)
            context.fill(Path(roundedRect: box, cornerRadius: max(0, radius - 20), style: .circular), with: .color(tone.opacity(0.8)))
        }
        .padding(-room)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
