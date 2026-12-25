import NimbusCore
import SwiftUI

// Cursos: un bloque enorme para el curso que toca y los demás al lado. El sitio de cada cosa lo dice `CoursesLayout`.

extension WindowModel {
    /// Pone delante un curso.
    func showCourse(_ id: UUID) {
        guard courses.contains(where: { $0.id == id }) else { return }
        courseInFront = id
    }

    /// Abre los cursos de Ajustes, que es donde se añaden y se cambian.
    func editCourses() { app.onOpenSettings(.courses) }
}

private extension CourseCard {
    /// Esperando, lo que ya va dentro de un plan sale apagado.
    var waitingTone: Tone { partOf == nil ? tone : .veil }
}

/// Los colores de un curso: `cursos.css` retoca algunos de los de las asignaturas.
enum CoursePaint {
    static func paint(_ tone: Tone, _ theme: Theme) -> Theme.Paint {
        func p(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ ink: Color, _ ink2: Color, _ shadow: Color) -> Theme.Paint {
            Theme.Paint(top: hex(a), middle: hex(b), bottom: hex(c), ink: ink, ink2: ink2, shadow: shadow)
        }
        if theme.isLight {
            switch tone {
            case .paper: return p(0xffffff, 0xf3f8ff, 0xd3e3ff, theme.ink, hex(0x4d5779), hex(0x325cb4, 0.55))
            case .orange: return p(0xfff6ec, 0xffe1c8, 0xffbd9b, hex(0x48150b), hex(0x5e2415), hex(0xde6e3c, 0.42))
            // Una sombra invisible, que no es «sin sombra»: así conserva el brillo de arriba.
            case .veil: return p(0xe6edf9, 0xdde6f5, 0xd3dff2, theme.over, hex(0x4d5779), hex(0x000000, 0))
            default: return theme.paint(tone)
            }
        }
        // Opaco: el bloque puede tapar la cabeza.
        if tone == .veil { return p(0x00594a, 0x005142, 0x004a3c, theme.over, theme.over2, .clear) }
        return theme.paint(tone)
    }

    /// El hilo del curso con fecha lleva el tono del fondo.
    static func thread(_ tone: Tone, _ theme: Theme) -> Color {
        if tone == .paper { return hex(theme.isLight ? 0x2b63cf : 0x00735d) }
        return paint(tone, theme).ink
    }

    private static func hex(_ rgb: UInt32, _ alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double(rgb >> 16 & 0xff) / 255, green: Double(rgb >> 8 & 0xff) / 255, blue: Double(rgb & 0xff) / 255, opacity: alpha)
    }
}

struct CourseBackground: View {
    var paint: Theme.Paint
    var radius: CGFloat
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            if paint.shadow != .clear { DropShadow(color: paint.shadow, radius: radius) }
            PaintFill(paint: paint, shape: RoundedRectangle(cornerRadius: radius, style: .circular))
        }
        .accessibilityHidden(true)
    }
}

extension EnvironmentValues {
    /// Al entrar, los hilos empiezan vacíos y se llenan.
    @Entry fileprivate var threadsAreFull = true
}

private enum CourseFocus: Hashable { case mark, plan, edit, card(UUID) }

