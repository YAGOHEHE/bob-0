import SwiftUI

// Las piezas comunes de la talla vertical. La colocación, en `TallStage`.

/// Los colores de lo que va encima del cuerpo de Bob-0 y los de la barra. Lo que va sobre el fondo, `theme.over`.
struct TallColors {
    /// Letra y letra menor.
    var ink: Color, ink2: Color
    /// Fondos sobre el cuerpo.
    var fill: Color, fill2: Color
    /// La piedra del plan, en Preguntar.
    var stone: Color
    /// `veil` opaco, la barra y la marca de la pantalla en la que se está.
    var veil: Color, bar: Color, marker: Color

    init(_ theme: Theme) {
        func hex(_ rgb: UInt32) -> Color {
            Color(.sRGB, red: Double(rgb >> 16 & 0xff) / 255, green: Double(rgb >> 8 & 0xff) / 255, blue: Double(rgb & 0xff) / 255)
        }
        ink = theme.eye
        ink2 = hex(theme.isLight ? 0xd6d8de : 0xd6ccbe)
        fill = hex(theme.isLight ? 0x353a57 : 0x2f2a27)
        fill2 = hex(theme.isLight ? 0x515670 : 0x464542)
        stone = hex(theme.isLight ? 0x414662 : 0x393532)
        veil = hex(theme.isLight ? 0xdbe6f7 : 0x004f3f)
        bar = veil
        marker = theme.isLight ? .white : hex(0x003a2e)
    }

    /// El botón que dice que no, encima del fondo o de `veil`: en Rico el blanco de `soft` ahí sale gris.
    static func quiet(_ theme: Theme) -> Theme {
        guard !theme.isLight else { return theme }
        var t = theme
        t.soft = theme.paper.opacity(0.18)
        t.softInk = theme.over
        return t
    }
}

/// Renglones con las medidas del dibujo: cada uno en una caja de `size × lineHeight`, así que la `y` con la que se coloca es
/// la de arriba de la caja, como en el HTML (interlínea 1 en los números, 1,02 en los títulos). `size`, ya en puntos.
/// Para encoger o partir según el sitio, `TextFit.fit` y `FittedText`.
struct TallText: View {
    var lines: [String]
    var size: CGFloat
    var weight: Double
    var width: Double = 100
    /// En em. Nil: el de la letra corrida (`plainTracking`).
    var tracking: CGFloat?
    /// En veces el tamaño.
    var lineHeight: CGFloat = 1
    var alignment = HorizontalAlignment.leading

    /// El dibujo aprieta la letra corrida un 0,6 % de 20, sea del tamaño que sea. En puntos.
    static let plainTracking: CGFloat = -0.12

    init(_ lines: String..., size: CGFloat, weight: Double, width: Double = 100, tracking: CGFloat? = nil, lineHeight: CGFloat = 1) {
        self.init(lines: lines, size: size, weight: weight, width: width, tracking: tracking, lineHeight: lineHeight)
    }

    init(lines: [String], size: CGFloat, weight: Double, width: Double = 100, tracking: CGFloat? = nil, lineHeight: CGFloat = 1,
         alignment: HorizontalAlignment = .leading) {
        self.lines = lines; self.size = size; self.weight = weight; self.width = width; self.tracking = tracking; self.lineHeight = lineHeight
        self.alignment = alignment
    }

    /// El navegador pone cada renglón en un punto entero, hacia arriba: lo que hay que mover el renglón `index`.
    static func lineShift(_ index: Int, _ height: CGFloat) -> CGFloat { (CGFloat(index) * height).rounded(.down) - CGFloat(index) * height }

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                // El rabo de una «j» se sale por la izquierda y se corta: con un espacio delante cabe, y la letra no se mueve.
                let hangs = line.hasPrefix("j")
                Text(AttributedString(hangs ? "\u{a0}" + line : line, tracking: spacing))
                    .font(.app(size, weight, width: width))
                    .fixedSize()
                    .padding(.leading, hangs ? -space : 0)
                    .offset(y: AppFont.baselineShift(size, weight, width: width, lineHeight: lineHeight) + Self.lineShift(index, size * lineHeight))
                    .frame(height: size * lineHeight)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lines.joined(separator: " "))
    }

    /// El apretado, en puntos.
    private var spacing: CGFloat { tracking.map { $0 * size } ?? Self.plainTracking }
    private var space: CGFloat { TextFit.width("\u{a0}", font: AppFont.ctFont(size, weight, width: width), tracking: 0) + spacing }
}

