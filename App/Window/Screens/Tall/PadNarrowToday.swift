import NimbusCore
import NimbusWeather
import SwiftUI

// Hoy en la pantalla partida estrecha (`diseno/11-split-view.html`, sobre 375×834): la hora a todo el ancho, el nombre con sus
// renglones junto a la cabeza y los bloques con el botón a lo ancho, colgados de la barra.

/// Dónde va cada cosa, en puntos de la pantalla, que acaba donde empieza la barra.
struct PadNarrowTodayLayout: Equatable {
    /// Hasta la barra en el dibujo.
    static let design = CGSize(width: 375, height: 748)

    var size: CGSize
    var k: CGFloat
    /// La tarea, quien espera y todo el sitio de los dos.
    var task: CGRect
    var waiting: CGRect
    var both: CGRect
    var expiry: CGRect
    var head: CGRect
    var nameY: CGFloat
    /// El ancho del nombre y el de sus renglones.
    var nameWidth: CGFloat
    var lineWidth: CGFloat

    /// Estrecha y alta: la mitad de la pantalla apaisada sigue con la talla mediana de siempre.
    static func fits(_ size: CGSize) -> Bool { size.width < 680 && size.height >= 560 && size.height >= 1.6 * size.width }

    /// `isStacked`: el nombre no cabe junto a la cabeza y va encima. `lines`: los renglones de debajo del nombre, y `credit` si lleva
    /// los enlaces del tiempo. `waitingLines`: los del título de quien espera. `free`: sin bloques, lo que ocupa lo de abajo.
    init(size: CGSize, isStacked: Bool = false, lines: Int = 3, credit: Bool = false, waitingLines: Int = 1, isExpiring: Bool = false,
         hasTask: Bool = true, hasWaiting: Bool = true, free: CGFloat? = nil) {
        self.size = size
        let k = min(size.width / Self.design.width, size.height / 730)
        self.k = k
        let extra = size.height - Self.design.height * k
        let margin = 12 * k, gap = 12 * k, width = size.width - 2 * margin, floor = size.height - gap
        let more = max(0, extra)
        // Con un renglón más en quien espera, y si falta alto, cede la tarea.
        let waitingHeight = (waitingLines > 1 ? 144 : 130) * k + 0.14 * more
        var taskHeight = (waitingLines > 1 ? 258 : 272) * k + min(0, extra) + 0.3 * more
        nameY = 174 * k
        let detail = 54 * k + CGFloat(lines) * max(22, 25 * k) + (credit ? 40 : 0)
        var top = floor - waitingHeight - gap - taskHeight
        // Los renglones no llegan al bloque: si hace falta, baja.
        let push = min(max(0, nameY + detail + 5 - top), taskHeight - 186 * k)
        taskHeight -= max(0, push)
        top = floor - waitingHeight - gap - taskHeight
        if let free { top = floor - free }
        let small = 84 * k, count = CGFloat((hasTask ? 1 : 0) + (hasWaiting ? 1 : 0))
        if isExpiring { top = max(top, floor - 232 * k - count * (small + gap)) }
        both = CGRect(x: margin, y: top, width: width, height: floor - top)
        task = CGRect(x: margin, y: top, width: width, height: taskHeight)
        waiting = CGRect(x: margin, y: floor - waitingHeight, width: width, height: waitingHeight)
        expiry = both
        if isExpiring {
            // El aviso arriba y los otros dos, en compacto.
            waiting = CGRect(x: margin, y: floor - small, width: width, height: small)
            task = CGRect(x: margin, y: floor - (hasWaiting ? 2 * small + gap : small), width: width, height: small)
            expiry.size.height = both.height - count * (small + gap)
        }

        // Con mucho alto de más, también va debajo de los renglones, y crece.
        let under = isStacked || extra > 150 * k
        let hidden: CGFloat = free == nil ? 0.857 : 1.0
        if under {
            let from = nameY + 50 * k
            let side = min(0.66 * size.width, max(112 * k, (top - from) / (0.94 * hidden)))
            head = CGRect(x: size.width - 13 * k - side, y: top - 0.94 * hidden * side, width: side, height: 0.94 * side)
            nameWidth = width - 2 * margin
            lineWidth = head.minY > nameY + detail - 10 * k ? nameWidth : head.minX - 25 * k - 8 * k
        } else {
            let side = 182 * k
            head = CGRect(x: size.width - 195 * k, y: top - (free == nil ? 156 * k : 0.94 * side + 8 * k), width: side, height: 0.94 * side)
            nameWidth = head.minX - 24 * k - 6 * k
            lineWidth = head.minX - 25 * k - 4 * k
        }
    }
}