struct CoursesView: View {
    var model: WindowModel
    @State private var isFull = false
    @State private var isScrolled = false
    @FocusState private var focus: CourseFocus?
    @State private var hop = false
    @State private var lastMark = Date.distantPast
    @Environment(\.piecePhase) private var phase
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let plan = model.plan {
                PlanView(model: model, plan: plan)
                    .transition(.opacity)
            } else {
                GeometryReader { proxy in
                    let asks = model.courseProposal.map { CourseProposalCard.smallHeight($0, window: proxy.size.width, theme: theme) }
                    let layout = CoursesLayout(width: proxy.size.width, height: proxy.size.height, gap: theme.gap, count: model.courses.count,
                                               asks: asks)
                    content(layout)
                }
                .transition(.opacity)
            }
        }
        .animation(isRendering || reduceMotion ? nil : .easeOut(duration: 0.2), value: model.plan?.courseID)
        // Al volver del plan, el teclado sigue donde estaba.
        .onChange(of: model.plan?.courseID) { old, new in
            guard old != nil, new == nil else { return }
            Task { focus = .plan }
        }
        .environment(\.threadsAreFull, isFull || isRendering || reduceMotion)
        .onChange(of: phase) { _, phase in if phase == .leaving { hop = false } }
        .task(id: phase) {
            guard phase == .shown, !isFull else { return }
            try? await Task.sleep(for: .milliseconds(280))
            isFull = true
        }
    }

    private func content(_ layout: CoursesLayout) -> some View {
        let order = CoursesLayout.order(model.courses, front: model.courseInFront)
        return ZStack(alignment: .topLeading) {
            Button { model.ask() } label: { Color.clear.contentShape(Ellipse()).modifier(WatchedFocus()) }
                .buttonStyle(.plain)
                .focusShape(Ellipse())
                .accessibilityLabel("Hablar con el asistente")
                .personaSlot(.peek)
                .accessibilitySortPriority(-1)
                .place(layout.head.offsetBy(dx: 0, dy: hop ? layout.head.width * 0.1 : 0))

            if let big = order.big {
                if let rect = layout.outsideTitle {
                    outsideTitle(big, layout: layout)
                        .piece(0)
                        .accessibilitySortPriority(4)
                        .place(rect)
                        .id(big.id)
                        .transition(Self.swap)
                }

                ForEach(blocks(big, order.others, layout: layout)) { block in
                    CourseBlock(paint: CoursePaint.paint(block.isBig ? block.card.tone : block.card.waitingTone, theme), radius: block.radius, lifts: !block.isBig) {
                        if block.isBig {
                            BigCourseCard(card: block.card, layout: layout, focus: $focus, mark: { mark(block.card, layout: layout) }, edit: { model.editCourses() },
                                          see: { model.openPlan(block.card.id) },
                                          fill: { model.fillLessons(block.card.id) })
                                .id(block.card.id)
                                .transition(Self.swap)
                        } else {
                            waitingCard(block.card, layout: layout, rect: block.rect, style: block.style)
                                .id(block.style)
                                .transition(Self.swap)
                        }
                    }
                    .piece(block.turn)
                    .accessibilitySortPriority(Double(3 - block.turn))
                    .place(block.rect)
                    .transition(reduceMotion ? .fade : .opacity)
                    // El que crece pasa por encima.
                    .zIndex(block.isBig ? 2 : 1)
                }

                if let proposal = model.courseProposal, let rect = layout.proposal {
                    proposalCard(proposal, layout: layout, rect: rect)
                        .piece(1)
                        .accessibilitySortPriority(2)
                        .place(rect)
                }

                if let rect = layout.list {
                    list(order.others, layout: layout, rect: rect)
                        .piece(1)
                        .accessibilitySortPriority(2)
                        .place(rect)
                }
            } else if let proposal = model.courseProposal {
                proposalCard(proposal, layout: layout, rect: layout.big, isMain: true)
                    .piece(0)
                    .accessibilitySortPriority(3)
                    .place(layout.big)
            } else {
                EmptyCourses(layout: layout) { model.editCourses() }
                    .piece(0)
                    .accessibilitySortPriority(3)
                    .place(layout.big)
            }
        }
        .animation(isRendering || reduceMotion ? nil : .stage(0.44), value: order.big?.id)
    }

    /// Un bloque conserva su identidad al cambiar de sitio: el pulsado crece hasta ser el grande y el grande se recoge.
    private struct Placed: Identifiable {
        var id: UUID
        var card: CourseCard
        var rect: CGRect
        var turn: Int
        var radius: CGFloat
        var style = WaitingCourseCard.Style.second
        var isBig: Bool { turn == 0 }
    }

    /// En la lista no hay de dónde crecer: el grande se queda en su sitio y cambia lo de dentro.
    private static let fixedBig = UUID()

    private func blocks(_ big: CourseCard, _ others: [CourseCard], layout: CoursesLayout) -> [Placed] {
        var placed = [Placed(id: layout.list == nil ? big.id : Self.fixedBig, card: big, rect: layout.big, turn: 0, radius: theme.radius)]
        // La propuesta puede haberse quedado el sitio mayor: entonces el primero que espera va al otro.
        let spots = [(layout.second, WaitingCourseCard.Style.second), (layout.third, .third)].filter { $0.0 != nil }
        for (i, spot) in spots.enumerated() {
            guard let rect = spot.0, others.indices.contains(i) else { continue }
            placed.append(Placed(id: others[i].id, card: others[i], rect: rect, turn: i + 1,
                                 radius: WaitingCourseCard.radius(spot.1, layout: layout, height: rect.height, theme: theme), style: spot.1))
        }
        return placed
    }

    private func proposalCard(_ proposal: CourseProposal, layout: CoursesLayout, rect: CGRect, isMain: Bool = false) -> some View {
        CourseProposalCard(proposal: proposal, layout: layout, rect: rect, isMain: isMain,
                           add: { model.addProposedCourse(proposal) }, decline: { model.declineProposedCourse(proposal) })
    }

    /// Lo de antes se va enseguida y lo nuevo aparece cuando el bloque casi ha llegado.
    private static let swap = AnyTransition.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.28).delay(0.18)),
                                                       removal: .opacity.animation(.easeOut(duration: 0.045)))

    private func open(_ card: CourseCard) {
        // Quien va con el teclado sigue en el curso que acaba de abrir.
        let hadFocus = focus == .card(card.id)
        model.showCourse(card.id)
        guard hadFocus else { return }
        Task { focus = CourseText.canMark(card) ? .mark : card.isPlan ? .plan : .edit }
    }

    private func waitingCard(_ card: CourseCard, layout: CoursesLayout, rect: CGRect, style: WaitingCourseCard.Style) -> some View {
        WaitingCourseCard(card: card, layout: layout, rect: rect, style: style) { open(card) }
            .focused($focus, equals: .card(card.id))
            .personaSlot(.interest)
            .contextMenu {
                Button("Ver este curso") { afterMenu { open(card) } }
                if CourseText.canMark(card) { Button(CourseText.button(card)) { afterMenu { model.lessonDone(card.id) } } }
                if card.isPlan { Button(CourseText.seePlan) { model.openPlan(card.id) } }
                Button("Editar cursos") { model.editCourses() }
            }
    }

    private func list(_ others: [CourseCard], layout: CoursesLayout, rect: CGRect) -> some View {
        let rows = VStack(spacing: layout.rowGap) {
            if let proposal = model.courseProposal {
                proposalCard(proposal, layout: layout, rect: CGRect(x: 0, y: 0, width: rect.width, height: layout.proposalHeight))
            }
            ForEach(others) { card in
                CourseBlock(paint: CoursePaint.paint(card.waitingTone, theme), radius: WaitingCourseCard.radius(.row, layout: layout, height: layout.rowHeight, theme: theme), lifts: false) {
                    waitingCard(card, layout: layout, rect: CGRect(x: 0, y: 0, width: rect.width, height: layout.rowHeight), style: .row)
                }
                .frame(height: layout.rowHeight)
            }
        }
        let fade: CGFloat = 30
        // Fuera de pantalla no se dibuja el desplazamiento de AppKit.
        return Group {
            if isRendering {
                rows.frame(width: rect.width, height: rect.height, alignment: .top)
            } else {
                ScrollView { rows.padding(.bottom, fade) }
                    .scrollIndicators(.never)
                    // Las sombras salen por los lados; por arriba y por abajo corta la máscara.
                    .scrollClipDisabled()
                    .scrollBounceBehavior(.basedOnSize)
                    .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 2 } action: { _, scrolled in isScrolled = scrolled }
            }
        }
        .contentShape(Rectangle())
        .clipShape(SideRoom(room: 40, top: isScrolled ? 0 : 40))
        // Lo que sigue se funde, para que se vea que hay más y no parezca cortado.
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(isScrolled ? 0 : 1), .black], startPoint: .top, endPoint: .bottom).frame(height: fade)
                Rectangle()
                // Sin desplazar, el fundido no llega a los botones de la propuesta.
                LinearGradient(colors: [.black, .black.opacity(layout.listOverflows ? 0 : 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: isScrolled ? fade : layout.footFade(fade))
            }
            .padding(.horizontal, -40)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Otros cursos")
    }

    private func outsideTitle(_ card: CourseCard, layout: CoursesLayout) -> some View {
        let rect = layout.outsideTitle ?? .zero
        let size = layout.bigMetrics.title
        let fit = TextFit.fit(CourseText.name(card), size: size, min: size * 0.72, lines: 2, extraLines: 4, weight: theme.titleWeight, extraMin: 17,
                              width: rect.width, height: rect.height, tracking: -0.026, lineHeight: 0.99, prefersTwo: true)
        return FittedText(fit: fit, weight: theme.titleWeight, tracking: -0.026, lineHeight: 0.99, isHeader: true)
            .foregroundStyle(theme.over)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    private func mark(_ card: CourseCard, layout: CoursesLayout) {
        // Un doble clic no cuenta dos lecciones.
        guard Date().timeIntervalSince(lastMark) > 0.6 else { return }
        lastMark = Date()
        model.lessonDone(card.id)
        // Con la última lección el botón desaparece.
        if focus == .mark, card.done + 1 >= card.total { Task { focus = .edit } }
        guard !reduceMotion, !isRendering else { return }
        let metrics = layout.bigMetrics, rect = layout.big
        let progress = card.total > 0 ? Double(card.done + 1) / Double(card.total) : 0
        let line = rect.width - 2 * metrics.pad - metrics.dot
        // La punta del hilo, para que los ojos la sigan.
        let y = rect.maxY - metrics.pad - max(metrics.button, 3 * metrics.phraseLine) - metrics.below * metrics.dot - metrics.dot / 2
        let x = rect.minX + metrics.pad + metrics.dot / 2 + LittleThread.filled(progress, line: line, dot: metrics.dot, lead: 10)
        model.persona.look(at: CGPoint(x: x, y: y), for: 1.5)
        withAnimation(.stage(0.2)) { hop = true }
        Task {
            try? await Task.sleep(for: .milliseconds(210))
            withAnimation(.stage(0.38)) { hop = false }
        }
    }
}

