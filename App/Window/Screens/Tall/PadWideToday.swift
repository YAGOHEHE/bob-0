import NimbusCore
import NimbusWeather
import SwiftUI

// Hoy en el iPad apaisado (`diseno/02-hoy-apaisada.html`, sobre 1194×834): la hora arriba a la izquierda,
// Bob-0 asomado a la derecha y los bloques en dos columnas, colgados de la barra.

/// Dónde va cada cosa, en puntos de la pantalla, que acaba donde empieza la barra.
struct PadWideTodayLayout: Equatable {
    /// El alto de la pantalla en el dibujo: hasta la barra.
    static let design = CGSize(width: 1194, height: 742)

    var size: CGSize
    var k: CGFloat
    /// La columna ancha (la tarea), la estrecha (quien espera) y las dos juntas.
    var left: CGRect
    var right: CGRect
    var both: CGRect
    var head: CGRect

    static func fits(_ size: CGSize) -> Bool { size.width >= 1000 && size.height >= 560 }

    init(size: CGSize) {
        self.size = size
        k = min(size.width / Self.design.width, size.height / Self.design.height)
        let margin: CGFloat = 20, gap: CGFloat = 16
        let height = 320 * k, y = size.height - 16 * k - height
        let inner = size.width - 2 * margin
        // Lo que sobra a lo ancho se reparte como en el dibujo (664 y 474).
        let wide = (inner - gap) * 664 / 1138
        left = CGRect(x: margin, y: y, width: wide, height: height)
        right = CGRect(x: margin + wide + gap, y: y, width: inner - gap - wide, height: height)
        both = CGRect(x: margin, y: y, width: inner, height: height)
        let side = 428 * k
        head = CGRect(x: size.width - (Self.design.width - 723) * k, y: y - 302 * k, width: side, height: 0.94 * side)
    }
}

extension TallStage {
    /// Solo para las medidas (`pt`, `font`, `touch`) del dibujo apaisado.
    init(wide size: CGSize, k: CGFloat) {
        full = size
        self.size = size
        hasStatus = false
        base = k
        self.k = k
    }
}

