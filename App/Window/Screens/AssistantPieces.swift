#if os(macOS)
import AppKit
#endif
import NimbusAI
import NimbusCore
import SwiftUI
#if !os(macOS)
import UIKit
#endif

/// Lo que se escribe sobre el cuerpo: `--ojo` sobre `--cuerpo`, y las láminas que salen de mezclarlos.
struct BodyInk {
    var eye: Color
    var body: Color
    var tint: Color
    var glass: Color
    var glassHover: Color
    var hollow: Color
    var voice: Color
    var shadow: Color
    /// El naranja de lo punteado, que en Claro sale pálido sobre el cuerpo.
    var looseOrange: Color?

    init(_ theme: Theme) {
        let glint = theme.isLight ? Color.white : Color(.sRGB, red: 205 / 255, green: 240 / 255, blue: 228 / 255)
        eye = theme.eye
        body = theme.body
        tint = theme.ink
        glass = theme.body.mix(with: glint, by: 0.14, in: .perceptual)
        glassHover = theme.body.mix(with: glint, by: 0.21, in: .perceptual)
        hollow = glint.opacity(0.10)
        voice = theme.body.mix(with: theme.eye, by: 0.84, in: .perceptual)
        // La sombra cae sobre el cuerpo, no sobre el fondo.
        shadow = theme.isLight ? Color(.sRGB, red: 12 / 255, green: 16 / 255, blue: 48 / 255, opacity: 0.5) : .black.opacity(0.55)
        looseOrange = theme.isLight ? Color(.sRGB, red: 1, green: 174 / 255, blue: 133 / 255) : nil
    }
}

// MARK: - El texto y lo de debajo

struct AssistantContent: View {
    var model: WindowModel
    var scene: AssistantScene
    var layout: AssistantLayout
    var ink: BodyInk
    var stones: [CGRect]
    var focus: FocusState<AssistantFocus?>.Binding
    @Environment(\.isPad) private var isPad
    /// Lo que mide todo lo de debajo de la frase.
    @State private var below: CGFloat = 0

    /// En el iPad el aviso ocupa el campo de preguntar, como en las otras pantallas; si no hay campo o se está escribiendo en él, la frase.
    /// En la partida con el teclado, al lado de los ojos no cabría.
    private var toastIsInField: Bool {
        scene.field != nil && (scene.key != "ask" && focus.wrappedValue != .field || scene.phrase.isEmpty || layout.phraseIsBeside && layout.size == .small)
    }