/// Recorta por arriba y por abajo, y deja sitio a los lados.
private struct SideRoom: Shape {
    var room: CGFloat
    var top: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX - room, y: rect.minY - top, width: rect.width + 2 * room, height: rect.height + top))
    }
}

/// La materia de un curso, con lo que lleve dentro. Al cambiar de sitio se estira ella; lo de dentro ya viene a su medida.
private struct CourseBlock<Content: View>: View {
    var paint: Theme.Paint
    var radius: CGFloat
    /// Sube un poco al señalarlo.
    var lifts: Bool
    @ViewBuilder var content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    var body: some View {
        GeometryReader { _ in
            ZStack(alignment: .topLeading) {
                CourseBackground(paint: paint, radius: radius)
                content
            }
        }
        .offset(y: isHovering && lifts && !reduceMotion ? -3 : 0)
        .animation(.stage(0.35), value: isHovering)
        .onHover { isHovering = $0 }
    }
}

/// Junta las cifras sin estrechar la última: `tracking` también la estrecha a ella, y en una ventana de verdad su canto sale cortado.
private func tight(_ text: String, by amount: CGFloat) -> AttributedString {
    var tight = AttributedString(text)
    if text.count > 1 { tight[tight.startIndex..<tight.index(beforeCharacter: tight.endIndex)].kern = -amount }
    return tight
}

