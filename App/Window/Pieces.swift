import NimbusCore
import SwiftUI

// MARK: - Lo que solo tiene el Mac

extension View {
    /// La forma del anillo de foco. iPadOS no deja elegirla.
    func focusShape(_ shape: some Shape) -> some View {
        #if os(macOS)
        contentShape(.focusEffect, shape)
        #else
        self
        #endif
    }

    /// Esc. En el iPad, con teclado, lo recoge un botón que no se ve.
    func onEscape(perform action: @escaping () -> Void) -> some View {
        #if os(macOS)
        onExitCommand(perform: action)
        #else
        background {
            Button("", action: action).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
        }
        #endif
    }
}

// Las piezas comunes de todas las pantallas. Medidas y tiempos, de `base.css` del prototipo.

extension Animation {
    /// La curva de movimiento del prototipo (`--va`).
    static func stage(_ duration: Double) -> Animation { .timingCurve(0.25, 0.85, 0.25, 1, duration: duration) }
    /// El rebote de los botones al señalarlos.
    static var springy: Animation { .timingCurve(0.3, 1.35, 0.5, 1, duration: 0.3) }
}

// MARK: - Entrar y salir

enum PiecePhase: Equatable {
    /// Aún no ha entrado.
    case waiting
    case shown
    case leaving
}

extension EnvironmentValues {
    /// La pone `StageView` en cada pantalla.
    @Entry var piecePhase = PiecePhase.shown
}

private struct PieceModifier: ViewModifier {
    var turn: Int
    @Environment(\.piecePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let delay = 0.115 + Double(turn) * 0.038
        // Lo que se va desaparece en 110 ms y lo que llega empieza justo después: nunca se leen dos pantallas a la vez.
        let fade: Animation = phase == .leaving ? .easeOut(duration: 0.11) : reduceMotion ? .easeOut(duration: 0.2) : .stage(0.13).delay(delay)
        let move: Animation? = reduceMotion ? nil : phase == .leaving ? .easeOut(duration: 0.11) : .stage(0.36).delay(delay)
        let y: CGFloat = reduceMotion ? 0 : phase == .waiting ? 56 : phase == .leaving ? 12 : 0
        content
            .opacity(phase == .shown ? 1 : 0)
            .animation(fade, value: phase)
            .offset(y: y)
            .animation(move, value: phase)
    }
}

extension AnyTransition {
    /// Lo que queda con «Reducir movimiento»: aparecer y desaparecer, sin moverse nada.
    static let fade = AnyTransition.opacity.animation(.easeOut(duration: 0.2))
}

extension View {
    /// Sube al entrar la pantalla y baja al salir. `turn`: su turno, 0, 1, 2…
    func piece(_ turn: Int = 0) -> some View { modifier(PieceModifier(turn: turn)) }
}

// MARK: - Materia

/// La sombra de CSS `0 y blur -encoge color`, que SwiftUI no tiene con encogido.
struct DropShadow: View {
    var color: Color
    var radius: CGFloat
    @Environment(\.theme) private var theme

    var body: some View {
        let blur = theme.shadowBlur / 2, inset = theme.shadowInset, y = theme.shadowY
        // Lo que sobresale la sombra por cada lado, para que el lienzo no la corte.
        let room = blur * 2 + y
        // En un lienzo: `--render` no recoge `.blur` y dibuja `.shadow` al revés.
        Canvas { context, size in
            let width = size.width - 2 * (room + inset), height = size.height - 2 * (room + inset)
            // Encogida del todo no hay sombra. `CGRect` da por positivo un alto negativo: se mira antes.
            guard width > 0, height > 0 else { return }
            let box = CGRect(x: room + inset, y: room + inset + y, width: width, height: height)
            context.addFilter(.blur(radius: blur))
            let corner = min(max(radius - inset, 0), box.width / 2, box.height / 2)
            context.fill(Path(roundedRect: box, cornerRadius: corner, style: .circular), with: .color(color))
        }
        .padding(-room)
        .allowsHitTesting(false)
    }
}

