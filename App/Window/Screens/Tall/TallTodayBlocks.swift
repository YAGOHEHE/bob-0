import NimbusCore
import SwiftUI

// Los bloques de Hoy en vertical: la tarea (y en marcha), quien espera, mañana y el aviso de que caduca.

/// El fondo de un bloque de Hoy. `mounted`: montado sobre el de arriba, con la sombra hacia él.
struct TallBlock<Content: View>: View {
    var tone: Tone
    var rect: CGRect
    var stage: TallStage
    var mounted = false
    var isLast = true
    /// Encima de Bob-0, la sombra es negra; si no, la de su color.
    var isOnBody = false
    /// Nil: el de los bloques de esta talla.
    var radius: CGFloat?
    @ViewBuilder var content: Content
    @Environment(\.theme) private var theme

    var body: some View {
        let paint = theme.paint(tone)
        let radius = radius ?? stage.pt(mounted ? 44 : theme.isLight ? 48 : 36), bottom = mounted && !isLast ? 0 : radius
        // Una sola forma para suelto y montado: al pasar de uno a otro se mueve, no se funde.
        let shape = UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: radius, style: .circular)
        ZStack(alignment: .topLeading) {
            DropShadow(color: isOnBody ? .black.opacity(0.6) : mounted ? theme.shadowTone : paint.shadow, radius: radius).opacity(mounted && !isLast ? 0 : 1)
            UpShadow(radius: radius, stage: stage).opacity(mounted ? 1 : 0)
            PaintFill(paint: paint, shape: shape)
            TopLight(shape: shape, stage: stage).opacity(mounted ? 1 : 0)
            // En su propia pila: lo que se va se pinta detrás de lo demás, y aquí detrás está el color del bloque.
            // Recortado: mientras el bloque crece o se encoge, nada asoma por debajo.
            ZStack(alignment: .topLeading) { content }
                .frame(width: rect.width, height: rect.height, alignment: .topLeading)
                .clipShape(shape)
        }
        .foregroundStyle(paint.ink)
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .contentShape(RoundedRectangle(cornerRadius: radius))
    }
}

/// La luz del borde de arriba de un bloque montado (`inset 0 1.5px 1px` blanco al 34 %).
struct TopLight<S: InsettableShape>: View {
    var shape: S
    var stage: TallStage

    var body: some View {
        shape.strokeBorder(.white.opacity(0.34), lineWidth: stage.pt(1.5))
            .mask(alignment: .top) { LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: stage.pt(26)) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// La sombra hacia arriba de un bloque montado (`0 -8px 26px -8px`).
struct UpShadow: View {
    var radius: CGFloat
    var stage: TallStage

    var body: some View {
        BoxShadow(color: Color(.sRGB, red: 52 / 255, green: 20 / 255, blue: 4 / 255, opacity: 0.34), radius: radius, y: stage.pt(-8), blur: stage.pt(26), inset: stage.pt(8))
    }
}

/// Un botón de los bloques con las medidas del dibujo.
private struct TallButton: View {
    var title: String
    var label: String?
    var kind = PillButtonStyle.Kind.normal
    var frame: CGRect
    var font: CGFloat
    var action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(.pill(kind, height: frame.height, fontSize: font, padding: 8, fills: true))
            .accessibilityLabel(label ?? title)
            .frame(width: frame.width)
            .offset(x: frame.minX, y: frame.minY)
    }
}

struct TallTask: View {
    var model: WindowModel
    var card: TaskCard
    var rect: CGRect
    /// Lo que sigue por debajo del siguiente, en puntos.
    var extra: CGFloat
    var style: TallTodayLayout.TaskStyle
    var isOnBody = false
    var stage: TallStage
    var state: TallTodayState
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TallBlock(tone: card.tone, rect: rect, stage: stage, mounted: style == .mounted, isLast: extra == 0, isOnBody: isOnBody) {
            Group {
                switch style {
                case .running: running
                case .compact: compact
                default: full
                }
            }
            // Al acabar una y venir otra, el bloque sigue siendo el mismo: cambian su color y lo que dice.
            .id("\(card.id)|\(style == .running)|\(style == .compact)")
            .transition(.blockFace)
        }
        .animation(isRendering ? nil : reduceMotion ? .easeInOut(duration: 0.3) : .stage(0.42), value: card.id)
        .liftedShape(stage.pt(theme.isLight ? 48 : 36))
        .contextMenu {
            if let url = card.url { Button("Abrir") { openURL(url) } }
            if !card.isRunning { Button("Hecho") { afterMenu { model.finishTask(card.id) } } }
        }
        // Después del menú: lo que se levanta es el bloque y no la ventana entera.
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