    var body: some View {
        let width = layout.width
        let size = layout.phraseSize * (scene.phraseScale ?? AssistantText.scale(scene.phrase))
        let bottomY = layout.window.height - layout.bottom
        let phrase = AssistantText.phrase(scene.phrase, size: size, width: width, maxX: layout.window.width, left: layout.pad,
                                          bottomY: bottomY - below, ceiling: layout.ceiling(withThread: scene.thread != nil), stones: stones)

        // Lo que se desplaza no sube hasta los ojos: lo que queda entre ellos y los botones, menos la frase.
        let room = bottomY - layout.ceiling(withThread: scene.thread != nil) - actionsHeight - (scene.phrase.isEmpty || layout.phraseIsBeside ? 0 : phraseRoom(size)) - (layout.isTight ? 16 : 0)

        VStack(alignment: .leading, spacing: 0) {
            if !scene.phrase.isEmpty, !layout.phraseIsBeside {
                FittedText(fit: phrase, weight: 570, tracking: -0.036, lineHeight: 0.98, isHeader: true)
                    .foregroundStyle(ink.eye)
                    .offset(x: (layout.isPadTall ? 0 : layout.isPadKeyboard ? -0.012 : -0.04) * phrase.size)
                    .modifier(PadToastPlace(model: model, isOn: !toastIsInField && scene.kind != .sleep))
                    .transition(isPad ? .blockFace : .opacity)
            }
            VStack(alignment: .leading, spacing: 0) {
                if !scene.detail.isEmpty, !layout.isPadLetter { detail }
                extra(room: max(room - aboutHeight, 56))
                if !scene.buttons.isEmpty || scene.field != nil, !layout.isPadLetter { actions.transition(isPad ? .blockFace : .opacity) }
            }
            .frame(width: width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { below = $0 }
        }
        .frame(width: width, alignment: .leading)
        .overlay(alignment: .bottomLeading) {
            if !scene.links.isEmpty, !linksInRow {
                if layout.isTallTalk { tallPie } else { pie.offset(y: linkHeight / 2 + 16 + (layout.size == .small ? 6 : 8)) }
            }
        }
        .padding(.leading, layout.pad)
        .padding(.bottom, layout.bottom)
        .frame(width: layout.window.width, height: layout.window.height, alignment: .bottomLeading)
        .overlay(alignment: .topLeading) { if layout.phraseIsBeside { phraseBeside.transition(.blockFace) } }
        .overlay(alignment: .topLeading) { if layout.isPadLetter { letterButtons.transition(.blockFace) } }
    }

    /// El dibujo 24. El papel sigue siendo la misma vista, solo que más arriba: rehecha, perdería el teclado al girar.
    private var letterButtons: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(scene.buttons.prefix(2).enumerated()), id: \.element.id) { i, b in
                let box = i == 0 ? layout.padRect(818, 302, 196, 76) : layout.padRect(1026, 302, 124, 76)
                button(b, fills: true, font: (i == 0 ? 28 : 25) * layout.padScale, padding: 14 * layout.padScale)
                    .frame(width: box.width)
                    .offset(x: box.minX, y: box.minY)
            }
        }
    }

    @ViewBuilder private var phraseBeside: some View {
        let box = layout.beside(stones)
        let k = layout.padScale
        if layout.isPadLetter {
            // Con algo que contar (su correo, un aviso, un fallo), la frase encoge y lo deja debajo.
            let size = (scene.detail.isEmpty ? 78 : 46) * k
            VStack(alignment: .leading, spacing: 8 * k) {
                FittedText(fit: TextFit.fit(scene.phrase, size: size, min: 20, lines: 1, extraLines: 2, weight: 570, width: box.width, tracking: -0.036, lineHeight: 0.98),
                           weight: 570, tracking: -0.036, lineHeight: 0.98, isHeader: true)
                    .foregroundStyle(ink.eye)
                if !scene.detail.isEmpty {
                    FittedText(fit: TextFit.fit(scene.detail, size: 22 * k, min: 16, lines: 2, extraLines: 3, weight: 470, width: box.width, tracking: -0.006, lineHeight: 1.24),
                               weight: 470, tracking: -0.006, lineHeight: 1.24)
                        .foregroundStyle(ink.eye)
                }
            }
            .modifier(PadToastPlace(model: model, isOn: !toastIsInField))
            .frame(width: box.width, height: box.height, alignment: .leading)
            .offset(x: box.minX, y: box.minY)
        } else if box.width >= (scene.isPaper ? 130 : 100), !scene.phrase.isEmpty {
            // En una ventana muy estrecha no cabe: mandan el papel y los botones. Una respuesta no se calla: en letra pequeña.
            FittedText(fit: TextFit.fit(scene.phrase, size: min(layout.phraseSize, box.height * 0.8), min: 20, lines: 1, extraLines: scene.isPaper ? 2 : 4, weight: 570,
                                        extraMin: scene.isPaper ? nil : 14, width: box.width, height: scene.isPaper ? .infinity : box.height + 12, tracking: -0.036, lineHeight: 0.98),
                       weight: 570, tracking: -0.036, lineHeight: 0.98, isHeader: true)
                .foregroundStyle(ink.eye)
                .modifier(PadToastPlace(model: model, isOn: !toastIsInField))
                .frame(width: box.width, height: box.height, alignment: .leading)
                .offset(x: box.minX, y: box.minY)
        }
    }

    /// Con sitio, lo menudo de la carta va en el renglón de los botones y la hoja no se mueve.
    private var linksInRow: Bool { scene.isPaper && layout.size != .small }

    /// En el iPad, el alto de un dedo; se ven igual.
    private var linkHeight: CGFloat { isPad ? 44 : 32 }

    /// Lo que ocupa el texto de debajo de la frase.
    private var aboutHeight: CGFloat {
        guard layout.isTallTalk else { return scene.detail.isEmpty ? 0 : layout.textSize * 2 }
        return 32 * layout.padScale + (scene.detail.isEmpty ? 0 : layout.textTop + CGFloat(detailFit.lines.count) * detailSize * 1.32)
    }

    /// Encima de la hoja manda la hoja.
    private var detailSize: CGFloat { scene.isPaper ? min(layout.textSize, layout.isTallTalk ? 24 * layout.padScale : 21) : layout.textSize }

    private var detailFit: TextFit.Result {
        let size = detailSize
        // Con el teclado encima, un renglón a todo lo ancho.
        if layout.phraseIsBeside, scene.isPaper {
            return TextFit.fit(scene.detail, size: size, min: 15, lines: 1, extraLines: 1, weight: 470, width: layout.width, tracking: -0.006, lineHeight: 1.3)
        }
        let most = min(layout.width, 34 * size)
        let font = AppFont.ctFont(size, 470)
        // Una dirección más larga que el renglón se parte: cortada con puntos no diría a dónde va.
        if scene.detail.split(separator: " ").contains(where: { TextFit.width(String($0), font: font, tracking: -0.006 * size) > most }) {
            return TextFit.Result(size: size, lines: AssistantText.addressLines(scene.detail, size: size, weight: 470, tracking: -0.006, width: most))
        }
        return TextFit.fit(scene.detail, size: size, min: size, lines: scene.detailLines ?? 6, extraLines: scene.detailLines ?? 6, weight: 470,
                           width: most, tracking: -0.006, lineHeight: 1.3)
    }

    private var detail: some View {
        return FittedText(fit: detailFit, weight: 470, tracking: -0.006, lineHeight: layout.size == .small ? 1.28 : layout.isTallTalk ? 1.32 : 1.3)
            .foregroundStyle(layout.isTallTalk ? ink.voice : ink.eye)
            .padding(.top, scene.phrase.isEmpty || layout.phraseIsBeside ? 0 : layout.textTop)
    }

    /// Con propuestas la frase puede encoger un poco para que se vean todas.
    private func phraseRoom(_ size: CGFloat) -> CGFloat {
        guard case .proposals = scene.extra else { return size * 1.2 }
        return TextFit.fit(scene.phrase, size: size, min: size * 0.5, lines: 1, extraLines: 2, weight: 570, width: layout.width, tracking: -0.036, lineHeight: 0.98).size * 0.95
    }

    private var actionsTop: CGFloat {
        if layout.isTallTalk { return (scene.isPaper ? 24 : 30) * layout.padScale }
        return switch scene.extra {
        case .paper: layout.size == .large ? (layout.isLow ? 16 : 24) : layout.window.height <= 575 && layout.size != .small ? 12 : 16
        // Las fichas llevan su propio aire: así caben las tres.
        case .proposals where layout.size == .medium: 18
        default: layout.actionsTop
        }
    }

    /// En vertical hay alto: el campo, en su renglón, como en la 25. Al lado de dos botones se quedaba en nada.
    private var fieldIsBelow: Bool { layout.isTallTalk && scene.field != nil && !scene.buttons.isEmpty }

    private var actionsHeight: CGFloat {
        guard !scene.buttons.isEmpty || scene.field != nil else { return 0 }
        let rows = layout.size == .small ? buttonRows.count + (scene.field == nil ? 0 : 1) : fieldIsBelow ? 2 : 1
        return actionsTop + CGFloat(rows) * layout.buttonHeight + CGFloat(max(rows - 1, 0)) * layout.actionsGap
    }

    @ViewBuilder private func extra(room: CGFloat) -> some View {
        switch scene.extra {
        case .none: EmptyView()
        case .paper(let draft):
            // Lo que queda con la frase ya pequeña: una carta larga se desplaza, no empuja la frase encima de los ojos.
            let least: CGFloat = layout.phraseIsBeside ? 0 : layout.size == .large ? 52 : layout.size == .medium ? 44 : 34
            let top = layout.ceiling(withThread: false), about = scene.detail.isEmpty ? 0 : layout.textTop + detailSize * 1.3 * CGFloat(detailFit.lines.count)
            PaperView(assistant: model.assistantModel, draft: draft, layout: layout, ink: ink, room: layout.isPadLetter ? 197 * layout.padScale : layout.window.height - layout.bottom - top - actionsHeight - about - least,
                      focus: focus)
        case .providers:
            BigChoices(choices: AIProvider.allCases.map { provider in
                .init(title: provider.spec.name, line: AskScreen.line(provider), label: "\(provider.spec.name). \(AskScreen.line(provider))") {
                    model.assistantModel.choose(provider)
                }
            }, layout: layout, ink: ink)
        case .servers:
            BigChoices(choices: MiniMaxServer.allCases.map { server in
                .init(title: AskScreen.webName(server), line: server == .china ? "La web de China continental." : "La web internacional.",
                      label: AskScreen.webName(server)) { model.assistantModel.choose(server) }
            }, layout: layout, ink: ink)
        case .key(let name): KeyField(assistant: model.assistantModel, name: name, layout: layout, ink: ink, focus: focus)
        case .sent(let data, let raw): SentList(data: data, raw: raw, layout: layout, ink: ink, room: room)
        case .proposals(let reply): ProposalList(model: model, reply: reply, layout: layout, ink: ink, room: room)
        case .reading(let text): Reading(text: text, layout: layout, ink: ink, room: room)
        }
    }

    // MARK: Botones y campo

    private var actions: some View {
        let small = layout.size == .small
        return VStack(alignment: .leading, spacing: layout.actionsGap) {
            if small {
                ForEach(Array(buttonRows.enumerated()), id: \.offset) { _, row in
                    EvenRow(spacing: layout.actionsGap) { ForEach(row) { button($0, fills: true) } }
                }
                if let placeholder = scene.field { field(placeholder) }
            } else {
                HStack(spacing: layout.actionsGap) {
                    ForEach(scene.buttons) { button($0, fills: false) }
                    if let placeholder = scene.field, !fieldIsBelow { field(placeholder) }
                    if linksInRow {
                        HStack(spacing: 18) { ForEach(scene.links) { PieLink(link: $0, size: layout.pieFont, ink: ink, isShort: layout.isTallTalk && scene.links.count > 2, height: linkHeight) } }.padding(.leading, 14)
                    }
                }
                if let placeholder = scene.field, fieldIsBelow { field(placeholder).padding(.top, 4 * layout.padScale) }
            }
        }
        .padding(.top, scene.phrase.isEmpty && scene.detail.isEmpty && scene.extra.isNone ? 0 : actionsTop)
    }

    /// En pequeño, de dos en dos; si son tres, el principal va solo.
    private var buttonRows: [[AssistantScene.Button]] {
        let all = scene.buttons
        if all.isEmpty { return [] }
        return all.count == 3 ? [[all[0]], Array(all[1...])] : stride(from: 0, to: all.count, by: 2).map { Array(all[$0..<min($0 + 2, all.count)]) }
    }

    private func button(_ b: AssistantScene.Button, fills: Bool, font: CGFloat? = nil, padding: CGFloat? = nil) -> some View {
        Button(b.title, action: b.action)
            .buttonStyle(BodyButtonStyle(ink: ink, isPrimary: b.isPrimary, height: layout.buttonHeight, fontSize: font ?? layout.buttonFont,
                                         padding: padding ?? (layout.size == .small ? 16 : layout.buttonHeight * 0.52), fills: fills))
            .disabled(b.isDisabled)
            .modifier(HappyOnHover(isOn: b.isHappy, persona: model.persona))
            .modifier(CommandReturn(isOn: b.isDefault))
            .accessibilityLabel(b.label ?? b.title)
    }

    private func field(_ placeholder: String) -> some View {
        let isAsk = scene.key == "ask"
        let most: CGFloat = layout.size == .large && !layout.isPadAsk ? (isAsk ? 860 : 520) : .infinity
        return BodyField(assistant: model.assistantModel, placeholder: placeholder, layout: layout, ink: ink, focus: focus)
            .modifier(PadToastPlace(model: model, isOn: toastIsInField, height: layout.buttonHeight))
            .frame(maxWidth: most, alignment: .leading)
    }

    /// En la 25, uno a cada lado y con sitio para el dedo. Lo que ha costado va en «Qué he enviado».
    private var tallPie: some View {
        let k = layout.padScale, many = scene.links.count > 2, isShort = layout.window.height + layout.shift < 1000 * k
        return HStack(spacing: 22 * k) {
            ForEach(Array(scene.links.enumerated()), id: \.element.id) { i, link in
                if i == 1, !many { Spacer(minLength: 0) }
                // Sin flecha, lo abierto dice «Cerrar».
                PieLink(link: link, size: (many ? 19 : 22) * k, ink: ink, isShort: link.isExpanded == true, height: 60 * k, hasArrow: false)
                    .padding(i == 0 ? .leading : .trailing, i == 0 ? 4 * k : many ? 0 : 4 * k - 10)
            }
            if many, let note = scene.note {
                Spacer(minLength: 0)
                Text(note).font(.app(17 * k, 470)).foregroundStyle(ink.voice).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .frame(width: layout.width, height: 60 * k, alignment: .leading)
        .offset(y: (isShort ? 68 : 78) * k)
    }

    private var pie: some View {
        HStack(spacing: layout.size == .small ? 14 : 22) {
            ForEach(scene.links) { PieLink(link: $0, size: layout.pieFont, ink: ink, isShort: layout.size == .small, height: linkHeight) }
            if let note = layout.size == .small ? scene.shortNote : scene.note {
                Spacer(minLength: 0)
                Text(note).font(.app(layout.pieFont - 1, 470)).foregroundStyle(ink.voice).monospacedDigit().lineLimit(1).fixedSize()
            }
        }
        .frame(width: layout.width, height: linkHeight, alignment: .leading)
    }
}

/// El aviso de cinco segundos de Preguntar, en el iPad: ocupa el sitio de lo que lleva esto, que vuelve cuando se va. No tapa ningún botón.
private struct PadToastPlace: ViewModifier {
    var model: WindowModel
    var isOn: Bool
    var height: CGFloat = 60
    @Environment(\.isPad) private var isPad
    @Environment(\.piecePhase) private var phase

    func body(content: Content) -> some View {
        if isPad {
            // Al irse a otra pantalla lo da la que llega.
            let toast = isOn && phase != .leaving ? model.toast : nil
            content.opacity(toast == nil ? 1 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) {
                    if let toast { PadToast(toast: toast, height: height) { model.hideToast() }.frame(maxWidth: 746).transition(.opacity).id(toast.id) }
                }
                .animation(.stage(0.3), value: toast?.id)
        } else {
            content
        }
    }
}

/// Los botones de un renglón, iguales mientras quepan; si uno necesita más, se lo quita a los otros.
private struct EvenRow: Layout {
    var spacing: CGFloat

    private func widths(_ total: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        let free = total - spacing * CGFloat(max(subviews.count - 1, 0)), even = free / CGFloat(max(subviews.count, 1))
        let needs = subviews.map { $0.sizeThatFits(.unspecified).width }
        guard needs.contains(where: { $0 > even }) else { return needs.map { _ in even } }
        // Ni apretando: a cada uno según lo que pide, para que encojan a la par.
        let sum = needs.reduce(0, +)
        if sum > free { return needs.map { free * $0 / sum } }
        let short = needs.filter { $0 <= even }, left = free - needs.filter { $0 > even }.reduce(0, +)
        return needs.map { $0 > even ? $0 : left / CGFloat(max(short.count, 1)) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width }, height: subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (view, width) in zip(subviews, widths(bounds.width, subviews)) {
            view.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }
}

private struct HappyOnHover: ViewModifier {
    var isOn: Bool
    var persona: Persona
    func body(content: Content) -> some View {
        if isOn { content.onHover { persona.content($0) } } else { content }
    }
}

private struct CommandReturn: ViewModifier {
    var isOn: Bool
    func body(content: Content) -> some View {
        if isOn { content.keyboardShortcut(.return, modifiers: .command).help("Comando e Intro") } else { content }
    }
}

struct BodyButtonStyle: ButtonStyle {
    var ink: BodyInk
    var isPrimary: Bool
    var height: CGFloat
    var fontSize: CGFloat
    var padding: CGFloat
    var fills = false

    func makeBody(configuration: Configuration) -> some View { Face(style: self, configuration: configuration) }

    private struct Face: View {
        var style: BodyButtonStyle
        var configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .font(.app(style.fontSize, 620))
                .tracking(-0.01 * style.fontSize)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(style.isPrimary ? style.ink.tint : style.ink.eye)
                .padding(.horizontal, style.padding)
                .frame(maxWidth: style.fills ? .infinity : nil)
                .frame(height: style.height)
                .background(style.isPrimary ? style.ink.eye : isHovering ? style.ink.glassHover : style.ink.glass, in: Capsule(style: .circular))
                .contentShape(Capsule(style: .circular))
                .focusShape(Capsule(style: .circular))
                .opacity(isEnabled ? 1 : 0.45)
                .scaleEffect(reduceMotion || !isEnabled ? 1 : configuration.isPressed ? 0.98 : isHovering ? 1.035 : 1)
                .animation(.springy, value: isHovering)
                .onHover { isHovering = $0 }
                .fixedSize(horizontal: !style.fills, vertical: false)
        }
    }
}

private struct PieLink: View {
    var link: AssistantScene.Link
    var size: CGFloat
    var ink: BodyInk
    var isShort: Bool
    var height: CGFloat = 32
    var hasArrow = true
    @State private var isHovering = false

    var body: some View {
        Button(action: link.action) {
            HStack(spacing: 6) {
                Text(isShort ? link.short ?? link.title : link.title).font(.app(size, 540)).lineLimit(1).fixedSize()
                if hasArrow, let open = link.isExpanded {
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .bold)).accessibilityHidden(true)
                }
            }
            .foregroundStyle(isHovering ? ink.eye : ink.voice)
            .padding(.horizontal, 10)
            .frame(height: height)
            .background(isHovering ? ink.hollow : .clear, in: Capsule(style: .circular))
            .contentShape(Capsule(style: .circular))
            .focusShape(Capsule(style: .circular))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(link.title)
        .padding(.leading, -10)
        .onHover { isHovering = $0 }
        .accessibilityValue(link.isExpanded.map { $0 ? "Abierto" : "Cerrado" } ?? "")
    }
}