struct PadWideToday: View {
    var model: WindowModel
    /// El mismo que en vertical: al girar no se pierde a quién se mira ni el cálculo abierto.
    var state: TallTodayState
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @Environment(\.piecePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @AppStorage(PadExpiry.key) private var mutedDay = ""
    @Environment(\.padExpiry) private var padExpiry

    private var board: TodayBoard { model.today }

    static func fits(_ size: CGSize) -> Bool { PadWideTodayLayout.fits(size) }

    var body: some View {
        GeometryReader { proxy in content(PadWideTodayLayout(size: proxy.size)) }
    }

    private func content(_ layout: PadWideTodayLayout) -> some View {
        let stage = TallStage(wide: layout.size, k: layout.k)
        let drawing = board.drawing(now: model.now, calendar: model.calendar)
        let running = drawing.isRunning
        let _ = mutedDay
        // Con la tarea en marcha, el aviso espera.
        let expiry = running ? nil : PadExpiry.notice(padExpiry, isRendering: isRendering, now: model.now, calendar: model.calendar)
        let task = board.task, waiting = running ? nil : board.waiting
        let key = "\(running)|\(task?.id ?? "")|\(waiting?.id ?? "")|\(expiry != nil)"

        return ZStack(alignment: .topLeading) {
            TallEyes(model: model, rect: layout.head)
                .accessibilitySortPriority(-1)
            Color.clear.personaSlot(.peek).padPlace(layout.head).accessibilityHidden(true)
            // Mira hacia lo que toca.
            Color.clear.personaGaze(TallStage.target(CGVector(dx: -0.95, dy: -0.3), ofHead: layout.head)).accessibilityHidden(true)

            top(layout, stage, drawing).accessibilitySortPriority(4)

            if task == nil, waiting == nil, expiry == nil, let empty = board.empty {
                let size = stage.font(62)
                let fit = TextFit.fit(empty, size: size, min: stage.font(34), lines: 1, extraLines: 2, weight: theme.titleWeight, width: layout.head.minX - stage.pt(60), tracking: -0.026)
                let bottom = layout.both.minY + (board.tomorrow == nil ? layout.both.height : stage.pt(134))
                TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
                    .foregroundStyle(theme.over)
                    .offset(x: stage.pt(48), y: bottom - CGFloat(fit.lines.count) * fit.size * 1.02)
                    .accessibilityAddTraits(.isHeader)
                    .tallPiece(1)
            }
            if task == nil, waiting == nil, expiry == nil, let tomorrow = board.tomorrow {
                let rect = CGRect(x: layout.both.minX, y: layout.both.maxY - stage.pt(170), width: layout.both.width, height: stage.pt(170))
                TallTomorrow(tomorrow: tomorrow, rect: rect, stage: stage).tallPiece(2)
            }

            if let expiry {
                let how = { model.app.onShowRenewal() }, later = { mutedDay = PadExpiry.day(model.now, model.calendar) }
                PadWideExpiry(expiry: expiry, now: model.now, rect: task == nil && waiting == nil ? layout.both : layout.left, stage: stage, how: how, later: later)
                    .tallPiece(2)
                    .accessibilitySortPriority(2.8)
                // A la derecha, la tarea y quien espera, más compactos.
                let both = task != nil && waiting != nil
                let half = (layout.right.height - stage.pt(16)) / 2
                if let task {
                    let rect = CGRect(x: layout.right.minX, y: layout.right.minY, width: layout.right.width, height: both ? half : layout.right.height)
                    PadWideTask(model: model, card: task, rect: rect, stage: stage, state: state).tallPiece(2).accessibilitySortPriority(2)
                }
                if let waiting {
                    let rect = CGRect(x: layout.right.minX, y: both ? layout.right.maxY - half : layout.right.minY, width: layout.right.width, height: both ? half : layout.right.height)
                    PadWideWaiting(model: model, card: current(waiting), more: more, rect: rect, stage: stage) { state.pass(board.allWaiting) }
                        .tallPiece(3).accessibilitySortPriority(1)
                }
            } else {
                if let task {
                    PadWideTask(model: model, card: task, rect: running || waiting == nil ? layout.both : layout.left, stage: stage, state: state)
                        .tallPiece(2)
                        .accessibilitySortPriority(2)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 40)))
                }
                if let waiting {
                    PadWideWaiting(model: model, card: current(waiting), more: more, rect: task == nil ? layout.both : layout.right, stage: stage) { state.pass(board.allWaiting) }
                        .tallPiece(3)
                        .accessibilitySortPriority(1)
                }
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        .animation(isRendering || reduceMotion ? nil : .stage(0.42), value: key)
        .onChange(of: expiry != nil, initial: true) { _, expiring in
            if phase != .leaving { model.persona.worry(expiring) }
        }
        .onChange(of: phase) { _, phase in if phase == .leaving { model.persona.worry(false) } }
        .onDisappear { model.persona.worry(false) }
        .onChange(of: board.task?.isRunning) { _, running in if running != true { state.isAdjusting = false } }
    }

    private var more: Int { max(0, board.allWaiting.count - 1) }

    private func current(_ first: WaitingCard) -> WaitingCard { state.waiting(first, board.allWaiting) }

    // MARK: La hora y lo siguiente

    @ViewBuilder private func top(_ layout: PadWideTodayLayout, _ stage: TallStage, _ drawing: TodayDrawing) -> some View {
        if !drawing.hasHour {
            if model.status == nil {
                TallText("Nada más", "con hora.", size: stage.pt(130), weight: theme.titleWeight, tracking: -0.026, lineHeight: 0.96)
                    .foregroundStyle(theme.over)
                    .offset(x: stage.pt(44), y: stage.pt(52))
                    .accessibilityAddTraits(.isHeader)
                    .tallPiece(0, still: true)
            }
        } else if let next = board.next {
            let open = { if let url = next.url { openURL(url) } }
            let room = layout.head.minX - stage.pt(52 + 16)
            let full = stage.pt(252)
            let size = min(full, full * room / max(1, TallClock.width(next.clock, size: full, weight: theme.clockWeight)))
            Button(action: open) {
                TallClock(clock: next.clock, size: size, weight: theme.clockWeight)
                    .foregroundStyle(theme.over)
                    .contentShape(Rectangle())
                    .modifier(WatchedFocus())
            }
            .buttonStyle(.plain)
            .offset(x: stage.pt(44), y: stage.pt(32))
            .accessibilityLabel(next.isNow ? "Acaba a las \(next.clock)" : "A las \(next.clock)")
            .tallPiece(0, still: true)

            name(next, drawing, stage, room: room, open: open)
                .tallPiece(1)
                .accessibilitySortPriority(3)
        }
    }