    private func button(_ title: String, _ label: String, _ frame: CGRect, _ font: CGFloat, kind: PillButtonStyle.Kind = .normal, action: @escaping () -> Void) -> some View {
        TallButton(title: title, label: label, kind: kind, frame: frame, font: font, action: action)
            .makesPersonaSmile(kind == .normal)
    }

    /// Del borde derecho y del de abajo del bloque.
    private func corner(_ width: CGFloat, _ height: CGFloat, right: CGFloat, bottom: CGFloat) -> CGRect {
        let w = stage.pt(width), h = stage.touch(height)
        return CGRect(x: rect.width - stage.pt(right) - w, y: rect.height - extra - stage.pt(bottom) - h, width: w, height: h)
    }

    // MARK: 01 y «te toca ya»

    private var full: some View {
        let mounted = style == .mounted
        let top = stage.pt(mounted ? 30 : 26), bottom = stage.pt(26)
        let lineSize = stage.font(25)
        let button = corner(222, 80, right: 26, bottom: 26)
        let lineWidth = min(stage.pt(510), button.minX - stage.pt(38) - 4)
        let lines = TallWrap.lines([card.lines.joined(separator: " ")], size: lineSize, width: lineWidth)
        // Si junto no cabe, un renglón por frase.
        let shown = lines.count > 1 ? TallWrap.lines(card.lines, size: lineSize, width: lineWidth) : lines
        let lineHeight = stage.pt(33)
        let room = rect.height - extra - top - bottom - CGFloat(shown.count) * lineHeight - 4
        let width = rect.width - stage.pt(72)
        func fit(_ width: CGFloat, _ size: CGFloat = 88) -> TextFit.Result {
            TextFit.fit(card.title, size: stage.font(size), min: stage.font(60), extraLines: 3, weight: theme.titleWeight, extraMin: stage.font(40),
                        width: width, height: room, tracking: -0.026, lineHeight: 1.02, prefersTwo: true)
        }
        // El último renglón no se mete debajo del botón.
        func isUnderButton(_ found: TextFit.Result) -> Bool {
            let last = TextFit.width(found.lines.last ?? "", font: AppFont.ctFont(found.size, theme.titleWeight), tracking: -0.026 * found.size)
            return top + CGFloat(found.lines.count) * found.size * 1.02 > button.minY - stage.pt(10) && stage.pt(36) + last > button.minX - 12
        }
        var found = fit(width)
        // Un nombre largo, como en `hoy-prueba-largos`: antes letra más pequeña que un renglón más.
        if isUnderButton(found) { found = fit(width, 68) }
        if isUnderButton(found) { found = fit(button.minX - stage.pt(48)) }

        return ZStack(alignment: .topLeading) {
            title(found, x: stage.pt(36), y: top)
            TallLines(lines: shown, size: lineSize, weight: 520, lineHeight: lineHeight / lineSize)
                .offset(x: stage.pt(38), y: rect.height - extra - bottom - CGFloat(shown.count) * lineHeight)
            self.button("Empezar", "Empezar: \(card.title)", button, stage.font(29)) { model.startTask(card.id) }
        }
    }

    // MARK: Caducando

    private var compact: some View {
        let button = CGRect(x: rect.width - stage.pt(28 + 174), y: stage.pt(40), width: stage.pt(174), height: stage.touch(68))
        let width = button.minX - stage.pt(52)
        let fit = TextFit.fit(card.title, size: stage.font(52), min: stage.font(34), lines: 1, extraLines: 1, weight: theme.titleWeight, width: width, tracking: -0.026).tidy(card.title)
        return ZStack(alignment: .topLeading) {
            title(fit, x: stage.pt(36), y: stage.pt(26))
            if let line = card.lines.first {
                let size = stage.font(24)
                TallLines(lines: [TextFit.oneLine(line, size: size, width: width)],
                          size: size, weight: 520, lineHeight: 30.0 / 24)
                    .offset(x: stage.pt(38), y: rect.height - stage.pt(27) - size * 30 / 24)
            }
            self.button("Empezar", "Empezar: \(card.title)", button, stage.font(25)) { model.startTask(card.id) }
        }
    }

    // MARK: 06, en marcha