// MARK: - El campo de preguntar

private struct BodyField: View {
    @Bindable var assistant: AssistantModel
    var placeholder: String
    var layout: AssistantLayout
    var ink: BodyInk
    var focus: FocusState<AssistantFocus?>.Binding
    @Environment(\.isRendering) private var isRendering
    @Environment(\.isPad) private var isPad
    @Environment(\.theme) private var theme
    @State private var isHovering = false
    @State private var isComposing = false

    var body: some View {
        let height = layout.buttonHeight, focused = focus.wrappedValue == .field
        // El círculo de enviar mide 58 en los dibujos del iPad.
        let inset = layout.isPadTall || layout.isTallTalk ? 11 * layout.padScale : layout.isPadKeyboard ? 10 * layout.padScale : 9, circle = height - 2 * inset
        let font = Font.app(layout.fieldFont, layout.isPadAsk || layout.isTallTalk ? 480 : 460)
        HStack(spacing: 0) {
            ZStack(alignment: .leading) {
                if assistant.question.isEmpty && !isComposing {
                    Text(placeholder).font(font).foregroundStyle(ink.voice).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true)
                }
                if isRendering {
                    Text(assistant.question).font(font).foregroundStyle(ink.eye).lineLimit(1)
                } else {
                    TextField("", text: $assistant.question)
                        .textFieldStyle(.plain)
                        .font(font)
                        .foregroundStyle(ink.eye)
                        .tint(isPad ? theme.paint(.orange).middle : ink.eye)
                        .focused(focus, equals: .field)
                        .watchesComposing($isComposing, isFocused: focused, ink: ink.eye)
                        .onSubmit { send() }
                        .background { CaretToEnd(isOn: focused).accessibilityHidden(true) }
                        .accessibilityLabel("Pregúntame algo")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { focus.wrappedValue = .field }
            if assistant.question.isEmpty, layout.isTallTalk {
                // Apagada hasta que haya algo que enviar.
                Image(systemName: "arrow.up").font(.system(size: circle * 0.34, weight: .bold, design: .rounded))
                    .foregroundStyle(ink.eye)
                    .frame(width: circle, height: circle)
                    .background(ink.glass, in: Circle())
                    .contentShape(Circle())
                    .onTapGesture { focus.wrappedValue = .field }
                    .accessibilityHidden(true)
            }
            if !assistant.question.isEmpty {
                Button { send() } label: {
                    Image(systemName: "arrow.up").font(.system(size: circle * (layout.isPadAsk || layout.isTallTalk ? 0.34 : 0.42), weight: .bold, design: .rounded))
                        .foregroundStyle(ink.tint)
                        .frame(width: circle, height: circle)
                        .background(ink.eye, in: Circle())
                        .focusShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Preguntar")
            }
        }
        .padding(.leading, layout.fieldLeading)
        .padding(.trailing, inset)
        .frame(height: height)
        .background((focused || isHovering) && !layout.isPadAsk && !layout.isTallTalk ? ink.eye.opacity(0.14) : ink.hollow, in: Capsule(style: .circular))
        .overlay { if focused { Capsule(style: .circular).strokeBorder(ink.eye, lineWidth: 2.5).allowsHitTesting(false) } }
        .onHover { isHovering = $0 }
    }

    private func send() {
        #if !os(macOS)
        // Con una palabra a medias (chino, japonés, coreano) se confirma y no se envía.
        if InputMethod.isComposing { return InputMethod.confirm() }
        #endif
        assistant.ask(assistant.question)
    }
}

#if os(macOS)
/// Al llegar al campo AppKit lo marca todo, y la segunda letra borraría la primera.
private struct CaretToEnd: NSViewRepresentable {
    var isOn: Bool

    final class Coordinator { var wasOn = false }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        defer { context.coordinator.wasOn = isOn }
        guard isOn, !context.coordinator.wasOn else { return }
        Task { @MainActor [weak view] in
            guard let editor = view?.window?.firstResponder as? NSTextView, editor.isFieldEditor else { return }
            editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        }
    }
}

/// Para llegar a la ventana en la que está una vista.
private struct WindowAnchor: NSViewRepresentable {
    @MainActor final class Box {
        weak var view: NSView?