    private func name(_ next: NextCard, _ drawing: TodayDrawing, _ stage: TallStage, room: CGFloat, open: @escaping () -> Void) -> some View {
        let night = drawing.kind == .night || drawing.kind == .nightFree
        var lines = next.tallLines
        if night { lines = [next.countdown, next.place, next.clashLine ?? ""].filter { !$0.isEmpty } }
        if drawing.kind == .due { lines = [next.countdown, next.dueLines.joined(separator: " · ")].filter { !$0.isEmpty } }
        let size = stage.font(80), lineSize = stage.font(24)
        let natural = TextFit.width(next.title, font: AppFont.ctFont(size, theme.titleWeight), tracking: -0.026 * size)
        let widest = lines.map { TextFit.width($0, font: AppFont.ctFont(lineSize, 520)) }.max() ?? 0
        // El nombre y sus renglones, uno al lado del otro si caben antes de Bob-0.
        let beside = natural + stage.pt(20) + widest <= room
        let fit = beside ? TextFit.Result(size: size, lines: [next.title])
            : TextFit.fit(next.title, size: stage.font(56), min: stage.font(34), extraLines: 2, weight: theme.titleWeight, width: room,
                          height: stage.pt(100), tracking: -0.026, lineHeight: 1, prefersTwo: true).tidy(next.title)
        let two = fit.lines.count > 1
        // El enlace de Open-Meteo va a continuación del dato; si no cabe antes de Bob-0, en el renglón de debajo.
        let hasCredit = !night && TallNext.hasCredit(next, model)
        let x = beside ? stage.pt(52 + 20) + natural : stage.pt(54)
        func creditX(_ shown: [String]) -> CGFloat? {
            let end = x + TextFit.width(shown.last ?? "", font: AppFont.ctFont(lineSize, 520)) + 14
            return end + CreditLinks.width <= stage.pt(52) + room ? end : nil
        }
        // Debajo del nombre no caben más que dos renglones, o uno si el nombre lleva dos.
        let most = beside ? 3 : two ? 1 : 2
        func wrap(_ parts: [String]) -> [String] { TallWrap.lines([parts.filter { !$0.isEmpty }.joined(separator: " · ")], size: lineSize, width: room) }
        var shown = Array((beside ? lines : wrap(lines)).prefix(most))
        if hasCredit, !beside, shown.count == most, creditX(shown) == nil {
            // Sin sitio para el enlace: se dice menos, que la hora ya está arriba.
            let shorter = [[drawing.kind == .due ? next.countdown : next.place, next.note], [next.note]].map(wrap)
            shown = shorter.first { $0.count < most || ($0.count == most && creditX($0) != nil) } ?? shown
        }
        let nameY = beside ? stage.pt(296) : stage.pt(two ? 263 : 282)
        return ZStack(alignment: .topLeading) {
            TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: beside ? 1.02 : 1)
                .foregroundStyle(theme.over)
                .contentShape(Rectangle())
                .onTapGesture(perform: open)
                .accessibilityAddTraits(.isHeader)
                .accessibilityActions { if next.url != nil { Button("Abrir", action: open) } }
                .offset(x: stage.pt(52), y: nameY)
            // Al lado, a media altura del nombre, sean dos renglones o uno.
            let y = beside ? stage.pt(shown.count == 1 ? 321.5 : 306) : nameY + CGFloat(fit.lines.count) * fit.size + stage.pt(4)
            TallLines(lines: shown, size: lineSize, weight: 520, lineHeight: 31.0 / 24)
                .foregroundStyle(theme.over2)
                .offset(x: x, y: y)
            if hasCredit, shown.last?.hasSuffix(next.note) == true {
                let after = creditX(shown)
                CreditLinks()
                    .foregroundStyle(theme.over2)
                    .offset(x: after ?? stage.pt(54), y: after == nil ? stage.pt(381) : CreditLinks.y(below: y, line: shown.count - 1, size: lineSize, lineHeight: 31.0 / 24))
            }
        }
    }
}