/// El degradado de un bloque, con la inclinación de CSS, y el brillo de Claro.
struct PaintFill<S: Shape>: View {
    var paint: Theme.Paint
    var shape: S
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { proxy in
            let w = max(proxy.size.width, 1), h = max(proxy.size.height, 1)
            let angle = theme.tilt * .pi / 180
            let dx = sin(angle), dy = -cos(angle)
            // La longitud de la línea del degradado en CSS: la proyección de la caja sobre el ángulo.
            let half = (abs(w * dx) + abs(h * dy)) / 2
            let start = UnitPoint(x: 0.5 - dx * half / w, y: 0.5 - dy * half / h)
            let end = UnitPoint(x: 0.5 + dx * half / w, y: 0.5 + dy * half / h)
            ZStack {
                LinearGradient(stops: [.init(color: paint.top, location: 0), .init(color: paint.middle, location: 0.58), .init(color: paint.bottom, location: 1)],
                               startPoint: start, endPoint: end)
                if theme.isLight && paint.shadow != .clear {
                    // radial-gradient(90% 52% at 50% 0, …). En un lienzo: `EllipticalGradient` descentrado sale mal en `--render`.
                    let sheen = theme.sheen
                    Canvas { context, size in
                        context.translateBy(x: size.width / 2, y: 0)
                        context.scaleBy(x: size.width * 0.9, y: size.height * 0.52)
                        context.fill(Path(CGRect(x: -1, y: 0, width: 2, height: 2)),
                                     with: .radialGradient(Gradient(colors: [sheen, sheen.opacity(0)]), center: .zero, startRadius: 0, endRadius: 1))
                    }
                }
            }
            .frame(width: w, height: h)
            .clipShape(shape)
        }
        .allowsHitTesting(false)
    }
}

/// El fondo de un bloque o de una cápsula: degradado, brillo y sombra.
struct BlockBackground: View {
    var tone: Tone
    /// Nil: el del tema.
    var radius: CGFloat?
    @Environment(\.theme) private var theme

    var body: some View {
        let paint = theme.paint(tone), r = radius ?? theme.radius
        ZStack {
            if paint.shadow != .clear { DropShadow(color: paint.shadow, radius: r) }
            PaintFill(paint: paint, shape: RoundedRectangle(cornerRadius: r, style: .circular))
        }
        .accessibilityHidden(true)
    }
}

extension View {
    func blockBackground(_ tone: Tone, radius: CGFloat? = nil) -> some View {
        background(BlockBackground(tone: tone, radius: radius))
    }
}

/// Un bloque: ocupa lo que se le dé, con su texto en la tinta que le toca. El contenido se coloca desde arriba a la izquierda.
struct Block<Content: View>: View {
    var tone: Tone
    var radius: CGFloat?
    @ViewBuilder var content: Content
    @Environment(\.theme) private var theme

    var body: some View {
        content
            .foregroundStyle(theme.paint(tone).ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .blockBackground(tone, radius: radius)
    }
}

/// La cápsula. Punteada (`isLoose`): propuesta, aún sin reservar.
struct Pod<Content: View>: View {
    var tone: Tone
    var isLoose = false
    @ViewBuilder var content: Content
    @Environment(\.theme) private var theme

    var body: some View {
        let paint = theme.paint(tone)
        content
            .foregroundStyle(isLoose ? theme.over : paint.ink)
            .background {
                if isLoose {
                    Capsule(style: .circular).fill(paint.middle.opacity(theme.isLight ? 0.38 : 0.16))
                        .overlay(Capsule(style: .circular).strokeBorder(theme.isLight ? paint.bottom : paint.middle, style: StrokeStyle(lineWidth: 2.5, dash: [6, 4])))
                } else {
                    ZStack {
                        if paint.shadow != .clear { DropShadow(color: paint.shadow, radius: 999) }
                        PaintFill(paint: paint, shape: Capsule(style: .circular))
                    }
                }
            }
    }
}

// MARK: - Botones

struct PillButtonStyle: ButtonStyle {
    enum Kind: Equatable { case normal, soft, veil }
    var kind = Kind.normal
    /// 46, 50, 58 o 66. La letra y el aire salen del alto.
    var height: CGFloat = 46
    var fontSize: CGFloat?
    var padding: CGFloat?
    /// Ocupa todo el ancho que le den.
    var fills = false