struct PadNarrowToday: View {
    var model: WindowModel
    /// El mismo que en las otras tallas: al girar o al partir la pantalla no se pierde a quién se mira ni el cálculo abierto.
    var state: TallTodayState
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @Environment(\.piecePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @AppStorage(PadExpiry.key) private var mutedDay = ""
    @Environment(\.padExpiry) private var padExpiry

    private var board: TodayBoard { model.today }

    var body: some View {
        GeometryReader { proxy in content(proxy.size) }
    }

    private func content(_ size: CGSize) -> some View {
        let drawing = board.drawing(now: model.now, calendar: model.calendar)
        let running = drawing.isRunning
        let _ = mutedDay
        let expiry = running ? nil : PadExpiry.notice(padExpiry, isRendering: isRendering, now: model.now, calendar: model.calendar)
        let task = board.task, waiting = running ? nil : board.waiting.map { state.waiting($0, board.allWaiting) }
        let isFree = task == nil && waiting == nil && expiry == nil
        let k = PadNarrowTodayLayout(size: size).k
        let lines = lines(drawing), credit = hasCredit
        let natural = board.next.map { TextFit.width($0.title, font: AppFont.ctFont(46 * k, theme.titleWeight), tracking: -0.026 * 46 * k) } ?? 0
        let free = isFree ? (board.tomorrow == nil ? 0 : 150 * k + 14 * k) + emptyHeight(size, k) : nil
        func make(_ count: Int) -> PadNarrowTodayLayout {
            PadNarrowTodayLayout(size: size, isStacked: drawing.hasHour && natural > 176 * k, lines: count, credit: credit,
                                 waitingLines: waiting.map { NarrowWaiting.titleFit($0, width: size.width - 72 * k, k: k).lines.count } ?? 1,
                                 isExpiring: expiry != nil, hasTask: task != nil, hasWaiting: waiting != nil, free: free)
        }
        let lineSize = max(17, 19 * k)
        // El ancho decide cuántos renglones son, y cuántos son, dónde queda la cabeza.
        let first = make(lines.count)
        let layout = make(min(4, TallWrap.lines(lines, size: lineSize, width: first.lineWidth).count))
        let shown = TallWrap.lines(lines, size: lineSize, width: layout.lineWidth, most: 4)
        let stage = TallStage(wide: size, k: k)
        let key = "\(running)|\(task?.id ?? "")|\(waiting?.id ?? "")|\(expiry != nil)"

        return ZStack(alignment: .topLeading) {
            TallEyes(model: model, rect: layout.head)
                .accessibilitySortPriority(-1)
            Color.clear.personaSlot(.peek).padPlace(layout.head).accessibilityHidden(true)
            Color.clear.personaGaze(TallStage.target(CGVector(dx: -0.45, dy: -0.9), ofHead: layout.head)).accessibilityHidden(true)

            top(layout, stage, drawing, shown, lineSize, credit: credit).accessibilitySortPriority(4)

            if isFree, board.empty != nil {
                let fit = emptyFit(size, k)
                TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.04)
                    .foregroundStyle(theme.over)
                    .offset(x: 24 * k, y: layout.both.minY + 6 * k)
                    .accessibilityAddTraits(.isHeader)
                    .tallPiece(1)
            }
            if isFree, let tomorrow = board.tomorrow {
                NarrowTomorrow(tomorrow: tomorrow, rect: CGRect(x: layout.both.minX, y: layout.both.maxY - 150 * k, width: layout.both.width, height: 150 * k), stage: stage)
                    .tallPiece(2)
            }
            if let expiry {
                NarrowExpiry(expiry: expiry, now: model.now, rect: layout.expiry, stage: stage,
                             how: { model.app.onShowRenewal() }, later: { mutedDay = PadExpiry.day(model.now, model.calendar) })
                    .tallPiece(2)
                    .accessibilitySortPriority(2.8)
            }
            if let task {
                let isAlone = running || waiting == nil && expiry == nil
                NarrowTask(model: model, card: task, rect: isAlone ? layout.both : layout.task, isCompact: expiry != nil, stage: stage, state: state)
                    .tallPiece(2)
                    .accessibilitySortPriority(2)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 40)))
            }
            if let waiting {
                NarrowWaiting(model: model, card: waiting, more: max(0, board.allWaiting.count - 1), rect: task == nil && expiry == nil ? layout.both : layout.waiting,
                              isCompact: expiry != nil, stage: stage) { state.pass(board.allWaiting) }
                    .tallPiece(3)
                    .accessibilitySortPriority(1)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(isRendering || reduceMotion ? nil : .stage(0.42), value: key)
        .onChange(of: expiry != nil, initial: true) { _, expiring in
            if phase != .leaving { model.persona.worry(expiring) }
        }
        .onChange(of: phase) { _, phase in if phase == .leaving { model.persona.worry(false) } }
        .onDisappear { model.persona.worry(false) }
        .onChange(of: board.task?.isRunning) { _, running in if running != true { state.isAdjusting = false } }
    }

    // MARK: La hora y lo siguiente

    private func lines(_ drawing: TodayDrawing) -> [String] {
        guard let next = board.next, drawing.hasHour else { return [] }
        switch drawing.kind {
        case .night, .nightFree: return [next.countdown, next.place, next.clashLine ?? ""].filter { !$0.isEmpty }
        case .due: return [next.countdown] + next.dueLines
        default: return next.tallLines
        }
    }

    /// La licencia de Open-Meteo pide el enlace junto al dato.
    private var hasCredit: Bool {
        guard let next = board.next else { return false }
        return !next.note.isEmpty && next.clashLine == nil && !model.isWeatherSample && model.app.eventWeather[next.id]?.note != nil
    }

    @ViewBuilder private func top(_ layout: PadNarrowTodayLayout, _ stage: TallStage, _ drawing: TodayDrawing, _ lines: [String], _ lineSize: CGFloat, credit: Bool) -> some View {
        let k = layout.k
        if !drawing.hasHour {
            if model.status == nil {
                TallText("Nada más", "con hora.", size: 64 * k, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1)
                    .foregroundStyle(theme.over)
                    .offset(x: 22 * k, y: 40 * k)
                    .accessibilityAddTraits(.isHeader)
                    .tallPiece(0, still: true)
            }
        } else if let next = board.next {
            let open = { if let url = next.url { openURL(url) } }
            let full = 150 * k
            let size = min(full, full * (layout.size.width - 32 * k) / max(1, TallClock.width(next.clock, size: full, weight: theme.clockWeight)))
            Button(action: open) {
                TallClock(clock: next.clock, size: size, weight: theme.clockWeight)
                    .foregroundStyle(theme.over)
                    .contentShape(Rectangle())
                    .modifier(WatchedFocus())
            }
            .buttonStyle(.plain)
            .offset(x: 18 * k, y: 30 * k)
            .accessibilityLabel(next.isNow ? "Acaba a las \(next.clock)" : "A las \(next.clock)")
            .tallPiece(0, still: true)

            let fit = TextFit.fit(next.title, size: 46 * k, min: max(24, 30 * k), lines: 1, extraLines: 2, weight: theme.titleWeight, extraMin: 21,
                                  width: layout.nameWidth, height: 50 * k, tracking: -0.026, lineHeight: 1).tidy(next.title)
            ZStack(alignment: .topLeading) {
                TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: fit.lines.count > 1 ? 1 : 1.02)
                    .foregroundStyle(theme.over)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: open)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityActions { if next.url != nil { Button("Abrir", action: open) } }
                    // En un renglón y más pequeño, la base no se mueve.
                    .offset(x: 24 * k, y: layout.nameY + (fit.lines.count > 1 ? 0 : (46 * k - fit.size) * 0.86))
                let lineHeight = max(22, 25 * k), y = layout.nameY + 54 * k
                TallLines(lines: lines, size: lineSize, weight: 520, lineHeight: lineHeight / lineSize)
                    .foregroundStyle(theme.over2)
                    .offset(x: 25 * k, y: y)
                if credit {
                    CreditLinks(isStacked: true).foregroundStyle(theme.over2).offset(x: 25 * k, y: y + CGFloat(lines.count) * lineHeight)
                }
            }
            .tallPiece(1)
            .accessibilitySortPriority(3)
        }
    }

    // MARK: Sin nada

    private func emptyFit(_ size: CGSize, _ k: CGFloat) -> TextFit.Result {
        TextFit.fit(board.empty ?? "", size: 44 * k, min: 26 * k, lines: 2, extraLines: 4, weight: theme.titleWeight, width: size.width - 48 * k,
                    height: 160 * k, tracking: -0.026, lineHeight: 1.04)
    }

    private func emptyHeight(_ size: CGSize, _ k: CGFloat) -> CGFloat {
        guard board.empty != nil else { return 0 }
        let fit = emptyFit(size, k)
        return CGFloat(fit.lines.count) * fit.size * 1.04 + 22 * k
    }
}