/// El hueco de Hoy apaisado, entre las cuatro palabras y «Pregúntame algo», para el botón del reloj.
struct PadClockSlot: View {
    var body: some View {
        #if !os(macOS)
        ClockButton()
        #endif
    }
}

/// Un botón de estos bloques.
struct PadWideButton: View {
    var title: String
    var label: String
    var kind = PillButtonStyle.Kind.normal
    var frame: CGRect
    var font: CGFloat
    var action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(.pill(kind, height: frame.height, fontSize: font, padding: 8, fills: true))
            .accessibilityLabel(label)
            .frame(width: frame.width)
            .offset(x: frame.minX, y: frame.minY)
    }
}

private struct PadWideTask: View {
    var model: WindowModel
    var card: TaskCard
    var rect: CGRect
    var stage: TallStage
    var state: TallTodayState
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL

    var body: some View {
        TallBlock(tone: card.tone, rect: rect, stage: stage) {
            Group { if card.isRunning { running } else if rect.height < stage.pt(200) { compact } else { full } }
                .id("\(card.id)|\(card.isRunning)|\(rect.height < stage.pt(200))")
                .transition(.blockFace)
        }
        .liftedShape(stage.pt(theme.isLight ? 48 : 36))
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
        let button = CGRect(x: rect.width - stage.pt(28 + 206), y: rect.height - stage.pt(28) - stage.touch(76), width: stage.pt(206), height: stage.touch(76))
        let size = stage.font(24)
        let lines = TallWrap.lines(card.lines, size: size, width: button.minX - stage.pt(50))
        let lineHeight = stage.pt(32)
        let fit = TextFit.fit(card.title, size: stage.font(88), min: stage.font(52), extraLines: 3, weight: theme.titleWeight, extraMin: stage.font(36),
                              width: rect.width - stage.pt(72), height: rect.height - stage.pt(34 + 32 + 8) - CGFloat(lines.count) * lineHeight,
                              tracking: -0.026, lineHeight: 1.02, prefersTwo: true)
        return ZStack(alignment: .topLeading) {
            title(fit, x: stage.pt(36), y: stage.pt(34))
            TallLines(lines: lines, size: size, weight: 520, lineHeight: lineHeight / size)
                .offset(x: stage.pt(38), y: rect.height - stage.pt(32) - CGFloat(lines.count) * lineHeight)
            PadWideButton(title: "Empezar", label: "Empezar: \(card.title)", frame: button, font: stage.font(27)) { model.startTask(card.id) }
                .makesPersonaSmile()
        }
    }

    /// Caducando: cede el sitio grande al aviso.
    private var compact: some View {
        let button = CGRect(x: rect.width - stage.pt(20 + 150), y: (rect.height - stage.touch(60)) / 2, width: stage.pt(150), height: stage.touch(60))
        let fit = TextFit.fit(card.title, size: stage.font(34), min: stage.font(26), extraLines: 2, weight: theme.titleWeight, width: button.minX - stage.pt(44),
                              tracking: -0.026, lineHeight: 1.02, prefersTwo: true)
        return ZStack(alignment: .topLeading) {
            title(fit, x: stage.pt(28), y: (rect.height - CGFloat(fit.lines.count) * fit.size * 1.02) / 2)
            PadWideButton(title: "Empezar", label: "Empezar: \(card.title)", frame: button, font: stage.font(23)) { model.startTask(card.id) }
                .makesPersonaSmile()
        }
    }