    static func fontSize(for height: CGFloat) -> CGFloat { height >= 66 ? 22 : height >= 58 ? 19 : 17 }
    static func padding(for height: CGFloat) -> CGFloat { height >= 66 ? 36 : height >= 58 ? 28 : 22 }

    /// Lo que medirá el botón, para repartir el sitio antes de dibujarlo.
    static func width(_ title: String, height: CGFloat, fontSize: CGFloat? = nil, padding: CGFloat? = nil) -> CGFloat {
        let size = fontSize ?? Self.fontSize(for: height)
        return TextFit.width(title, font: AppFont.ctFont(size, 620), tracking: -0.01 * size) + 2 * (padding ?? Self.padding(for: height))
    }

    func makeBody(configuration: Configuration) -> some View { PillBody(style: self, configuration: configuration) }

    private struct PillBody: View {
        var style: PillButtonStyle
        var configuration: Configuration
        @Environment(\.theme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovering = false

        var body: some View {
            let size = style.fontSize ?? PillButtonStyle.fontSize(for: style.height)
            let fill = style.kind == .normal ? theme.button : style.kind == .soft ? theme.soft : theme.veil
            let ink = style.kind == .normal ? theme.buttonInk : style.kind == .soft ? theme.softInk : theme.over
            configuration.label
                .font(.app(size, 620))
                .tracking(-0.01 * size)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(ink)
                .offset(y: AppFont.baselineShift(size, 620))
                .padding(.horizontal, style.padding ?? PillButtonStyle.padding(for: style.height))
                .frame(maxWidth: style.fills ? .infinity : nil)
                .frame(height: style.height)
                .background(fill, in: Capsule(style: .circular))
                .contentShape(Capsule(style: .circular))
                .focusShape(Capsule(style: .circular))
                .opacity(isEnabled ? 1 : 0.45)
                .scaleEffect(reduceMotion || !isEnabled ? 1 : configuration.isPressed ? 0.98 : isHovering ? 1.035 : 1)
                .animation(.springy, value: isHovering)
                .animation(.springy, value: configuration.isPressed)
                .modifier(WatchedFocus())
                .onHover { isHovering = $0 }
        }
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static func pill(_ kind: PillButtonStyle.Kind = .normal, height: CGFloat = 46, fontSize: CGFloat? = nil, padding: CGFloat? = nil, fills: Bool = false) -> PillButtonStyle {
        PillButtonStyle(kind: kind, height: height, fontSize: fontSize, padding: padding, fills: fills)
    }
}

/// El botón redondo del acento.
struct RoundButton: View {
    var symbol = "arrow.up"
    /// Para VoiceOver.
    var title: String
    var size: CGFloat = 40
    var action: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .bold, design: .rounded))
                .foregroundStyle(theme.accentInk)
                .frame(width: size, height: size)
                .background(theme.accent, in: Circle())
                .focusShape(Circle())
                .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovering && !reduceMotion ? 1.06 : 1)
        .animation(.springy, value: isHovering)
        .onHover { isHovering = $0 }
        .accessibilityLabel(title)
    }
}

// MARK: - El hilo pequeño

/// Dos puntos y una línea que se llena, del color del texto. (No se llama `Thread` para no tapar la de Foundation.)
struct LittleThread: View {
    /// De 0 a 1.
    var progress: Double
    var dot: CGFloat = 16
    /// Cuánto asoma de la bola en cuanto hay algo hecho. Cero: en proporción justa.
    var lead: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Lo lleno, desde el centro de la primera bola.
    static func filled(_ progress: Double, line: CGFloat, dot: CGFloat, lead: CGFloat) -> CGFloat {
        let p = min(max(progress, 0), 1)
        guard p > 0 else { return 0 }
        guard lead > 0, p < 1 else { return p * line }
        // A medias, sin tocar la segunda bola: si no, parece terminado.
        let start = min(dot / 2 + lead, line), end = max(start, line - dot / 2 - 3)
        return start + p * (end - start)
    }