// MARK: - Los bloques

private struct NarrowTask: View {
    var model: WindowModel
    var card: TaskCard
    var rect: CGRect
    var isCompact: Bool
    var stage: TallStage
    var state: TallTodayState
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL

    var body: some View {
        TallBlock(tone: card.tone, rect: rect, stage: stage, radius: NarrowBlock.radius(theme, stage)) {
            Group { if card.isRunning { running } else if isCompact { compact } else { full } }
                .id("\(card.id)|\(card.isRunning)|\(isCompact)")
                .transition(.blockFace)
        }
        .liftedShape(NarrowBlock.radius(theme, stage))
        .contextMenu {
            if let url = card.url { Button("Abrir") { openURL(url) } }
            if !card.isRunning { Button("Hecho") { afterMenu { model.finishTask(card.id) } } }
        }
        .padPlace(rect)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Lo que toca")
        .accessibilityActions {
            if let url = card.url { Button("Abrir") { openURL(url) } }
            if !card.isRunning { Button("Hecho") { model.finishTask(card.id) } }
        }
    }

    private func title(_ fit: TextFit.Result, x: CGFloat, y: CGFloat) -> some View {
        TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
            .contentShape(Rectangle())
            .onTapGesture { if let url = card.url { openURL(url) } }
            .accessibilityAddTraits(.isHeader)
            .offset(x: x, y: y)
    }

