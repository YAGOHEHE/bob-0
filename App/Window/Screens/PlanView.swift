import NimbusCore
import SwiftUI

// Un plan de estudio, dentro de Cursos: el paso de ahora en grande y el plan entero por fases y semanas.

private enum PlanFocus: Hashable { case back, main }

struct PlanView: View {
    var model: WindowModel
    var plan: PlanBoard
    /// Solo la lista, en todo el hueco: la abre el plan vertical del iPad.
    var listOnly = false
    /// El color de la semana de ahora en la lista.
    var nowTone = Tone.orange
    /// Se ha elegido un paso en la lista.
    var onPick: () -> Void = {}
    @FocusState private var focus: PlanFocus?
    @State private var lastMark = Date.distantPast
    /// El plan ya no está arriba del todo: lo que sale por arriba se funde.
    @State private var isScrolled = false
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var picked: PlanBoard.Row? { (model.planStep ?? plan.now).flatMap { plan.row($0) } }

    var body: some View {
        GeometryReader { proxy in
            content(PlanLayout(width: proxy.size.width, height: proxy.size.height, gap: theme.gap))
        }
        // ↑ y ↓ recorren los pasos, tenga quien tenga el foco.
        .background {
            Group {
                Button("Paso anterior") { step(-1) }.keyboardShortcut(.upArrow, modifiers: [])
                Button("Paso siguiente") { step(1) }.keyboardShortcut(.downArrow, modifiers: [])
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
        .onAppear {
            // El doble clic en «Ver el plan» cae en «Sesión hecha», que ocupa ese sitio.
            lastMark = Date()
            if !isRendering { Task { focus = plan.now == nil ? .back : .main } }
        }
        // Lo mismo al volver a la de ahora por cualquier camino.
        .onChange(of: (model.planStep ?? plan.now) == plan.now) { _, _ in lastMark = Date() }
    }

    private func content(_ base: PlanLayout) -> AnyView {
        var layout = base
        if listOnly {
            layout.list = CGRect(origin: .zero, size: base.window)
            // A todo el ancho y para el dedo, con la letra grande.
            layout.size = .large
        }
        // En una columna, el bloque de arriba mide lo que le toca, y el resto es para el plan.
        // Solo crece si lo imprescindible no cabe: la fila pulsada apenas se mueve de sitio.
        if layout.size == .small {
            let width = layout.card.width - 2 * layout.pad, row = picked
            // En un bloque de varias sesiones, la sección dice por cuál vas: tampoco puede faltar.
            let counts = row.map { $0.id == plan.now && $0.sessions > 1 } ?? false
            let texts = PlanText.texts(plan, row: row, isSmall: true).filter { $0.0 != .rest && ($0.0 != .section || counts) }
            let essential = PlanStepFit.make(texts, width: width, height: 0, type: layout.type, titleWeight: theme.titleWeight)
            layout.fitCard(essential.height, buttons: row != nil)
        }
        if listOnly { return AnyView(list(layout).planPlace(layout.list)) }
        return AnyView(ZStack(alignment: .topLeading) {
            Button { model.ask() } label: { Color.clear.contentShape(Ellipse()).modifier(WatchedFocus()) }
                .buttonStyle(.plain)
                .focusShape(Ellipse())
                .accessibilityLabel("Hablar con el asistente")
                .personaSlot(.peek)
                .accessibilitySortPriority(-1)
                .planPlace(layout.head)

            Button { model.closePlan() } label: { Label(PlanText.back, systemImage: "chevron.left").labelStyle(.titleAndIcon) }
                .buttonStyle(.pill(.veil, height: layout.back.height, fontSize: 15, padding: 14))
                .focused($focus, equals: .back)
                .help("Volver a los cursos")
                .accessibilityHint("Vuelve a los cursos")
                .fixedSize()
                .frame(width: layout.back.width, height: layout.back.height, alignment: .leading)
                .position(x: layout.back.midX, y: layout.back.midY)
                .accessibilitySortPriority(5)

            title(layout)
                .piece(0)
                .accessibilitySortPriority(4)
                .planPlace(layout.title)

            card(layout)
                .piece(0)
                .accessibilitySortPriority(3)
                .planPlace(layout.card)

            list(layout)
                .piece(1)
                .accessibilitySortPriority(2)
                .planPlace(layout.list)
        })
    }

    private func title(_ layout: PlanLayout) -> some View {
        let countSize = layout.countSize
        let fit = layout.nameFit(plan.name, weight: theme.titleWeight)
        return VStack(alignment: .leading, spacing: 2) {
            FittedText(fit: fit, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.1, isHeader: true)
                .foregroundStyle(theme.over)
                .accessibilityLabel(plan.name)
            Text(PlanText.subtitle(plan))
                .font(.app(countSize, 560))
                .foregroundStyle(theme.over2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    // MARK: El paso en grande

    private func card(_ layout: PlanLayout) -> some View {
        let row = picked
        let isNow = row?.id == plan.now
        let paint = CoursePaint.paint(row == nil ? .mint : .paper, theme)
        let width = layout.card.width - 2 * layout.pad
        // Los botones: uno a lo ancho, o «Voy por aquí» y volver a la de ahora.
        let pair = row != nil && !isNow && plan.now != nil
        let title = isNow ? PlanText.mark(plan) : row == nil ? nil : PlanText.goHere
        func buttonWidth(_ t: String) -> CGFloat { PillButtonStyle.width(t, height: layout.button, fontSize: layout.buttonFont, padding: 16) }
        let stacked = pair && buttonWidth(PlanText.goHere) + buttonWidth(PlanText.seeNow) + 8 > width
        let buttons = title == nil ? 0 : stacked ? 2 * layout.button + 6 : layout.button
        let room = layout.card.height - 2 * layout.pad - (buttons > 0 ? buttons + 20 : 0)
        let isSmall = layout.size == .small
        let fit = PlanStepFit.make(PlanText.texts(plan, row: row, isSmall: isSmall), width: width, height: room, type: layout.type,
                                   titleWeight: theme.titleWeight, trims: isSmall)
        let overflows = fit.height > room

        return ZStack {
            DropShadow(color: paint.shadow, radius: theme.radius)
            PaintFill(paint: paint, shape: RoundedRectangle(cornerRadius: theme.radius, style: .circular))
            VStack(alignment: .leading, spacing: 20) {
                stepTexts(fit, ink2: paint.ink2, height: max(room, 0), overflows: overflows, centered: row == nil)
                    // Cada paso empieza por arriba.
                    .id(row?.id)
                if let title {
                    let both = stacked ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
                    both {
                        Button(title) { isNow ? mark() : row.map { goHere($0.id) } ?? () }
                            .buttonStyle(.pill(height: layout.button, fontSize: layout.buttonFont, padding: 16, fills: true))
                            .focused($focus, equals: .main)
                            .accessibilityHint(isNow ? "" : "Deja hecho todo lo anterior a este paso")
                            .makesPersonaSmile(isNow)
                        if pair {
                            Button(PlanText.seeNow) { seeNow() }
                                .buttonStyle(.pill(.soft, height: layout.button, fontSize: layout.buttonFont, padding: 16, fills: stacked))
                                .environment(\.theme, soft(paint))
                        }
                    }
                }
            }
            .padding(layout.pad)
            .frame(width: layout.card.width, height: layout.card.height, alignment: .topLeading)
            .foregroundStyle(paint.ink)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isNow ? "Lo que toca" : "Paso elegido")
    }

    private func soft(_ paint: Theme.Paint) -> Theme {
        var t = theme
        t.soft = paint.ink.opacity(0.09)
        t.softInk = paint.ink
        return t
    }

    @ViewBuilder private func stepTexts(_ fit: PlanStepFit, ink2: Color, height: CGFloat, overflows: Bool, centered: Bool) -> some View {
        let place: Alignment = centered ? .leading : .topLeading
        let texts = VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(fit.pieces.enumerated()), id: \.offset) { _, p in
                FittedText(fit: p.fit, weight: PlanStepFit.weight(p.role, title: theme.titleWeight), tracking: p.role == .title || p.role == .figure ? -0.022 : 0,
                           lineHeight: p.lineHeight, isHeader: p.role == .title)
                    .foregroundStyle(p.role == .section || p.role == .note ? AnyShapeStyle(ink2) : AnyShapeStyle(.primary))
                    .padding(.top, p.above)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Group {
            // Fuera de pantalla no se dibuja el desplazamiento de AppKit.
            if isRendering {
                texts.fixedSize(horizontal: false, vertical: true).frame(height: height, alignment: place).clipped()
            } else {
                ScrollView { texts.padding(.bottom, overflows ? 20 : 0).frame(minHeight: height, alignment: place) }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.never)
                    .frame(height: height)
            }
        }
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                if overflows { LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 22) }
            }
        }
    }

    // MARK: El plan entero

    /// Hasta dónde se desplaza la lista al entrar: a la semana de ahora; en una columna, al paso siguiente, que el de ahora ya está arriba.
    private struct Target {
        var phase: Int
        /// Nil: desde el título de la fase.
        var section: Int?
        /// Nil: desde la cabecera de la semana.
        var row: Int?
        var id: String { row.map { "a-r\($0)" } ?? section.map { "a-s\($0)" } ?? "a-f\(phase)" }
    }

    private func target(isSmall: Bool, step: Int?) -> Target? {
        guard var id = step else { return nil }
        if isSmall && id == plan.now && plan.row(id + 1) != nil { id += 1 }
        guard let phase = plan.phase(of: id), let section = plan.section(of: id) else { return nil }
        // Las semanas hechas van juntas encima: se ven con el título de la fase.
        let isFirst = phase.sections.first { phase.id != plan.nowPhase || $0.done < $0.sessions }?.id == section.id || phase.sections.first?.id == section.id
        let row = isSmall && section.rows.count > 1 && section.rows.first?.id != id ? id : nil
        return Target(phase: phase.id, section: isFirst && !phase.title.isEmpty && row == nil ? nil : section.id, row: row)
    }

    private func list(_ layout: PlanLayout) -> some View {
        let isSmall = layout.size == .small
        // Fuera de pantalla no hay desplazamiento: se empieza a dibujar por donde empezaría.
        let from = isRendering ? target(isSmall: isSmall, step: model.planStep ?? plan.now) : nil
        let blocks = VStack(alignment: .leading, spacing: isSmall ? 8 : 10) {
            ForEach(plan.phases.filter { $0.id >= (from?.phase ?? 0) }) { phase in
                self.phase(phase, layout: layout, from: from?.phase == phase.id ? from : nil)
            }
        }
        .frame(width: layout.list.width, alignment: .leading)

        return Group {
            if isRendering {
                blocks.fixedSize(horizontal: false, vertical: true).frame(width: layout.list.width, height: layout.list.height, alignment: .top)
            } else {
                ScrollViewReader { scroll in
                    ScrollView { blocks.padding(.bottom, 16) }
                        .scrollIndicators(.never)
                        .scrollClipDisabled()
                        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 2 } action: { _, scrolled in isScrolled = scrolled }
                        .onAppear { Task { show(scroll, isSmall: isSmall) } }
                        // Al elegir con el teclado, o al pasar de paso, se queda a la vista.
                        .onChange(of: model.planStep) { _, new in
                            guard let id = new ?? plan.now else { return }
                            Task { withAnimation(reduceMotion ? nil : .stage(0.3)) { scroll.scrollTo("r\(id)") } }
                        }
                        .onChange(of: plan.now) { _, _ in Task { withAnimation(reduceMotion ? nil : .stage(0.3)) { show(scroll, isSmall: isSmall) } } }
                }
            }
        }
        .contentShape(Rectangle())
        .clipShape(PlanClip())
        // Lo que sigue se funde, para que no parezca cortado.
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(isScrolled ? 0 : 1), .black], startPoint: .top, endPoint: .bottom).frame(height: 22)
                Rectangle()
                LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 26)
            }
            .padding(.horizontal, -30)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("El plan entero")
    }

    @ViewBuilder private func phase(_ phase: PlanBoard.Phase, layout: PlanLayout, from: Target?) -> some View {
        let isSmall = layout.size == .small
        let isOpen = phase.title.isEmpty || model.planPhases.contains(phase.id)
        let isCurrent = phase.id == plan.nowPhase
        let sessions = phase.sections.reduce(0) { $0 + $1.sessions }, done = phase.sections.reduce(0) { $0 + $1.done }
        if !isOpen {
            PlanBlock(title: phase.title, note: "\(sessions) sesiones", tone: done == sessions ? .mint : isCurrent ? nowTone : .veil,
                      isDone: done == sessions, isOpen: false, size: isSmall ? 20 : 24, noteSize: isSmall ? 15 : 17, width: layout.list.width) {
                toggle { model.planPhases.insert(phase.id) }
            }
            .planAnchor("a-f\(phase.id)")
        } else {
            if !phase.title.isEmpty && from?.section == nil {
                Button { toggle { model.planPhases.remove(phase.id) } } label: {
                    FittedText(fit: TextFit.fit(phase.title, size: isSmall ? 16 : 18, min: isSmall ? 16 : 18, lines: 4, extraLines: 4, weight: 660,
                                                width: layout.list.width - 16), weight: 660)
                        .foregroundStyle(theme.over)
                        .padding(.horizontal, listOnly ? 20 : 8)
                        .contentShape(Rectangle())
                        .modifier(WatchedFocus())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(phase.title)
                .accessibilityValue("abierto")
                .accessibilityAddTraits(.isHeader)
                .padding(.top, phase.id == 0 || from != nil ? 0 : 10)
                .planAnchor("a-f\(phase.id)")
            }
            let finished = isCurrent ? phase.sections.filter { $0.done == $0.sessions } : []
            if !finished.isEmpty && from?.section == nil {
                PlanBlock(title: PlanText.doneGroup(finished), note: nil, tone: .mint, isDone: true, isOpen: model.planShowsDone,
                          size: isSmall ? 17 : layout.size == .large ? 22 : 19, noteSize: 15, width: layout.list.width) {
                    toggle { model.planShowsDone.toggle() }
                }
            }
            let hidden = model.planShowsDone ? [] : finished.map(\.id)
            ForEach(phase.sections.filter { !hidden.contains($0.id) && $0.id >= (from?.section ?? 0) }) { section in
                PlanSection(model: model, plan: plan, section: section, size: layout.size, width: layout.list.width, nowTone: nowTone, onPick: onPick,
                            from: from?.section == section.id ? from?.row : nil)
                    .planAnchor("a-s\(section.id)")
            }
        }
    }

    private func toggle(_ change: () -> Void) {
        withAnimation(reduceMotion ? nil : .stage(0.3), change)
    }

    private func show(_ scroll: ScrollViewProxy, isSmall: Bool) {
        if let target = target(isSmall: isSmall, step: plan.now) { scroll.scrollTo(target.id, anchor: .top) }
    }

    // MARK: Lo que se hace

    /// El paso de antes o de después, dicho en voz alta.
    private func step(_ delta: Int) {
        guard let row = model.moveStep(delta) else { return }
        AccessibilityNotification.Announcement(PlanText.spoken(row)).post()
    }

    /// El botón cambia de sitio o de oficio: un segundo clic seguido no es otra orden.
    private func goHere(_ step: Int) {
        lastMark = Date()
        model.goHere(step)
    }

    private func seeNow() {
        lastMark = Date()
        model.selectStep(plan.now)
    }

    private func mark() {
        // Un doble clic no cuenta dos sesiones.
        guard Date().timeIntervalSince(lastMark) > 0.6 else { return }
        lastMark = Date()
        model.lessonDone(plan.courseID)
        // Con la última, el botón desaparece.
        if plan.done + 1 >= plan.total { Task { focus = .back } }
    }
}