    var body: some View {
        GeometryReader { proxy in
            let line = max(proxy.size.width - dot, 0), thickness = dot * 0.36
            ZStack(alignment: .leading) {
                Rectangle().opacity(0.2).frame(width: line, height: thickness).offset(x: dot / 2)
                Capsule(style: .circular).frame(width: Self.filled(progress, line: line, dot: dot, lead: lead), height: thickness).offset(x: dot / 2)
                Circle().frame(width: dot, height: dot)
                Circle().frame(width: dot, height: dot).offset(x: line)
            }
        }
        .frame(height: dot)
        .animation(reduceMotion ? nil : .stage(0.5), value: progress)
        .accessibilityElement()
        .accessibilityValue("\(Int((min(max(progress, 0), 1) * 100).rounded())) %")
    }
}

// MARK: - La píldora para preguntar

struct AskField: View {
    @Binding var text: String
    var placeholder = "Pregúntame algo"
    var height: CGFloat = 58
    var fontSize: CGFloat = 17
    var leading: CGFloat = 24
    var trailing: CGFloat = 9
    var button: CGFloat = 40
    var onSubmit: (String) -> Void
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @FocusState private var isFocused: Bool
    @State private var isComposing = false

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .leading) {
                if text.isEmpty && !isComposing {
                    Text(placeholder).font(.app(fontSize)).foregroundStyle(theme.paper2).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true)
                }
                // Fuera de pantalla no se dibuja el campo de AppKit.
                if !isRendering {
                    TextField("", text: $text)
                        .textFieldStyle(.plain)
                        .font(.app(fontSize))
                        .foregroundStyle(theme.ink)
                        .tint(theme.ink)
                        .focused($isFocused)
                        .watchesComposing($isComposing, isFocused: isFocused, ink: theme.ink)
                        .onSubmit(submit)
                        .accessibilityLabel(placeholder)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { isFocused = true }
            RoundButton(title: "Preguntar", size: button, action: submit)
        }
        .padding(.leading, leading)
        .padding(.trailing, trailing)
        .frame(height: height)
        .blockBackground(.paper, radius: height / 2)
        .overlay {
            if isFocused {
                Capsule(style: .circular).inset(by: -3.5).stroke(theme.focus, lineWidth: 3).allowsHitTesting(false)
            }
        }
    }

    private func submit() {
        let asked = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        onSubmit(asked)
    }
}

// MARK: - Avisos

/// La cápsula de un aviso, con «Deshacer». La coloca `StageView`.
struct ToastView: View {
    var toast: Toast
    var isSmall: Bool
    /// En el asistente el fondo es el cuerpo oscuro y el aviso va sobre papel.
    var onBody = false
    var close: () -> Void
    @Environment(\.theme) private var theme

    /// Lo que mide en ventanas medianas y grandes, para saber si cabe junto a la navegación.
    static func width(_ toast: Toast) -> CGFloat {
        let undo = toast.undo == nil ? 0 : TextFit.width("Deshacer", font: AppFont.ctFont(15, 660)) + 12
        return TextFit.width(toast.text, font: AppFont.ctFont(15, 560)) + undo + 28
    }

    var body: some View {
        // En Claro, un aviso blanco no se separaría del fondo.
        let inverted = theme.isLight && !onBody
        let ink = inverted ? theme.paper : theme.ink
        let size: CGFloat = isSmall ? 16 : 15
        let height: CGFloat = isSmall ? 54 : 32
        HStack(spacing: 4) {
            Text(toast.text).font(.app(size, 560)).lineLimit(isSmall ? 2 : 1).truncationMode(.middle)
            if isSmall { Spacer(minLength: 8) }
            if let undo = toast.undo {
                Button { undo(); close() } label: {
                    Text("Deshacer").font(.app(size, 660)).underline().padding(.horizontal, 8).frame(height: height).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusShape(Capsule(style: .circular))
                .fixedSize()
                .padding(.trailing, -8)
            }
        }
        .foregroundStyle(ink)
        .padding(.horizontal, isSmall ? 22 : 14)
        .frame(height: height)
        .background {
            ZStack {
                DropShadow(color: theme.shadowTone, radius: height / 2)
                Capsule(style: .circular).fill(inverted ? theme.ink : theme.paper)
            }
        }
    }
}

/// Lo que falla o no es de verdad.
struct StatusPillView: View {
    var pill: StatusPill
    var onBody = false
    var act: () -> Void
    @Environment(\.theme) private var theme