    private var full: some View {
        let height = stage.touch(62), top = stage.pt(24)
        let button = CGRect(x: stage.pt(18), y: rect.height - stage.pt(18) - height, width: rect.width - stage.pt(36), height: height)
        let size = stage.font(19), lineHeight = max(22, stage.pt(25))
        let lines = TallWrap.lines(card.lines, size: size, width: rect.width - stage.pt(49))
        let room = button.minY - top - stage.pt(14)
        func fit(_ count: Int, _ most: CGFloat, _ least: CGFloat) -> TextFit.Result {
            TextFit.fit(card.title, size: most, min: least, extraLines: 3, weight: theme.titleWeight, extraMin: stage.font(24), width: rect.width - stage.pt(48),
                        height: room - stage.pt(10) - CGFloat(count) * lineHeight, tracking: -0.026, lineHeight: 1.02, prefersTwo: true)
        }
        // La tarea primero; con lo que quede, uno o todos los renglones.
        let found = fit(min(1, lines.count), stage.pt(rect.height > stage.pt(340) ? 64 : 50), stage.pt(36))
        let titleHeight = CGFloat(found.lines.count) * found.size * 1.02
        let count = max(min(1, lines.count), min(lines.count, Int((room - titleHeight - stage.pt(10)) / lineHeight)))
        return ZStack(alignment: .topLeading) {
            title(found, x: stage.pt(24), y: top)
            TallLines(lines: Array(lines.prefix(count)), size: size, weight: 520, lineHeight: lineHeight / size)
                .offset(x: stage.pt(25), y: top + titleHeight + stage.pt(10))
            PadWideButton(title: "Empezar", label: "Empezar: \(card.title)", frame: button, font: stage.font(23)) { model.startTask(card.id) }
                .makesPersonaSmile()
        }
    }