    private var secondsLeft: Int {
        guard let endsAt = card.endsAt else { return card.startSeconds }
        return max(0, Int(endsAt.timeIntervalSince(model.now).rounded(.up)))
    }

    private var endLines: [String] { Self.endLines(card, model: model, secondsLeft: secondsLeft) }

    /// «Acabas a las 14:35,» y «antes de Física.».
    static func endLines(_ card: TaskCard, model: WindowModel, secondsLeft: Int) -> [String] {
        guard let endsAt = card.endsAt, secondsLeft > 0 else { return [] }
        let time = AssistantText.theClock(endsAt, model.calendar)
        if let next = model.today.next, !next.isNow, let start = next.start, endsAt <= start, model.calendar.isDate(start, inSameDayAs: endsAt) {
            return ["Acabas a \(time),", "antes de \(next.title)\(next.title.last.map { ".?!…".contains($0) } == true ? "" : ".")"]
        }
        return ["Acabas a \(time)."]
    }

    private var running: some View {
        let left = secondsLeft, minutes = (left + 59) / 60
        let total = max(1, model.sessionSeconds ?? card.startSeconds)
        let done = min(max(1 - Double(left) / Double(total), 0), 1)
        let width = rect.width - stage.pt(72)
        let titleFit = TextFit.fit(card.title, size: stage.font(52), min: stage.font(34), lines: 1, extraLines: 1, weight: theme.titleWeight, width: width, tracking: -0.026).tidy(card.title)
        let number = stage.pt(240), unit = stage.pt(84)
        let natural = TallClock.width("\(minutes)", size: number, weight: theme.clockWeight) + stage.pt(22) + TextFit.width("min", font: AppFont.ctFont(unit, 640, width: 92), tracking: -0.03 * unit)
        let scale = min(1, stage.pt(722) / max(1, natural))
        let buttonY = rect.height - stage.pt(26) - stage.touch(80)
        let done_ = CGRect(x: rect.width - stage.pt(26 + 222), y: buttonY, width: stage.pt(222), height: stage.touch(80))
        let leave = CGRect(x: rect.width - stage.pt(262 + 176), y: buttonY, width: stage.pt(176), height: stage.touch(80))

        return ZStack(alignment: .topLeading) {
            title(titleFit, x: stage.pt(36), y: stage.pt(27))
            if minutes == 0 {
                TallLines(lines: ["Se ha acabado", "el tiempo."], size: stage.font(84), weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
                    .offset(x: stage.pt(36), y: stage.pt(100))
            } else {
                Button { state.isAdjusting.toggle() } label: {
                    HStack(alignment: .firstTextBaseline, spacing: stage.pt(22) * scale) {
                        TallClock(clock: "\(minutes)", size: number * scale, weight: theme.clockWeight)
                        Text("min").font(.app(unit * scale, 640, width: 92, contextual: false)).tracking(-0.03 * unit * scale)
                    }
                    .fixedSize()
                    .contentShape(Rectangle())
                    .modifier(WatchedFocus())
                }
                .buttonStyle(.plain)
                .offset(x: stage.pt(26) + TallClock.plumb("\(minutes)", size: number * scale, weight: theme.clockWeight), y: stage.pt(71))
                .accessibilityLabel(minutes == 1 ? "Queda 1 minuto" : "Quedan \(minutes) minutos")
                .accessibilityHint("Cambia tu cálculo")
                if state.isAdjusting { adjuster }
            }
            bar(done).padPlace(CGRect(x: stage.pt(36), y: rect.height - stage.pt(126) - stage.pt(30), width: width, height: stage.pt(30)))
            // Un renglón por frase: el nombre que no cabe se corta.
            let ends = endLines.map { TextFit.oneLine($0, size: stage.font(25), width: leave.minX - stage.pt(46)) }
            TallLines(lines: ends, size: stage.font(25), weight: 520, lineHeight: 33.0 / 25)
                .offset(x: stage.pt(38), y: rect.height - stage.pt(32) - stage.font(25) * 33 / 25 * CGFloat(max(1, ends.count)))
            button("Dejarlo", "Dejarlo", leave, stage.font(27), kind: .soft) { state.isAdjusting = false; model.leaveTask() }
            button("Hecho", "Hecho: \(card.title)", done_, stage.font(29)) { state.isAdjusting = false; model.finishTask(card.id) }
        }
    }

    /// Lo pasado sobre lo total.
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
    private var adjuster: some View {
        let current = card.minutes ?? (card.startSeconds + 59) / 60
        let width = stage.pt(130), height = stage.touch(64)
        let x = rect.width - stage.pt(26) - width
        return ZStack(alignment: .topLeading) {
            button("+15", "Sumar 15 minutos", CGRect(x: x, y: stage.pt(100), width: width, height: height), stage.font(25), kind: .soft) {
                model.setMinutes(current + 15, task: card.id)
            }
            button("\u{2212}15", "Quitar 15 minutos", CGRect(x: x, y: stage.pt(100) + height + 10, width: width, height: height), stage.font(25), kind: .soft) {
                model.setMinutes(max(current - 15, 15), task: card.id)
            }
            .disabled(current <= 15)
        }
    }
}

struct TallWaiting: View {
    var model: WindowModel
    var card: WaitingCard
    var more: Int
    var rect: CGRect
    var style: TallTodayLayout.WaitingStyle
    var isOnBody = false
    var stage: TallStage
    var next: () -> Void
    @Environment(\.theme) private var theme