        /// El texto que ocupa el mismo sitio que esta vista.
        func scrollTextToTop() {
            guard let view, let root = view.window?.contentView else { return }
            let frame = view.convert(view.bounds, to: nil)
            func find(_ v: NSView) -> NSTextView? {
                if let text = v as? NSTextView, text.convert(text.visibleRect, to: nil).intersects(frame) { return text }
                return v.subviews.lazy.compactMap(find).first
            }
            find(root)?.scroll(.zero)
        }
    }
    var anchor: Box
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}
#else
/// UIKit ya deja el cursor al final, o donde se ha tocado. Solo si al llegar lo marca todo se quita la marca: la primera letra lo borraría.
private struct CaretToEnd: View {
    var isOn: Bool
    var body: some View {
        Color.clear.onChange(of: isOn, initial: true) { _, isOn in
            guard isOn else { return }
            Task { @MainActor in
                guard let field = InputMethod.focused as? UITextField, field.markedTextRange == nil, field.selectedTextRange?.isEmpty == false else { return }
                field.selectedTextRange = field.textRange(from: field.endOfDocument, to: field.endOfDocument)
            }
        }
    }
}

/// Para llegar a la ventana en la que está una vista.
private struct WindowAnchor: UIViewRepresentable {
    @MainActor final class Box {
        weak var view: UIView?

        /// El texto que ocupa el mismo sitio que esta vista.
        func scrollTextToTop() {
            guard let view, let root = view.window else { return }
            let frame = view.convert(view.bounds, to: nil)
            func find(_ v: UIView) -> UITextView? {
                if let text = v as? UITextView, text.convert(text.bounds, to: nil).intersects(frame) { return text }
                return v.subviews.lazy.compactMap(find).first
            }
            if let text = find(root) { text.setContentOffset(CGPoint(x: 0, y: -text.adjustedContentInset.top), animated: false) }
        }
    }
    var anchor: Box
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        anchor.view = view
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { anchor.view = view }
}
#endif

// MARK: - Materia

/// La sombra `0 y blur -encoge` de un bloque o de una piedra sobre el cuerpo.
private struct BodyShadow: View {
    var color: Color
    var radius: CGFloat
    var y: CGFloat
    var blur: CGFloat
    var inset: CGFloat

    var body: some View {
        let room = blur + y
        Canvas { context, size in
            let box = CGRect(x: room + inset, y: room + inset + y, width: size.width - 2 * (room + inset), height: size.height - 2 * (room + inset))
            guard box.width > 0, box.height > 0 else { return }
            context.addFilter(.blur(radius: blur / 2))
            let corner = min(max(radius - inset, 0), box.width / 2, box.height / 2)
            context.fill(Path(roundedRect: box, cornerRadius: corner, style: .circular), with: .color(color))
        }
        .padding(-room)
        .allowsHitTesting(false)
    }
}

private struct OnBody: ViewModifier {
    var tone: Tone
    var radius: CGFloat
    var ink: BodyInk
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content.background {
            ZStack {
                BodyShadow(color: ink.shadow, radius: radius, y: theme.shadowY, blur: theme.shadowBlur, inset: theme.shadowInset)
                PaintFill(paint: theme.paint(tone), shape: RoundedRectangle(cornerRadius: radius, style: .circular))
            }
            .accessibilityHidden(true)
        }
    }
}