    /// Caducando: cede el sitio grande al aviso.
    private var compact: some View {
        NarrowBlock.Row(title: card.title, rect: rect, stage: stage) {
            PadWideButton(title: "Empezar", label: "Empezar: \(card.title)", frame: $0, font: stage.font(18)) { model.startTask(card.id) }
                .makesPersonaSmile()
        }
    }

    private var secondsLeft: Int {
        guard let endsAt = card.endsAt else { return card.startSeconds }
        return max(0, Int(endsAt.timeIntervalSince(model.now).rounded(.up)))
    }

    /// En marcha, los dos bloques: el nombre, los minutos, la barra y los dos botones.
    private var running: some View {
        let left = secondsLeft, minutes = (left + 59) / 60
        let total = max(1, model.sessionSeconds ?? card.startSeconds)
        let done = min(max(1 - Double(left) / Double(total), 0), 1)
        let width = rect.width - stage.pt(48)
        let titleFit = TextFit.fit(card.title, size: stage.font(34), min: stage.font(24), lines: 2, extraLines: 2, weight: theme.titleWeight, width: width, tracking: -0.026).tidy(card.title)
        let height = stage.touch(62), half = (rect.width - stage.pt(36 + 10)) / 2
        let buttonY = rect.height - stage.pt(18) - height
        let endSize = stage.font(19), endLine = max(22, stage.pt(25))
        let ends = PadWideTaskText.ends(card, model: model, secondsLeft: left)
        // El sitio de los renglones es también el del ajuste.
        let endY = buttonY - stage.pt(14) - max(2 * endLine, stage.touch(50))
        let barY = endY - stage.pt(14) - stage.pt(22)
        let titleBottom = stage.pt(22) + CGFloat(titleFit.lines.count) * titleFit.size * 1.02
        let number = min(stage.pt(170), barY - titleBottom), unit = number * 0.36
        let natural = TallClock.width("\(minutes)", size: number, weight: theme.clockWeight) + number * 0.1 + TextFit.width("min", font: AppFont.ctFont(unit, 640, width: 92), tracking: -0.03 * unit)
        let scale = min(1, width / max(1, natural))
        let numberY = titleBottom + (barY - titleBottom - number * scale) / 2

        return ZStack(alignment: .topLeading) {
            title(titleFit, x: stage.pt(24), y: stage.pt(22))
            if minutes == 0 {
                TallLines(lines: ["Se ha acabado", "el tiempo."], size: stage.font(44), weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
                    .offset(x: stage.pt(24), y: titleBottom + stage.pt(16))
            } else {
                Button { state.isAdjusting.toggle() } label: {
                    HStack(alignment: .firstTextBaseline, spacing: number * scale * 0.1) {
                        TallClock(clock: "\(minutes)", size: number * scale, weight: theme.clockWeight)
                        Text("min").font(.app(unit * scale, 640, width: 92, contextual: false)).tracking(-0.03 * unit * scale)
                    }
                    .fixedSize()
                    .contentShape(Rectangle())
                    .modifier(WatchedFocus())
                }
                .buttonStyle(.plain)
                .offset(x: stage.pt(17) + TallClock.plumb("\(minutes)", size: number * scale, weight: theme.clockWeight), y: numberY)
                .accessibilityLabel(minutes == 1 ? "Queda 1 minuto" : "Quedan \(minutes) minutos")
                .accessibilityHint("Cambia tu cálculo")
            }
            NarrowBlock.Progress(done: done, tone: card.tone).padPlace(CGRect(x: stage.pt(24), y: barY, width: width, height: stage.pt(22)))
            ZStack(alignment: .topLeading) {
                if state.isAdjusting, minutes > 0 {
                    let current = card.minutes ?? (card.startSeconds + 59) / 60, touch = stage.touch(50)
                    PadWideButton(title: "\u{2212}15", label: "Quitar 15 minutos", kind: .soft, frame: CGRect(x: stage.pt(18), y: endY, width: half, height: touch), font: stage.font(21)) {
                        model.setMinutes(max(current - 15, 15), task: card.id)
                    }
                    .disabled(current <= 15)
                    PadWideButton(title: "+15", label: "Sumar 15 minutos", kind: .soft, frame: CGRect(x: stage.pt(28) + half, y: endY, width: half, height: touch), font: stage.font(21)) {
                        model.setMinutes(current + 15, task: card.id)
                    }
                } else {
                    TallLines(lines: ends.map { TextFit.oneLine($0, size: endSize, width: width) }, size: endSize, weight: 520, lineHeight: endLine / endSize)
                        .offset(x: stage.pt(25), y: endY)
                }
            }
            PadWideButton(title: "Dejarlo", label: "Dejarlo", kind: .soft, frame: CGRect(x: stage.pt(18), y: buttonY, width: half, height: height), font: stage.font(22)) {
                state.isAdjusting = false; model.leaveTask()
            }
            PadWideButton(title: "Hecho", label: "Hecho: \(card.title)", frame: CGRect(x: stage.pt(28) + half, y: buttonY, width: half, height: height), font: stage.font(23)) {
                state.isAdjusting = false; model.finishTask(card.id)
            }
            .makesPersonaSmile()
        }
    }
}

private struct NarrowWaiting: View {
    var model: WindowModel
    var card: WaitingCard
    var more: Int
    var rect: CGRect
    var isCompact: Bool
    var stage: TallStage
    var next: () -> Void
    @Environment(\.theme) private var theme

