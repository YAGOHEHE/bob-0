import NimbusCore
import SwiftUI

// Los cursos que esperan, debajo del que manda: tarjetas (Bob-0), filas (camino), franjas de agua (pila), y dos por dos
// cuando son más de dos.

/// Traer un curso delante, con sus acciones al mantener pulsado.
private struct OpensCourse: ViewModifier {
    var model: WindowModel
    var card: CourseCard
    /// Lo que se levanta al mantener el dedo, cuando no es toda la pieza.
    var lifted = AnyShape(Rectangle())

    func body(content: Content) -> some View {
        Button { model.showCourse(card.id) } label: { content.modifier(WatchedFocus()) }
            .buttonStyle(.plain)
            #if os(iOS)
            .contentShape(.contextMenuPreview, lifted)
            #endif
            .contextMenu { actions(after: afterMenu) }
            .accessibilityLabel("Ver \(CourseText.spoken(card))")
            .accessibilityValue(card.partOf == nil ? CoursesTall.shortNote(card.phrase) : "")
            .accessibilityActions { actions { $0() } }
    }

    @ViewBuilder private func actions(after: @escaping (@escaping () -> Void) -> Void) -> some View {
        Button("Ver este curso") { after { model.showCourse(card.id) } }
        if CourseText.canMark(card) { Button(CourseText.button(card)) { after { model.lessonDone(card.id) } } }
        if card.isPlan { Button(CourseText.seePlan) { model.openPlan(card.id) } }
        Button("Editar cursos") { model.editCourses() }
    }
}

private extension TallStage {
    /// El número y «de 24», en la misma línea base.
    @ViewBuilder func count(_ card: CourseCard, big: CGFloat, small: CGFloat, gap: CGFloat, weight: Double, clock: Double,
                            tracking: CGFloat = CoursesTall.countTracking) -> some View {
        if card.total == 0 || card.partOf != nil {
            Text(AttributedString(card.partOf != nil ? CourseText.inside : CourseText.count(card), tracking: tracking * font(small)))
                .font(.app(font(small), 600)).fixedSize()
        } else {
            // El apretado del número también quita aire por su derecha.
            HStack(alignment: .firstTextBaseline, spacing: pt(gap - 0.03 * big)) {
                Text(AttributedString("\(card.done)", tracking: -0.03 * pt(big))).font(.app(pt(big), clock, width: 92))
                Text(AttributedString("de \(card.total)", tracking: tracking * font(small))).font(.app(font(small), weight))
            }
            .fixedSize()
        }
    }
}

struct TallWaitingArea: View {
    var model: WindowModel
    var stage: TallStage
    var others: [CourseCard]
    var face: CoursesFace
    var size: CGSize
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Un curso en su hueco. Con movimiento reducido, el que cambia de hueco se funde en el nuevo en vez de cruzar la pantalla.
    struct Place: Identifiable {
        var id: String, card: CourseCard, index: Int
        init(_ card: CourseCard, at index: Int, still: Bool) {
            (self.card, self.index) = (card, index)
            id = still ? "\(card.id) \(index)" : "\(card.id)"
        }
    }

    var body: some View {
        if let proposal = model.courseProposal {
            // La propuesta, arriba; los demás, en lo que queda.
            let height = others.isEmpty ? size.height : min(size.height, stage.pt(116))
            VStack(spacing: stage.pt(16)) {
                proposalCard(proposal).frame(width: size.width, height: height)
                if !others.isEmpty {
                    grid(CGSize(width: size.width, height: max(0, size.height - height - stage.pt(16))), alwaysGrid: true)
                }
            }
        } else {
            grid(size, alwaysGrid: false)
        }
    }

    private func layout(_ size: CGSize, alwaysGrid: Bool) -> CoursesTall.Waiting {
        let gap = stage.pt(16)
        guard alwaysGrid else {
            return CoursesTall.waiting(count: others.count, width: size.width, height: size.height, gap: gap, stacked: face != .bob)
        }
        // Bajo la propuesta solo queda una fila; lo demás se desliza.
        let half = (size.width - gap) / 2
        // Con más de una fila, la segunda asoma.
        let row = others.count > 2 ? size.height - gap - stage.pt(14) : size.height
        let rects = others.count == 1 ? [CGRect(origin: .zero, size: size)] : others.indices.map {
            CGRect(x: CGFloat($0 % 2) * (half + gap), y: CGFloat($0 / 2) * (row + gap), width: half, height: row)
        }
        let content = rects.map(\.maxY).max() ?? 0
        return CoursesTall.Waiting(rects: rects, contentHeight: content, scrolls: content > size.height + 0.5)
    }

