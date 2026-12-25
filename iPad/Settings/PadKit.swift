import NimbusCore
import SwiftUI

// Las piezas que comparten los Ajustes del iPad y la entrada en Google. Las medidas son las de los dibujos (834 × 1194).

extension EnvironmentValues {
    /// Pantalla partida: letra más pequeña y los botones uno debajo de otro.
    @Entry var isPadNarrow = false
}

/// La letra más grande, sin pasar de `size`, con la que caben todos los renglones: así salen del mismo tamaño.
func padTitleSize(_ title: String, _ size: CGFloat, _ weight: Double, width: CGFloat) -> CGFloat {
    let font = AppFont.ctFont(100, weight)
    let widest = title.split(separator: "\n").map { TextFit.width(String($0), font: font, tracking: -2.6) }.max() ?? 0
    return widest > 0 ? min(size, (width / widest * 100).rounded(.down)) : size
}

/// Un texto con la letra de la app.
struct PadText: View {
    var text: String
    private var full: CGFloat
    var weight: Double = 520
    var color: Color?
    var lines: Int?
    @Environment(\.isPadNarrow) private var isNarrow

    init(_ text: String, _ size: CGFloat, _ weight: Double = 520, color: Color? = nil, lines: Int? = nil) {
        self.text = text; self.full = size; self.weight = weight; self.color = color; self.lines = lines
    }

    private var size: CGFloat { isNarrow ? full > 40 ? max(34, full * 0.55) : min(full, 22) : full }

    var body: some View {
        // Sin color, el de quien lo lleva.
        if let color { block.foregroundStyle(color) } else { block }
    }

    @ViewBuilder private var block: some View {
        // Los titulares de dos renglones van más juntos que lo que pide la letra, y SwiftUI no encoge el interlineado.
        if full >= 50 && text.contains("\n") {
            VStack(alignment: .leading, spacing: 0) {
                // El alto fijo va fuera: si no, la letra se encoge para caber en él.
                ForEach(Array(text.split(separator: "\n").enumerated()), id: \.offset) {
                    line(String($1)).lineLimit(1).fixedSize(horizontal: false, vertical: true).frame(height: size * 1.03)
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            line(text).lineSpacing(0.04 * size).lineLimit(lines).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(.app(size, weight))
            .tracking((weight >= 560 && size > 40 ? -0.026 : -0.006) * size)
            .minimumScaleFactor(lines == nil ? 1 : 0.55)
    }
}

/// La cápsula que se pulsa.
struct PadButton: View {
    enum Kind { case main, paper, soft, veil, eye, glass }
    var title: String
    var kind = Kind.main
    var height: CGFloat = 76
    var size: CGFloat = 28
    /// Nil: todo el ancho que le den.
    var width: CGFloat?
    var chevron = false
    var isCurrent = false
    /// Con un teclado, también con Esc.
    var isCancel = false
    var action: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.isPadNarrow) private var isNarrow

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                PadText(title, size, 620, lines: 1)
                if chevron { Chevron(size: size) }
            }
            .padding(.horizontal, 22)
            .frame(maxWidth: isNarrow ? .infinity : width ?? .infinity)
            .frame(height: height)
            .foregroundStyle(ink)
            .background(fill, in: Capsule(style: .circular))
            .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(Sinking())
        .keyboardShortcut(isCancel ? .cancelAction : nil)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private var fill: Color {
        switch kind {
        case .main: theme.button
        // Sobre papel y sobre los bloques de color.
        case .paper: theme.ink.opacity(0.09)
        case .soft: theme.soft
        case .veil: theme.veil
        case .eye: theme.eye
        case .glass: theme.eye.opacity(0.11)
        }
    }

    private var ink: Color {
        switch kind {
        case .main: theme.buttonInk
        case .paper: theme.ink
        case .soft: theme.softInk
        case .veil: theme.over
        case .eye: theme.ink
        case .glass: theme.eye
        }
    }

    private struct Sinking: ButtonStyle {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .opacity(isEnabled ? configuration.isPressed ? 0.8 : 1 : 0.45)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
                .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
        }
    }
}

struct Chevron: View {
    var size: CGFloat = 24
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: size * 0.8, weight: .bold)).opacity(0.7).accessibilityHidden(true)
    }
}

/// Lo que va en fila y, en una ventana estrecha, uno debajo de otro.
struct PadRow<Content: View>: View {
    var spacing: CGFloat = 16
    @ViewBuilder var content: Content
    @Environment(\.isPadNarrow) private var isNarrow

    var body: some View {
        let layout = isNarrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: spacing))
        layout { content }
    }
}

/// Un enlace en letra pequeña con sitio para el dedo.
struct PadWebLink: View {
    var title: String
    var url: URL
    var size: CGFloat = 21
    var body: some View {
        Link(destination: url) { PadText(title, size, 620).underline().frame(minHeight: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
    }
}

/// El interruptor grande: 118 × 66.
struct PadSwitch: View {
    var title: String
    var isOn: Bool
    var action: (Bool) -> Void
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button { action(!isOn) } label: {
            Capsule(style: .circular).fill(isOn ? theme.button : theme.ink.opacity(0.2))
                .frame(width: 118, height: 66)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle().fill(isOn ? theme.buttonInk : theme.paper).frame(width: 52, height: 52).padding(7)
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isOn)
        }
        .buttonStyle(.plain)
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "Activado" : "Desactivado")
        .accessibilityAddTraits(.isButton)
    }
}