    private var mailID: String? { if case .reply(let id) = card.action { id } else { nil } }

    /// Mientras se puede deshacer, los segundos que quedan.
    private var countdown: String? {
        let left = model.outbox.secondsLeft
        return card.action == .undoSend && left > 0 ? "\(left == 1 ? "Queda" : "Quedan") \(left) s." : nil
    }

    /// Un renglón a 23, como en el dibujo; si no cabe, dos a 21.
    static func titleFit(_ card: WaitingCard, width: CGFloat, k: CGFloat, weight: Double = 660) -> TextFit.Result {
        let size = max(19, 23 * k)
        if TextFit.width(card.title, font: AppFont.ctFont(size, weight), tracking: -0.026 * size) <= width { return TextFit.Result(size: size, lines: [card.title]) }
        return TextFit.fit(card.title, size: max(18, 21 * k), min: 17, lines: 2, extraLines: 2, weight: weight, width: width, tracking: -0.026, lineHeight: 1.18)
    }

    var body: some View {
        TallBlock(tone: .pink, rect: rect, stage: stage, radius: NarrowBlock.radius(theme, stage)) {
            Group { if isCompact { compact } else if rect.height > stage.pt(230) { alone } else { full } }
                .id("\(card.id)|\(isCompact)")
                .transition(.blockFace)
        }
        .liftedShape(NarrowBlock.radius(theme, stage))
        .contextMenu {
            if let mailID { Button("Luego") { afterMenu { model.snooze(mailID) } } }
            if card.canDismiss { Button("Ya está") { afterMenu { model.dismiss(card) } } }
        }
        .padPlace(rect)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Espera tu respuesta")
        .accessibilityActions {
            if let mailID { Button("Luego") { model.snooze(mailID) } }
            if card.canDismiss { Button("Ya está") { model.dismiss(card) } }
        }
    }