    @ViewBuilder private func grid(_ size: CGSize, alwaysGrid: Bool) -> some View {
        let layout = layout(size, alwaysGrid: alwaysGrid)
        let mini = alwaysGrid || others.count > 2
        let cards = ZStack(alignment: .topLeading) {
            ForEach(zip(others, layout.rects).enumerated().map { Place($1.0, at: $0, still: reduceMotion) }) { place in
                let card = place.card, rect = layout.rects[place.index]
                Group {
                    if mini { miniCard(card, rect.size) }
                    else if face == .bob { tallCard(card, rect.size) }
                    else { rowCard(card, rect.size) }
                }
                .modifier(OpensCourse(model: model, card: card, lifted: AnyShape(RoundedRectangle(cornerRadius: radius, style: .circular))))
                .padPlace(rect)
                .transition(.blockFace)
            }
        }
        .frame(width: size.width, height: layout.scrolls ? layout.contentHeight : size.height, alignment: .topLeading)
        if layout.scrolls {
            FadingList(size: size, fade: stage.pt(22)) { cards }
        } else {
            cards
        }
    }

    /// La lista que se desliza: lo que sigue se funde por abajo, y por arriba lo que ya ha pasado.
    private struct FadingList<Content: View>: View {
        var size: CGSize
        var fade: CGFloat
        @ViewBuilder var content: Content
        @State private var isScrolled = false
        @State private var isAtEnd = false
        @Environment(\.isRendering) private var isRendering