private extension View {
    func onBody(_ tone: Tone, radius: CGFloat, ink: BodyInk) -> some View { modifier(OnBody(tone: tone, radius: radius, ink: ink)) }
}

/// El sitio que se pulsa y que lee VoiceOver. No se mueve ni se ve.
struct StoneButton: View {
    var stone: AssistantScene.Stone
    var diameter: CGFloat
    @Binding var hovered: String?
    @Binding var pressed: String?

    var body: some View {
        let label = stone.label ?? [stone.top, stone.bottom].compactMap { $0 }.joined(separator: " ").replacingOccurrences(of: "\n", with: " ")
        let area = Color.clear.frame(width: diameter, height: diameter).contentShape(Circle())
        if let action = stone.action {
            Button(action: action) { area }
                .buttonStyle(Watched { isPressed in
                    if isPressed { pressed = stone.id } else if pressed == stone.id { pressed = nil }
                })
                .focusShape(Circle())
                .onHover { isOver in
                    if isOver { hovered = stone.id } else if hovered == stone.id { hovered = nil }
                }
                .accessibilityLabel(label)
                .accessibilityAddTraits(stone.isPressed == true ? .isSelected : [])
        } else {
            area.accessibilityElement().accessibilityLabel(label)
        }
    }

    private struct Watched: ButtonStyle {
        var changed: (Bool) -> Void
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.onChange(of: configuration.isPressed) { _, isPressed in changed(isPressed) }
        }
    }
}

/// La piedra que se ve.
struct StoneFace: View {
    var stone: AssistantScene.Stone
    var diameter: CGFloat
    var ink: BodyInk
    var isHovering = false
    var isPressing = false
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        face
            .opacity(isPressing ? 0.75 : 1)
            .scaleEffect(isHovering && !reduceMotion ? 1.045 : 1)
            .animation(.springy, value: isHovering)
    }

    private var face: some View {
        let d = diameter
        let paint = theme.paint(stone.tone)
        let isGlass = stone.tone == .veil
        let dash = stone.tone == .orange ? ink.looseOrange ?? paint.middle : paint.middle
        let color = stone.isLoose || isGlass ? ink.eye : paint.ink
        let size = max(14, d * (stone.textScale ?? (stone.action == nil ? 0.19 : 0.128)))
        return VStack(spacing: 0) {
            if let top = stone.top {
                let fit = TextFit.fit(top, size: d * 0.3, min: 13, lines: 1, extraLines: 1, weight: 620, width: d * 0.84, tracking: -0.045)
                Text(fit.lines.first ?? top).font(.app(fit.size, 620)).tracking(-0.045 * fit.size).fixedSize()
                    .foregroundStyle(stone.isLoose ? dash : color)
                    .frame(height: d * 0.3)
                    .padding(.bottom, fit.size * 0.03)
            }
            bottomText(size: size)
        }
        .foregroundStyle(color)
        .multilineTextAlignment(.center)
        .frame(width: d, height: d)
        .background {
            ZStack {
                if stone.isLoose {
                    Circle().fill(ink.glass)
                    Circle().fill(dash.opacity(0.09))
                    Circle().strokeBorder(dash, style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
                } else {
                    BodyShadow(color: ink.shadow, radius: d / 2, y: d * 0.15, blur: d * 0.2, inset: d * 0.1)
                    if isGlass { Circle().fill(isHovering ? ink.glassHover : ink.glass) } else { PaintFill(paint: paint, shape: Circle()) }
                    // La luz de arriba, por dentro.
                    Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.4), .white.opacity(0)], startPoint: .top, endPoint: .center), lineWidth: 1.5)
                }
            }
        }
        .contentShape(Circle())
    }

    private func bottomText(size: CGFloat) -> some View {
        let lines: [String]
        var used = size
        if stone.bottom.contains("\n") {
            // Un nombre largo encoge y, si ni así, se corta: no se sale de la piedra.
            let fits = stone.bottom.split(separator: "\n").map {
                TextFit.fit(String($0), size: size, min: 11, lines: 1, extraLines: 1, weight: 570, width: diameter * 0.82, tracking: -0.012)
            }
            used = fits.map(\.size).min() ?? size
            lines = fits.map { $0.lines.first ?? "" }
        } else {
            let fit = TextFit.fit(stone.bottom, size: size, min: 11, lines: stone.top == nil ? 4 : 1, extraLines: stone.top == nil ? 5 : 2, weight: 570,
                                  width: diameter * (stone.top == nil ? 0.78 : 0.82), height: diameter * (stone.top == nil ? 0.8 : 0.34), tracking: -0.012,
                                  lineHeight: 1.12)
            lines = fit.lines
            used = fit.size
        }
        return VStack(spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line).font(.app(used, 570)).tracking(-0.012 * used).fixedSize().frame(height: used * 1.12)
            }
        }
    }
}

// MARK: - El papel

struct PaperView: View {
    var assistant: AssistantModel
    var draft: ReplyDraft
    var layout: AssistantLayout
    var ink: BodyInk
    var room: CGFloat
    var focus: FocusState<AssistantFocus?>.Binding
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @State private var anchor = WindowAnchor.Box()

    static func hidesMore(lines: Int, lineHeight: CGFloat, height: CGFloat) -> Bool { CGFloat(lines) * lineHeight > height + 0.5 }

    private func measures(short: Bool) -> (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat) {
        let k = layout.padScale
        if layout.isPadLetter { return (32 * k, 20 * k, 20 * k, 0, 32 * k) }
        if layout.isTallTalk { return (32 * k, 28 * k, 28 * k, 24 * k, 32 * k) }
        return switch layout.size {
        case .small: (20, 18, 18, 14, 19)
        case .medium: short ? (26, 15, 17, 12, 22) : (28, 22, 24, 18, 27)
        case .large: layout.isLow ? (30, 22, 22, 18, 26) : (38, 32, 32, 26, 37)
        }
    }