    private func buttons(height: CGFloat, bottom: CGFloat, font: CGFloat) -> some View {
        let y = rect.height - bottom - height, chip = more > 0 ? stage.pt(66) : 0
        let x = stage.pt(18) + (more > 0 ? chip + stage.pt(8) : 0)
        return ZStack(alignment: .topLeading) {
            if more > 0 {
                PadWideButton(title: "+\(more)", label: more == 1 ? "Ver al otro que espera" : "Ver al siguiente, esperan \(more) más", kind: .soft,
                              frame: CGRect(x: stage.pt(18), y: y, width: chip, height: height), font: font, action: next)
            }
            PadWideButton(title: card.actionTitle, label: "\(card.actionTitle): \(card.title)", kind: .soft,
                          frame: CGRect(x: x, y: y, width: rect.width - x - stage.pt(18), height: height), font: font) { model.act(on: card) }
        }
    }

    private var full: some View {
        let height = stage.touch(52), bottom = stage.pt(16)
        var fit = Self.titleFit(card, width: rect.width - stage.pt(48), k: stage.k)
        // Con cuenta atrás, un renglón es para ella.
        if let countdown { fit = TextFit.Result(size: stage.font(21), lines: [TextFit.fit(card.title, size: stage.font(21), min: stage.font(21), lines: 1, extraLines: 1, weight: theme.titleWeight, width: rect.width - stage.pt(48), tracking: -0.026).lines.first ?? card.title, countdown]) }
        let leading: CGFloat = 27.0 / 23, text = CGFloat(fit.lines.count) * fit.size * leading
        let y = fit.lines.count == 1 && rect.height < stage.pt(136) ? stage.pt(18) : (rect.height - bottom - height - text) / 2
        return ZStack(alignment: .topLeading) {
            TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: leading).offset(x: stage.pt(24), y: y)
            buttons(height: height, bottom: bottom, font: stage.font(20))
        }
    }

    /// Sin tarea, en su sitio y con sus tamaños.
    private var alone: some View {
        let height = stage.touch(62), lineHeight = max(22, stage.pt(25)), width = rect.width - stage.pt(48)
        let told = TextFit.fit(countdown ?? card.detail, size: stage.font(19), min: TallStage.smallestText, lines: 3, extraLines: 3, weight: 520, width: width)
        let size = told.size, lines = told.lines
        let fit = TextFit.fit(card.title, size: stage.pt(44), min: stage.font(28), lines: 4, extraLines: 5, weight: theme.titleWeight, width: width,
                              height: rect.height - stage.pt(24 + 10 + 14 + 18) - height - CGFloat(lines.count) * lineHeight, tracking: -0.026, lineHeight: 1.04)
        return ZStack(alignment: .topLeading) {
            TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.04).offset(x: stage.pt(24), y: stage.pt(24))
            TallLines(lines: lines, size: size, weight: 520, lineHeight: lineHeight / size)
                .offset(x: stage.pt(25), y: stage.pt(34) + CGFloat(fit.lines.count) * fit.size * 1.04)
            buttons(height: height, bottom: stage.pt(18), font: stage.font(23))
        }
    }

    private var compact: some View {
        NarrowBlock.Row(title: countdown ?? card.title, rect: rect, stage: stage) {
            PadWideButton(title: card.actionTitle, label: "\(card.actionTitle): \(card.title)", kind: .soft, frame: $0, font: stage.font(18)) { model.act(on: card) }
        }
    }
}

private struct NarrowTomorrow: View {
    var tomorrow: TomorrowCard
    var rect: CGRect
    var stage: TallStage
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL

    var body: some View {
        let width = rect.width - stage.pt(48)
        let fit = TextFit.fit("\(tomorrow.clock) \(tomorrow.title)", size: stage.pt(46), min: stage.font(30), lines: 1, extraLines: 2, weight: theme.titleWeight, width: width,
                              tracking: -0.03, lineHeight: 1.02)
        Button { if let url = tomorrow.url { openURL(url) } } label: {
            TallBlock(tone: tomorrow.tone, rect: rect, stage: stage, radius: NarrowBlock.radius(theme, stage)) {
                TallLines(lines: [tomorrow.label], size: stage.font(19), weight: 520, lineHeight: 1.3).offset(x: stage.pt(25), y: stage.pt(22))
                TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.03, lineHeight: 1.02)
                    .offset(x: stage.pt(24), y: rect.height - stage.pt(22) - CGFloat(fit.lines.count) * fit.size * 1.02)
            }
            .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .padPlace(rect)
        .accessibilityLabel("\(tomorrow.label). \(tomorrow.clock), \(tomorrow.title)")
    }
}