// MARK: - El que manda

private struct BigCourseCard: View {
    var card: CourseCard
    var layout: CoursesLayout
    var focus: FocusState<CourseFocus?>.Binding
    var mark: () -> Void
    var edit: () -> Void
    var see: () -> Void
    var fill: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.threadsAreFull) private var isFull
    @State private var bumps = 0

    var body: some View {
        let paint = CoursePaint.paint(card.tone, theme)
        let m = layout.bigMetrics, rect = layout.big
        let width = rect.width - 2 * m.pad

        // El nombre va dentro salvo en Pequeña. Deja sitio al botón de editar.
        let title = layout.outsideTitle == nil
            ? TextFit.fit(CourseText.name(card), size: min(m.title, (layout.size == .large ? 0.094 : 0.116) * width), min: 28, lines: 2, extraLines: 4,
                          weight: theme.titleWeight, extraMin: 20, width: width - 36, height: rect.height * 0.3, tracking: -0.026, lineHeight: 1, prefersTwo: true)
            : nil
        let titleHeight = title.map { CGFloat($0.lines.count) * $0.size } ?? 0

        let canMark = CourseText.canMark(card)
        // Un plan lleva dos botones: van siempre debajo de la frase.
        let pair = card.isPlan ? PlanButtons(mark: canMark ? CourseText.button(card) : nil, metrics: m, width: width) : nil
        // Sin lecciones, en el sitio de «Lección hecha» va el que lleva a ponerlas.
        let fills = card.total == 0 && !card.isPlan
        let single = canMark || fills
        let buttonWidth = single ? PillButtonStyle.width(fills ? CourseText.addLessons : CourseText.button(card), height: m.button, fontSize: m.buttonFont, padding: m.buttonPadding) : 0
        // Con un botón ancho y poco sitio, la frase va encima.
        let beside = width - buttonWidth - m.columnGap
        let isStacked = pair != nil || single && beside < 118
        let phraseWidth = !single || isStacked ? width : beside
        // Sin saber cuántas lecciones son, un «0» enorme y un hilo vacío no dicen nada.
        let isEmpty = card.total == 0
        let big = card.isFinished || isEmpty
        // En un plan hay sitio para pocos renglones: la frase encoge antes de gastar más.
        let phrase = CourseText.bySentence(card.phrase, TextFit.fit(card.phrase, size: big ? 30 : m.phrase, min: big ? 22 : 14, lines: isStacked ? 2 : 3,
                                                                    extraLines: isStacked ? 4 : 4, weight: big ? theme.titleWeight : 520, width: phraseWidth),
                                           weight: big ? theme.titleWeight : 520, width: phraseWidth)
        // Lo que toca de un plan se lee como «Terminado.»: en grande y con la tinta del bloque.
        let next = card.isPaused ? nil : card.next
        let nextSize: CGFloat = layout.size == .large ? 30 : layout.size == .medium ? 24 : 20
        let lead: CGFloat = layout.size == .large ? 17 : layout.size == .medium ? 15 : 14
        let leadWidth = ceil(TextFit.width("Toca", font: AppFont.ctFont(lead, 560))) + 8
        let toca = next.map { TextFit.fit(PlanText.glued($0.short), size: nextSize, min: 16, lines: 2, extraLines: 2, weight: theme.titleWeight,
                                          width: width - leadWidth, tracking: -0.026) }
        let phraseLine = big ? phrase.size * 1.15 : m.phraseLine * phrase.size / m.phrase
        let phraseHeight = toca.map { CGFloat($0.lines.count) * $0.size * 1.15 } ?? CGFloat(phrase.lines.count) * phraseLine
        let gap: CGFloat = toca == nil ? 8 : 18
        let buttons = pair.map { CGFloat($0.rows) * $0.height + CGFloat($0.rows - 1) * 8 } ?? m.button
        let lastRow = isStacked ? phraseHeight + gap + buttons : max(phraseHeight, single ? m.button : 56)

        let threadBlock = m.dot * (1 + m.above + m.below)
        let room = rect.height - 2 * m.pad - titleHeight - threadBlock - lastRow - (title == nil ? 0 : layout.size == .large ? 22 : 16)
        let n = number(width: width, room: room, metrics: m)

        return VStack(alignment: .leading, spacing: 0) {
            if let title {
                FittedText(fit: title, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1, isHeader: true)
            }
            Spacer(minLength: 0)
            if !isEmpty {
                figure(n, metrics: m, ink2: paint.ink2)
                thread
                    .padding(.top, m.above * m.dot)
                    .padding(.bottom, m.below * m.dot)
            }
            let row = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: gap)) : AnyLayout(HStackLayout(alignment: .center, spacing: m.columnGap))
            row {
                Group {
                    if let toca {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("Toca").font(.app(lead, 560)).foregroundStyle(paint.ink2).fixedSize()
                                .offset(y: AppFont.baselineShift(toca.size, theme.titleWeight, lineHeight: 1.15))
                            FittedText(fit: toca, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.15)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(card.phrase)
                    } else {
                        FittedText(fit: phrase, weight: big ? theme.titleWeight : 520, tracking: big ? -0.026 : 0, lineHeight: phraseLine / phrase.size)
                            .foregroundStyle(big ? paint.ink : paint.ink2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let pair {
                    let both = pair.rows == 1 ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
                    both {
                        if canMark { markButton(height: pair.height, fontSize: pair.fontSize, padding: pair.padding, fills: true) }
                        Button(CourseText.seePlan, action: see)
                            .focused(focus, equals: .plan)
                            .buttonStyle(.pill(.soft, height: pair.height, fontSize: pair.fontSize, padding: pair.padding, fills: !canMark || pair.rows > 1))
                            .fixedSize(horizontal: canMark && pair.rows == 1, vertical: false)
                            .environment(\.theme, seeTheme(paint))
                            .accessibilityLabel("\(CourseText.seePlan), \(CourseText.name(card))")
                    }
                } else if canMark {
                    markButton(height: m.button, fontSize: m.buttonFont, padding: m.buttonPadding, fills: isStacked)
                } else if fills {
                    Button(CourseText.addLessons, action: fill)
                        .focused(focus, equals: .mark)
                        .buttonStyle(.pill(height: m.button, fontSize: m.buttonFont, padding: m.buttonPadding, fills: isStacked))
                        .fixedSize(horizontal: !isStacked, vertical: false)
                        .environment(\.theme, buttonTheme)
                        .accessibilityLabel("\(CourseText.addLessons), \(CourseText.name(card))")
                }
            }
            .frame(minHeight: lastRow, alignment: single || card.isPlan ? .center : .bottom)
        }
        .padding(m.pad)
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .foregroundStyle(paint.ink)
        .overlay(alignment: .topTrailing) { editButton(paint) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(CourseText.name(card))
        .contextMenu {
            if canMark { Button(CourseText.button(card)) { afterMenu(mark) } }
            if card.isPlan { Button(CourseText.seePlan, action: see) }
            Button("Editar cursos", action: edit)
        }
        .onChange(of: card.done) { old, new in if new > old { bumps += 1 } }
    }

    private func markButton(height: CGFloat, fontSize: CGFloat, padding: CGFloat, fills: Bool) -> some View {
        Button(CourseText.button(card), action: mark)
            .focused(focus, equals: .mark)
            .buttonStyle(.pill(height: height, fontSize: fontSize, padding: padding, fills: fills))
            // La frase se parte; el botón no se estruja.
            .fixedSize(horizontal: !fills, vertical: false)
            // Sobre el verde hondo, el botón oscuro se perdería.
            .environment(\.theme, buttonTheme)
            .accessibilityLabel("\(CourseText.button(card)), \(CourseText.name(card))")
            .makesPersonaSmile()
    }

    /// El segundo botón, un velo de la tinta del bloque.
    private func seeTheme(_ paint: Theme.Paint) -> Theme {
        var t = theme
        t.soft = paint.ink.opacity(0.09)
        t.softInk = paint.ink
        return t
    }

    private var buttonTheme: Theme {
        var t = theme
        if card.tone == .veil && !theme.isLight { t.button = theme.paper; t.buttonInk = theme.ink }
        return t
    }

    /// Tan grande como quepa de ancho y de alto.
    private func number(width: CGFloat, room: CGFloat, metrics m: CoursesLayout.Big) -> CGFloat {
        let digits = TextFit.width("\(card.done)", font: AppFont.ctFont(100, theme.clockWeight, width: 92), tracking: -3) / 100
        let rest = TextFit.width("de \(card.total)", font: AppFont.ctFont(100, 620), tracking: -2.5) / 100
        let ems = card.total == 0 ? digits : digits + rest * m.ratio + 0.045 - 0.03 + 0.01
        return max(min(min(m.tall, width / ems), min(m.top, room / 0.74)), 34)
    }

    private func figure(_ n: CGFloat, metrics m: CoursesLayout.Big, ink2: Color) -> some View {
        let font = AppFont.ctFont(n, theme.clockWeight, width: 92)
        let ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font)
        // La línea base donde la pone CSS con `line-height: .73`.
        let baseline = (0.73 * n - ascent - descent) / 2 + ascent
        return ZStack(alignment: .topLeading) {
            HStack(alignment: .firstTextBaseline, spacing: n * 0.015) {
                Text(tight("\(card.done)", by: 0.03 * n))
                    .font(.app(n, theme.clockWeight, width: 92))
                    .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(card.done)))
                    .animation(isRendering ? nil : .stage(0.4), value: card.done)
                if card.total > 0 {
                    let of = max(n * m.ratio, 13)
                    Text("de \(card.total)")
                        .font(.app(of, 620))
                        .tracking(-0.025 * of)
                        .foregroundStyle(ink2)
                }
            }
            .fixedSize()
            .alignmentGuide(.top) { $0[.firstTextBaseline] - baseline }
        }
        .frame(height: 0.73 * n, alignment: .topLeading)
        .offset(x: -0.03 * n)
        .personaSlot(.rest)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CourseText.progress(card))
    }

    private var thread: some View {
        let m = layout.bigMetrics
        let tint = CoursePaint.thread(card.tone, theme)
        return LittleThread(progress: isFull ? card.progress : 0, dot: m.dot, lead: 10)
            .foregroundStyle(tint)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    let travel = LittleThread.filled(card.progress, line: proxy.size.width - m.dot, dot: m.dot, lead: 10)
                    // Al marcar una lección, un bulto recorre el hilo hasta la punta.
                    Circle()
                        .fill(tint)
                        .frame(width: m.dot * 0.62, height: m.dot * 0.62)
                        .keyframeAnimator(initialValue: Bump(), trigger: bumps) { view, bump in
                            view.scaleEffect(bump.scale).opacity(bump.opacity)
                                .offset(x: m.dot * 0.19 + bump.along * travel, y: m.dot * 0.19)
                        } keyframes: { _ in
                            KeyframeTrack(\.opacity) { MoveKeyframe(reduceMotion ? 0 : 1); LinearKeyframe(reduceMotion ? 0 : 1, duration: 0.55); LinearKeyframe(0, duration: 0.09) }
                            KeyframeTrack(\.along) { MoveKeyframe(0); CubicKeyframe(1, duration: 0.52) }
                            KeyframeTrack(\.scale) { MoveKeyframe(1); LinearKeyframe(1, duration: 0.5); CubicKeyframe(0.5, duration: 0.14) }
                        }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .accessibilityHidden(true)
    }

    private struct Bump {
        var along = 0.0, scale = 1.0, opacity = 0.0
    }

    private func editButton(_ paint: Theme.Paint) -> some View {
        Button(action: edit) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(paint.ink2)
                .frame(width: 32, height: 32)
                .background(paint.ink.opacity(0.07), in: Circle())
                .contentShape(Circle())
                .focusShape(Circle())
                .modifier(WatchedFocus())
                #if !os(macOS)
                // Se ve igual y se toca en 44.
                .frame(width: 44, height: 44).contentShape(Circle())
                #endif
        }
        .buttonStyle(.plain)
        .focused(focus, equals: .edit)
        .help("Editar cursos")
        .accessibilityLabel("Editar cursos")
        #if !os(macOS)
        .padding(-6)
        #endif
        // Con la esquina muy redonda de Claro, a 10 puntos rozaría la curva.
        .padding(max(layout.size == .small ? 10 : layout.size == .large ? 18 : 14, theme.radius * 0.34))
    }
}