    static let size: CGFloat = 14

    /// Lo que mide, para saber si cabe junto a la navegación.
    static func width(_ pill: StatusPill) -> CGFloat {
        let text = TextFit.width(pill.text, font: AppFont.ctFont(size, 560))
        let action = pill.actionTitle.map { TextFit.width($0, font: AppFont.ctFont(size, 680)) + 14 } ?? 0
        return text + action + 28
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(pill.text).font(.app(Self.size, 560)).lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.leading)
            if let title = pill.actionTitle {
                Button(action: act) {
                    Text(title).font(.app(Self.size, 680)).underline().padding(.horizontal, 4).frame(height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
        }
        .foregroundStyle(onBody ? theme.ink : theme.over)
        .padding(.horizontal, 14)
        .frame(height: 32)
        .background(onBody ? theme.paper : theme.veil, in: Capsule(style: .circular))
    }
}

// MARK: - Texto que cabe

extension AttributedString {
    /// El espaciado de CSS, salvo tras la última letra: con él la caja sale más estrecha que el dibujo y, en una ventana
    /// de verdad, a una «7», una «f» o una «r» les falta el canto. Quien quiera la caja de antes, `.padding(.trailing, tracking)`.
    init(_ text: String, tracking: CGFloat) {
        self.init(text)
        if let last = characters.indices.last { self[startIndex..<last].tracking = tracking }
    }
}

/// Parte un texto en renglones como el prototipo (`text-wrap: balance`): primero a su tamaño, luego encoge hasta un mínimo legible
/// y solo entonces gasta más renglones.
enum TextFit {
    struct Result: Equatable {
        var size: CGFloat
        var lines: [String]
    }

    static func width(_ text: String, font: CTFont, tracking: CGFloat = 0) -> CGFloat {
        let attributed = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let line = CTLineCreateWithAttributedString(attributed)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) + tracking * CGFloat(text.count)
    }

    /// - Parameters:
    ///   - extraMin: hasta dónde encoge ya con renglones de más. Nil: `min`.
    ///   - tracking: en em. `lineHeight`: en veces el tamaño.
    ///   - prefersTwo: un título de varias palabras va en dos renglones aunque quepa en uno, como en el prototipo: llena su bloque.
    static func fit(_ text: String, size: CGFloat, min minSize: CGFloat, lines: Int = 2, extraLines: Int = 3, weight: Double,
                    extraMin: CGFloat? = nil, width: CGFloat, height: CGFloat = .infinity, tracking: CGFloat = 0, lineHeight: CGFloat = 1.2,
                    prefersTwo: Bool = false) -> Result {
        let words = text.split(separator: " ").map(String.init)
        guard !words.isEmpty, width > 0 else { return Result(size: size, lines: text.isEmpty ? [] : [text]) }
        let floor = Swift.min(minSize, size)
        let splits = prefersTwo && lines > 1 && words.count > 2 && text.count > 15

        func attempt(_ s: CGFloat, _ limit: Int) -> [String]? {
            let font = AppFont.ctFont(s, weight)
            func measure(_ t: String) -> CGFloat { Self.width(t, font: font, tracking: tracking * s) }
            guard words.allSatisfy({ measure($0) <= width }) else { return nil }
            let wrapped = wrap(words, width, measure)
            guard wrapped.count <= limit, CGFloat(wrapped.count) * s * lineHeight <= height + 0.5 else { return nil }
            if splits, wrapped.count == 1, 2 * s * lineHeight <= height + 0.5 { return balance(words, width, 2, measure) }
            return balance(words, width, wrapped.count, measure)
        }

        var s = size
        while s >= floor {
            if let found = attempt(s, lines) { return Result(size: s, lines: found) }
            s -= 1
        }
        // Más renglones: con la letra lo más grande que quepa sin pasar de un término medio.
        let lowest = Swift.min(extraMin ?? floor, floor)
        s = Swift.max(lowest, ((size + floor) / 2).rounded())
        while s >= lowest {
            if let found = attempt(s, extraLines) { return Result(size: s, lines: found) }
            s -= 1
        }
        // No cabe de ninguna manera: se corta al final.
        let font = AppFont.ctFont(lowest, weight)
        func measure(_ t: String) -> CGFloat { Self.width(t, font: font, tracking: tracking * lowest) }
        let room = height.isFinite ? Swift.max(1, Int((height + 0.5) / (lowest * lineHeight))) : extraLines
        let limit = Swift.min(extraLines, room)
        var cut = wrap(words, width, measure)
        let overflows = cut.count > limit
        cut = Array(cut.prefix(limit))
        for i in cut.indices where measure(cut[i]) > width || (overflows && i == cut.count - 1) {
            var line = cut[i]
            while !line.isEmpty && measure(line + "…") > width { line.removeLast() }
            // Sin coma ni dos puntos colgando delante de los puntos suspensivos.
            cut[i] = line.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:")) + "…"
        }
        return Result(size: lowest, lines: cut)
    }