private struct NarrowExpiry: View {
    var expiry: Expiry
    var now: Date
    var rect: CGRect
    var stage: TallStage
    var how: () -> Void
    var later: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        let width = rect.width - stage.pt(48), height = stage.touch(52), inner = rect.width - stage.pt(36 + 8)
        let buttonY = rect.height - stage.pt(16) - height, first = inner * 0.4
        let fit = TextFit.fit(expiry.spoken(now: now), size: stage.pt(38), min: stage.font(26), lines: 1, extraLines: 2, weight: theme.titleWeight, width: width, tracking: -0.026, lineHeight: 1.02)
        let y = stage.pt(18), text = y + CGFloat(fit.lines.count) * fit.size * 1.02 + stage.pt(7)
        let size: CGFloat = max(17, stage.pt(17)), leading: CGFloat = 1.24, lineHeight = size * leading
        let lines = TallWrap.lines([TallExpiry.lines.joined(separator: " ")], size: size, width: width)
        TallBlock(tone: .paper, rect: rect, stage: stage, radius: NarrowBlock.radius(theme, stage)) {
            TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
                .offset(x: stage.pt(24), y: y)
                .accessibilityAddTraits(.isHeader)
            // Si no cabe, lo cuenta «Ver cómo».
            if text + CGFloat(lines.count) * lineHeight + 4 <= buttonY {
                TallLines(lines: lines, size: size, weight: 520, lineHeight: leading)
                    .foregroundStyle(theme.paint(.paper).ink2)
                    .offset(x: stage.pt(25), y: text)
            }
            PadWideButton(title: "Ver cómo", label: "Ver cómo se renueva", frame: CGRect(x: stage.pt(18), y: buttonY, width: first, height: height), font: stage.font(19), action: how)
            LaterButton(frame: CGRect(x: stage.pt(26) + first, y: buttonY, width: inner - first, height: height), font: stage.font(18), action: later)
        }
        .padPlace(rect)
    }
}

private enum NarrowBlock {
    /// 32 en la partida; en Claro, algo más, como en las otras tallas.
    @MainActor static func radius(_ theme: Theme, _ stage: TallStage) -> CGFloat { stage.pt(theme.isLight ? 40 : 32) }

    /// Un bloque compacto: el título a la izquierda y un botón a la derecha.
    struct Row<B: View>: View {
        var title: String
        var rect: CGRect
        var stage: TallStage
        @ViewBuilder var button: (CGRect) -> B
        @Environment(\.theme) private var theme

        var body: some View {
            let height = stage.touch(52)
            let frame = CGRect(x: rect.width - stage.pt(16 + 112), y: (rect.height - height) / 2, width: stage.pt(112), height: height)
            let fit = TextFit.fit(title, size: stage.font(22), min: 17, lines: 2, extraLines: 3, weight: theme.titleWeight, width: frame.minX - stage.pt(34),
                                  height: rect.height - stage.pt(16), tracking: -0.026, lineHeight: 1.12, prefersTwo: true)
            ZStack(alignment: .topLeading) {
                TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.12)
                    .offset(x: stage.pt(24), y: (rect.height - CGFloat(fit.lines.count) * fit.size * 1.12) / 2)
                button(frame)
            }
        }
    }

    struct Progress: View {
        var done: Double
        var tone: Tone
        @Environment(\.theme) private var theme

        var body: some View {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule(style: .circular).fill(theme.paint(tone).ink.opacity(0.17))
                    Capsule(style: .circular).fill(theme.button).frame(width: max(proxy.size.height, proxy.size.width * done)).opacity(done > 0 ? 1 : 0)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Avance")
            .accessibilityValue("\(Int((done * 100).rounded())) %")
        }
    }
}