    var body: some View {
        let short = layout.size != .small && layout.window.height <= 575
        let (padX, padTop, padBottom, top, font) = measures(short: short)
        let width = layout.isPadLetter ? 746 * layout.padScale : layout.size == .large ? min(layout.width, 860) : layout.width
        let column = min(width - 2 * padX, 18.6 * font)
        let radius = layout.isPadLetter || layout.isTallTalk ? max(theme.radius, 44 * layout.padScale) : theme.radius
        let text = assistant.text(for: draft)
        let lineHeight = (layout.isPadLetter || layout.isTallTalk ? 1.3 : 1.26) * font
        let lines = AssistantText.lines(text, size: font, weight: 530, tracking: -0.012, width: column)
        let signed: CGFloat = assistant.author(of: draft) == nil ? 0 : 28
        let address = draft.address, small = max(13, (font * 0.55).rounded()), head = small * 1.3 + 6
        let share: CGFloat = layout.phraseIsBeside ? 1 : layout.size == .medium ? 0.26 : 0.30
        let most = min(layout.window.height * share, room - top - padTop - padBottom - signed) - (address == nil ? 0 : head)
        // Renglones enteros, y sitio para escribir aunque esté casi vacío.
        let height = CGFloat(min(max(lines.count, layout.isPadLetter ? 3 : 2), max(Int(most / lineHeight), 2))) * lineHeight
        // Con renglones debajo que no se ven, el último se desvanece: si no, la carta parecería acabar ahí.
        let hidesMore = Self.hidesMore(lines: lines.count, lineHeight: lineHeight, height: height) && focus.wrappedValue != .paper
        let paint = theme.paint(.pink)
        let ct = CTFontGetAscent(AppFont.ctFont(font, 530)) + CTFontGetDescent(AppFont.ctFont(font, 530)) + CTFontGetLeading(AppFont.ctFont(font, 530))

        VStack(alignment: .leading, spacing: 8) {
            Group {
                if isRendering {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.app(font, 530)).tracking(-0.012 * font).fixedSize().frame(height: lineHeight)
                        }
                    }
                    .frame(width: column, height: height, alignment: .topLeading)
                    .clipped()
                } else {
                    TextEditor(text: Binding(get: { assistant.text(for: draft) }, set: { assistant.write($0, in: draft) }))
                        .font(.app(font, 530))
                        .tracking(-0.012 * font)
                        .lineSpacing(max(0, lineHeight - ct))
                        .scrollContentBackground(.hidden)
                        .scrollIndicators(.never)
                        .tint(paint.ink)
                        .focused(focus, equals: .paper)
                        .watchesComposing(.constant(false), isFocused: focus.wrappedValue == .paper, ink: paint.ink)
                        // El margen propio del campo de AppKit.
                        .padding(.horizontal, -5)
                        #if os(iOS)
                        // El de UIKit trae además 8 pt arriba y abajo: cortarían el último renglón.
                        .padding(.vertical, -8)
                        #endif
                        .frame(width: column, height: height)
                        .disabled(assistant.isDrafting)
                        .background { WindowAnchor(anchor: anchor).accessibilityHidden(true) }
                        // Al encoger (sale un aviso encima) el campo se quedaría enseñando el final: vuelve al principio.
                        .onChange(of: height) { _, _ in
                            guard focus.wrappedValue != .paper else { return }
                            Task { @MainActor in anchor.scrollTextToTop() }
                        }
                        #if os(macOS)
                        // Tabular sale del papel: dentro solo metería un hueco en el correo.
                        .onKeyPress(keys: [.tab], phases: .down) { press in
                            guard let window = anchor.view?.window, press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
                            if press.modifiers.contains(.shift) { window.selectPreviousKeyView(nil) } else { window.selectNextKeyView(nil) }
                            return .handled
                        }
                        #else
                        .onKeyPress(keys: [.tab], phases: .down) { press in
                            guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
                            focus.wrappedValue = nil
                            return .handled
                        }
                        #endif
                        .accessibilityLabel("Tu respuesta a \(draft.to)")
                }
            }
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .black.opacity(hidesMore ? 0.12 : 1)], startPoint: .top, endPoint: .bottom).frame(height: lineHeight)
                }
                .padding(.horizontal, -8)
            }
            .foregroundStyle(paint.ink)
            .opacity(assistant.isDrafting ? 0.5 : 1)
            .padding(.top, address == nil ? 0 : head)
            .overlay(alignment: .topLeading) {
                if let address {
                    // El nombre lo pone quien escribe; la dirección no engaña.
                    Text("Para \(address)").font(.app(small, 520)).lineLimit(1).truncationMode(.middle).foregroundStyle(paint.ink.opacity(0.78))
                        .frame(height: small * 1.3, alignment: .leading).help(address)
                }
            }
            .padding(.horizontal, padX)
            .padding(.top, padTop)
            .padding(.bottom, padBottom)
            .frame(width: width, alignment: .leading)
            .onBody(.pink, radius: min(radius, (height + padTop + padBottom + (address == nil ? 0 : head)) / 2), ink: ink)
            .overlay {
                if focus.wrappedValue == .paper {
                    RoundedRectangle(cornerRadius: radius + 4, style: .circular).inset(by: -4.5).stroke(ink.eye, lineWidth: 3).allowsHitTesting(false)
                }
            }

            if let author = assistant.author(of: draft) {
                HStack(spacing: 10) {
                    let size: CGFloat = layout.isTallTalk ? 17 : 15
                    Text("Borrador de \(author.spec.name). Léelo antes de enviarlo.").font(.app(size, 470)).foregroundStyle(ink.voice)
                    Button("Quitarlo") { assistant.discardAIText(draft) }
                        .buttonStyle(.plain).font(.app(size, 640)).underline().foregroundStyle(ink.eye)
                        #if os(iOS)
                        .contentShape(Rectangle().inset(by: -13))
                        #endif
                }
            }
        }
        .padding(.top, top)
    }
}

// MARK: - Con qué IA

/// Dos opciones grandes: la IA, o la web donde está la cuenta.
private struct BigChoices: View {
    struct Choice {
        var title: String
        var line: String
        var label: String
        var action: @MainActor () -> Void
    }
    var choices: [Choice]
    var layout: AssistantLayout
    var ink: BodyInk
    @Environment(\.theme) private var theme