/// Un bloque de los Ajustes. Crece con lo que lleva y como mínimo mide lo del dibujo.
struct PadBlock<Content: View>: View {
    var tone: Tone
    var minHeight: CGFloat = 0
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content
    @Environment(\.theme) private var theme
    @Environment(\.isPadNarrow) private var isNarrow

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(.horizontal, isNarrow ? 24 : 36).padding(.vertical, isNarrow ? 22 : 28)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
            .foregroundStyle(theme.paint(tone).ink)
            .blockBackground(tone, radius: theme.isLight ? 48 : 36)
    }
}

/// El personaje quieto de una pantalla de Ajustes: asomado en una caja, o llenándola con los ojos donde se diga.
struct PadBob: View {
    enum Mood { case calm, happy, worried }
    var pose: Persona.Pose
    var rest: CGPoint
    var mood = Mood.calm
    @State private var persona = Persona()

    var body: some View {
        PersonaView(persona: persona)
            .onChange(of: pose, initial: true) {
                persona.move(to: pose, animated: false)
                persona.rest(on: rest)
            }
            .onChange(of: mood, initial: true) {
                persona.worry(mood == .worried)
                if mood == .happy { persona.smile(for: 86400) }
            }
            .ignoresSafeArea()
    }
}

/// Las cuatro pantallas y «Pregúntame algo», abajo, como en el resto de la app.
struct PadBar: View {
    var go: (Screen) -> Void
    var ask: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(Screen.tabs.enumerated()), id: \.element) { index, tab in
                    if index > 0 { Spacer(minLength: 0) }
                    Button { go(tab) } label: {
                        PadText(tab.title, 21, 570, color: theme.over, lines: 1)
                            .fixedSize().padding(.horizontal, 20).frame(height: 56).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(6)
            .frame(maxWidth: 436)
            .background(theme.veil, in: Capsule(style: .circular))
            .layoutPriority(1)
            Spacer(minLength: 16)
            Button(action: ask) {
                HStack {
                    PadText("Pregúntame algo", 21, color: theme.paper2, lines: 1)
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.up").font(.system(size: 20, weight: .bold))
                        .foregroundStyle(theme.accentInk).frame(width: 48, height: 48).background(theme.accent, in: Circle())
                }
                .padding(.leading, 28).padding(.trailing, 10)
                .frame(maxWidth: 474).frame(height: 68)
                .background(theme.paper, in: Capsule(style: .circular))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Pregúntame algo")
        }
    }
}

/// «Volver», arriba a la izquierda.
struct PadBack: View {
    var action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.left").font(.system(size: 19, weight: .bold))
                PadText("Volver", 23, 620, lines: 1)
            }
            .foregroundStyle(theme.over)
            .frame(width: 156, height: 60)
            .background(theme.veil, in: Capsule(style: .circular))
            .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
    }
}

/// El bloque con un campo donde se escribe: el que tiene que quedar encima del teclado.
enum PadField { static let block = "campo" }

/// La forma de 21: «Volver», Bob-0, un título y debajo uno o varios bloques. En apaisado, los bloques van en columnas.
struct PadPage<Content: View>: View {
    var title: String
    var titleSize: CGFloat = 92
    /// Dónde empiezan los bloques en apaisado.
    var wideTop: CGFloat = 214
    var back: () -> Void
    var go: (Screen) -> Void
    var ask: () -> Void
    @ViewBuilder var content: (_ wide: Bool) -> Content
    @Environment(\.theme) private var theme
    /// El alto de la ventana, con teclado o sin él.
    @State private var full: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            // Con el teclado se va la barra de abajo, como en el resto de la app, y en apaisado la cabecera se encoge:
            // si no, del campo donde se escribe se veía medio.
            let typing = h < full - 100
            let wide = w > max(h, full), narrow = w < 680, low = wide && typing
            let head: CGFloat = low ? 104 : wide ? 250 : narrow ? 170 : 330
            let top: CGFloat = low ? 108 : wide ? wideTop : narrow ? 206 : 320
            ZStack(alignment: .topLeading) {
                StageGround(isMoving: false)
                PadBob(pose: .peek(CGRect(x: w - head - (narrow ? 20 : 46), y: wide ? 24 : 58, width: head, height: head * 0.94)),
                       rest: CGPoint(x: w / 2, y: h * 0.6))
                PadBack(action: back).offset(x: 20, y: wide ? 30 : 46)
                PadText(title, low ? 48 : wide ? min(titleSize, 84) : titleSize, theme.titleWeight, color: theme.over, lines: 1)
                    .frame(width: max(0, w - head - (low ? 270 : narrow ? 60 : 90)), alignment: .leading)
                    .offset(x: low ? 200 : narrow ? 26 : 39, y: low ? 31 : wide ? 96 : narrow ? 130 : 170 - (titleSize - 92) * 0.75)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 2) {
                    ScrollViewReader { reader in
                        ScrollView {
                            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
                            layout { content(wide) }.padding(.horizontal, 20).padding(.bottom, 14)
                        }
                        .scrollIndicators(.hidden)
                        .scrollDismissesKeyboard(.interactively)
                        // El sistema solo deja a la vista el renglón: cuando acaba, se sube el bloque entero.
                        .task(id: typing) {
                            guard typing else { return }
                            try? await Task.sleep(for: .milliseconds(350))
                            withAnimation(.easeOut(duration: 0.25)) { reader.scrollTo(PadField.block, anchor: .top) }
                        }
                    }
                    if !narrow && !typing { PadBar(go: go, ask: ask).padding(.horizontal, 20) }
                }
                .padding(.top, top)
                .padding(.bottom, typing ? 0 : narrow ? 12 : 26)
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .environment(\.isPadNarrow, narrow)
        }
        .ignoresSafeArea(.container)
        .background {
            // El fondo, también por debajo del teclado, que se transparenta.
            StageGround(isMoving: false).ignoresSafeArea()
            GeometryReader { Color.clear.onChange(of: $0.size.height, initial: true) { full = $1 } }.ignoresSafeArea()
        }
    }
}