    private var secondsLeft: Int {
        guard let endsAt = card.endsAt else { return card.startSeconds }
        return max(0, Int(endsAt.timeIntervalSince(model.now).rounded(.up)))
    }

    /// En marcha, a todo el ancho: la cuenta a la izquierda y los botones a la derecha.
    private var running: some View {
        let left = secondsLeft, minutes = (left + 59) / 60
        let total = max(1, model.sessionSeconds ?? card.startSeconds)
        let done = min(max(1 - Double(left) / Double(total), 0), 1)
        let column = CGRect(x: rect.width - stage.pt(28 + 336), y: 0, width: stage.pt(336), height: rect.height)
        let width = column.minX - stage.pt(36 + 30)
        let titleFit = TextFit.fit(card.title, size: stage.font(48), min: stage.font(30), lines: 1, extraLines: 1, weight: theme.titleWeight, width: width, tracking: -0.026).tidy(card.title)
        let number = stage.pt(200), unit = stage.pt(72)
        let end = PadWideTaskText.ends(card, model: model, secondsLeft: left)

        return ZStack(alignment: .topLeading) {
            title(titleFit, x: stage.pt(36), y: stage.pt(26))
            if minutes == 0 {
                TallLines(lines: ["Se ha acabado", "el tiempo."], size: stage.font(76), weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
                    .offset(x: stage.pt(36), y: stage.pt(92))
            } else {
                Button { state.isAdjusting.toggle() } label: {
                    HStack(alignment: .firstTextBaseline, spacing: stage.pt(20)) {
                        TallClock(clock: "\(minutes)", size: number, weight: theme.clockWeight)
                        Text("min").font(.app(unit, 640, width: 92, contextual: false)).tracking(-0.03 * unit)
                    }
                    .fixedSize()
                    .contentShape(Rectangle())
                    .modifier(WatchedFocus())
                }
                .buttonStyle(.plain)
                .offset(x: stage.pt(26) + TallClock.plumb("\(minutes)", size: number, weight: theme.clockWeight), y: stage.pt(72))
                .accessibilityLabel(minutes == 1 ? "Queda 1 minuto" : "Quedan \(minutes) minutos")
                .accessibilityHint("Cambia tu cálculo")
                if state.isAdjusting { adjuster(x: column.minX - stage.pt(160)) }
            }
            bar(done).padPlace(CGRect(x: stage.pt(36), y: rect.height - stage.pt(28 + 30), width: width, height: stage.pt(30)))
            TallLines(lines: end.map { TextFit.oneLine($0, size: stage.font(25), width: column.width) }, size: stage.font(25), weight: 520, lineHeight: 33.0 / 25)
                .offset(x: column.minX, y: stage.pt(40))
            PadWideButton(title: "Dejarlo", label: "Dejarlo", kind: .soft, frame: CGRect(x: column.minX, y: stage.pt(140), width: column.width, height: stage.touch(76)),
                          font: stage.font(27)) { state.isAdjusting = false; model.leaveTask() }
            PadWideButton(title: "Hecho", label: "Hecho: \(card.title)", frame: CGRect(x: column.minX, y: rect.height - stage.pt(16) - stage.touch(72), width: column.width, height: stage.touch(72)),
                          font: stage.font(29)) { state.isAdjusting = false; model.finishTask(card.id) }
                .makesPersonaSmile()
        }
    }

    private func bar(_ done: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule(style: .circular).fill(theme.paint(card.tone).ink.opacity(0.17))
                Capsule(style: .circular).fill(theme.button).frame(width: max(proxy.size.height, proxy.size.width * done)).opacity(done > 0 ? 1 : 0)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Avance")
        .accessibilityValue("\(Int((done * 100).rounded())) %")
    }

    /// El cálculo de la persona, de 15 en 15.
    private func adjuster(x: CGFloat) -> some View {
        let current = card.minutes ?? (card.startSeconds + 59) / 60
        let width = stage.pt(130), height = stage.touch(64)
        return ZStack(alignment: .topLeading) {
            PadWideButton(title: "+15", label: "Sumar 15 minutos", kind: .soft, frame: CGRect(x: x, y: stage.pt(90), width: width, height: height), font: stage.font(25)) {
                model.setMinutes(current + 15, task: card.id)
            }
            PadWideButton(title: "\u{2212}15", label: "Quitar 15 minutos", kind: .soft, frame: CGRect(x: x, y: stage.pt(90) + height + 10, width: width, height: height), font: stage.font(25)) {
                model.setMinutes(max(current - 15, 15), task: card.id)
            }
            .disabled(current <= 15)
        }
    }
}

enum PadWideTaskText {
    @MainActor static func ends(_ card: TaskCard, model: WindowModel, secondsLeft: Int) -> [String] {
        TallTask.endLines(card, model: model, secondsLeft: secondsLeft)
    }
}

private struct PadWideWaiting: View {
    var model: WindowModel
    var card: WaitingCard
    var more: Int
    var rect: CGRect
    var stage: TallStage
    var next: () -> Void
    @Environment(\.theme) private var theme