    var body: some View {
        let small = layout.size == .small, big = layout.isRoomy
        let gap: CGFloat = small ? 10 : big ? 20 : 14
        let name: CGFloat = small ? 30 : big ? 62 : layout.isLow ? 42 : 38, font: CGFloat = big ? 21 : 16
        let padX: CGFloat = small ? 24 : big ? 42 : 28
        let width = (small ? layout.width : (layout.width - gap) / 2) - 2 * padX
        let short = small && layout.window.height < 560
        let stack = small ? AnyLayout(VStackLayout(spacing: gap)) : AnyLayout(HStackLayout(spacing: gap))
        stack {
            ForEach(choices, id: \.title) { choice in
                Button(action: choice.action) {
                    VStack(alignment: .leading, spacing: small ? 6 : big ? 14 : 8) {
                        // Un dominio es más largo que un nombre: encoge hasta caber.
                        let title = TextFit.fit(choice.title, size: name, min: 20, lines: 1, extraLines: 1, weight: 620, width: width, tracking: -0.035).size
                        Text(choice.title).font(.app(title, 620)).tracking(-0.035 * title).fixedSize().frame(height: name)
                        FittedText(fit: TextFit.fit(choice.line, size: font, min: font, lines: 4, extraLines: 4, weight: 470, width: min(width, 19 * font), lineHeight: 1.28),
                                   weight: 470, lineHeight: 1.28)
                            .foregroundStyle(theme.paper2)
                    }
                    .foregroundStyle(theme.ink)
                    .padding(.horizontal, padX)
                    .padding(.vertical, short ? 13 : small ? 18 : big ? 36 : 24)
                    .frame(maxWidth: .infinity, minHeight: small ? 0 : big ? 212 : 148, maxHeight: small ? nil : .infinity, alignment: .leading)
                    .onBody(.paper, radius: theme.radius, ink: ink)
                    .contentShape(RoundedRectangle(cornerRadius: theme.radius, style: .circular))
                    .focusShape(RoundedRectangle(cornerRadius: theme.radius, style: .circular))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(choice.label)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, small ? 18 : big ? 36 : 26)
    }
}

// MARK: - La clave

private struct KeyField: View {
    var assistant: AssistantModel
    var name: String
    var layout: AssistantLayout
    var ink: BodyInk
    var focus: FocusState<AssistantFocus?>.Binding
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering

    var body: some View {
        @Bindable var settings = assistant.settings
        let small = layout.size == .small, big = layout.isRoomy
        let height: CGFloat = small ? 60 : big ? 86 : 68
        let button: CGFloat = small ? 46 : big ? 62 : 50
        let font: CGFloat = small ? 18 : big ? 25 : 20
        let checking = settings.status == .checking
        HStack(spacing: 8) {
            ZStack(alignment: .leading) {
                if settings.draft.isEmpty {
                    Text("Clave de API").font(.app(font, 470)).foregroundStyle(theme.paper2).allowsHitTesting(false).accessibilityHidden(true)
                }
                if isRendering {
                    Text(String(repeating: "•", count: min(settings.draft.count, 24))).font(.app(font, 520)).foregroundStyle(theme.ink)
                } else {
                    SecureField("", text: $settings.draft)
                        .textFieldStyle(.plain)
                        .font(.system(size: font))
                        .foregroundStyle(theme.ink)
                        .tint(theme.ink)
                        .focused(focus, equals: .key)
                        .onSubmit { Task { await assistant.saveKey() } }
                        .accessibilityLabel("Clave de API de \(name)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(checking ? "Comprobando" : "Comprobar") { Task { await assistant.saveKey() } }
                .buttonStyle(.pill(.normal, height: button, fontSize: small ? 16 : big ? 21 : 17, padding: small ? 18 : big ? 32 : 22))
                .disabled(checking)
        }
        .padding(.leading, small ? 22 : big ? 40 : 30)
        .padding(.trailing, small ? 7 : big ? 12 : 9)
        .frame(height: height)
        .onBody(.paper, radius: height / 2, ink: ink)
        .frame(maxWidth: big ? 860 : .infinity, alignment: .leading)
        .padding(.top, small ? 18 : big ? 34 : 24)
    }
}

// MARK: - Qué he enviado

/// Reparte en renglones y estira lo de cada uno (`flex: 1 1 auto`).
private struct Wrapping: Layout {
    var spacing: CGFloat
    var grows: Bool

    struct IsWide: LayoutValueKey { static let defaultValue = false }

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> [[(index: Int, size: CGSize)]] {
        var rows: [[(Int, CGSize)]] = [], used: CGFloat = 0, closed = true
        for (i, view) in subviews.enumerated() {
            var size = view.sizeThatFits(.unspecified)
            let wide = view[IsWide.self]
            if wide || size.width > width { size = CGSize(width: width, height: view.sizeThatFits(ProposedViewSize(width: width, height: nil)).height) }
            if closed || wide || used + spacing + size.width > width {
                rows.append([(i, size)])
                used = size.width
            } else {
                rows[rows.count - 1].append((i, size))
                used += spacing + size.width
            }
            closed = wide
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        let rows = rows(width, subviews)
        let height = rows.reduce(0) { $0 + ($1.map(\.size.height).max() ?? 0) } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            let height = row.map(\.size.height).max() ?? 0
            let free = bounds.width - row.reduce(0) { $0 + $1.size.width } - spacing * CGFloat(row.count - 1)
            let extra = grows ? max(free, 0) / CGFloat(row.count) : 0
            var x = bounds.minX
            for item in row {
                let width = item.size.width + extra
                subviews[item.index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: width, height: height))
                x += width + spacing
            }
            y += height + spacing
        }
    }
}

/// Lo que no quepa se desplaza. En `--render` se corta: fuera de pantalla no se dibuja el desplazamiento.
private struct Scrolling<Content: View>: View {
    var most: CGFloat
    @ViewBuilder var content: Content
    @Environment(\.isRendering) private var isRendering
    @State private var natural: CGFloat = 0

    var body: some View {
        let measured = content.fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { natural = $0 }
        let height = natural == 0 ? most : min(natural, most)
        Group {
            if isRendering {
                measured.frame(height: height, alignment: .top).clipped()
            } else {
                ScrollView { measured }.scrollIndicators(.never).frame(height: height).focusable()
            }
        }
        .mask {
            // Se funde por abajo cuando queda más.
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: natural > most ? 1 - 34 / max(most, 35) : 1),
                                   .init(color: natural > most ? .clear : .black, location: 1)], startPoint: .top, endPoint: .bottom)
        }
    }
}

private struct SentList: View {
    var data: SentData
    var raw: Bool
    var layout: AssistantLayout
    var ink: BodyInk
    var room: CGFloat
    @Environment(\.theme) private var theme

