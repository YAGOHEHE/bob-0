import NimbusCore
import SwiftUI

// Dentro de un plan, en vertical (`MEDIDAS.md`, apartado 5, dibujo 26): lo que toca, lo que queda de esta semana y
// todas las semanas como piedras, que abren la lista entera.

struct TallPlan: View {
    var model: WindowModel
    var stage: TallStage
    @State private var lastMark = Date.distantPast
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let plan = model.plan {
                if model.planShowsList {
                    ZStack(alignment: .topLeading) { list(plan) }.transition(.blockFace)
                } else {
                    // Al marcar o elegir, cada texto cede el sitio al nuevo y las filas suben.
                    ZStack(alignment: .topLeading) { board(plan) }
                        .transition(.blockFace)
                        .animation(isRendering ? nil : reduceMotion ? .easeOut(duration: 0.2) : .stage(0.3), value: model.planStep ?? plan.now)
                }
            }
        }
        .onEscape { if model.planShowsList { model.planShowsList = false } else { model.back() } }
        // El doble toque en el camino cae en «Sesión hecha».
        .onAppear { lastMark = Date() }
    }

    private var back: some View {
        let height = stage.touch(60)
        return Button {
            if model.planShowsList { model.planShowsList = false } else { model.closePlan() }
        } label: {
            HStack(spacing: 0) {
                BackGlyph(size: stage.pt(26)).padding(.trailing, stage.pt(4))
                Text("Volver")
            }
            .padding(.trailing, stage.pt(10))
        }
        .buttonStyle(.pill(.veil, height: height, fontSize: stage.font(23), padding: 0, fills: true))
        .environment(\.theme, veilTheme)
        .frame(width: stage.pt(156))
        .accessibilityHint(model.planShowsList ? "Vuelve al plan" : "Vuelve a los cursos")
        .offset(x: TallStage.margin, y: stage.y(46))
        .accessibilitySortPriority(10)
        .tallPiece(0)
    }

    private var veilTheme: Theme {
        var t = theme
        t.veil = TallColors(theme).veil
        return t
    }

    @ViewBuilder private func board(_ plan: PlanBoard) -> some View {
        // Cuelga de la tarjeta, que le tapa el pie: en una ventana más alta (el mini) no se separan.
        let head = CGRect(x: stage.right(436), y: stage.up(42), width: stage.pt(356), height: stage.pt(356) * 0.94)
        let section = plan.nowSection.flatMap { id in plan.sections.first { $0.id == id } }
        // Las dos siguientes sin hacer. Al elegir una se queda en su sitio, señalada: nada se mueve bajo el dedo.
        let rows = Array((section?.rows ?? []).filter { $0.state != .done && $0.id != plan.now }.prefix(2))
        let extra = section == nil ? 188 : CGFloat(2 - rows.count) * 45

        TallEyes(model: model, rect: CGRect(x: stage.right(488), y: stage.up(150), width: stage.pt(220), height: stage.pt(130)))
        // La marca va antes de colocarla: después, su caja es la ventana entera.
        Color.clear.frame(width: head.width, height: head.height).personaSlot(.peek).position(x: head.midX, y: head.midY).accessibilityHidden(true)
        Color.clear.frame(width: 2, height: 2).personaSlot(.rest).position(TallStage.target(CGVector(dx: -0.6, dy: 0.35), ofHead: head)).accessibilityHidden(true)

        back
        heading(plan)
        card(plan, rect: CGRect(x: TallStage.margin, y: stage.up(320), width: stage.blockWidth, height: stage.pt(324 + extra)))
        if let section { week(plan, section: section, rows: rows, rect: stage.block(660 + extra, 172 - extra)) }
        stones(plan)
    }

    private func heading(_ plan: PlanBoard) -> some View {
        let fit = TextFit.fit(plan.name, size: stage.font(64), min: stage.font(40), lines: 2, extraLines: 3, weight: theme.titleWeight,
                              width: stage.pt(390), tracking: -0.026, lineHeight: 1.02, prefersTwo: true)
        let below = 128 + CGFloat(fit.lines.count) * fit.size * 1.02 / stage.k + 7
        return Group {
            TallText(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
                .foregroundStyle(theme.over)
                .offset(x: stage.x(40), y: stage.y(128))
                .accessibilityAddTraits(.isHeader)
                .accessibilitySortPriority(9)
            TallText(PlanText.progress(plan) + (plan.isPaused ? ", en pausa" : ""), size: stage.font(25), weight: 520, tracking: TallText.small, lineHeight: 1.3)
                .foregroundStyle(theme.over2)
                .offset(x: stage.x(42), y: stage.y(below))
                .id(PlanText.progress(plan))
                .transition(.blockFace)
                .accessibilitySortPriority(8)
        }
        .tallPiece(1)
    }

    // MARK: Lo que toca

    private func card(_ plan: PlanBoard, rect: CGRect) -> some View {
        let row = (model.planStep ?? plan.now).flatMap { plan.row($0) }
        let isNow = row?.id == plan.now
        let inner = rect.width - stage.pt(72)
        let title = TextFit.fit(row.map { PlanText.glued($0.short) } ?? "Plan terminado.", size: stage.pt(84), min: stage.pt(56), lines: 2, extraLines: 3,
                                weight: theme.titleWeight, width: inner, height: rect.height - stage.pt(140), tracking: -0.026, lineHeight: 1.02,
                                prefersTwo: true)
        let practice = row.map { $0.practice.isEmpty ? $0.deliverable ?? "" : $0.practice } ?? plan.phrase
        let note = TextFit.fit(practice, size: stage.font(27), min: stage.font(21), lines: 2, extraLines: 3, weight: 520,
                               width: row == nil ? inner : inner - stage.pt(CoursesTall.button.width + 12), tracking: TallText.small, lineHeight: 35.0 / 27)
        let height = stage.touch(CoursesTall.button.height)

        return ZStack(alignment: .topLeading) {
            Block(tone: .paper, radius: theme.isLight ? 48 : 36) { Color.clear }
            TallText(lines: title.lines, size: title.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
                .offset(x: stage.pt(36), y: stage.pt(24))
                .id(title.lines)
                .transition(.blockFace)
                .accessibilityAddTraits(.isHeader)
            if isNow || row == nil {
                TallText(lines: note.lines, size: note.size, weight: 520, tracking: TallText.small, lineHeight: 35.0 / 27)
                    .frame(height: rect.height - stage.pt(30), alignment: .bottomLeading)
                    .offset(x: stage.pt(38))
                    .id(note.lines)
                    .transition(.blockFace)
            }
            if let row {
                HStack(spacing: stage.pt(16)) {
                    if !isNow, plan.now != nil {
                        Button(PlanText.seeNow) { lastMark = Date(); model.selectStep(plan.now) }
                            .buttonStyle(.pill(.soft, height: height, fontSize: stage.font(27), padding: 12, fills: true))
                            .environment(\.theme, soft)
                            .transition(.blockFace)
                    }
                    let does = isNow ? PlanText.mark(plan) ?? "" : PlanText.goHere
                    Button {
                        if isNow { mark(plan) } else { lastMark = Date(); model.goHere(row.id) }
                    } label: {
                        ZStack { Text(does).id(does).transition(.blockFace) }
                    }
                    .buttonStyle(.pill(height: height, fontSize: stage.font(30), padding: 12, fills: true))
                    .frame(width: stage.pt(CoursesTall.button.width))
                    .accessibilityHint(isNow ? "" : "Deja hecho todo lo anterior a este paso")
                }
                .padding(.horizontal, stage.pt(26))
                .padding(.bottom, stage.pt(26))
                .frame(width: rect.width, height: rect.height, alignment: .bottomTrailing)
            }
        }
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .foregroundStyle(theme.ink)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isNow ? "Lo que toca" : row == nil ? "Plan terminado" : "Paso elegido")
        .padPlace(rect)
        .accessibilitySortPriority(7)
        .tallPiece(2)
    }

    private var soft: Theme {
        var t = theme
        t.soft = theme.ink.opacity(0.09)
        t.softInk = theme.ink
        return t
    }

    private func mark(_ plan: PlanBoard) {
        // Un doble toque no cuenta dos sesiones.
        guard Date().timeIntervalSince(lastMark) > 0.6 else { return }
        lastMark = Date()
        model.lessonDone(plan.courseID)
    }

    // MARK: Esta semana

    /// El mismo color que su tarjeta en Cursos.
    private func tone(_ plan: PlanBoard) -> Tone {
        switch CoursesTall.tones(model.app.settings.courses)[plan.courseID] ?? plan.tone {
        case .paper: .mint
        case .veil: .yellow
        case .pink: .cream
        case let tone: tone
        }
    }

    private func weekTitle(_ plan: PlanBoard, _ section: PlanBoard.Section) -> String {
        let head = PlanText.head(section.title)
        if head.isEmpty { return "Ahora" }
        return head.hasPrefix("Semana ") ? "\(head) de \(plan.sections.count)" : head
    }

    private func week(_ plan: PlanBoard, section: PlanBoard.Section, rows: [PlanBoard.Row], rect: CGRect) -> some View {
        let count = "\(section.done) de \(section.sessions) hechas"
        let countWidth = TextFit.width(count, font: AppFont.ctFont(stage.font(27), 600), tracking: TallText.small * stage.font(27))
        return Block(tone: tone(plan), radius: theme.isLight ? 48 : 36) {
            ZStack(alignment: .topLeading) {
                TallLine(text: weekTitle(plan, section), size: stage.font(38), weight: theme.titleWeight, width: rect.width - stage.pt(88) - countWidth,
                         least: 0.6, tracking: -0.026, lineHeight: 44.0 / 38)
                    .offset(x: stage.pt(36), y: stage.pt(20))
                    .id(weekTitle(plan, section))
                    .transition(.blockFace)
                    .accessibilityAddTraits(.isHeader)
                TallText(count, size: stage.font(27), weight: 600, tracking: TallText.small, lineHeight: 34.0 / 27)
                    .offset(x: rect.width - stage.pt(36) - countWidth, y: stage.pt(26))
                    .id(count)
                    .transition(.blockFace)
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                    let isChosen = model.planStep == row.id
                    Button { model.selectStep(isChosen ? plan.now : row.id) } label: {
                        Text(row.title).font(.app(stage.font(25), isChosen ? 700 : 540)).tracking(-0.012 * stage.font(25)).lineLimit(1).truncationMode(.tail)
                            .frame(width: rect.width - stage.pt(72), height: max(TallStage.smallestTouch, stage.pt(45)), alignment: .leading)
                            .contentShape(Rectangle())
                            .modifier(WatchedFocus())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(PlanText.spoken(row))
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                    .offset(x: stage.pt(36), y: stage.pt(68 + 45 * CGFloat(i)))
                    .transition(.blockFace)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .padPlace(rect)
        .accessibilitySortPriority(6)
        .tallPiece(3)
    }

    // MARK: Todas

    private func stones(_ plan: PlanBoard) -> some View {
        let sections = plan.sections
        let layout = PlanStones.points(sections.count)
        let now = plan.nowSection
        let week = theme.paint(tone(plan))
        let veil = TallColors(theme).veil
        let idle = theme.isLight ? Color(red: 185 / 255, green: 201 / 255, blue: 232 / 255) : Color(red: 56 / 255, green: 120 / 255, blue: 104 / 255)
        let goal = theme.isLight ? theme.ink : theme.paper
        let rect = stage.block(848, 236)
        let done = sections.filter { $0.done == $0.sessions }.count
        let unit = sections.first.map { PlanText.head($0.title).hasPrefix("Semana ") } == true ? "semanas" : "partes"
        return Button { model.planShowsList = true } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: theme.isLight ? 48 : 36, style: .circular).fill(veil)
                ForEach(Array(zip(sections, layout.points).enumerated()), id: \.offset) { i, pair in
                    let section = pair.0
                    let isDone = section.done == section.sessions, isNow = section.id == now
                    let d = stage.pt(isNow ? layout.stone * 50 / 36 : layout.stone)
                    ZStack {
                        if isNow {
                            PaintFill(paint: week, shape: Circle())
                            Text("\(i + 1)").font(.app(stage.pt(26), 680)).foregroundStyle(week.ink)
                        } else if i == sections.count - 1 && !isDone {
                            Circle().strokeBorder(goal, lineWidth: stage.pt(5))
                        } else {
                            Circle().fill(isDone ? theme.paper : idle)
                        }
                    }
                    .frame(width: d, height: d)
                    .position(x: stage.mid(pair.1.x) - rect.minX, y: stage.up(pair.1.y) - rect.minY)
                }
            }
            .frame(width: rect.width, height: rect.height)
            .contentShape(Rectangle())
            .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Todo el plan: \(done) de \(sections.count) \(unit) hechas")
        .accessibilityHint("Abre la lista entera")
        .padPlace(rect)
        .accessibilitySortPriority(5)
        .tallPiece(4)
    }

    // MARK: La lista entera

    @ViewBuilder private func list(_ plan: PlanBoard) -> some View {
        let fit = TextFit.fit(plan.name, size: stage.font(64), min: stage.font(36), lines: 2, extraLines: 3, weight: theme.titleWeight,
                              width: stage.pt(754), tracking: -0.026, lineHeight: 1.02)
        let below = stage.y(128) + CGFloat(fit.lines.count) * fit.size * 1.02 + stage.pt(20)
        back
        TallText(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
            .foregroundStyle(theme.over)
            .offset(x: stage.x(40), y: stage.y(128))
            .accessibilityAddTraits(.isHeader)
            .tallPiece(1)
        PlanView(model: model, plan: plan, listOnly: true, nowTone: tone(plan)) { model.planShowsList = false }
            .padPlace(CGRect(x: TallStage.margin, y: below, width: stage.blockWidth, height: stage.floor - below))
            .tallPiece(2)
    }
}