/// Recorta por arriba y por abajo, y deja sitio a las sombras de los lados.
private struct PlanClip: Shape {
    func path(in rect: CGRect) -> Path { Path(rect.insetBy(dx: -30, dy: 0)) }
}

/// Un bloque entero que se pulsa: una fase cerrada o las semanas hechas.
private struct PlanBlock: View {
    var title: String
    var note: String?
    var tone: Tone
    var isDone: Bool
    var isOpen: Bool
    var size: CGFloat, noteSize: CGFloat
    var width: CGFloat
    var action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        let paint = CoursePaint.paint(tone, theme)
        let radius = min(theme.radius * 0.8, 28)
        let fit = TextFit.fit(title, size: size, min: size, lines: 3, extraLines: 3, weight: 650, width: width - 36 - 52)
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    FittedText(fit: fit, weight: 650, lineHeight: 1.15)
                    if let note { Text(note).font(.app(noteSize, 560)).monospacedDigit() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isDone { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)) }
                Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(paint.ink2).frame(width: 14)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: note == nil ? 56 : 72)
            .foregroundStyle(paint.ink)
            .background { PlanPaint(paint: paint, radius: radius) }
            .contentShape(Rectangle())
            .focusShape(RoundedRectangle(cornerRadius: radius, style: .circular))
            .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .accessibilityLabel([title, note, isDone && note != nil ? "hecha" : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(isOpen ? "abierto" : "cerrado")
        .accessibilityAddTraits(.isHeader)
    }
}