    private var mailID: String? { if case .reply(let id) = card.action { id } else { nil } }

    private var detail: String {
        let left = model.outbox.secondsLeft
        guard card.action == .undoSend, left > 0 else { return card.detail }
        return "\(left == 1 ? "Queda" : "Quedan") \(left) s."
    }

    var body: some View {
        TallBlock(tone: .pink, rect: rect, stage: stage) {
            if rect.height < stage.pt(200) { compact } else if rect.width > stage.pt(800) { alone } else { full }
        }
        .liftedShape(stage.pt(theme.isLight ? 48 : 36))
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

    private var chipLabel: String { more == 1 ? "Ver al otro que espera" : "Ver al siguiente, esperan \(more) más" }

    /// Sin tarea, a todo el ancho y con todo donde lo tiene la tarea.
    private var alone: some View {
        let button = CGRect(x: rect.width - stage.pt(28 + 206), y: rect.height - stage.pt(28) - stage.touch(76), width: stage.pt(206), height: stage.touch(76))
        let chip = CGRect(x: button.minX - stage.pt(12 + 84), y: button.minY, width: stage.pt(84), height: button.height)
        let lineHeight = stage.pt(32)
        let told = TextFit.fit(detail, size: stage.font(24), min: TallStage.smallestText, extraLines: 2, weight: 520, width: (more > 0 ? chip : button).minX - stage.pt(50))
        let size = told.size, lines = told.lines
        let fit = TextFit.fit(card.title, size: stage.font(80), min: stage.font(52), extraLines: 3, weight: theme.titleWeight, extraMin: stage.font(36),
                              width: rect.width - stage.pt(72), height: rect.height - stage.pt(34 + 32 + 8) - CGFloat(max(1, lines.count)) * lineHeight,
                              tracking: -0.026, lineHeight: 1.02, prefersTwo: true)
        return ZStack(alignment: .topLeading) {
            TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
                .offset(x: stage.pt(36), y: stage.pt(34))
            TallLines(lines: lines, size: size, weight: 520, lineHeight: lineHeight / size)
                .offset(x: stage.pt(38), y: rect.height - stage.pt(32) - CGFloat(lines.count) * lineHeight)
            if more > 0 {
                PadWideButton(title: "+\(more)", label: chipLabel, kind: .soft, frame: chip, font: stage.font(27), action: next)
            }
            PadWideButton(title: card.actionTitle, label: "\(card.actionTitle): \(card.title)", kind: .soft, frame: button, font: stage.font(27)) { model.act(on: card) }
        }
    }

    private var full: some View {
        let width = rect.width - stage.pt(64)
        let size = stage.font(41)
        let leading: CGFloat = 45.0 / 41
        let height = stage.touch(68), y = rect.height - stage.pt(28) - height
        let told = TextFit.fit(detail, size: stage.font(22), min: TallStage.smallestText, extraLines: 2, weight: 520, width: width)
        let detailHeight = CGFloat(told.lines.count) * told.size * 28 / 22
        // Con el detalle en dos renglones, el título cede antes de que lleguen al botón.
        let fit = TextFit.fit(card.title, size: size, min: stage.font(30), extraLines: 3, weight: theme.titleWeight, width: width,
                              height: min(stage.pt(140), y - stage.pt(34 + 8 + 8) - detailHeight), tracking: -0.026, lineHeight: leading, prefersTwo: true)
        let titleBottom = stage.pt(34) + CGFloat(fit.lines.count) * fit.size * leading
        let chipWidth = more > 0 ? stage.pt(76) : 0
        let x = stage.pt(28) + (more > 0 ? chipWidth + stage.pt(12) : 0)
        return ZStack(alignment: .topLeading) {
            TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: leading)
                .offset(x: stage.pt(32), y: stage.pt(34))
            if !told.lines.isEmpty {
                TallLines(lines: told.lines, size: told.size, weight: 520, lineHeight: 28.0 / 22)
                    .offset(x: stage.pt(33), y: max(titleBottom + stage.pt(8), stage.pt(136)))
            }
            if more > 0 {
                PadWideButton(title: "+\(more)", label: chipLabel, kind: .soft, frame: CGRect(x: stage.pt(28), y: y, width: chipWidth, height: height),
                              font: stage.font(25), action: next)
            }
            PadWideButton(title: card.actionTitle, label: "\(card.actionTitle): \(card.title)", kind: .soft,
                          frame: CGRect(x: x, y: y, width: rect.width - x - stage.pt(28), height: height), font: stage.font(25)) { model.act(on: card) }
        }
    }

