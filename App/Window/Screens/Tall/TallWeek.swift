import NimbusCore
import SwiftUI

// Semana en vertical (`MEDIDAS.md`, apartado 4). La colocación, en `TallWeekLayout`; lo que dice y ofrece, `WeekBar`, como en el Mac.

struct TallWeek: View {
    var model: WindowModel
    var stage: TallStage
    var hand: WeekHand
    @Environment(\.theme) private var theme
    @Environment(\.piecePhase) private var phase
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.weekPreset) private var preset

    private var board: WeekBoard { model.week }
    private var today: Int { board.days.firstIndex(where: \.isToday) ?? 0 }
    private var k: CGFloat { stage.k }

    /// Lo pulsado, mientras siga existiendo.
    private var pick: WeekPick? { WeekBar.valid(hand.pick ?? preset.pick, in: board) }
    private var ask: WeekAsk? { hand.ask ?? preset.ask }

    /// El día que se ha tocado. Vive en el modelo: aguanta el giro y lo puede pedir otra pantalla.
    private var chosen: Int? {
        if let day = preset.day { return day }
        guard let date = model.weekDay, let index = board.days.firstIndex(where: { model.calendar.isDate($0.date, inSameDayAs: date) }),
              index != today else { return nil }
        return index
    }

    /// Los días tal y como quedarían con lo que se está preguntando.
    private var days: [WeekDay] {
        guard case .asking(let id, let later) = pick, let ask, !later else { return board.days }
        let parts = model.calendar.dateComponents([.hour, .minute], from: ask.proposed)
        let preview = WeekPreview(itemID: id, from: (parts.hour ?? 0) * 60 + (parts.minute ?? 0))
        return board.days.map { WeekLayout.previewed($0, preview) }
    }

    private func time(_ date: Date) -> String {
        let parts = model.calendar.dateComponents([.hour, .minute], from: date)
        return WeekLayout.clock((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
    }

    /// Lo de siempre de la barra del Mac, sin nada pulsado.
    private var base: WeekBar { bar(nil) }

    private func bar(_ pick: WeekPick?) -> WeekBar {
        WeekBar.make(board, pick: pick, sending: model.sending, secondsLeft: model.outbox.secondsLeft, ask: ask, isSmall: false, time: time)
    }

    private var topButton: WeekButton? {
        board.isProposing ? nil : base.buttons.first { $0.action == .plan || $0.action == .removeAll }
    }

    private var noticeText: String? {
        guard !board.isProposing, !isHolding, let text = base.text else { return nil }
        return text == board.line ? board.shortLine : text
    }

    private var isHolding: Bool { if case .holding = model.sending { true } else { false } }

    /// Lo que dice la lámina de abajo y sus botones. Nil: no hay lámina.
    private var sheet: (text: String, buttons: [WeekButton])? {
        if let pick {
            let shown = bar(pick)
            let own = shown.buttons.filter { !base.buttons.contains($0) }
            return shown.text.map { ($0, own) }
        }
        if let day = hand.past, board.days.indices.contains(day) { return (past(board.days[day]), []) }
        if isHolding || hand.isNoticeOpen, let text = base.text {
            return (text, base.buttons.filter { $0.action != .plan && $0.action != .removeAll && $0.action != .discard && $0.action != .reserve })
        }
        return nil
    }

    private func past(_ day: WeekDay) -> String {
        let name = day.long.prefix(1).uppercased() + day.long.dropFirst()
        if day.items.isEmpty { return "\(name) \(day.number): \(day.isKnown ? "nada apuntado" : "sin leer")." }
        let things = day.items.map { $0.isAllDay ? $0.title : "\($0.title) a \(WeekLayout.the(WeekLayout.clock($0.from)))" }
        return "\(name) \(day.number): \(WeekLayout.list(things))."
    }

    private var layout: TallWeekLayout {
        var input = TallWeekLayout.Input()
        input.width = stage.size.width / k
        input.extra = max(0, (stage.floor - stage.top) / k - TallWeekLayout.floor)
        input.days = days
        input.nextMonday = board.nextMonday
        input.isProposing = board.isProposing
        input.hasButton = topButton != nil
        input.hasNotice = noticeText != nil
        input.chosen = chosen
        return TallWeekLayout(input)
    }

    /// Del dibujo a la ventana.
    private func place(_ r: CGRect) -> CGRect { CGRect(x: r.minX * k, y: stage.y(r.minY), width: r.width * k, height: r.height * k) }

    var body: some View {
        let layout = layout
        let today = self.today
        let sheet = sheet

        ZStack(alignment: .topLeading) {
            // Tocar fuera quita lo pulsado.
            if sheet != nil && !isHolding {
                Color.clear.contentShape(Rectangle()).onTapGesture { clear() }.accessibilityHidden(true)
            }
            // Los ojos abren Preguntar; donde pise otra cosa, gana la otra.
            TallEyes(model: model, rect: CGRect(x: stage.mid(434), y: stage.y(layout.cima + 44), width: stage.pt(322), height: stage.pt(170)))

            content(layout, today: today)

            // Con un solo botón dentro, la prioridad le daría el marco de la ventana entera: Control por voz tocaría el centro.
            corner(layout).accessibilityElement(children: .contain).accessibilitySortPriority(25)

            if let sheet { sheetView(sheet).accessibilitySortPriority(30) }
        }
        .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
        // A lo de hoy; con la propuesta puesta, hacia arriba, a lo que ha caído.
        .personaGaze(TallStage.target(board.isProposing ? CGVector(dx: -0.05, dy: -0.45) : CGVector(dx: -0.35, dy: 0.8), of: pose(layout)))
        .modifier(Arrangement(key: "\(today)-\(chosen ?? -1)-\(board.isProposing)", board: board, isStill: isRendering, reduce: reduceMotion))
        .personaTall(pose(layout))
        // A medianoche, o al despertar otro día: vuelve a mandar hoy.
        .onChange(of: board.days.first(where: \.isToday)?.date) { old, _ in
            guard old != nil else { return }
            clear()
            model.weekDay = nil
        }
        .onChange(of: board.isProposing) { _, proposing in
            clear()
            guard proposing else { return }
            model.weekDay = nil
            smileWhenLanded()
        }
        .onChange(of: model.sending) { clear() }
        .onChange(of: phase) { _, phase in if phase == .leaving { model.persona.content(false) } }
        .onChange(of: sheet?.text) { _, text in
            // La cuenta atrás no: sonaría cada segundo.
            if let text, !isHolding { AccessibilityNotification.Announcement(text).post() }
        }
        .onChange(of: isHolding) { _, holding in
            if holding, let line = board.line { AccessibilityNotification.Announcement(line).post() }
        }
    }

    private func pose(_ layout: TallWeekLayout) -> TallPose {
        TallPose(cx: stage.mid(524), top: stage.y(layout.cima), left: stage.pt(406), right: stage.pt(440), curve: stage.pt(430),
                 eyes: CGPoint(x: stage.mid(442), y: stage.y(layout.cima + 54)), eye: stage.pt(146), seconds: 0.6)
    }

    // MARK: - Los días

    @ViewBuilder private func content(_ layout: TallWeekLayout, today: Int) -> some View {
        if let top = layout.scrollTop {
            pieces(layout, today: today) { $0 < top }
            // La cabeza no se mueve: lo de debajo se desliza por dentro.
            let y = stage.y(top)
            let height = max(0, stage.floor - y)
            let inner = pieces(layout, today: today) { $0 >= top }
                .frame(width: stage.size.width, height: (layout.bottom * k + stage.top + 12) - y, alignment: .topLeading)
                .offset(y: -y)
                .frame(width: stage.size.width, height: max(0, (layout.bottom * k + stage.top + 12) - y), alignment: .topLeading)
            Group {
                // `--render` no dibuja un `ScrollView`.
                if isRendering { inner.frame(height: height, alignment: .top).clipped() }
                else { ScrollView(.vertical) { inner }.scrollIndicators(.hidden).frame(height: height) }
            }
            .frame(width: stage.size.width, height: height, alignment: .top)
            // Lo que se va se apaga en el borde, no se corta.
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10)
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14)
                }
            }
            .offset(y: y)
        } else {
            pieces(layout, today: today) { _ in true }
        }
    }

    /// Lo colocado cuya altura de arriba cumple la condición.
    private func pieces(_ layout: TallWeekLayout, today: Int, _ isIn: @escaping (CGFloat) -> Bool) -> some View {
        let proposals = layout.caps.filter { $0.item?.kind == .proposed }.map(\.id)

        return ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)

            if isIn(layout.cima) { todayHeader(layout, today: today) }

            ForEach(layout.labels.filter { $0.day != today && isIn($0.rect.minY) }) { label in
                dayLabel(label, today: today)
                    .tallPiece(min(label.day, 3))
                    .accessibilitySortPriority(20 - Double(label.day))
            }

            ForEach(layout.caps.filter { isIn($0.rect.minY) }) { cap in
                TallWeekCap(cap: cap, stage: stage, spoken: spoken(cap), actions: actions(cap)) { tap(cap, at: place(cap.rect).center) }
                    .padPlace(place(cap.rect))
                    .zIndex(cap.isOver ? 1 : 0)
                    .modifier(TallMark(interest: cap.item?.kind == .asked))
                    .tallPiece(min(cap.day, 4))
                    .transition(transition(cap, proposals: proposals))
                    .accessibilitySortPriority(20 - Double(cap.day) - Double(cap.item?.from ?? 0) / 1500)
            }

            ForEach(layout.dues.filter { isIn($0.y - 22) }) { due in
                dueView(due)
                    .tallPiece(min(due.day, 4))
                    .accessibilitySortPriority(20 - Double(due.day) - 0.99)
            }

            ForEach(layout.resolves.filter { isIn($0.rect.minY) }) { entry in
                pill("Resolver", size: 23, rect: place(entry.rect), fill: theme.accent, ink: theme.accentInk) {
                    tap(entry.item, at: place(entry.rect).center)
                }
                .accessibilityLabel("Resolver: \(entry.item.phrase)")
                .zIndex(2)
                .tallPiece(min(entry.day, 4))
                .accessibilitySortPriority(20 - Double(entry.day) - 0.98)
            }

            ForEach(layout.mores.filter { isIn($0.rect.minY) }) { more in
                pill("+\(more.ids.count) más", size: 22, rect: place(more.rect), fill: TallColors(theme).fill, ink: theme.eye) {
                    hand.past = nil
                    hand.pick = .more(more.ids)
                }
                .accessibilityLabel(more.ids.count == 1 ? "1 cosa más" : "\(more.ids.count) cosas más")
                .accessibilitySortPriority(20 - Double(more.day) - 0.97)
            }
        }
        .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
    }

    // MARK: Los números

    @ViewBuilder private func todayHeader(_ layout: TallWeekLayout, today: Int) -> some View {
        if board.days.indices.contains(today) {
            let day = board.days[today]
            Button { choose(today) } label: {
                ZStack(alignment: .topLeading) {
                    TallText("\(day.number)", size: stage.pt(176), weight: theme.clockWeight, width: 92, tracking: -0.03)
                    TallText("hoy", size: stage.font(30), weight: 600, lineHeight: 1.2).offset(x: stage.pt(16), y: stage.pt(158))
                }
                .foregroundStyle(theme.over)
                .frame(width: stage.pt(150), height: stage.pt(196), alignment: .topLeading)
                .contentShape(Rectangle())
                .modifier(WatchedFocus())
            }
            .buttonStyle(.plain)
            .offset(x: stage.x(18), y: stage.y(layout.cima))
            .accessibilityLabel(dayName(day))
            .accessibilityAddTraits(.isHeader)
            .tallPiece(0, still: true)
            .accessibilitySortPriority(20 - Double(today) + 0.5)
        }
    }

    private func dayLabel(_ label: TallWeekLayout.Label, today: Int) -> some View {
        let day = label.day < 7 ? board.days[label.day] : board.nextMonday
        let isPast = label.day < today
        let rect = place(label.rect)
        let color = label.isOnBody ? theme.eye : isPast ? theme.over2 : theme.over
        let number = stage.pt(label.number)
        return Button {
            // El lunes que viene solo se enseña.
            if isPast { pickPast(label.day) } else if label.day < 7 { choose(label.day) }
        } label: {
            VStack(spacing: stage.pt(9)) {
                Text("\(day?.number ?? 0)")
                    .font(.app(number, theme.clockWeight, width: 92, contextual: false))
                    .tracking(-0.035 * number)
                    .fixedSize()
                    .offset(y: AppFont.baselineShift(number, theme.clockWeight, width: 92, lineHeight: 0.76))
                    .frame(height: number * 0.76)
                TallText(day?.short ?? "", size: stage.font(22), weight: 570)
            }
            .foregroundStyle(color)
            .frame(width: rect.width, height: rect.height)
            .contentShape(Rectangle())
            .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .padPlace(rect)
        .accessibilityLabel(day.map(dayName) ?? "")
        .accessibilityAddTraits(chosen == label.day ? [.isHeader, .isSelected] : .isHeader)
    }

    private func dayName(_ day: WeekDay) -> String {
        var parts = ["\(day.long) \(day.number)"]
        if day.isToday { parts.append("hoy") }
        if !day.isKnown && day.items.isEmpty { parts.append("sin leer") }
        else if day.items.isEmpty { parts.append("libre") }
        return parts.joined(separator: ", ")
    }

    // MARK: Lo que vence

    @ViewBuilder private func dueView(_ due: TallWeekLayout.Due) -> some View {
        if board.days.indices.contains(due.day), let first = board.days[due.day].dues.first {
            let dues = board.days[due.day].dues
            let size = stage.font(20), dot = stage.pt(16), gap = stage.pt(9)
            let room = stage.pt(due.width) - dot - gap
            let label = WeekLayout.dueLabel(first, more: dues.count - 1) {
                TextFit.width($0, font: AppFont.ctFont(size, 600), tracking: -0.012 * size) <= room
            }
            let height = stage.touch(44)
            Button {
                hand.past = nil
                hand.pick = .due(due.day)
                model.persona.look(at: CGPoint(x: stage.x(due.x + 60), y: stage.y(due.y)), for: 1.6)
            } label: {
                HStack(spacing: gap) {
                    Circle().fill(theme.paint(first.tone).middle).frame(width: dot, height: dot)
                    TallText(label, size: size, weight: 600, tracking: -0.012, lineHeight: 26.0 / 20)
                }
                .foregroundStyle(theme.eye)
                .frame(height: height)
                .contentShape(Rectangle())
                .modifier(WatchedFocus())
            }
            .buttonStyle(.plain)
            .offset(x: stage.x(due.x), y: stage.y(due.y) - height / 2)
            .accessibilityLabel(dues.map(\.phrase).joined(separator: " "))
            .accessibilityAction(named: "Empezar") { model.perform(.start(first.id)) }
        }
    }

    // MARK: Arriba a la derecha

    private func corner(_ layout: TallWeekLayout) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            if board.isProposing {
                card(place(layout.card))
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.45, anchor: .topTrailing).combined(with: .opacity))
            } else if let button = topButton {
                planButton(button, rect: place(layout.button))
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .topTrailing).combined(with: .opacity))
            }
            if let text = noticeText {
                // Sin el botón arriba, el aviso ocupa su sitio.
                notice(text, rect: place(layout.notice))
                    .transition(.opacity)
            }
        }
        .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
        .animation(isRendering ? nil : .stage(0.3), value: board.isProposing)
        .tallPiece(1)
    }

    private func planButton(_ button: WeekButton, rect: CGRect) -> some View {
        let isPlan = button.action == .plan
        let size = stage.font(isPlan ? 23 : 22)
        return Button { perform(button.action) } label: {
            HStack(spacing: 0) {
                if isPlan && !button.tones.isEmpty {
                    HStack(spacing: stage.pt(4)) {
                        ForEach(Array(button.tones.prefix(3).enumerated()), id: \.offset) { _, tone in
                            let paint = theme.paint(tone)
                            RoundedRectangle(cornerRadius: stage.pt(9), style: .circular)
                                .fill(LinearGradient(colors: [paint.middle, paint.bottom], startPoint: .top, endPoint: .bottom))
                                .frame(width: stage.pt(14), height: stage.pt(26))
                        }
                    }
                    .padding(.trailing, stage.pt(12))
                    .accessibilityHidden(true)
                }
                TallText(button.title, size: size, weight: 620, tracking: -0.01, lineHeight: 1.3)
            }
            .foregroundStyle(isPlan ? theme.ink : theme.over)
            .frame(width: rect.width, height: rect.height)
            .background {
                ZStack {
                    if isPlan { DropShadow(color: theme.shadowTone, radius: rect.height / 2) }
                    Capsule(style: .circular).fill(isPlan ? theme.paper : TallColors(theme).veil)
                }
            }
            .contentShape(Capsule(style: .circular))
            .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .padPlace(rect)
    }

    private func card(_ rect: CGRect) -> some View {
        let text = base.text == board.line ? board.shortLine ?? "" : base.text ?? ""
        let radius = stage.pt(theme.isLight ? 48 : 36)
        let quiet = theme.isLight ? Color(.sRGB, red: 0.91, green: 0.933, blue: 0.984) : Color(.sRGB, red: 0.914, green: 0.878, blue: 0.816)
        let big = stage.font(42), width = rect.width - stage.pt(56)
        let isBig = TextFit.width(text, font: AppFont.ctFont(big, theme.titleWeight), tracking: -0.026 * big) <= width

        return ZStack(alignment: .topLeading) {
            DropShadow(color: theme.shadowTone, radius: radius)
            RoundedRectangle(cornerRadius: radius, style: .circular).fill(theme.paper)
            Group {
                if isBig {
                    TallText(text, size: big, weight: theme.titleWeight, tracking: -0.026, lineHeight: 48.0 / 42)
                        .offset(x: stage.pt(28), y: stage.pt(14))
                } else {
                    let fit = TextFit.fit(text, size: stage.font(25), min: stage.font(17), weight: theme.titleWeight, width: width,
                                          height: stage.pt(60), tracking: -0.02, lineHeight: 1.12)
                    FittedText(fit: fit, weight: theme.titleWeight, tracking: -0.02, lineHeight: 1.12)
                        .frame(width: width, height: stage.pt(60), alignment: .leading)
                        .offset(x: stage.pt(28), y: stage.pt(10))
                }
            }
            .foregroundStyle(theme.ink)
            cardButton("Quitar", size: 23, width: 150, fill: quiet, ink: theme.ink, action: .discard)
                .offset(x: stage.pt(12), y: rect.height - stage.pt(74))
            cardButton("Reservar", size: 25, width: 256, fill: theme.button, ink: theme.buttonInk, action: .reserve)
                .offset(x: rect.width - stage.pt(268), y: rect.height - stage.pt(74))
        }
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .padPlace(rect)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Propuesta: \(text)")
    }

    private func cardButton(_ title: String, size: CGFloat, width: CGFloat, fill: Color, ink: Color, action: WeekAction) -> some View {
        let w = stage.pt(width), h = stage.touch(62)
        return Button { perform(action) } label: {
            TallText(title, size: stage.font(size), weight: 620, tracking: -0.01, lineHeight: 1.3)
                .foregroundStyle(ink)
                .frame(width: w, height: h)
                .background(fill, in: Capsule(style: .circular))
                .contentShape(Capsule(style: .circular))
                .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
    }

    private func notice(_ text: String, rect: CGRect) -> some View {
        let fit = TextFit.fit(text, size: stage.font(18), min: 17, lines: 3, extraLines: 4, weight: 600, width: rect.width - stage.pt(25),
                              tracking: -0.012, lineHeight: 22.0 / 18)
        let hasButtons = base.buttons.contains { $0.action != .plan && $0.action != .removeAll }
        return Button {
            guard hasButtons else { return }
            hand.pick = nil
            hand.past = nil
            hand.isNoticeOpen.toggle()
        } label: {
            ZStack(alignment: .topLeading) {
                Circle().fill(theme.paint(.pink).middle).frame(width: stage.pt(16), height: stage.pt(16)).offset(y: stage.pt(3))
                TallText(lines: fit.lines, size: fit.size, weight: 600, tracking: -0.012, lineHeight: 22.0 / 18)
                    .offset(x: stage.pt(25))
            }
            .foregroundStyle(theme.over)
            .frame(width: rect.width, height: rect.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .padPlace(rect)
        .accessibilityLabel(text)
        .accessibilityAddTraits(hasButtons ? .isButton : .isStaticText)
    }

    // MARK: La lámina de abajo

    /// La frase de lo pulsado, justo encima de la barra, con lo que se puede hacer.
    private func sheetView(_ sheet: (text: String, buttons: [WeekButton])) -> some View {
        let colors = TallColors(theme)
        let width = stage.size.width - 2 * TallStage.margin
        let size = stage.font(20), height = stage.pt(64), buttonHeight = stage.touch(48)
        let buttons = sheet.buttons.reduce(0) { $0 + TextFit.width($1.title, font: AppFont.ctFont(size, 620)) + 44 + 8 }
        let room = width - 52 - buttons
        // Si la frase no cabe junto a sus botones, los botones pasan debajo.
        let isStacked = !sheet.buttons.isEmpty && TextFit.width(sheet.text, font: AppFont.ctFont(size, 560)) > 1.7 * room
        let fit = TextFit.fit(sheet.text, size: size, min: 17, lines: 2, extraLines: 4, weight: 560, width: isStacked ? width - 52 : max(room, 100),
                              lineHeight: 1.2)
        let textHeight = CGFloat(fit.lines.count) * fit.size * 1.2
        let total = isStacked ? textHeight + buttonHeight + 28 : max(height, textHeight + 20)
        let row = HStack(spacing: 8) {
            ForEach(sheet.buttons) { button in
                Button { perform(button.action) } label: {
                    Text(button.title)
                        .font(.app(size, 620))
                        .foregroundStyle(button.isPrimary ? theme.ink : theme.eye)
                        .lineLimit(1)
                        .padding(.horizontal, 22)
                        .frame(height: buttonHeight)
                        .background(button.isPrimary ? theme.paper : colors.fill2, in: Capsule(style: .circular))
                        .contentShape(Capsule(style: .circular))
                        .modifier(WatchedFocus())
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
        }
        let text = FittedText(fit: fit, weight: 560, lineHeight: 1.2).accessibilityElement(children: .ignore).accessibilityLabel(sheet.text)

        return Group {
            if isStacked {
                VStack(alignment: .leading, spacing: 8) {
                    text
                    HStack { Spacer(); row }
                }
                .padding(.horizontal, 26)
            } else {
                HStack(spacing: 8) {
                    text.frame(maxWidth: .infinity, alignment: .leading)
                    row
                }
                .padding(.leading, 26)
                .padding(.trailing, sheet.buttons.isEmpty ? 26 : 8)
            }
        }
        .foregroundStyle(theme.eye)
        .frame(width: width, height: total)
        .background {
            ZStack {
                DropShadow(color: .black.opacity(0.6), radius: min(total / 2, 32))
                RoundedRectangle(cornerRadius: min(total / 2, 32), style: .circular).fill(colors.fill)
            }
        }
        .offset(x: TallStage.margin, y: stage.floor - total)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 12)))
        .accessibilityAction(.escape) { clear() }
    }

    // MARK: - Las piezas

    private func pill(_ title: String, size: CGFloat, rect: CGRect, fill: Color, ink: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            TallText(title, size: stage.font(size), weight: 620, tracking: -0.01, lineHeight: 1.3)
                .foregroundStyle(ink)
                .frame(width: rect.width, height: rect.height)
                .background(fill, in: Capsule(style: .circular))
                .contentShape(Capsule(style: .circular))
                .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .padPlace(rect)
    }

    private func spoken(_ cap: TallWeekLayout.Cap) -> String {
        if let item = cap.item {
            var phrase = item.phrase
            if item.kind == .proposed { phrase = "Propuesta: \(phrase)" }
            if item.kind == .reserved { phrase = "Reservado: \(phrase)" }
            if item.clashes { phrase += " Se pisa con otra cosa." }
            return phrase
        }
        guard cap.fill == .past, cap.day < 7, board.days.indices.contains(cap.day) else { return cap.text }
        let day = board.days[cap.day]
        return "\(day.long) \(day.number): \(cap.text)"
    }

    private func actions(_ cap: TallWeekLayout.Cap) -> [(String, () -> Void)] {
        guard let item = cap.item, let reference = item.reference else { return [] }
        if item.kind == .reserved, !item.isPast { return [("Quitar la reserva", { perform(.remove(reference)) })] }
        if item.kind == .asked { return [("Responder", { perform(.reply(reference, nil)) })] }
        return []
    }

    private func transition(_ cap: TallWeekLayout.Cap, proposals: [String]) -> AnyTransition {
        if reduceMotion { return .opacity }
        if cap.item?.kind == .proposed {
            // Caen a su hueco desde arriba, de una en una.
            let order = proposals.firstIndex(of: cap.id) ?? 0
            let fall = AnyTransition.offset(y: -(place(cap.rect).maxY + 30))
                .animation(.timingCurve(0.34, 1.2, 0.5, 1, duration: 0.45).delay(0.1 + Double(order) * 0.06))
            return .asymmetric(insertion: fall.combined(with: .opacity), removal: .offset(y: -46).combined(with: .opacity))
        }
        return .scale(scale: 0.9).combined(with: .opacity)
    }

    // MARK: - Lo que se hace

    private func clear() {
        hand.clear()
        model.persona.content(false)
    }

    private func choose(_ day: Int) {
        guard board.days.indices.contains(day) else { return }
        clear()
        // Otro toque lo deja como estaba.
        model.weekDay = day == today || chosen == day ? nil : board.days[day].date
    }

    private func pickPast(_ day: Int) {
        let was = hand.past
        clear()
        hand.past = was == day ? nil : day
    }

    private func tap(_ cap: TallWeekLayout.Cap, at point: CGPoint) {
        if let item = cap.item { tap(item, at: point) }
        else if cap.fill == .past, cap.day < today { pickPast(cap.day) }
    }

    private func tap(_ item: WeekItem, at point: CGPoint) {
        model.persona.look(at: point, for: 1.6)
        hand.past = nil
        hand.isNoticeOpen = false
        if let choice = model.weekAsk(for: item) {
            hand.ask = choice
            hand.pick = .asking(item.id, later: false)
        } else {
            hand.ask = nil
            hand.pick = .item(item.id)
        }
    }

    private func perform(_ action: WeekAction) {
        if action == .reserve { model.persona.smile(for: 1.2) }
        model.perform(action)
        clear()
    }

    /// Cuando han caído las propuestas a su hueco.
    private func smileWhenLanded() {
        let count = board.days.flatMap(\.items).filter { $0.kind == .proposed }.count
        Task {
            try? await Task.sleep(for: .milliseconds(560 + count * 60))
            if board.isProposing && model.screen == .week { model.persona.smile(for: 0.9) }
        }
    }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}

/// Lo que cambia de sitio se mueve; con «Reducir movimiento», se funde.
private struct Arrangement: ViewModifier {
    var key: String
    var board: WeekBoard
    var isStill: Bool
    var reduce: Bool

    func body(content: Content) -> some View {
        if reduce {
            content.id(key).transition(.opacity).animation(isStill ? nil : .easeOut(duration: 0.3), value: key)
        } else {
            content
                .animation(isStill ? nil : .stage(0.32), value: key)
                // Al pasar la medianoche, todo baja despacio.
                .animation(isStill ? nil : .stage(0.6), value: board.days.first(where: \.isToday)?.date)
                .animation(isStill ? nil : .stage(0.36), value: board)
        }
    }
}

/// Bob-0 mira de vez en cuando, con interés, a quien pregunta.
private struct TallMark: ViewModifier {
    var interest: Bool

    func body(content: Content) -> some View {
        content.transformAnchorPreference(key: PersonaPlacementKey.self, value: .bounds) {
            if interest { $0.interest.append($1) }
        }
    }
}

/// Una cápsula: de una cosa, de un día pasado o una nota.
private struct TallWeekCap: View {
    var cap: TallWeekLayout.Cap
    var stage: TallStage
    var spoken: String
    var actions: [(String, () -> Void)]
    var tap: () -> Void
    @Environment(\.theme) private var theme

    private var isLoose: Bool { cap.item?.kind == .proposed }

    var body: some View {
        let size = CGSize(width: cap.rect.width * stage.k, height: cap.rect.height * stage.k)
        Button(action: tap) {
            ZStack {
                fill(size)
                label(size)
                    .foregroundStyle(ink)
                    // La que va encima tapa un trozo: el texto se centra en lo que queda.
                    .padding(.trailing, stage.pt(cap.covered))
                    .frame(width: size.width, height: size.height)
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Capsule(style: .circular))
            .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .rotationEffect(.degrees(cap.angle))
        .accessibilityLabel(spoken)
        .accessibilityActions {
            ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                Button(action.0, action: action.1)
            }
        }
    }

    private var ink: Color {
        if isLoose { return theme.eye }
        switch cap.fill {
        case .past: return theme.over2
        case .allDay: return theme.eye
        case .tone: return theme.paint(cap.item?.tone ?? .cream).ink
        }
    }

    @ViewBuilder private func fill(_ size: CGSize) -> some View {
        switch cap.fill {
        case .past: Capsule(style: .circular).fill(theme.veil)
        case .allDay: Capsule(style: .circular).fill(TallColors(theme).fill)
        case .tone:
            let paint = theme.paint(cap.item?.tone ?? .cream)
            ZStack {
                // Propuesta: rayas y el 15 % del tono. Al reservarla, el color sube desde abajo.
                Capsule(style: .circular).fill(theme.body.mix(with: paint.middle, by: theme.isLight ? 0.18 : 0.15, in: .device))
                    .overlay(Capsule(style: .circular).strokeBorder(paint.middle, style: StrokeStyle(lineWidth: stage.pt(3), dash: [stage.pt(9), stage.pt(7)])))
                    .opacity(isLoose ? 1 : 0)
                ZStack {
                    DropShadow(color: .black.opacity(0.6), radius: size.height / 2)
                    PaintFill(paint: paint, shape: Capsule(style: .circular)).clipShape(Capsule(style: .circular))
                }
                .mask { Rectangle().padding(-60).offset(y: isLoose ? size.height + 130 : 0) }
            }
        }
    }

    @ViewBuilder private func label(_ size: CGSize) -> some View {
        let room = size.width - stage.pt(cap.covered) - min(16, size.width * 0.06)
        switch cap.look {
        case .stack(let time, let name):
            VStack(spacing: 0) {
                if let clock {
                    digits(clock, shrunk(clock, stage.font(time), theme.titleWeight, -0.04, room))
                }
                word(cap.text, stage.font(name), 560, room, lineHeight: 1.1)
            }
        case .line(let time, let name):
            let big = stage.font(time)
            let taken = clock.map { TextFit.width($0, font: AppFont.ctFont(big, theme.titleWeight), tracking: -0.04 * big) + stage.pt(9) } ?? 0
            HStack(alignment: .firstTextBaseline, spacing: stage.pt(9)) {
                if let clock { digits(clock, big) }
                word(cap.text, stage.font(name), 560, room - taken, lineHeight: 1)
            }
        case .text(let base):
            let full = stage.font(base)
            // Si no cabe en un renglón y hay alto, dos.
            if TextFit.width(cap.text, font: AppFont.ctFont(full, 560), tracking: -0.012 * full) > room, size.height >= 2 * full * 1.1 + 4 {
                // En dos renglones la letra baja a 21, como en el dibujo.
                let fit = TextFit.fit(cap.text, size: min(full, stage.font(21)), min: 17, lines: 2, extraLines: 2, weight: 560, width: room, height: size.height - 4,
                                      tracking: -0.012, lineHeight: 1.1)
                VStack(spacing: 0) {
                    ForEach(Array(fit.lines.prefix(2).enumerated()), id: \.offset) { index, line in
                        word(index == 1 && fit.lines.count > 2 ? line + "…" : line, fit.size, 560, room, lineHeight: 1.1)
                    }
                }
            } else {
                word(cap.text, full, 560, room, lineHeight: 1.1)
            }
        }
    }

    /// En CSS el espaciado de la última cifra también cuenta: centrada, la hora queda un poco a la derecha.
    private func digits(_ clock: String, _ size: CGFloat) -> some View {
        TallText(clock, size: size, weight: theme.titleWeight, tracking: -0.04).padding(.trailing, -0.04 * size)
    }

    /// La hora de la cosa. Lo que viene del día de antes dice hasta cuándo.
    private var clock: String? {
        guard let item = cap.item, !item.isAllDay, item.kind != .asked else { return nil }
        return item.from == 0 ? "hasta \(WeekLayout.clock(item.to))" : WeekLayout.clock(item.from)
    }

    private func shrunk(_ text: String, _ size: CGFloat, _ weight: Double, _ tracking: CGFloat, _ room: CGFloat) -> CGFloat {
        let width = TextFit.width(text, font: AppFont.ctFont(size, weight), tracking: tracking * size)
        return width <= room || width <= 0 ? size : max(17, size * room / width)
    }

    /// Un nombre: encoge hasta 17 y, si aún no cabe, se corta.
    private func word(_ text: String, _ size: CGFloat, _ weight: Double, _ room: CGFloat, lineHeight: CGFloat) -> some View {
        let fitted = shrunk(text, size, weight, -0.012, room)
        var shown = text
        while shown.count > 2, TextFit.width(shown == text ? shown : shown + "…", font: AppFont.ctFont(fitted, weight), tracking: -0.012 * fitted) > room {
            shown = String(shown.dropLast()).trimmingCharacters(in: .whitespaces)
        }
        return TallText(shown == text ? text : shown + "…", size: fitted, weight: weight, tracking: -0.012, lineHeight: lineHeight)
    }
}