private struct PlanPaint: View {
    var paint: Theme.Paint
    var radius: CGFloat

    var body: some View {
        ZStack {
            if paint.shadow != .clear { DropShadow(color: paint.shadow, radius: radius) }
            PaintFill(paint: paint, shape: RoundedRectangle(cornerRadius: radius, style: .circular))
        }
        .accessibilityHidden(true)
    }
}

/// Una semana: se abre y enseña sus pasos. La que es un solo paso no se abre: es un bloque que se pulsa.
private struct PlanSection: View {
    var model: WindowModel
    var plan: PlanBoard
    var section: PlanBoard.Section
    var size: StageSize
    var width: CGFloat
    var nowTone: Tone
    var onPick: () -> Void
    /// Solo al dibujar fuera de pantalla: la primera fila que sale.
    var from: Int?
    @Environment(\.isPad) private var isPad
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isOpen: Bool { model.planOpen.contains(section.id) }
    private var isNow: Bool { section.id == plan.nowSection }
    private var isDone: Bool { section.done == section.sessions }
    private var radius: CGFloat { min(theme.radius * 0.8, 28) }
    /// En el iPad, nada por debajo de 17.
    private func least(_ size: CGFloat) -> CGFloat { isPad ? max(TallStage.smallestText, size) : size }