    var body: some View {
        let small = layout.size == .small, big = layout.isRoomy
        let many = data.lines.count > 4
        let most = min(layout.window.height * 0.36, room)
        Group {
            if raw {
                Scrolling(most: most) {
                    Text(verbatim: data.raw)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(theme.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                        .background(theme.paper, in: RoundedRectangle(cornerRadius: 22, style: .circular))
                }
            } else {
                Scrolling(most: most) {
                    Wrapping(spacing: small ? 8 : big ? 14 : 10, grows: layout.size != .large) {
                        ForEach(Array(data.lines.enumerated()), id: \.offset) { _, line in
                            chip(line, small: small, big: big, many: many).layoutValue(key: Wrapping.IsWide.self, value: line.isWide)
                        }
                    }
                }
                .accessibilityLabel("Lo que he enviado")
            }
        }
        .frame(maxWidth: big ? 960 : .infinity, alignment: .leading)
        .padding(.top, small ? 16 : big ? 34 : 24)
    }

    private func chip(_ line: SentData.Line, small: Bool, big: Bool, many: Bool) -> some View {
        let title: CGFloat = many ? (big ? 21 : 17) : small ? 18 : big ? 27 : 20
        let body: CGFloat = many ? (big ? 17 : 15) : small ? 15 : big ? 20 : 16
        let paint = theme.paint(line.tone)
        let radius: CGFloat = many ? 26 : small ? 28 : big ? 46 : 32
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: line.title).font(.app(title, 620)).tracking(-0.02 * title).foregroundStyle(paint.ink).lineLimit(2)
            if !line.detail.isEmpty {
                Text(verbatim: line.detail).font(.app(body, 470)).foregroundStyle(paint.ink2).lineLimit(line.isWide ? 6 : 3)
            }
        }
        .padding(.horizontal, many || small ? 20 : big ? 34 : 24)
        .padding(.vertical, many ? 10 : small ? 12 : big ? 22 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { PaintFill(paint: paint, shape: RoundedRectangle(cornerRadius: radius, style: .circular)) }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Propuestas

private struct ProposalList: View {
    var model: WindowModel
    var reply: AIReply
    var layout: AssistantLayout
    var ink: BodyInk
    var room: CGFloat
    /// Las que se han dejado con «Ahora no».
    @State private var declined: Set<Int> = []
    @Environment(\.theme) private var theme

    private var assistant: AssistantModel { model.assistantModel }

    var body: some View {
        let shown = reply.proposals.indices.filter { !declined.contains($0) }
        // Vacía no ocupa nada: midiendo cero se quedaba con todo el hueco.
        if !shown.isEmpty {
            Scrolling(most: min(layout.window.height * (layout.size == .small ? 0.32 : 0.4), room)) {
                VStack(alignment: .leading, spacing: layout.isTallTalk ? 10 * layout.padScale : 6) {
                    ForEach(shown, id: \.self) { i in
                        if layout.isTallTalk { tallCard(i, reply.proposals[i]) } else { card(i, reply.proposals[i]) }
                    }
                }
            }
            .frame(maxWidth: layout.isTallTalk ? .infinity : 860, alignment: .leading)
            .padding(.top, layout.isTallTalk ? 32 * layout.padScale : layout.size == .small ? 14 : 18)
            .transition(.opacity)
        }
    }

    /// El bloque de la 25. Si son varias o está el teclado, más bajo, con el botón al lado.
    private func tallCard(_ index: Int, _ proposal: Proposal) -> some View {
        let text = ProposalText(proposal, snapshot: model.app.snapshot, courses: model.app.settings.courses, now: model.now, calendar: model.calendar)
        let state = assistant.state(of: index), paint = theme.paint(text.tone), k = layout.padScale
        let isWhole = reply.proposals.count == 1 && room >= 276 * k, width = layout.width - 68 * k
        let detail = state == .stale ? "Esta propuesta ya no vale." : text.spoken ?? text.detail
        let accept = Button(state == .done ? "Hecho" : text.button) { assistant.accept(index) }
            .disabled(state == .done)
            .accessibilityLabel("\(state == .done ? "Hecho" : text.button). Propuesta: \(text.title). \(text.detail)")
        return Group {
            if isWhole {
                VStack(alignment: .leading, spacing: 0) {
                    FittedText(fit: TextFit.fit(text.title, size: 58 * k, min: 34 * k, lines: 1, extraLines: 2, weight: 620, extraMin: 30 * k, width: width, height: 70 * k,
                                                tracking: -0.023, lineHeight: 1.02), weight: 620, tracking: -0.023, lineHeight: 1.02)
                        .frame(height: 69 * k, alignment: .leading)
                    FittedText(fit: TextFit.fit(detail, size: 27 * k, min: 19 * k, lines: 1, extraLines: 2, weight: 480, extraMin: 19 * k, width: width, height: 46 * k,
                                                tracking: -0.006, lineHeight: 1.2), weight: 480, tracking: -0.006, lineHeight: 1.2)
                        .foregroundStyle(paint.ink)
                        .frame(height: 46 * k, alignment: .leading)
                        .padding(.leading, 2 * k)
                    Spacer(minLength: 0)
                    if state != .stale {
                        HStack(spacing: 14 * k) {
                            accept.buttonStyle(.pill(.normal, height: 84 * k, fontSize: 30 * k, padding: 12 * k, fills: true))
                            if state != .done {
                                Button("Ahora no") { withAnimation(.easeInOut(duration: 0.25)) { _ = declined.insert(index) } }
                                    .buttonStyle(.pill(.soft, height: 84 * k, fontSize: 27 * k, padding: 12 * k, fills: true))
                                    .frame(width: 246 * k)
                            }
                        }
                        .frame(height: 84 * k)
                        .padding(.horizontal, -8 * k)
                    }
                }
                .padding(.init(top: 28 * k, leading: 34 * k, bottom: 26 * k, trailing: 34 * k))
                .frame(height: 276 * k)
            } else {
                HStack(spacing: 16 * k) {
                    VStack(alignment: .leading, spacing: 4 * k) {
                        Text(verbatim: text.title).font(.app(30 * k, 620)).tracking(-0.6 * k).lineLimit(2)
                        Text(verbatim: detail).font(.app(max(17, 21 * k), 480)).foregroundStyle(paint.ink2).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if state != .stale {
                        accept.buttonStyle(.pill(.normal, height: 64 * k, fontSize: 24 * k, padding: 28 * k)).fixedSize()
                    }
                }
                .padding(.init(top: 18 * k, leading: 30 * k, bottom: 18 * k, trailing: 20 * k))
            }
        }
        .foregroundStyle(paint.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { PaintFill(paint: paint, shape: RoundedRectangle(cornerRadius: (isWhole ? 44 : 36) * k, style: .circular)) }
        .opacity(state == .stale ? 0.6 : 1)
    }

    private func card(_ index: Int, _ proposal: Proposal) -> some View {
        let text = ProposalText(proposal, snapshot: model.app.snapshot, courses: model.app.settings.courses, now: model.now, calendar: model.calendar)
        let state = assistant.state(of: index)
        let paint = theme.paint(text.tone)
        let big = layout.isRoomy
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: text.title).font(.app(big ? 21 : 17, 620)).lineLimit(2)
                Text(verbatim: state == .stale ? "Esta propuesta ya no vale." : text.detail).font(.app(big ? 17 : 14, 470)).foregroundStyle(paint.ink2).lineLimit(2)
            }
            .foregroundStyle(paint.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            if state != .stale {
                Button(state == .done ? "Hecho" : text.button) { assistant.accept(index) }
                    .buttonStyle(.pill(.normal, height: big ? 46 : 40, fontSize: big ? 18 : 15, padding: big ? 22 : 16))
                    .disabled(state == .done)
                    .accessibilityLabel("\(state == .done ? "Hecho" : text.button). Propuesta: \(text.title). \(text.detail)")
            }
        }
        .padding(.leading, big ? 28 : 20)
        .padding(.trailing, big ? 14 : 12)
        .padding(.vertical, big ? 10 : 8)
        .background { PaintFill(paint: paint, shape: RoundedRectangle(cornerRadius: big ? 34 : 28, style: .circular)) }
        .opacity(state == .stale ? 0.6 : 1)
    }
}

/// Cómo se cuenta una propuesta. Lo de fuera va tal cual, sin enlaces.
struct ProposalText: Equatable {
    var title: String
    var detail = ""
    var button: String
    var tone: Tone
    /// Con el bloque grande delante no hace falta decir que es una propuesta.
    var spoken: String?

    init(_ proposal: Proposal, snapshot: Snapshot?, courses: [Course], now: Date, calendar: Calendar) {
        switch proposal {
        case .draftReply(let id, let text):
            let name = snapshot?.mails.first { $0.id == id }?.fromName ?? ""
            title = name.isEmpty ? "Responder a ese correo" : "Responder a \(name)"
            detail = "Propuesta de borrador: «\(text)»"
            button = "Revisar"
            tone = .pink
        case .respondInvitation(let id, let accept):
            let name = snapshot?.events.first { $0.id == id }?.title ?? "la invitación"
            title = "\(accept ? "Aceptar" : "Rechazar") «\(name)»"
            detail = "Propuesta. Se contesta en Google Calendar."
            button = "Abrir en Calendar"
            tone = .mint
        case .calendarBlock(let name, let start, let end, _):
            title = name
            let day = AssistantText.day(start, now: now, calendar)
            detail = "Propuesta: \(day) de \(AssistantText.clock(start, calendar)) a \(AssistantText.clock(end, calendar)). Solo en esta app."
            let short = day.hasPrefix("el ") ? String(day.dropFirst(3)) : day
            spoken = "\(short.prefix(1).uppercased() + short.dropFirst()), de \(AssistantText.clock(start, calendar)) a \(AssistantText.clock(end, calendar)). Solo lo apunto aquí."
            button = "Reservar"
            tone = .yellow
        case .markDone(let kind, let id):
            if kind == .task {
                title = "Dar por hecha «\(snapshot?.assignments.first { $0.id == id }?.title ?? "la tarea")»"
                detail = "Propuesta. No la entrega en Classroom."
            } else {
                let course = courses.first { $0.id.uuidString == id }
                title = "Apuntar una \(course?.isPlan == true ? "sesión" : "lección") de \(course?.name ?? "un curso")"
                detail = "Propuesta. Se puede deshacer."
            }
            button = "Marcar"
            tone = .cream
        }
    }
}

/// Una respuesta larga, en letra de leer.
private struct Reading: View {
    var text: String
    var layout: AssistantLayout
    var ink: BodyInk
    var room: CGFloat

    var body: some View {
        let size = layout.textSize * (layout.size == .small ? 1.1 : 1.2)
        Scrolling(most: min(layout.window.height * 0.42, room)) {
            Text(verbatim: text)
                .font(.app(size, 500))
                .lineSpacing(size * 0.08)
                .foregroundStyle(ink.eye)
                .textSelection(.enabled)
                .frame(maxWidth: min(layout.width, 34 * size), alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