    private var compact: some View {
        let button = CGRect(x: rect.width - stage.pt(20 + 150), y: (rect.height - stage.touch(60)) / 2, width: stage.pt(150), height: stage.touch(60))
        let fit = TextFit.fit(card.title, size: stage.font(26), min: stage.font(21), extraLines: 2, weight: theme.titleWeight, width: button.minX - stage.pt(44),
                              tracking: -0.026, lineHeight: 1.1, prefersTwo: true)
        return ZStack(alignment: .topLeading) {
            TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.1)
                .offset(x: stage.pt(28), y: (rect.height - CGFloat(fit.lines.count) * fit.size * 1.1) / 2)
            PadWideButton(title: card.actionTitle, label: "\(card.actionTitle): \(card.title)", kind: .soft, frame: button, font: stage.font(21)) { model.act(on: card) }
        }
    }
}

/// El aviso de que caduca, en la columna ancha.
private struct PadWideExpiry: View {
    var expiry: Expiry
    var now: Date
    var rect: CGRect
    var stage: TallStage
    var how: () -> Void
    var later: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        let title = expiry.spoken(now: now)
        let width = rect.width - stage.pt(72)
        let full = stage.font(68)
        let size = min(full, full * width / max(1, TextFit.width(title, font: AppFont.ctFont(full, theme.titleWeight), tracking: -0.026 * full)))
        let buttonY = rect.height - stage.pt(28) - stage.touch(76)
        let inner = rect.width - stage.pt(56 + 12)
        TallBlock(tone: .paper, rect: rect, stage: stage) {
            TallLines(lines: [title], size: size, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
                .offset(x: stage.pt(36), y: stage.pt(34))
                .accessibilityAddTraits(.isHeader)
            TallLines(lines: TallWrap.lines(TallExpiry.lines, size: stage.font(24), width: width), size: stage.font(24), weight: 520, lineHeight: 32.0 / 24)
                .foregroundStyle(theme.paint(.paper).ink2)
                .offset(x: stage.pt(38), y: stage.pt(124))
            PadWideButton(title: "Ver cómo", label: "Ver cómo se renueva", frame: CGRect(x: stage.pt(28), y: buttonY, width: inner * 0.62, height: stage.touch(76)),
                          font: stage.font(27), action: how)
            LaterButton(frame: CGRect(x: stage.pt(40) + inner * 0.62, y: buttonY, width: inner * 0.38, height: stage.touch(76)), font: stage.font(23), action: later)
        }
        .padPlace(rect)
    }
}