    var body: some View {
        if section.rows.count == 1, let row = section.rows.first { single(row) } else { week }
    }

    private var week: some View {
        let paint = CoursePaint.paint(isNow ? nowTone : isDone ? .mint : .veil, theme)
        return VStack(alignment: .leading, spacing: 6) {
            if from == nil { header(paint) }
            if isOpen {
                ForEach(section.rows.filter { $0.id >= (from ?? 0) }) { row in
                    PlanRow(row: row, paint: paint, isPicked: model.planStep == row.id, size: size, width: width - 12) {
                        model.selectStep(row.id)
                        onPick()
                    }
                    .background { Color.clear.id("r\(row.id)") }
                }
            }
        }
        .padding(6)
        .foregroundStyle(paint.ink)
        .background { PlanPaint(paint: paint, radius: radius) }
        .accessibilityElement(children: .contain)
    }

    private func header(_ paint: Theme.Paint) -> some View {
        let name = section.title.isEmpty ? section.rows.first?.short ?? "" : section.title
        let isStarted = section.done > 0
        let count = PlanText.count(done: section.done, of: section.sessions)
        let headSize: CGFloat = size == .large ? 22 : size == .medium ? 19 : 17
        let countSize = least(size == .large ? 17 : 15)
        let countWidth = isStarted ? TextFit.width(count, font: AppFont.ctFont(countSize, 560)) + 10 : 0
        let room = width - 12 - 24 - countWidth - (isDone ? 26 : 0) - 24
        // En una columna, solo «Semana 1».
        let head = TextFit.fit(PlanText.head(name), size: headSize, min: size == .small ? 14 : headSize, lines: size == .small ? 1 : 3,
                               extraLines: size == .small ? 1 : 3, weight: 650, width: room)
        let sub = size == .small ? "" : PlanText.theme(name)
        let subSize = least(size == .large ? 16 : 15)
        return Button {
            withAnimation(reduceMotion ? nil : .stage(0.3)) {
                if isOpen { model.planOpen.remove(section.id) } else { model.planOpen.insert(section.id) }
            }
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    FittedText(fit: head, weight: 650, lineHeight: 1.15)
                    if !sub.isEmpty {
                        FittedText(fit: TextFit.fit(sub, size: subSize, min: subSize, lines: 3, extraLines: 3, weight: 520, width: room), weight: 520)
                            .foregroundStyle(paint.ink2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isDone { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)) }
                if isStarted { Text(count).font(.app(countSize, 560)).monospacedDigit().fixedSize() }
                Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(paint.ink2).frame(width: 14)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, size == .small ? 9 : 12)
            .contentShape(Rectangle())
            .focusShape(RoundedRectangle(cornerRadius: 20, style: .circular))
            .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name), \(section.done) de \(section.sessions) sesiones hechas\(isNow ? ", la de ahora" : "")")
        .accessibilityValue(isOpen ? "abierto" : "cerrado")
        .accessibilityAddTraits(.isHeader)
    }

    private func single(_ row: PlanBoard.Row) -> some View {
        let isPicked = model.planStep == row.id
        // El elegido lleva el papel del bloque grande, para que se vea cuál es.
        let paint = CoursePaint.paint(isPicked ? .paper : isNow ? nowTone : isDone ? .mint : .veil, theme)
        let inner = width - 36
        let textSize: CGFloat = size == .large ? 20 : size == .medium ? 18 : 17
        let short = TextFit.fit(PlanText.glued(row.short), size: textSize, min: 15, lines: 2, extraLines: 2, weight: 650, width: inner)
        let isHalf = row.done > 0 && row.done < row.sessions
        let small = least(15)
        let head = PlanText.head(section.title)
        return Button { model.selectStep(row.id); onPick() } label: {
            VStack(alignment: .leading, spacing: 4) {
                if !head.isEmpty {
                    FittedText(fit: TextFit.fit(head, size: small, min: small, lines: 3, extraLines: 3, weight: 560, width: inner), weight: 560)
                        .foregroundStyle(paint.ink2)
                }
                FittedText(fit: short, weight: 650, lineHeight: 1.2)
                if isHalf {
                    HStack(spacing: 12) {
                        LittleThread(progress: Double(row.done) / Double(row.sessions), dot: 14, lead: 10).accessibilityHidden(true)
                        Text(PlanText.count(done: row.done, of: row.sessions)).font(.app(small, 660)).monospacedDigit().fixedSize()
                    }
                    .padding(.top, 4)
                } else if row.sessions > 1 || row.state == .done {
                    HStack(spacing: 8) {
                        if row.sessions > 1 { Text("\(row.sessions) sesiones").font(.app(small, 560)).monospacedDigit() }
                        if row.state == .done { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .foregroundStyle(paint.ink)
            .background { PlanPaint(paint: paint, radius: radius) }
            .contentShape(Rectangle())
            .focusShape(RoundedRectangle(cornerRadius: radius, style: .circular))
            .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .background { Color.clear.id("r\(row.id)") }
        .accessibilityLabel(PlanText.spoken(row))
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

private struct PlanRow: View {
    var row: PlanBoard.Row
    var paint: Theme.Paint
    var isPicked: Bool
    var size: StageSize
    var width: CGFloat
    var action: () -> Void
    @State private var isHovering = false
    @Environment(\.theme) private var theme

    var body: some View {
        let isNow = row.state == .now, isDone = row.state == .done
        let paper = CoursePaint.paint(.paper, theme)
        // El de ahora, en negro; el elegido, con el papel del bloque grande.
        let ink = isPicked ? paper.ink : isNow ? theme.buttonInk : paint.ink
        let shape = RoundedRectangle(cornerRadius: 18, style: .circular)
        let textSize: CGFloat = size == .large ? 18 : size == .medium ? 17 : 16
        let weight: Double = isNow || isPicked ? 640 : 540
        let count = row.sessions > 1 ? PlanText.count(done: row.done, of: row.sessions) : ""
        let countWidth = count.isEmpty ? 0 : TextFit.width(count, font: AppFont.ctFont(textSize, 660)) + 10
        let fit = TextFit.fit(PlanText.glued(row.title), size: textSize, min: textSize, lines: 12, extraLines: 12, weight: weight,
                              width: width - 24 - countWidth - (isDone ? 26 : 0))
        Button(action: action) {
            HStack(spacing: 10) {
                FittedText(fit: fit, weight: weight)
                    // Lo hecho se ve hecho sin tacharlo: más suave y con su marca.
                    .opacity(isDone && !isPicked ? PlanRow.doneInk : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !count.isEmpty { Text(count).font(.app(textSize, 660)).monospacedDigit().fixedSize() }
                if isDone { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)) }
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 12)
            .padding(.vertical, size == .small ? 8 : 10)
            .background {
                if isPicked { PaintFill(paint: paper, shape: shape) } else if isNow { shape.fill(theme.button) } else if isHovering { shape.fill(paint.ink.opacity(0.08)) }
            }
            .contentShape(shape)
            .focusShape(shape)
            .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(PlanText.spoken(row))
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    static let doneInk = 0.75
}

private extension View {
    /// Un sitio al que desplazarse, 26 puntos por encima: el fundido de arriba no se come el bloque.
    func planAnchor(_ id: String) -> some View {
        background(alignment: .top) { Color.clear.frame(height: 26).id(id).padding(.top, -26) }
    }

    func planPlace(_ rect: CGRect) -> some View {
        frame(width: max(rect.width, 0), height: max(rect.height, 0)).position(x: rect.midX, y: rect.midY)
    }
}