// MARK: - Los que esperan

private struct WaitingCourseCard: View {
    enum Style { case second, third, row }
    var card: CourseCard
    var layout: CoursesLayout
    var rect: CGRect
    var style: Style
    var open: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.threadsAreFull) private var isFull

    static func radius(_ style: Style, layout: CoursesLayout, height: CGFloat, theme: Theme) -> CGFloat {
        style == .row || (style == .third && layout.size == .small) ? min(layout.rowRadius, height / 2) : theme.radius
    }

    private var insideSize: CGFloat { layout.size == .large ? 21 : layout.size == .medium ? 17 : 16 }
    private var radius: CGFloat { Self.radius(style, layout: layout, height: rect.height, theme: theme) }
    /// En Pequeña y en las filas estrechas, nombre, hilo y cuenta van en un renglón.
    private var isLine: Bool { layout.size == .small && (style == .third || style == .row) }

    var body: some View {
        let paint = CoursePaint.paint(card.waitingTone, theme)
        Button(action: open) {
            Group {
                if isLine { line(paint) }
                else if style == .second && layout.size != .small { tall(paint) }
                else { flat(paint) }
            }
            .frame(width: rect.width, height: rect.height, alignment: .topLeading)
            .foregroundStyle(paint.ink)
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .circular))
            .focusShape(RoundedRectangle(cornerRadius: radius, style: .circular))
            .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .help(CourseText.name(card))
        .accessibilityLabel("Ver \(CourseText.spoken(card))")
    }

    private var thread: some View {
        LittleThread(progress: isFull ? card.progress : 0, dot: (style == .second ? layout.secondMetrics : layout.thirdMetrics).dot, lead: CourseText.waitingLead)
            .accessibilityHidden(true)
    }

    private func natural(_ size: CGFloat) -> CGFloat {
        TextFit.width(CourseText.name(card), font: AppFont.ctFont(size, theme.titleWeight), tracking: -0.026 * size)
    }

    /// En pausa y con un nombre largo, la cuenta cede su sitio: sigue en el hilo y en VoiceOver.
    private func count(_ m: CoursesLayout.Small, room: CGFloat) -> String {
        if card.partOf != nil { return CourseText.inside }
        let count = CourseText.count(card)
        let fits = natural(m.title) + TextFit.width(count, font: AppFont.ctFont(m.count, 520)) <= room
        return fits || !card.isPaused || card.isFinished || card.total == 0 ? count : "En pausa"
    }

    /// En un renglón: si no cabe ni encogiendo un poco, se corta al final.
    private func name(_ size: CGFloat) -> some View {
        Text(AttributedString(CourseText.name(card), tracking: -0.026 * size)).font(.app(size, theme.titleWeight)).lineLimit(1).truncationMode(.tail)
    }

    private func name(_ size: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        let fit = TextFit.fit(CourseText.name(card), size: size, min: max(size * 0.8, 15), lines: 2, extraLines: 3, weight: theme.titleWeight,
                              width: width, height: height, tracking: -0.026, lineHeight: 1.08)
        return FittedText(fit: fit, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.08)
    }

    /// El bloque alto de Mediana y Grande.
    private func tall(_ paint: Theme.Paint) -> some View {
        let m = layout.secondMetrics
        let width = rect.width - 2 * m.padX
        let note = CourseText.note(card)
        var figure = m.figure
        let natural = TextFit.width("\(card.done) de \(card.total)", font: AppFont.ctFont(figure, theme.titleWeight))
        if natural > width { figure *= width / natural }
        return VStack(alignment: .leading, spacing: 0) {
            // En Grande el nombre no pasa de once letras de ancho.
            name(m.title, width: min(width, layout.size == .large ? m.title * 11 : width), height: rect.height - 2 * m.padY - 0.73 * figure - m.dot - (layout.size == .large ? 37 : 27))
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: m.count * 0.3) {
                if card.partOf != nil {
                    Text(CourseText.inside).font(.app(insideSize, 560))
                } else if card.total == 0 || card.isFinished {
                    Text(CourseText.count(card)).font(.app(m.count * 1.2, theme.titleWeight))
                } else {
                    Text(tight("\(card.done)", by: 0.03 * figure)).font(.app(figure, theme.titleWeight)).padding(.trailing, -0.03 * figure)
                    Text("de \(card.total)").font(.app(m.count, 520))
                    if let note { Spacer(minLength: 4); Text(note).font(.app(m.count, 520)).foregroundStyle(paint.ink2) }
                }
            }
            .lineLimit(1)
            .fixedSize()
            // La línea base a 17 puntos del hilo, como en el prototipo.
            .alignmentGuide(.bottom) { $0[.lastTextBaseline] }
            .frame(height: max(0.73 * figure, m.count), alignment: Alignment(horizontal: .leading, vertical: .bottom))
            .padding(.bottom, 17)
            thread
        }
        .padding(.horizontal, m.padX)
        .padding(.vertical, m.padY)
    }

    /// Nombre y cuenta arriba, hilo abajo.
    private func flat(_ paint: Theme.Paint) -> some View {
        let m = style == .second ? layout.secondMetrics : layout.thirdMetrics
        let count = count(m, room: rect.width - 2 * m.padX - 11)
        let countWidth = TextFit.width(count, font: AppFont.ctFont(card.partOf == nil ? m.count : insideSize, 520))
        let room = rect.width - 2 * m.padX - countWidth - 11
        // En Pequeña no hay alto para dos renglones.
        let isTwoLines = layout.size != .small && natural(m.title) > room
        let padY = isTwoLines ? 12 : style == .row ? (layout.size == .small ? 8 : 14) : m.padY
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if isTwoLines {
                    name(m.title, width: room, height: rect.height - 2 * padY - m.dot - 5)
                } else {
                    name(CoursesLayout.nameSize(m.title, natural: natural(m.title), room: room, least: 0.85))
                }
                Spacer(minLength: 0)
                Text(count).font(.app(card.partOf == nil ? m.count : insideSize, 520)).foregroundStyle(layout.size == .small ? paint.ink : paint.ink2).fixedSize()
            }
            Spacer(minLength: 0)
            thread
        }
        .padding(.horizontal, m.padX)
        .padding(.vertical, padY)
    }

    private func line(_ paint: Theme.Paint) -> AnyView {
        let m = layout.thirdMetrics
        let count = count(m, room: rect.width - 2 * m.padX - 32 - 48)
        let countWidth = TextFit.width(count, font: AppFont.ctFont(card.partOf == nil ? m.count : insideSize, 520))
        // El nombre deja al hilo un mínimo.
        let most = max(rect.width - 2 * m.padX - countWidth - 32 - 48, 80)
        let title = CoursesLayout.nameSize(m.title, natural: natural(m.title), room: most - 1, least: 0.88)
        // «Dentro del plan» al lado del nombre lo cortaría: va debajo.
        if card.partOf != nil {
            return AnyView(HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    name(m.title)
                    Text(count).font(.app(insideSize, 520)).foregroundStyle(paint.ink2).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                thread.frame(width: 48)
            }
            .padding(.horizontal, m.padX)
            .frame(maxHeight: .infinity))
        }
        return AnyView(HStack(spacing: 16) {
            name(title).frame(width: min(most, ceil(natural(title)) + 1), alignment: .leading)
            thread
            Text(count).font(.app(card.partOf == nil ? m.count : insideSize, 520)).foregroundStyle(paint.ink2).fixedSize()
        }
        .padding(.horizontal, m.padX)
        .frame(maxHeight: .infinity))
    }
}