extension TallText {
    /// El apretado de la letra pequeña en el dibujo, en em. Las frases, los botones y los títulos tienen el suyo.
    static let small: CGFloat = -0.005
}

/// Un solo renglón: si no cabe encoge hasta `least` y, si ni así, se corta con puntos suspensivos. Las medidas, ya en puntos.
struct TallLine: View {
    var text: String
    var size: CGFloat
    var weight: Double
    var width: CGFloat
    /// En veces el tamaño.
    var least: CGFloat = 0.7
    var tracking: CGFloat = TallText.small
    var lineHeight: CGFloat = 1.2

    var body: some View {
        let fit = TextFit.fit(text, size: size, min: size * least, lines: 1, extraLines: 1, weight: weight, width: max(width, 40),
                              tracking: tracking, lineHeight: lineHeight)
        // La caja, siempre la del tamaño entero: al encoger, el renglón se queda centrado en ella.
        TallText(lines: fit.lines, size: fit.size, weight: weight, tracking: tracking, lineHeight: lineHeight)
            .frame(width: max(width, 40), height: size * lineHeight, alignment: .leading)
    }
}

/// El brillo del canto de arriba (`inset 0 1.5px 1px`), por dentro de la forma. En un lienzo, para que `--render` lo recoja.
struct EdgeLight<S: Shape>: View {
    var shape: S