    private var mailID: String? { if case .reply(let id) = card.action { id } else { nil } }

    /// Con la cuenta atrás en marcha, los segundos que quedan de verdad.
    private var detail: String {
        let left = model.outbox.secondsLeft
        guard card.action == .undoSend, left > 0 else { return card.detail }
        return "\(left == 1 ? "Queda" : "Quedan") \(left) s."
    }

    var body: some View {
        TallBlock(tone: .pink, rect: rect, stage: stage, mounted: style == .mounted, isOnBody: isOnBody) { face }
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

    private var face: some View {
        let big = style == .big
        let button: CGRect = switch style {
        case .big: CGRect(x: rect.width - stage.pt(26 + 222), y: rect.height - stage.pt(26) - stage.touch(80), width: stage.pt(222), height: stage.touch(80))
        case .compact: CGRect(x: rect.width - stage.pt(28 + 174), y: stage.pt(32), width: stage.pt(174), height: stage.touch(64))
        case .mounted: CGRect(x: rect.width - stage.pt(26 + 182), y: stage.pt(57), width: stage.pt(182), height: stage.touch(64))
        case .row: CGRect(x: rect.width - stage.pt(26 + 182), y: (rect.height - stage.touch(64)) / 2, width: stage.pt(182), height: stage.touch(64))
        }
        let chip = CGRect(x: button.minX - stage.pt(12 + 76), y: button.minY, width: stage.pt(76), height: button.height)
        let width = big ? rect.width - stage.pt(72) : (more > 0 ? chip.minX : button.minX) - stage.pt(36) - 12
        let full = stage.font(big ? 64 : style == .compact ? 35 : 36), floor = stage.font(big ? 40 : 30)
        let leading: CGFloat = big ? 1.05 : style == .compact ? 40.0 / 35 : 39.0 / 36
        // El detalle se dice entero: si no cabe en un renglón, en dos y con el título algo más pequeño.
        let told = big ? TextFit.fit(detail, size: stage.font(25), min: TallStage.smallestText, extraLines: 2, weight: 520, width: button.minX - stage.pt(50)).tidy(detail)
            : TextFit.detail(style == .compact ? "" : detail, size: stage.font(21), width: width)
        let showsDetail = !told.lines.isEmpty
        let detailHeight = CGFloat(told.lines.count) * told.size * 27 / 21
        let taken = stage.pt(big ? 30 + 26 + 10 : style == .mounted ? 36 + 12 : 24) + stage.pt(5) + detailHeight
        let fit = TextFit.fit(card.title, size: full, min: floor, extraLines: big ? 3 : 2, weight: theme.titleWeight, width: width,
                              height: told.lines.count > 1 ? rect.height - taken : .infinity, tracking: -0.026, lineHeight: leading, prefersTwo: true)
        let titleHeight = CGFloat(fit.lines.count) * fit.size * leading
        let top: CGFloat = switch style {
        case .big: stage.pt(30)
        case .compact: stage.pt(24)
        case .mounted: stage.pt(36)
        case .row: max(stage.pt(10), (rect.height - titleHeight - (showsDetail ? stage.pt(5) + detailHeight : 0)) / 2 + stage.pt(2))
        }

        return ZStack(alignment: .topLeading) {
            TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: leading)
                .offset(x: stage.pt(36), y: top)
            if showsDetail {
                TallLines(lines: told.lines, size: told.size, weight: 520, lineHeight: 27.0 / 21)
                    .offset(x: stage.pt(37), y: big ? rect.height - stage.pt(26) - detailHeight : top + titleHeight + stage.pt(5))
            }
            if more > 0 {
                TallButton(title: "+\(more)", label: more == 1 ? "Ver al otro que espera" : "Ver al siguiente, esperan \(more) más", kind: .soft,
                           frame: chip, font: stage.font(25), action: next)
            }
            TallButton(title: card.actionTitle, label: "\(card.actionTitle): \(card.title)", kind: .soft, frame: button, font: stage.font(big ? 29 : 23)) {
                model.act(on: card)
            }
        }
    }
}

struct TallTomorrow: View {
    var tomorrow: TomorrowCard
    var rect: CGRect
    var isOnBody = false
    var stage: TallStage
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL

    var body: some View {
        let text = "\(tomorrow.clock) \(tomorrow.title)"
        let width = rect.width - stage.pt(72)
        let full = stage.font(80)
        let natural = TextFit.width(text, font: AppFont.ctFont(full, theme.titleWeight), tracking: -0.03 * full)
        let size = max(stage.font(56), min(full, full * width / max(1, natural)))
        let line = TextFit.fit(text, size: size, min: size, lines: 1, extraLines: 1, weight: theme.titleWeight, width: width, tracking: -0.03).lines.first ?? text
        let label = stage.font(27)
        Button { if let url = tomorrow.url { openURL(url) } } label: {
            TallBlock(tone: tomorrow.tone, rect: rect, stage: stage, isOnBody: isOnBody) {
                TallLines(lines: [tomorrow.label], size: label, weight: 520, lineHeight: 1.3)
                    .offset(x: stage.pt(38), y: stage.pt(24))
                TallLines(lines: [line], size: size, weight: theme.titleWeight, tracking: -0.03, lineHeight: 1.02)
                    .offset(x: stage.pt(36), y: rect.height - stage.pt(26) - size * 1.02)
            }
            .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .padPlace(rect)
        .accessibilityLabel("\(tomorrow.label). \(tomorrow.clock), \(tomorrow.title)")
    }
}

struct TallExpiry: View {
    var expiry: Expiry
    var now: Date
    var rect: CGRect
    var stage: TallStage
    var how: () -> Void
    var later: () -> Void
    @Environment(\.theme) private var theme

    static let lines = ["Pulsa «Renovar Bob-0» en el Mac, con los dos", "en la misma wifi. Tus cosas no se borran."]

    var body: some View {
        let title = expiry.spoken(now: now)
        let width = rect.width - stage.pt(72)
        let full = stage.font(92)
        let size = min(full, full * width / max(1, TextFit.width(title, font: AppFont.ctFont(full, theme.titleWeight), tracking: -0.026 * full)))
        let buttonY = rect.height - stage.pt(28) - stage.touch(78)
        TallBlock(tone: .paper, rect: rect, stage: stage) {
            TallLines(lines: [title], size: size, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
                .offset(x: stage.pt(36), y: stage.pt(32))
                .accessibilityAddTraits(.isHeader)
            TallLines(lines: TallWrap.lines(Self.lines, size: stage.font(28), width: width), size: stage.font(28), weight: 520, lineHeight: 36.0 / 28)
                .foregroundStyle(theme.paint(.paper).ink2)
                .offset(x: stage.pt(38), y: stage.pt(144))
            TallButton(title: "Ver cómo", label: "Ver cómo se renueva", frame: CGRect(x: stage.pt(28), y: buttonY, width: stage.pt(460), height: stage.touch(78)),
                       font: stage.font(28), action: how)
            LaterButton(frame: CGRect(x: rect.width - stage.pt(28 + 264), y: buttonY, width: stage.pt(264), height: stage.touch(78)), font: stage.font(25), action: later)
        }
        .padPlace(rect)
    }
}

/// «Avísame mañana». Sobre el papel, el botón suave de siempre no se ve en Claro.
struct LaterButton: View {
    var frame: CGRect
    var font: CGFloat
    var action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Text("Avísame mañana").font(.app(font, 620)).tracking(-0.01 * font).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(theme.paint(.paper).ink)
                .frame(width: frame.width, height: frame.height)
                .background(theme.paint(.paper).ink.opacity(0.09), in: Capsule(style: .circular))
                .contentShape(Capsule(style: .circular))
                .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .offset(x: frame.minX, y: frame.minY)
    }
}