// MARK: - Sin cursos

private struct EmptyCourses: View {
    var layout: CoursesLayout
    var add: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        let m = layout.bigMetrics, rect = layout.big
        let paint = CoursePaint.paint(.paper, theme)
        let width = rect.width - 2 * m.pad
        let size: CGFloat = layout.size == .large ? min(84, 0.068 * layout.window.width) : layout.size == .medium ? 50 : min(44, 0.105 * layout.window.width)
        let title = TextFit.fit("Ningún curso todavía.", size: size, min: 28, lines: 2, extraLines: 3, weight: theme.titleWeight, width: width, tracking: -0.026, lineHeight: 1.02, prefersTwo: true)
        let text = TextFit.fit("Añade los cursos que haces por tu cuenta. El avance lo apuntas tú.", size: m.phrase + 1, min: 15, lines: 3, extraLines: 5,
                               weight: 520, width: min(width, (m.phrase + 1) * 20))
        return VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            FittedText(fit: title, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02, isHeader: true)
            FittedText(fit: text, weight: 520, lineHeight: 1.3)
                .foregroundStyle(paint.ink2)
                .padding(.top, 16)
            Button("Añadir un curso", action: add)
                .buttonStyle(.pill(height: m.button, fontSize: m.buttonFont, padding: m.buttonPadding))
                .padding(.top, 26)
                .accessibilityHint("Abre los cursos en Ajustes")
        }
        .padding(m.pad)
        .frame(width: rect.width, height: rect.height, alignment: .bottomLeading)
        .foregroundStyle(paint.ink)
        .background(CourseBackground(paint: paint, radius: theme.radius))
        .accessibilityElement(children: .contain)
    }
}

private extension View {
    func place(_ rect: CGRect) -> some View {
        frame(width: max(rect.width, 0), height: max(rect.height, 0)).position(x: rect.midX, y: rect.midY)
    }
}