        var body: some View {
            Group {
                if isRendering {
                    content.frame(width: size.width, height: size.height, alignment: .topLeading)
                } else {
                    ScrollView { content }
                        .scrollIndicators(.never)
                        // Las sombras salen por los lados; por arriba y por abajo corta la máscara.
                        .scrollClipDisabled()
                        .scrollBounceBehavior(.basedOnSize)
                        .onScrollGeometryChange(for: [Bool].self) {
                            [$0.contentOffset.y > 2, $0.contentOffset.y + $0.containerSize.height > $0.contentSize.height - 2]
                        } action: { _, now in (isScrolled, isAtEnd) = (now[0], now[1]) }
                        .frame(width: size.width, height: size.height)
                }
            }
            .contentShape(Rectangle())
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(isScrolled ? 0 : 1), .black], startPoint: .top, endPoint: .bottom).frame(height: fade)
                    Rectangle()
                    LinearGradient(colors: [.black, .black.opacity(isAtEnd ? 1 : 0)], startPoint: .top, endPoint: .bottom).frame(height: fade)
                }
                .padding(.horizontal, -40)
                .animation(.easeOut(duration: 0.15), value: isScrolled)
                .animation(.easeOut(duration: 0.15), value: isAtEnd)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Otros cursos")
        }
    }

    private func paint(_ card: CourseCard) -> Theme.Paint {
        let tone = CoursesTall.waitingTone(card)
        if tone != .veil { return theme.paint(tone) }
        let veil = TallColors(theme).veil
        return Theme.Paint(top: veil, middle: veil, bottom: veil, ink: theme.over, ink2: theme.over2, shadow: .black.opacity(0.6))
    }

    private var radius: CGFloat { theme.isLight ? 48 : 36 }

    private func background(_ paint: Theme.Paint) -> some View {
        ZStack {
            DropShadow(color: face == .bob ? .black.opacity(0.6) : paint.shadow, radius: radius)
            PaintFill(paint: paint, shape: RoundedRectangle(cornerRadius: radius, style: .circular))
        }
    }

    private func title(_ text: String, size: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        // En las cuartas de tarjeta, tres palabras van en dos renglones aunque quepan en uno (dibujo 25).
        let line = TextFit.width(text, font: AppFont.ctFont(stage.font(size), theme.titleWeight), tracking: -0.026 * stage.font(size))
        let room = size < 35 && text.split(separator: " ").count > 2 ? min(width, line * 0.75) : width
        let lineHeight: CGFloat = size < 35 ? 35.0 / 31 : 38.0 / 35
        let fit = TextFit.fit(text, size: stage.font(size), min: stage.font(size * 0.68), lines: 2, extraLines: 3, weight: theme.titleWeight,
                              width: max(room, 40), height: height, tracking: -0.026, lineHeight: lineHeight, prefersTwo: size < 40)
        return FittedText(fit: fit, weight: theme.titleWeight, tracking: -0.026, lineHeight: lineHeight)
    }

    /// La de Bob-0: nombre en dos renglones, nota, cuenta y la probeta.
    private func tallCard(_ card: CourseCard, _ size: CGSize) -> some View {
        let paint = paint(card)
        let tube = stage.pt(56), inset = stage.pt(24)
        let width = size.width - stage.pt(28) - tube - inset - stage.pt(12)
        let note = card.partOf == nil ? CoursesTall.shortNote(card.phrase) : CourseText.inside
        let fit = TextFit.fit(note, size: stage.font(21), min: stage.font(17), lines: 2, extraLines: 2, weight: 520, width: width,
                              tracking: TallText.small, lineHeight: 26.0 / 21)
        let f = CoursesTall.fraction(done: card.done, total: card.total)
        let room = size.height - 2 * inset
        return ZStack(alignment: .topLeading) {
            background(paint)
            title(CourseText.name(card), size: 35, width: width, height: stage.pt(80))
                .offset(x: stage.pt(28), y: stage.pt(20))
            TallText(lines: CoursesTall.greedy(note, size: fit.size, width: width) ?? fit.lines, size: fit.size, weight: 520,
                     tracking: TallText.small, lineHeight: 26.0 / 21)
                .offset(x: stage.pt(29), y: stage.pt(100))
            stage.count(card, big: 64, small: 29, gap: 9, weight: 560, clock: theme.clockWeight, tracking: TallText.small)
                .frame(height: size.height - stage.pt(10), alignment: .bottomLeading)
                .offset(x: stage.pt(27))
            ZStack(alignment: .bottom) {
                Capsule(style: .circular).fill(Color(red: 27 / 255, green: 18 / 255, blue: 17 / 255, opacity: 0.13))
                if f > 0 {
                    UnevenRoundedRectangle(topLeadingRadius: stage.pt(14), topTrailingRadius: stage.pt(14), style: .circular)
                        .fill(theme.body)
                        .frame(height: max(stage.pt(9), f * room))
                }
            }
            .frame(width: tube, height: room)
            .clipShape(Capsule(style: .circular))
            .offset(x: size.width - tube - inset, y: inset)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .foregroundStyle(paint.ink)
        .contentShape(Rectangle())
    }

    /// La del camino: a todo el ancho.
    private func rowCard(_ card: CourseCard, _ size: CGSize) -> some View {
        let paint = paint(card)
        let count = CoursesTall.countWidth(card, big: stage.pt(92), small: stage.font(29), clock: theme.clockWeight)
        let width = size.width - stage.pt(36 + 36 + 20) - count
        let note = card.partOf == nil ? card.phrase : CourseText.inside
        let y = max(0, (size.height - stage.pt(113)) / 2)
        return ZStack(alignment: .topLeading) {
            background(paint)
            TallLine(text: CourseText.name(card), size: stage.pt(44), weight: theme.titleWeight, width: width, least: 0.6, tracking: -0.026, lineHeight: 50.0 / 44)
                .offset(x: stage.pt(36), y: y + stage.pt(13))
            TallLine(text: note, size: stage.font(24), weight: 520, width: width, lineHeight: 31.0 / 24)
                .offset(x: stage.pt(38), y: y + stage.pt(64))
            stage.count(card, big: 92, small: 29, gap: 11, weight: 600, clock: theme.clockWeight)
                .frame(width: size.width - stage.pt(36), height: stage.pt(96), alignment: .bottomTrailing)
                .offset(y: y + stage.pt(16))
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .foregroundStyle(paint.ink)
        .contentShape(Rectangle())
    }

    /// Dos por dos: el nombre y la cuenta en columna.
    private func miniCard(_ card: CourseCard, _ size: CGSize) -> some View {
        let paint = paint(card)
        let column = max(stage.pt(90), CoursesTall.countWidth(card, big: stage.pt(70), small: stage.font(21), clock: theme.clockWeight, stacked: true))
        let width = size.width - stage.pt(28 + 26 + 8) - column
        return ZStack {
            background(paint)
            HStack(spacing: 0) {
                title(CourseText.name(card), size: 31, width: width, height: size.height - 16)
                    .padding(.leading, stage.pt(28))
                Spacer(minLength: 0)
                VStack(spacing: stage.pt(2)) {
                    if card.total == 0 || card.partOf != nil {
                        Text(card.partOf != nil ? "En el plan" : "Sin\nlecciones").font(.app(stage.font(21), 600)).multilineTextAlignment(.center)
                    } else {
                        Text(AttributedString("\(card.done)", tracking: -0.03 * stage.pt(70)))
                            .font(.app(stage.pt(70), theme.clockWeight, width: 92))
                            .offset(x: stage.pt(1.5))
                            .frame(height: stage.pt(60))
                        Text(AttributedString("de \(card.total)", tracking: TallText.small * stage.font(21))).font(.app(stage.font(21), 600))
                    }
                }
                .fixedSize()
                .offset(y: -stage.pt(1))
                .padding(.trailing, stage.pt(26))
            }
        }
        .frame(width: size.width, height: size.height)
        .foregroundStyle(paint.ink)
        .contentShape(Rectangle())
    }

    private func proposalCard(_ proposal: CourseProposal) -> some View {
        let paint = paint(CourseCard(id: UUID(), name: "", done: 0, total: 0, progress: 0, tone: .veil, phrase: ""))
        var add = theme
        add.button = theme.paper
        add.buttonInk = theme.ink
        return ZStack {
            background(paint)
            HStack(spacing: stage.pt(16)) {
                title("¿Añado «\(proposal.name)»?", size: 31, width: size.width - stage.pt(340), height: stage.pt(90))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Button("Añadir") { model.addProposedCourse(proposal) }
                    .buttonStyle(.pill(height: stage.touch(64), fontSize: stage.font(23)))
                    .environment(\.theme, add)
                    .accessibilityLabel("Añadir \(proposal.name)")
                Button("No") { model.declineProposedCourse(proposal) }
                    .buttonStyle(.pill(.soft, height: stage.touch(64), fontSize: stage.font(23)))
                    .environment(\.theme, TallColors.quiet(theme))
                    .accessibilityLabel("No añadir \(proposal.name)")
            }
            .padding(.horizontal, stage.pt(28))
        }
        .foregroundStyle(paint.ink)
    }
}

extension CoursesTall {
    /// El de «de 24», en em.
    static let countTracking: CGFloat = -0.012

    /// La «a», la «e», la «o» y la «y» van con la palabra que sigue.
    static func glue(_ text: String) -> String {
        ["a", "e", "o", "y"].reduce(text) { $0.replacingOccurrences(of: " \($1) ", with: " \($1)\u{a0}") }
    }

    /// Dos renglones llenando el primero, como en las fotos; `nil` si no cabe así.
    static func greedy(_ text: String, size: CGFloat, width: CGFloat) -> [String]? {
        let font = AppFont.ctFont(size, 520), tracking = TallText.small * size
        let glued = glue(text)
        let words = glued.split(separator: " ").map(String.init)
        var first: [String] = []
        for word in words where TextFit.width((first + [word]).joined(separator: " "), font: font, tracking: tracking) <= width { first.append(word) }
        guard !first.isEmpty, Array(words.prefix(first.count)) == first else { return nil }
        let rest = words.dropFirst(first.count).joined(separator: " ")
        if rest.isEmpty { return [glued] }
        return TextFit.width(rest, font: font, tracking: tracking) <= width ? [first.joined(separator: " "), rest] : nil
    }

    /// Lo que ocupa la cuenta, para saber cuánto queda para el nombre.
    static func countWidth(_ card: CourseCard, big: CGFloat, small: CGFloat, clock: Double, stacked: Bool = false) -> CGFloat {
        let tracking = countTracking * small
        if card.total == 0 || card.partOf != nil {
            return TextFit.width(card.partOf != nil ? CourseText.inside : CourseText.count(card), font: AppFont.ctFont(small, 600), tracking: tracking)
        }
        let number = TextFit.width("\(card.done)", font: AppFont.ctFont(big, clock, width: 92), tracking: -0.03 * big)
        let of = TextFit.width("de \(card.total)", font: AppFont.ctFont(small, 600), tracking: tracking)
        return stacked ? max(number, of) : number + of + small * 0.4
    }
}

/// Una franja de la pila: el color flojo, el agua hasta lo que lleva y lo escrito donde no lo corte.
struct TallWaitingStrip: View {
    var model: WindowModel
    var stage: TallStage
    var card: CourseCard
    /// Lo que se ve de ella; `rect` es más alta y la siguiente la tapa.
    var height: CGFloat
    var rect: CGRect
    var index: Int
    var isLast: Bool
    var isSmall: Bool
    @Environment(\.theme) private var theme
    /// Lo que mide una onda, en el dibujo.
    private static let wave: CGFloat = 520

    var body: some View {
        let tone = CoursesTall.waitingTone(card)
        let veil = TallColors(theme).veil
        let paint = tone == .veil ? Theme.Paint(top: veil, middle: veil, bottom: veil, ink: theme.over, ink2: theme.over2, shadow: .clear) : theme.paint(tone)
        // El pie, redondo también cuando lo tapa la siguiente: al traer otro delante, a medias se ve.
        let top = stage.pt(isSmall ? 30 : 44), bottom = isLast && isSmall ? stage.pt(36) : top
        let shape = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top, style: .circular)
        let f = CoursesTall.fraction(done: card.done, total: card.total)
        // En puntos del dibujo, como en `reparte`.
        let h = height / stage.k
        let level = f > 0 ? h - max(9, f * h) : h + 20
        let split = CoursesTall.split(level: level, height: h)
        let count = CoursesTall.countWidth(card, big: stage.pt(isSmall ? 46 : 92), small: stage.font(isSmall ? 25 : 29), clock: theme.clockWeight)
        let width = max(40, rect.width - stage.pt(36 + 36 + 20) - count)

        let phase = (300 * CGFloat(index) + 120).truncatingRemainder(dividingBy: Self.wave)
        // El degradado mide lo que la onda entera, que se sale por los dos lados.
        let from = -(Self.wave + phase) * stage.k / max(rect.width, 1), to = (3 * Self.wave - phase) * stage.k / max(rect.width, 1)

        ZStack(alignment: .topLeading) {
            LiftShadow(radius: top)
            if isLast { DropShadow(color: theme.shadowTone, radius: bottom) }
            if isSmall || tone == .veil {
                PaintFill(paint: paint, shape: shape)
            } else {
                shape.fill(pale(tone, paint))
                TallWave(form: WaveForm(level: stage.pt(level), amplitude: stage.pt(f * h > 14 ? 7 : 4), length: stage.pt(Self.wave), phase: stage.pt(phase)),
                         fill: WaveFill(colors: [paint.top, paint.bottom], stops: [0, 1], from: UnitPoint(x: from, y: 0.5), to: UnitPoint(x: to, y: 0.5)), period: nil)
                    .clipShape(shape)
            }
            EdgeLight(shape: shape)

            TallLine(text: CourseText.name(card), size: stage.font(isSmall ? 33 : 44), weight: theme.titleWeight, width: width, least: 0.6,
                     tracking: -0.026, lineHeight: isSmall ? 38.0 / 33 : 50.0 / 44)
                .offset(x: stage.pt(36), y: isSmall ? (height - stage.pt(38)) / 2 : stage.pt(split.name))
            if !isSmall, let note = split.note {
                TallLine(text: card.partOf == nil ? card.phrase : CourseText.inside, size: stage.font(24), weight: 520, width: width, lineHeight: 31.0 / 24)
                    .offset(x: stage.pt(38), y: stage.pt(note))
            }
            countView
                .frame(width: rect.width - stage.pt(36), height: isSmall ? height : stage.pt(96), alignment: isSmall ? .trailing : .bottomTrailing)
                .offset(y: isSmall ? 0 : stage.pt(17))
        }
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .foregroundStyle(paint.ink)
        .contentShape(Rectangle())
        .modifier(OpensCourse(model: model, card: card, lifted: AnyShape(Visible(height: height, radius: top))))
    }

    /// Solo lo que se ve de la franja.
    private struct Visible: Shape {
        var height: CGFloat, radius: CGFloat
        func path(in rect: CGRect) -> Path {
            RoundedRectangle(cornerRadius: radius, style: .circular).path(in: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: height))
        }
    }

    private var countView: some View {
        stage.count(card, big: isSmall ? 46 : 92, small: isSmall ? 25 : 29, gap: 11, weight: 600, clock: theme.clockWeight)
    }

    /// El color de la parte vacía.
    private func pale(_ tone: Tone, _ paint: Theme.Paint) -> Color {
        func hex(_ rgb: UInt32) -> Color { Color(.sRGB, red: Double(rgb >> 16 & 0xff) / 255, green: Double(rgb >> 8 & 0xff) / 255, blue: Double(rgb & 0xff) / 255) }
        switch tone {
        case .orange: return hex(theme.isLight ? 0xfff0e0 : 0xffc398)
        case .yellow: return hex(theme.isLight ? 0xfff8e2 : 0xffe9ae)
        case .mint: return theme.paper
        case .cream: return hex(0xfff8ec)
        default: return paint.top
        }
    }
}