    var body: some View {
        Canvas { context, size in
            let path = shape.path(in: CGRect(origin: .zero, size: size))
            context.clip(to: path)
            var outside = Path(CGRect(origin: .zero, size: size).insetBy(dx: -20, dy: -20))
            outside.addPath(path.offsetBy(dx: 0, dy: 1.5))
            context.addFilter(.blur(radius: 0.5))
            context.fill(outside, with: .color(.white.opacity(0.4)), style: FillStyle(eoFill: true))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Una sombra de CSS (`0 y blur -inset`), en un lienzo como `DropShadow`, que lleva las medidas del tema. Tal cual, la de un botón
/// de papel (`0 16px 26px -14px`, negra): con la del tema, verde, sobre Bob-0 brillaba.
struct BoxShadow: View {
    var color = Color.black.opacity(0.6)
    /// El de las esquinas de lo que da la sombra.
    var radius: CGFloat
    /// Hacia abajo; en negativo, hacia arriba.
    var y: CGFloat = 16
    var blur: CGFloat = 26
    var inset: CGFloat = 14
    /// Debajo de un cristal no se pinta: se vería a través.
    var isHollow = false

    static let navy = Color(.sRGB, red: 44 / 255, green: 72 / 255, blue: 136 / 255)

    var body: some View {
        let room = blur + abs(y)
        Canvas { context, size in
            let box = CGRect(x: room, y: room, width: size.width - 2 * room, height: size.height - 2 * room)
            guard box.width > 2 * inset, box.height > 2 * inset, size.width > 2 * room, size.height > 2 * room else { return }
            if isHollow {
                var outside = Path(CGRect(origin: .zero, size: size))
                outside.addPath(Path(roundedRect: box, cornerRadius: min(radius, box.width / 2, box.height / 2), style: .circular))
                context.clip(to: outside, style: FillStyle(eoFill: true))
            }
            let shade = box.insetBy(dx: inset, dy: inset).offsetBy(dx: 0, dy: y)
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: blur / 2))
                layer.fill(Path(roundedRect: shade, cornerRadius: min(max(radius - inset, 0), shade.width / 2, shade.height / 2), style: .circular), with: .color(color))
            }
        }
        .padding(-room)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// La sombra hacia arriba de lo que se apila (`0 -8px 26px -8px`): lo de detrás queda detrás.
struct LiftShadow: View {
    var radius: CGFloat
    private static let blur: CGFloat = 13, inset: CGFloat = 8, room: CGFloat = 40

    var body: some View {
        Canvas { context, size in
            let box = CGRect(x: Self.room + Self.inset, y: Self.room + Self.inset - 8, width: size.width - 2 * (Self.room + Self.inset),
                             height: size.height - 2 * (Self.room + Self.inset))
            guard size.width > 2 * (Self.room + Self.inset), size.height > 2 * (Self.room + Self.inset) else { return }
            context.addFilter(.blur(radius: Self.blur))
            context.fill(Path(roundedRect: box, cornerRadius: min(radius, box.width / 2, box.height / 2), style: .circular),
                         with: .color(Color(.sRGB, red: 52 / 255, green: 20 / 255, blue: 4 / 255, opacity: 0.34)))
        }
        .padding(-Self.room)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// La flecha de «Pregúntame algo», con el trazo del dibujo (caja de 24).
struct UpArrowGlyph: View {
    var size: CGFloat

    var body: some View {
        let u = size / 24
        Path { p in
            p.move(to: CGPoint(x: 12 * u, y: 19 * u))
            p.addLine(to: CGPoint(x: 12 * u, y: 5 * u))
            p.move(to: CGPoint(x: 5.5 * u, y: 11.5 * u))
            p.addLine(to: CGPoint(x: 12 * u, y: 5 * u))
            p.addLine(to: CGPoint(x: 18.5 * u, y: 11.5 * u))
        }
        .stroke(style: StrokeStyle(lineWidth: 2.6 * u, lineCap: .round, lineJoin: .round))
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// La flecha de «Volver», con el trazo del dibujo (caja de 24).
struct BackGlyph: View {
    var size: CGFloat

    var body: some View {
        let u = size / 24
        Path { p in
            p.move(to: CGPoint(x: 14.5 * u, y: 5.5 * u))
            p.addLine(to: CGPoint(x: 8 * u, y: 12 * u))
            p.addLine(to: CGPoint(x: 14.5 * u, y: 18.5 * u))
        }
        .stroke(style: StrokeStyle(lineWidth: 2.6 * u, lineCap: .round, lineJoin: .round))
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Los tres mandos del botón de editar, con el trazo del dibujo (caja de 24).
struct SlidersGlyph: View {
    var size: CGFloat

    var body: some View {
        let u = size / 24
        Path { p in
            for (x0, x1, y) in [(3.5, 13.0, 6.5), (18, 20.5, 6.5), (3.5, 6, 12), (11, 20.5, 12), (3.5, 13, 17.5), (18, 20.5, 17.5)] {
                p.move(to: CGPoint(x: x0 * u, y: y * u))
                p.addLine(to: CGPoint(x: x1 * u, y: y * u))
            }
            for (x, y) in [(15.5, 6.5), (8.5, 12), (15.5, 17.5)] {
                p.addEllipse(in: CGRect(x: (x - 2.3) * u, y: (y - 2.3) * u, width: 4.6 * u, height: 4.6 * u))
            }
        }
        .stroke(style: StrokeStyle(lineWidth: 2 * u, lineCap: .round, lineJoin: .round))
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Lo que elige el menú de mantener pulsado cuando quita o mueve su propia pieza. iPadOS deja la pieza levantada encima
/// hasta seis décimas después de tocar: si todo se mueve ya, la que se va tapa a la que baja y desaparece de golpe.
@MainActor func afterMenu(_ action: @escaping () -> Void) {
    #if os(iOS)
    Task {
        try? await Task.sleep(for: .milliseconds(700))
        action()
    }
    #else
    action()
    #endif
}

extension View {
    /// En ese rectángulo de la ventana, dentro de un `ZStack` que la ocupa entera. El contenido, desde arriba a la izquierda.
    /// Las marcas del personaje (`personaSlot`) van antes, sobre una vista con su `frame`.
    func padPlace(_ rect: CGRect) -> some View {
        frame(width: max(rect.width, 0), height: max(rect.height, 0), alignment: .topLeading).position(x: rect.midX, y: rect.midY)
    }

    /// Al mantener pulsado se levanta con esa forma. El menú va antes de colocar: si no, se levanta la ventana entera.
    @ViewBuilder func liftedShape(_ radius: CGFloat) -> some View {
        #if os(macOS)
        self
        #else
        contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: radius, style: .circular))
        #endif
    }

    /// Hacia dónde mira en reposo, en puntos de la ventana.
    func personaGaze(_ point: CGPoint) -> some View {
        background(alignment: .topLeading) {
            Color.clear.frame(width: 2, height: 2).personaSlot(.rest).position(x: point.x, y: point.y).accessibilityHidden(true)
        }
    }

    /// Cómo entra un bloque: sube 24 y aparece, uno detrás de otro cada 0,05 s. `still`: la hora o el número, sin moverse.
    func tallPiece(_ turn: Int = 0, still: Bool = false) -> some View { modifier(TallPiece(turn: turn, still: still)) }
}

private struct TallPiece: ViewModifier {
    var turn: Int
    var still: Bool
    @Environment(\.piecePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // Lo que se va desaparece antes de que llegue lo nuevo.
        let delay = 0.11 + Double(turn) * 0.05
        let animation: Animation = phase == .leaving ? .easeOut(duration: 0.11) : reduceMotion ? .easeOut(duration: 0.3) : .stage(0.35).delay(delay)
        content
            .opacity(phase == .shown ? 1 : 0)
            .offset(y: phase == .waiting && !still && !reduceMotion ? 24 : 0)
            .animation(animation, value: phase)
    }
}

extension AnyTransition {
    /// Un texto por otro en el mismo sitio: lo de antes se va antes de que llegue lo nuevo, y a medias no se leen los dos encimados.
    static var blockFace: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.22).delay(0.1)), removal: .opacity.animation(.easeOut(duration: 0.1)))
    }
}

/// Los ojos se tocan y abren Preguntar; el cuerpo, no. Va el primero en el `ZStack`: donde pise otra cosa, gana la otra.
struct TallEyes: View {
    var model: WindowModel
    var rect: CGRect

    var body: some View {
        Button { model.askResting() } label: { Color.clear.contentShape(Rectangle()).modifier(WatchedFocus()) }
            .buttonStyle(.plain)
            .padPlace(rect)
            .accessibilityLabel("Preguntar a \(model.app.settings.spokenCharacterName)")
    }
}

extension TallStage {
    /// Bob-0 de cuerpo entero con los números de `MEDIDAS.md`: cima y ojos se cuentan desde la barra.
    /// `eyes`: la esquina de arriba a la izquierda del primer ojo.
    func bob(top: CGFloat, cx: CGFloat, left: CGFloat, right: CGFloat? = nil, curve: CGFloat, eyes: CGPoint, eye: CGFloat = 146,
             lid: Double = -8, seconds: Double = 0.44) -> TallPose {
        TallPose(cx: mid(cx), top: up(top), left: pt(left), right: pt(right ?? left), curve: pt(curve),
                 eyes: CGPoint(x: mid(eyes.x), y: up(eyes.y)), eye: pt(eye), lid: lid, seconds: seconds)
    }

    /// Dónde poner lo que mira (`personaSlot(.rest)`) para que la mirada sea la del dibujo: `gaze` es su `data-mira`, de -1 a 1.
    static func target(_ gaze: CGVector, eyes: CGPoint, eye: CGFloat) -> CGPoint {
        // Las cuentas de `PersonaMotion`, al revés.
        let reach = max(eye * 2.2, 130)
        return CGPoint(x: eyes.x + gaze.dx * reach, y: eyes.y + gaze.dy * reach * 0.8)
    }

    static func target(_ gaze: CGVector, of pose: TallPose) -> CGPoint {
        let g = PersonaGeometry.tall(pose, stage: .zero)
        return target(gaze, eyes: CGPoint(x: g.px, y: g.py), eye: g.e)
    }

    static func target(_ gaze: CGVector, ofHead head: CGRect) -> CGPoint {
        let g = PersonaGeometry.peek(head)
        return target(gaze, eyes: CGPoint(x: g.px, y: g.py), eye: g.e)
    }

    /// Lo mismo, para Bob-0 de cuerpo entero (`bob`) con los ojos en `eyes`, en medidas del dibujo.
    func target(_ gaze: CGVector, eyes: CGPoint, eye: CGFloat = 146) -> CGPoint {
        Self.target(gaze, eyes: CGPoint(x: mid(eyes.x) + pt(1.08 * eye), y: up(eyes.y) + pt(0.545 * eye)), eye: pt(eye))
    }

    /// El cuerpo de Hoy (01, 03, 06, 08) y de Preguntar.
    static let bodyTop: CGFloat = 361

    /// Un rectángulo del dibujo, colgado de la barra y centrado (los toques de los ojos).
    func onBody(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: mid(x), y: up(y), width: pt(width), height: pt(height))
    }
}