/// La plantilla de 27: Bob-0 grande y un bloque con una frase, un detalle y uno o dos botones.
struct PadTemplate<Extra: View>: View {
    var tone: Tone
    var title: String
    var titleSize: CGFloat = 118
    var detail = ""
    var mood = PadBob.Mood.calm
    var primary: String
    var secondary: String?
    /// La barra de abajo, como en 27. En la primera vez no va.
    var bar: PadBar?
    var onPrimary: () -> Void
    var onSecondary: () -> Void = {}
    @ViewBuilder var extra: Extra
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let wide = w > h, narrow = w < 680
            // Con pasos el bloque sube más: la cabeza es menor para que los ojos queden por encima.
            let head = wide ? min(w * 0.36, 440) : min(w * 0.72, narrow ? h * 0.28 : .infinity, Extra.self == EmptyView.self ? 600 : 510)
            let block = wide ? w - head - 80 : w - (narrow ? 24 : 40)
            let inset: CGFloat = narrow ? 24 : 36
            let below: CGFloat = bar == nil || narrow ? 26 : 110
            ZStack(alignment: .topLeading) {
                StageGround(isMoving: false)
                PadBob(pose: .peek(CGRect(x: wide ? 30 : (w - head) / 2, y: wide ? bar == nil ? h - head * 0.82 : h - below - head * 0.94 : narrow && h < 800 ? 40 : 78, width: head, height: head * 0.94)),
                       rest: CGPoint(x: wide ? w : w * 0.3, y: h * 0.8), mood: mood)
                ScrollView {
                    VStack(alignment: .leading, spacing: narrow ? 14 : 18) {
                        PadText(title, padTitleSize(title, titleSize, theme.titleWeight, width: (block - 2 * inset) / (narrow ? 0.55 : 1)), theme.titleWeight,
                                lines: title.contains("\n") ? 2 : 1)
                            .accessibilityAddTraits(.isHeader)
                        if !detail.isEmpty { PadText(detail, 30, color: theme.paint(tone).ink2) }
                        extra
                        Spacer(minLength: 0)
                        PadRow {
                            PadButton(title: primary, height: 88, size: 31, action: onPrimary)
                            if let secondary {
                                PadButton(title: secondary, kind: tone == .paper ? .paper : .soft, height: 88, size: 28, width: 264, isCancel: true, action: onSecondary)
                            }
                        }
                        .padding(.horizontal, -8)
                    }
                    .padding(.horizontal, inset).padding(.top, narrow ? 28 : 46).padding(.bottom, 28)
                    .frame(width: block, alignment: .topLeading)
                    // En vertical empieza donde en el dibujo, haya barra o no.
                    .frame(minHeight: wide ? 536 : narrow ? 0 : 646 - below, alignment: .top)
                    .foregroundStyle(theme.paint(tone).ink)
                    .blockBackground(tone, radius: theme.isLight ? 48 : 36)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.trailing, wide ? 20 : 0)
                    .padding(.bottom, wide && bar == nil ? 0 : below)
                    .frame(maxWidth: .infinity, minHeight: h, alignment: wide ? .trailing : .bottom)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                if let bar, !narrow { bar.padding(.horizontal, 20).padding(.bottom, 26).frame(width: w, height: h, alignment: .bottom) }
            }
            .frame(width: w, height: h)
            .environment(\.isPadNarrow, narrow)
        }
        .ignoresSafeArea(.container)
    }
}

/// Pasos con su número, para «Ver cómo» y «Cómo se renueva».
struct PadSteps: View {
    var steps: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 22) {
                    PadText("\(index + 1)", 58, 650).fixedSize().frame(width: 36, alignment: .leading)
                    PadText(step, 26)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