    private static func wrap(_ words: [String], _ width: CGFloat, _ measure: (String) -> CGFloat) -> [String] {
        var lines: [String] = []
        for word in words {
            if let last = lines.last, measure(last + " " + word) <= width {
                lines[lines.count - 1] = last + " " + word
            } else {
                lines.append(word)
            }
        }
        return lines
    }

    /// El ancho más estrecho que mantiene el mismo número de renglones los deja parejos.
    private static func balance(_ words: [String], _ width: CGFloat, _ count: Int, _ measure: (String) -> CGFloat) -> [String] {
        guard count > 1 else { return [words.joined(separator: " ")] }
        var low = words.map(measure).max() ?? 0, high = width
        while high - low > 1 {
            let middle = (low + high) / 2
            if wrap(words, middle, measure).count > count { low = middle } else { high = middle }
        }
        let lines = wrap(words, high, measure)
        // Como el navegador con el que se aprobó: antes que dejar una palabra sola al final, baja también la anterior,
        // si cabe y los renglones no quedan mucho más desparejos.
        if count == 2, words.count > 3, lines.last == words.last {
            let other = [words.dropLast(2).joined(separator: " "), words.suffix(2).joined(separator: " ")]
            func raggedness(_ lines: [String]) -> CGFloat { lines.reduce(0) { $0 + pow(width - measure($1), 2) } }
            if measure(other[1]) <= width, raggedness(other) - raggedness(lines) < 10_000 { return other }
        }
        return lines
    }
}

/// Renglones ya partidos, con el interlineado de CSS (que puede ser menor que el de la letra).
struct FittedText: View {
    var fit: TextFit.Result
    var weight: Double
    /// En em.
    var tracking: CGFloat = 0
    /// En veces el tamaño.
    var lineHeight: CGFloat = 1.2
    var alignment = HorizontalAlignment.leading
    var isHeader = false

    var height: CGFloat { CGFloat(fit.lines.count) * fit.size * lineHeight }

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            ForEach(Array(fit.lines.enumerated()), id: \.offset) { _, line in
                Text(AttributedString(line, tracking: tracking * fit.size))
                    .font(.app(fit.size, weight))
                    .fixedSize()
                    .padding(.trailing, tracking * fit.size)
                    .offset(y: AppFont.baselineShift(fit.size, weight, lineHeight: lineHeight))
                    .frame(height: fit.size * lineHeight)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fit.lines.joined(separator: " "))
        .accessibilityAddTraits(isHeader ? [.isStaticText, .isHeader] : .isStaticText)
    }
}
