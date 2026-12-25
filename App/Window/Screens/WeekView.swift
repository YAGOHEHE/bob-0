import NimbusCore
import SwiftUI

// Semana: siete columnas de cápsulas y, abajo, el personaje hecho barra. Las medidas, en `WeekLayout`.

/// Solo para `--render`: la pantalla ya con algo pulsado o señalado.
struct WeekPreset: Equatable {
    var day: Int?
    var pick: WeekPick?
    var hover: String?
    var ask: WeekAsk?
}

extension EnvironmentValues {
    @Entry var weekPreset = WeekPreset()
}

struct WeekView: View {
    var model: WindowModel
    @State private var chosenDays: WeekDays?
    @State private var ownPick: WeekPick?
    @State private var ownAsk: WeekAsk?
    /// En el iPad lo pulsado se comparte con la talla vertical, para que aguante el giro.
    @Environment(\.sharedWeekHand) private var hand
    /// Señalando «No, a las 16:00» se ve cómo quedaría.
    @State private var isShowingLater = false
    @State private var hovered: String?
    @FocusState private var isAsking: Bool
    @State private var isComposing = false
    /// Con el teclado en «No, a las 16:00» también se ve.
    @FocusState private var focusedButton: String?
    @Environment(\.theme) private var theme
    @Environment(\.piecePhase) private var phase
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.weekPreset) private var preset
    /// En el iPad apaisado, la barra de Semana va en la fila de las cuatro palabras.
    @Environment(\.padBarSlot) private var barSlot

    private var chosenPick: WeekPick? {
        get { hand == nil ? ownPick : hand?.pick }
        nonmutating set { if let hand { hand.pick = newValue } else { ownPick = newValue } }
    }
    private var asked: WeekAsk? {
        get { hand == nil ? ownAsk : hand?.ask }
        nonmutating set { if let hand { hand.ask = newValue } else { ownAsk = newValue } }
    }

    private var board: WeekBoard { model.week }
    private var today: Int { board.days.firstIndex(where: \.isToday) ?? 0 }
    private var days: WeekDays {
        var days = chosenDays ?? WeekDays(today: today)
        // Manda la fecha, no el sitio en la semana: otra pantalla puede pedir un día.
        if let date = model.weekDay, let index = board.days.firstIndex(where: { model.calendar.isDate($0.date, inSameDayAs: date) }) {
            days.choose(index, today: today)
        }
        if let day = preset.day { days.choose(day, today: today) }
        return days
    }
    /// Lo pulsado, mientras siga existiendo.
    private var pick: WeekPick? {
        WeekBar.valid(chosenPick ?? preset.pick, in: board)
    }
    private var ask: WeekAsk? { asked ?? preset.ask }
    private var later: Bool { if case .asking(_, let later) = pick { later || isShowingLater } else { false } }

    private var preview: WeekPreview? {
        guard case .asking(let id, _) = pick, let ask, board.days.indices.contains(today) else { return nil }
        if later { return WeekPreview(itemID: id, from: nil) }
        let parts = model.calendar.dateComponents([.hour, .minute], from: ask.proposed)
        return WeekPreview(itemID: id, from: (parts.hour ?? 0) * 60 + (parts.minute ?? 0))
    }

    private func time(_ date: Date) -> String {
        let parts = model.calendar.dateComponents([.hour, .minute], from: date)
        return WeekLayout.clock((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
    }

    var body: some View {
        GeometryReader { proxy in
            content(WeekLayout(width: proxy.size.width, height: proxy.size.height, gap: theme.gap, days: board.days, selection: days, preview: preview, barSlot: barSlot),
                    proxy.size)
        }
        .onChange(of: focusedButton) { _, id in
            if case .asking = pick { isShowingLater = id?.hasPrefix("No,") == true }
        }
        // A medianoche, o al despertar otro día: vuelve a mandar hoy.
        .onChange(of: board.days.first(where: \.isToday)?.date) { old, _ in
            guard old != nil else { return }
            clear()
            chosenDays = nil
            model.weekDay = nil
        }
        .onChange(of: board.isProposing) { _, proposing in
            clear()
            guard proposing else { return }
            showProposal()
            smileWhenLanded()
        }
        .onChange(of: model.sending) { clear() }
        .onChange(of: phase) { _, phase in if phase == .leaving { model.persona.content(false) } }
    }

    private func content(_ layout: WeekLayout, _ size: CGSize) -> some View {
        let bar = WeekBar.make(board, pick: pick, sending: model.sending, secondsLeft: model.outbox.secondsLeft, ask: ask, isSmall: layout.size == .small, time: time)
        let nextID = nextCapsule(layout)

        return ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { clear() }
                .accessibilityHidden(true)

            if layout.size == .small { strip(layout).accessibilitySortPriority(30) }

            ForEach(layout.columns) { column in
                // En Pequeña, al cambiar de día entra otra columna.
                DayColumn(view: self, layout: layout, column: column, nextID: nextID)
                    .piece(column.id / 2)
                    .transition(reduceMotion ? .fade : .asymmetric(insertion: .offset(x: 34).combined(with: .opacity), removal: .opacity))
                    .place(column.frame)
                    .accessibilitySortPriority(20 - Double(column.id))
            }

            if let rect = layout.resolve, let item = layout.resolveItem {
                Button { tap(item, at: CGPoint(x: rect.midX, y: rect.midY)) } label: {
                    let size: CGFloat = layout.pad.map { max(17, 21 * $0) } ?? (layout.size == .medium ? 15 : 16)
                    Text("Resolver")
                        .font(.app(size, 620))
                        .foregroundStyle(theme.ink)
                        .offset(y: AppFont.baselineShift(size, 620))
                        .frame(width: rect.width, height: rect.height)
                        .background { ZStack { DropShadow(color: theme.shadowTone, radius: rect.height / 2); Capsule(style: .circular).fill(theme.paper) } }
                        .focusShape(Capsule(style: .circular))
                        .modifier(WatchedFocus())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Resolver: \(item.phrase)")
                .piece(2)
                .place(rect)
                .zIndex(2)
                .accessibilitySortPriority(5)
            }

            bottom(layout, bar).accessibilitySortPriority(1)
        }
        .accessibilityElement(children: .contain)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(isRendering || reduceMotion ? nil : .stage(0.38), value: days)
        .animation(isRendering || reduceMotion ? nil : .stage(0.38), value: board)
        .animation(isRendering || reduceMotion ? nil : .stage(0.3), value: preview)
        // Solo mientras hay algo pulsado: si no, Esc es de la ventana.
        .background {
            if pick != nil {
                Button("Cerrar") { clear() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
            }
        }
        .onKeyPress(.leftArrow) { move(-1) }
        .onKeyPress(.rightArrow) { move(1) }
        .onChange(of: spoken(bar)) { _, text in
            if let text { AccessibilityNotification.Announcement(text).post() }
        }
    }

    /// Lo que se dice en voz alta al cambiar. La cuenta atrás no: sonaría cada segundo.
    private func spoken(_ bar: WeekBar) -> String? {
        if case .holding = model.sending { return board.line }
        return bar.text
    }

    // MARK: Lo que se hace

    fileprivate func clear() {
        chosenPick = nil
        asked = nil
        isShowingLater = false
        // El botón señalado puede desaparecer sin que el puntero salga de él.
        model.persona.content(false)
    }

    fileprivate func choose(_ day: Int, look point: CGPoint? = nil) {
        var next = days
        next.choose(day, today: today)
        guard next != days else { return }
        clear()
        chosenDays = next
        model.weekDay = board.days[day].date
        if let point { model.persona.look(at: point, for: 1.2) }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        let day = days.chosen + step
        guard model.weekQuestion.isEmpty, board.days.indices.contains(day) else { return .ignored }
        choose(day)
        return .handled
    }

    private func showProposal() {
        let proposed = board.days.indices.filter { board.days[$0].items.contains { $0.kind == .proposed } }
        guard let first = proposed.first, !proposed.contains(days.chosen) else { return }
        choose(first)
    }

    /// Cuando han caído las propuestas a su hueco.
    private func smileWhenLanded() {
        let count = board.days.flatMap(\.items).filter { $0.kind == .proposed }.count
        Task {
            try? await Task.sleep(for: .milliseconds(620 + count * 150))
            if board.isProposing && model.screen == .week { model.persona.smile(for: 0.9) }
        }
    }

    fileprivate func tap(_ item: WeekItem, at point: CGPoint) {
        model.persona.look(at: point, for: 1.6)
        if let choice = model.weekAsk(for: item) {
            asked = choice
            isShowingLater = false
            chosenPick = .asking(item.id, later: false)
            // «Resolver» acaba de desaparecer: el teclado sigue en la respuesta.
            Task { if case .asking = chosenPick { focusedButton = "Sí" } }
        } else {
            asked = nil
            chosenPick = .item(item.id)
        }
    }

    fileprivate func pickDue(_ day: Int, at point: CGPoint) {
        model.persona.look(at: point, for: 1.6)
        chosenPick = .due(day)
    }

    fileprivate func pickMore(_ ids: [String]) { chosenPick = .more(ids) }

    private func perform(_ action: WeekAction) {
        model.perform(action)
        clear()
    }

    /// La pulsada enseña hasta qué hora va. La que se está preguntando, no.
    fileprivate var pickedID: String? { if case .item(let id) = pick { id } else { nil } }
    fileprivate var pointedID: String? { hovered ?? preset.hover }
    fileprivate func point(_ id: String, _ inside: Bool) {
        if inside { hovered = id } else if hovered == id { hovered = nil }
    }
    fileprivate var sharedModel: WindowModel { model }

    /// Lo siguiente de hoy: a eso mira.
    private func nextCapsule(_ layout: WeekLayout) -> String? {
        layout.columns.first { $0.day.isToday }?.capsules.first { !$0.item.isPast && !$0.item.isAllDay }?.id
    }

    // MARK: La tira de Pequeña

    private func strip(_ layout: WeekLayout) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            ForEach(Array(zip(board.days.indices, layout.letters)), id: \.0) { index, rect in
                let day = board.days[index]
                let isChosen = index == days.chosen
                let proposed = day.items.first { $0.kind == .proposed }
                let letter = ["L", "M", "X", "J", "V", "S", "D"][index]
                Button { choose(index, look: CGPoint(x: rect.midX, y: rect.midY)) } label: {
                    Text(letter)
                        .font(.app(17, 600))
                        .foregroundStyle(isChosen ? (theme.isLight ? theme.paper : theme.ink) : theme.over2)
                        .offset(y: AppFont.baselineShift(17, 600))
                        .frame(width: 42, height: 42)
                        .background(isChosen ? (theme.isLight ? theme.ink : theme.paper) : .clear, in: Circle())
                        .overlay(alignment: .bottom) {
                            if let proposed {
                                let paint = theme.paint(proposed.tone)
                                Capsule(style: .circular).fill(paint.middle.opacity(0.3))
                                    .overlay(Capsule(style: .circular).strokeBorder(theme.isLight ? paint.bottom : paint.middle, style: StrokeStyle(lineWidth: 2, dash: [4, 2.5])))
                                    .frame(width: 18, height: 11)
                                    .offset(y: 12)
                            } else if let due = day.dues.first {
                                Circle().fill(dot(due.tone)).frame(width: 9, height: 9).offset(y: 11)
                            }
                        }
                        .contentShape(Circle())
                        .focusShape(Circle())
                        .modifier(WatchedFocus())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(dayLabel(day))
                .accessibilityAddTraits(isChosen ? .isSelected : [])
                .place(rect)
            }
        }
        .piece(0)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Elegir día")
    }

    fileprivate func dayLabel(_ day: WeekDay) -> String {
        var parts = ["\(day.long) \(day.number)"]
        if day.isToday { parts.append("hoy") }
        if !day.isKnown && day.items.isEmpty { parts.append("sin leer") }
        parts += day.dues.map(\.short)
        return parts.joined(separator: ", ")
    }

    /// El color de una cuenta: en Claro, un poco más hondo para que se vea.
    fileprivate func dot(_ tone: Tone) -> Color {
        let paint = theme.paint(tone)
        return theme.isLight ? paint.bottom.mix(with: paint.ink, by: 0.14) : paint.middle
    }

    // MARK: La barra

    private struct Placed: Identifiable {
        var button: WeekButton
        var rect: CGRect
        var id: String { button.id }
    }

    private func buttonFont(_ layout: WeekLayout) -> CGFloat { barSlot != nil ? 22 : layout.size == .small ? 16 : layout.size == .large ? 20 : 18 }

    private func dotsWidth(_ count: Int, _ layout: WeekLayout) -> CGFloat {
        CGFloat(min(count, 5)) * (layout.size == .large ? 18 : 16) - 4
    }

    private func place(_ buttons: [WeekButton], _ layout: WeekLayout) -> [Placed] {
        let bar = layout.bar
        if layout.size == .small {
            // En columna, a la izquierda del día; lo principal arriba.
            var bottom = bar.minY - 12
            return buttons.map { button in
                let height: CGFloat = !button.tones.isEmpty ? (layout.isLow ? 76 : 88) : button.title == "Quitar reservas" ? 60 : layout.isLow ? 44 : 50
                let rect = CGRect(x: bar.minX, y: bottom - height, width: layout.buttonSide, height: height)
                bottom = rect.minY - 8
                return Placed(button: button, rect: rect)
            }
        }
        let size = buttonFont(layout)
        let widths = buttons.map { button -> CGFloat in
            // En el iPad apaisado, «Planificar» mide lo del dibujo, y «Quitar reservas», lo mismo: lo de al lado no se mueve.
            if barSlot != nil && (!button.tones.isEmpty || button.action == .removeAll) { return 212 }
            var width = TextFit.width(button.title, font: AppFont.ctFont(size, 620), tracking: -0.012 * size) + (layout.size == .large ? 64 : 52)
            if !button.tones.isEmpty { width += dotsWidth(button.tones.count, layout) + 14 }
            return max(width.rounded(.up), button.isPrimary ? 88 : 0)
        }
        var x = bar.maxX - widths.reduce(0, +) - CGFloat(max(buttons.count - 1, 0)) * 10
        if barSlot != nil && leads(buttons) { x = bar.minX }
        return zip(buttons, widths).map { button, width in
            defer { x += width + 10 }
            return Placed(button: button, rect: CGRect(x: x, y: bar.minY, width: width, height: bar.height))
        }
    }

    /// En el iPad apaisado, sin nada que decir, los botones van primero: entre las cuatro palabras y «Pregúntame algo».
    private func leads(_ buttons: [WeekButton]) -> Bool {
        barSlot != nil && !buttons.isEmpty && buttons.allSatisfy { $0.action == .plan || $0.action == .removeAll }
            && WeekBar.make(board, pick: pick, sending: model.sending, secondsLeft: model.outbox.secondsLeft, ask: ask, isSmall: false, time: time).text == nil
    }

    private func bottom(_ layout: WeekLayout, _ bar: WeekBar) -> some View {
        let placed = place(bar.buttons, layout)
        let isLed = leads(bar.buttons)
        let start = isLed ? (placed.last?.rect.maxX ?? layout.bar.minX) + 16 : layout.bar.minX
        let end = layout.size == .small || isLed ? layout.bar.maxX : placed.first.map { $0.rect.minX - layout.junction } ?? layout.bar.maxX
        let voice = CGRect(x: start, y: layout.bar.minY, width: max(end - start, 0), height: layout.bar.height)
        return ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            // La cápsula la pinta el personaje, debajo.
            Color.clear
                .frame(width: voice.width, height: voice.height)
                .personaSlot(.pill)
                .position(x: voice.midX, y: voice.midY)
                .allowsHitTesting(false)
            field(layout, bar, voice)
                .place(voice)
                .modifier(Lit())
            ForEach(Array(placed.enumerated()), id: \.element.id) { index, entry in
                button(entry, layout)
                    .place(entry.rect)
                    .piece(2)
                    .transition(reduceMotion ? .fade : .opacity.combined(with: .offset(y: 10)))
                    .accessibilitySortPriority(Double(-index))
            }
        }
        .animation(isRendering || reduceMotion ? nil : .stage(0.26), value: bar)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Barra")
    }

    private func field(_ layout: WeekLayout, _ bar: WeekBar, _ voice: CGRect) -> some View {
        let small = layout.size == .small
        let size: CGFloat = barSlot != nil ? 21 : small ? 16 : layout.size == .large ? 20 : 18
        let leading = voice.height * (small ? 1.98 : 2.06)
        let width = max(voice.width - leading - 13, 40)
        return ZStack(alignment: .leading) {
            Button { model.ask() } label: { Color.clear.contentShape(Capsule(style: .circular)).modifier(WatchedFocus()) }
                .buttonStyle(.plain)
                .focusShape(Capsule(style: .circular))
                .frame(width: voice.height * 1.9)
                .accessibilityLabel("Hablar con \(model.app.settings.spokenCharacterName)")

            if let text = bar.text {
                // En la barra baja, tres renglones a 1,2 rozarían los bordes.
                let tight = voice.height < 60
                let two = TextFit.fit(text, size: size, min: 14, lines: 2, extraLines: 2, weight: 560, width: width, height: voice.height - 8, lineHeight: 1.2)
                let fit = two.lines.last?.hasSuffix("…") == true
                    ? TextFit.fit(text, size: 14, min: 13, lines: 3, extraLines: 3, weight: 560, width: width, height: voice.height - 8, lineHeight: tight ? 1.12 : 1.2) : two
                FittedText(fit: fit, weight: 560, lineHeight: tight && fit.lines.count > 2 ? 1.12 : 1.2)
                    .foregroundStyle(theme.eye)
                    .frame(width: width, height: voice.height, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard !board.isProposing else { return }
                        clear()
                        // Con un aviso fijo en la barra no hay campo: se pregunta en grande.
                        guard board.line == nil else { return model.ask() }
                        Task { isAsking = true }
                    }
                    // Entero, aunque en la barra no quepa.
                    .accessibilityElement()
                    .accessibilityLabel(text)
                    .padding(.leading, leading)
            } else {
                HStack(spacing: 8) {
                    ZStack(alignment: .leading) {
                        if model.weekQuestion.isEmpty && !isComposing {
                            Text("Pregúntame algo").font(.app(small ? 17 : size)).foregroundStyle(theme.eye.opacity(0.78))
                                .lineLimit(1).allowsHitTesting(false).accessibilityHidden(true)
                        }
                        // Fuera de pantalla no se dibuja el campo de AppKit.
                        if !isRendering {
                            TextField("", text: Bindable(model).weekQuestion)
                                .textFieldStyle(.plain)
                                .font(.app(small ? 17 : size))
                                .foregroundStyle(theme.eye)
                                .tint(theme.eye)
                                .focused($isAsking)
                                .watchesComposing($isComposing, isFocused: isAsking, ink: theme.eye)
                                .onSubmit(submit)
                                // Con el campo vacío las flechas no tienen nada que mover: cambian de día.
                                .onKeyPress(.leftArrow) { move(-1) }
                                .onKeyPress(.rightArrow) { move(1) }
                                .accessibilityLabel("Pregúntame algo")
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { isAsking = true }
                    if !model.weekQuestion.isEmpty {
                        Button(action: submit) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .foregroundStyle(theme.body)
                                .frame(width: 42, height: 42)
                                .background(theme.eye, in: Circle())
                                .focusShape(Circle())
                                .modifier(WatchedFocus())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Preguntar")
                    }
                }
                .padding(.leading, leading)
                .padding(.trailing, 13)
            }
        }
        .frame(width: voice.width, height: voice.height, alignment: .leading)
        .overlay {
            if isAsking { Capsule(style: .circular).inset(by: -3.5).stroke(theme.focus, lineWidth: 3).allowsHitTesting(false) }
        }
    }

    private func submit() {
        let text = model.weekQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        model.weekQuestion = ""
        model.ask(text)
    }

    private func button(_ entry: Placed, _ layout: WeekLayout) -> some View {
        let button = entry.button
        let small = layout.size == .small
        let isAsked = if case .asking = pick { true } else { false }
        return Button { perform(button.action) } label: {
            let stack = small && !button.tones.isEmpty ? AnyLayout(VStackLayout(spacing: 9)) : AnyLayout(HStackLayout(spacing: 14))
            stack {
                if !button.tones.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(Array(button.tones.prefix(5).enumerated()), id: \.offset) { _, tone in
                            let paint = theme.paint(tone)
                            RoundedRectangle(cornerRadius: layout.size == .large ? 7 : 6, style: .circular)
                                .fill(LinearGradient(colors: [paint.middle, paint.bottom], startPoint: .top, endPoint: .bottom))
                                .frame(width: layout.size == .large ? 14 : 12, height: layout.size == .large ? 26 : 22)
                        }
                    }
                    .accessibilityHidden(true)
                }
                Text(button.title)
                    .font(.app(buttonFont(layout), 620))
                    .tracking(-0.012 * buttonFont(layout))
                    .multilineTextAlignment(.center)
                    .lineLimit(small ? 2 : 1)
                    .minimumScaleFactor(0.8)
                    .offset(y: AppFont.baselineShift(buttonFont(layout), 620))
            }
            .padding(.horizontal, 6)
        }
        .buttonStyle(WeekButtonStyle(isPrimary: button.isPrimary, radius: small && !button.tones.isEmpty ? 32 : entry.rect.height / 2))
        .makesPersonaSmile(button.action == .reserve || (isAsked && button.isPrimary))
        .onHover { inside in
            if isAsked, !button.isPrimary { isShowingLater = inside }
        }
        .focused($focusedButton, equals: button.id)
    }
}

// MARK: - Un día

private struct DayColumn: View {
    var view: WeekView
    var layout: WeekLayout
    var column: WeekColumn
    var nextID: String?
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    private var day: WeekDay { column.day }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)

            if column.isFine { fineBackdrop }

            header
                // En la estrecha ya lo dice el botón que la abre.
                .accessibilityHidden(column.isFine)
                .accessibilitySortPriority(10)

            ForEach(Array(column.capsules.enumerated()), id: \.element.id) { index, capsule in
                WeekCapsuleView(view: view, layout: layout, column: column, capsule: capsule, isNext: capsule.id == nextID)
                    .zIndex(capsule.clash == .over || view.pointedID == capsule.id ? 1 : 0)
                    .transition(transition(capsule))
                    .accessibilitySortPriority(9 - Double(index) / 100)
            }

            if let rect = column.more {
                Button { view.pickMore(column.hidden.map(\.id)) } label: {
                    Text(column.isFine ? "+\(column.hidden.count)" : "+\(column.hidden.count) más")
                        .font(.app(13, 660))
                        .foregroundStyle(theme.over)
                        .frame(width: rect.width, height: rect.height)
                        .background(theme.veil, in: Capsule(style: .circular))
                        .focusShape(Capsule(style: .circular))
                        .modifier(WatchedFocus())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(column.hidden.count == 1 ? "1 cosa más" : "\(column.hidden.count) cosas más")
                .accessibilitySortPriority(8)
                .place(rect)
            }

            if let note = column.note {
                // Con algo ya puesto, arriba y en pequeño.
                let isTop = !column.capsules.isEmpty
                Text(column.isFine ? note.replacingOccurrences(of: " ", with: "\n") : note)
                    .font(.app(column.isFine ? 13 : isTop ? 17 : layout.size == .small ? 34 : 26, 600))
                    .tracking(column.isFine || isTop ? 0 : -0.5)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(theme.over2)
                    .place(isTop ? CGRect(x: column.track.minX, y: column.track.minY, width: column.track.width, height: WeekLayout.unreadStrip) : column.track)
                    .allowsHitTesting(false)
                    .accessibilitySortPriority(7)
            }

            foot.accessibilitySortPriority(1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(view.dayLabel(day))
    }

    private func transition(_ capsule: WeekCapsule) -> AnyTransition {
        if reduceMotion { return .fade }
        if capsule.item.kind == .proposed {
            // Caen a su hueco desde arriba, un día detrás de otro.
            let fall = AnyTransition.offset(y: -(column.frame.minY + capsule.rect.maxY + 30))
                .animation(.timingCurve(0.34, 1.2, 0.5, 1, duration: 0.45).delay(0.2 + Double(column.id % 4) * 0.15))
            return .asymmetric(insertion: fall.combined(with: .opacity), removal: .offset(y: -46).combined(with: .opacity))
        }
        return .scale(scale: 0.9).combined(with: .opacity)
    }

    /// En una columna estrecha, todo el alto abre el día.
    private var fineBackdrop: some View {
        let height = layout.window.height - column.frame.minY - layout.bar.height - layout.margin - 4 + 6
        return Button { view.choose(column.id, look: CGPoint(x: column.frame.midX, y: column.frame.minY + 30)) } label: {
            RoundedRectangle(cornerRadius: 28, style: .circular)
                .fill(isHovering ? theme.veil : .clear)
                .contentShape(RoundedRectangle(cornerRadius: 28, style: .circular))
                .focusShape(RoundedRectangle(cornerRadius: 28, style: .circular))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("Abrir \(view.dayLabel(day))")
        .accessibilityValue(day.items.map { $0.isAllDay ? $0.short : "\(WeekLayout.clock($0.from)), \($0.short)" }.joined(separator: ". "))
        .place(CGRect(x: -6, y: -6, width: column.frame.width + 12, height: height))
        // Por encima de las cápsulas: en la columna estrecha no se pulsan una a una.
        .zIndex(3)
    }

    // MARK: El número

    /// La línea base que daría CSS a un renglón de alto `line`, contando desde su borde de arriba.
    private static func baseline(_ font: CTFont, line: CGFloat) -> CGFloat {
        (line + CTFontGetAscent(font) - CTFontGetDescent(font)) / 2
    }

    @ViewBuilder private var header: some View {
        let isSmall = layout.size == .small
        let number: CGFloat = isSmall || column.isChosen ? layout.numberSize : column.isFine ? 22 : layout.smallNumberSize
        let name: CGFloat = layout.pad.map { (column.isChosen ? 27 : 20) * $0 } ?? (isSmall ? (layout.isLow ? 22 : 24) : column.isFine ? 14 : layout.size == .large ? (column.isChosen ? 26 : 18) : column.isChosen ? 20 : 16)
        let numberFont = AppFont.ctFont(number, theme.clockWeight, width: 92)
        let nameFont = AppFont.ctFont(name, isSmall ? 600 : 560)
        let digits = tracked("\(day.number)", Font(numberFont), -0.035 * number)
            .foregroundStyle(day.isPast ? theme.over2 : theme.over)
        let label = Text(day.isToday ? "hoy" : isSmall ? day.long : day.short).font(Font(nameFont)).foregroundStyle(theme.over)
        let bottom = column.header.maxY

        Group {
            if isSmall {
                let labelTop = column.header.minY + 0.74 * number + (layout.isLow ? 14 : 18)
                ZStack(alignment: .topLeading) {
                    digits.fixedSize().offset(x: 2, y: column.header.minY + Self.baseline(numberFont, line: 0.74 * number) - CTFontGetAscent(numberFont))
                    label.fixedSize().offset(x: 2, y: labelTop + Self.baseline(nameFont, line: 0.8 * name) - CTFontGetAscent(nameFont))
                }
                .frame(width: layout.side, height: column.header.maxY, alignment: .topLeading)
                .allowsHitTesting(false)
                .accessibilityElement()
            } else if column.isFine {
                let labelBaseline = bottom - 0.74 * number - 9 - 0.8 * name + Self.baseline(nameFont, line: 0.8 * name)
                ZStack(alignment: .top) {
                    Color.clear
                    digits.fixedSize().offset(y: bottom - 0.74 * number + Self.baseline(numberFont, line: 0.74 * number) - CTFontGetAscent(numberFont))
                    label.fixedSize().offset(y: labelBaseline - CTFontGetAscent(nameFont))
                }
                .frame(width: column.frame.width, height: bottom)
                .allowsHitTesting(false)
                .accessibilityElement()
            } else {
                Button { view.choose(column.id, look: CGPoint(x: column.frame.midX, y: column.frame.minY + bottom / 2)) } label: {
                    // CSS también junta lo que va tras la última cifra.
                    HStack(alignment: .firstTextBaseline, spacing: (layout.pad.map { 8 * $0 } ?? 7) - 0.035 * number) {
                        digits
                        label
                    }
                    .fixedSize()
                    .offset(y: bottom - 0.74 * number + Self.baseline(numberFont, line: 0.74 * number) - CTFontGetAscent(numberFont))
                    .frame(width: column.frame.width, height: bottom, alignment: .top)
                    .contentShape(Rectangle())
                    .focusShape(RoundedRectangle(cornerRadius: 24, style: .circular))
                    .modifier(WatchedFocus())
                }
                .buttonStyle(.plain)
            }
        }
        // Sin `accessibilityElement()` aquí: el botón perdería su acción.
        .accessibilityLabel(view.dayLabel(day))
        .accessibilityAddTraits(column.isChosen ? [.isHeader, .isSelected] : .isHeader)
        .modifier(Interest(on: day.isToday && !column.isFine))
    }

    // MARK: Lo que vence

    /// En el iPad apaisado, la frase puede salirse un poco de su columna si al lado no hay otra.
    private var footRoom: CGFloat {
        guard layout.pad != nil else { return column.foot.width }
        let isBeside = layout.columns.contains { abs($0.id - column.id) == 1 && !$0.day.dues.isEmpty && !$0.isChosen } && !column.isChosen
        return column.foot.width + layout.junction * (isBeside ? 1 : 3)
    }

    /// El primer día y el último, hacia dentro de la ventana.
    private var footSide: Alignment { layout.pad == nil ? .center : column.id == 6 ? .trailing : column.id == 0 ? .leading : .center }

    @ViewBuilder private var foot: some View {
        if let due = day.dues.first {
            let rect = column.foot
            let more = day.dues.count - 1
            let look = CGPoint(x: column.frame.minX + rect.midX, y: column.frame.minY + rect.midY)
            let size: CGFloat = layout.pad.map { max(16, 18 * $0) } ?? (column.isFine ? 12 : layout.size == .small ? 16 : min(max(0.108 * column.frame.width, 13), layout.size == .large ? 16 : 15))
            let dot: CGFloat = column.isFine ? 10 : min(max(0.1 * column.frame.width, 11), 14)
            Button { view.pickDue(column.id, at: look) } label: {
                if column.isFine {
                    // La palabra debajo de la cuenta: se lee sin abrir el día.
                    VStack(spacing: 1) {
                        Circle().fill(view.dot(due.tone)).frame(width: dot, height: dot)
                        Text(more > 0 ? "\(more + 1) plazos" : WeekLayout.dueWord(due.short))
                            .font(.app(size, 600))
                            .tracking(-0.2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(width: rect.width + layout.junction - 2)
                    .contentShape(Rectangle())
                    .modifier(WatchedFocus())
                } else {
                    let room = footRoom - dot - (layout.pad == nil ? 7 : 8)
                    let label = WeekLayout.dueLabel(due, more: more) { TextFit.width($0, font: AppFont.ctFont(size, 600), tracking: -0.012 * size) <= room }
                    HStack(spacing: layout.pad == nil ? min(7, 0.045 * column.frame.width) : 8) {
                        Circle().fill(view.dot(due.tone)).frame(width: dot, height: dot)
                        Text(label).font(.app(size, 600)).tracking(-0.012 * size).lineLimit(1).minimumScaleFactor(0.85)
                            .offset(y: AppFont.baselineShift(size, 600))
                    }
                    .frame(width: footRoom, height: rect.height, alignment: footSide)
                    .frame(width: rect.width, alignment: footSide)
                    .contentShape(Rectangle())
                    .modifier(WatchedFocus())
                }
            }
            .buttonStyle(.plain)
            .focusShape(Capsule(style: .circular))
            .foregroundStyle(theme.over)
            .accessibilityLabel(day.dues.map(\.phrase).joined(separator: " "))
            .frame(width: rect.width, height: rect.height, alignment: .top)
            .position(x: rect.midX, y: rect.midY)
            // Por encima del fondo que abre la columna estrecha.
            .zIndex(4)
        }
    }
}

// MARK: - Una cápsula

private struct WeekCapsuleView: View {
    var view: WeekView
    var layout: WeekLayout
    var column: WeekColumn
    var capsule: WeekCapsule
    var isNext: Bool
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var item: WeekItem { capsule.item }
    private var isPointed: Bool { view.pointedID == item.id || view.pickedID == item.id }
    private var isPastLook: Bool { item.isPast && !item.isAllDay }
    private var isSoft: Bool { item.isAllDay }

    var body: some View {
        let rect = capsule.rect
        let center = CGPoint(x: column.frame.minX + rect.midX, y: column.frame.minY + rect.midY)
        Button { if capsule.extra > 0 { view.pickMore(column.day.items.filter(\.isAllDay).map(\.id)) } else { view.tap(item, at: center) } } label: {
            ZStack {
                fill
                text
                    .opacity(showsText ? 1 : 0)
                    .foregroundStyle(ink)
            }
            .frame(width: rect.width, height: rect.height)
            .contentShape(Capsule(style: .circular))
            .focusShape(Capsule(style: .circular))
            .modifier(WatchedFocus())
        }
        .buttonStyle(Bare())
        // En la columna estrecha se abre el día entero: ni ratón, ni tabulador, ni VoiceOver paran en cada una.
        .disabled(column.isFine)
        .accessibilityHidden(column.isFine)
        .onHover { view.point(item.id, $0) }
        .rotationEffect(.degrees(capsule.clash == .over ? 5 : 0))
        .scaleEffect(view.pointedID == item.id && !reduceMotion ? 1.02 : 1)
        .opacity(capsule.isCeded ? 0.28 : 1)
        .accessibilityLabel(spoken)
        .modifier(Rest(on: isNext))
        .modifier(Interest(on: item.kind == .asked))
        .position(x: rect.midX, y: rect.midY)
    }

    private var spoken: String {
        var phrase = item.phrase
        if item.kind == .proposed { phrase = "Propuesta: \(phrase)" }
        if item.kind == .reserved { phrase = "Reservado: \(phrase)" }
        if item.clashes { phrase += " Se pisa con otra cosa." }
        if capsule.extra > 0 { phrase += " Y \(capsule.extra) más de todo el día." }
        return phrase
    }

    // MARK: El fondo

    private var tone: Tone { isPastLook ? .veil : item.tone }

    private var ink: Color {
        if capsule.isLoose { return theme.over }
        if isPastLook { return theme.over2 }
        if isSoft { return theme.isLight ? theme.paint(.cream).ink : theme.over }
        return theme.paint(tone).ink
    }

    @ViewBuilder private var fill: some View {
        if isSoft {
            // Un cumpleaños dura el día entero: queda apagado, sin quitarle el sitio a lo que tiene hora.
            let paint = theme.paint(.cream)
            Capsule(style: .circular).fill(LinearGradient(colors: theme.isLight ? [paint.top, paint.middle, paint.bottom]
                                                              : softStops,
                                                          startPoint: .top, endPoint: .bottom))
                // La tira lleva letra pequeña: casi sin fondo, para que se lea, y con borde, para que se vea.
                .overlay { if capsule.isStrip && !theme.isLight { Capsule(style: .circular).strokeBorder(theme.paper.opacity(0.3), lineWidth: 1.5) } }
        } else {
            ZStack {
                loose.opacity(capsule.isLoose ? 1 : 0)
                // Al reservarla, el color sube desde abajo.
                Pod(tone: tone) { Color.clear }
                    .mask { Rectangle().padding(-60).offset(y: capsule.isLoose ? capsule.rect.height + 130 : 0) }
                    .opacity(capsule.isLoose && theme.isLight ? 0 : 1)
            }
            .environment(\.theme, smallSheen)
        }
    }

    /// Punteada. En Color, el tono va mezclado con el fondo: transparente, en las pantallas P3 sale pardo.
    @ViewBuilder private var loose: some View {
        if theme.isLight {
            Pod(tone: item.tone, isLoose: true) { Color.clear }
        } else {
            let paint = theme.paint(item.tone)
            let ground = ground(at: capsule.rect.midY)
            Capsule(style: .circular).fill(ground.mix(with: paint.middle, by: 0.09, in: .device))
                .overlay(Capsule(style: .circular).strokeBorder(paint.middle, style: StrokeStyle(lineWidth: 2.5, dash: [6, 4])))
        }
    }

    private func ground(at y: CGFloat) -> Color {
        let y = Double((column.frame.minY + y) / max(layout.window.height, 1))
        return y < 0.5 ? theme.ground[0].mix(with: theme.ground[1], by: y * 2, in: .device) : theme.ground[1].mix(with: theme.ground[2], by: y * 2 - 1, in: .device)
    }

    private var softStops: [Color] {
        // En el iPad, la del dibujo; mezclada con el fondo, porque transparente también sale parda.
        if layout.pad != nil, !capsule.isStrip {
            return zip([capsule.rect.minY, capsule.rect.midY, capsule.rect.maxY], [0.17, 0.13, 0.09]).map { ground(at: $0).mix(with: theme.paper, by: $1, in: .device) }
        }
        return [0.055, 0.045, 0.03].map { theme.paper.opacity(capsule.isStrip ? 0.04 : $0) }
    }

    /// En Claro, el brillo de arriba se comería el borde de una cápsula pequeña.
    private var smallSheen: Theme {
        var soft = theme
        if theme.isLight { soft.sheen = .white.opacity(0.34) }
        // Las bajas van juntas: con la sombra entera se haría una mancha.
        if capsule.rect.height < 48 { (soft.shadowY, soft.shadowBlur, soft.shadowInset) = (4, 8, 4) }
        return soft
    }

    // MARK: El texto

    private var showsText: Bool {
        guard !column.isFine, !capsule.isCeded else { return false }
        return !(column.day.isPast && !column.isChosen) || isPointed
    }

    private func clamp(_ low: CGFloat, _ value: CGFloat, _ high: CGFloat) -> CGFloat { min(max(value, low), high) }

    @ViewBuilder private var text: some View {
        let rect = capsule.rect
        let cq = column.frame.width / 100
        let tall = layout.unit * 90
        let h = rect.height
        let chosen = column.isChosen || layout.size == .small
        if capsule.isStrip {
            Text(stripTitle(rect.width - 20)).lineLimit(1).font(.app(13, 600))
            .padding(.horizontal, 10)
        } else if isSoft {
            let size = layout.pad.map { max(16, (chosen ? 23 : 20) * $0) } ?? clamp(14, min(chosen ? 9.4 * cq : 12.4 * cq, tall * 0.2), chosen ? 21 : 18)
            let fit = TextFit.fit(item.title, size: size, min: 13, lines: 2, extraLines: max(2, min(6, Int((h - 30) / (size * 1.16)))), weight: 560,
                                  width: max(min(rect.width - 14, size * 7), 30), height: max(h - 24, size * 1.2), tracking: -0.012, lineHeight: 1.16)
            VStack(spacing: 2) {
                FittedText(fit: fit, weight: 560, tracking: -0.012, lineHeight: 1.16, alignment: .center)
                if isPointed && h > 70 { Text("todo el día").font(.app(14, 540)) }
            }
        } else {
            let sizes = lettering(cq: cq, tall: tall, h: h, chosen: chosen)
            textBody(name: sizes.name, time: sizes.time, showsTime: sizes.showsTime, low: sizes.low)
        }
    }

    /// El título si cabe entero; si no, cuántas hay o el nombre corto.
    private func stripTitle(_ room: CGFloat) -> String {
        let full = item.title + (capsule.extra > 0 ? " +\(capsule.extra)" : "")
        if TextFit.width(full, font: AppFont.ctFont(13, 600)) <= room { return full }
        return capsule.extra > 0 ? "\(capsule.extra + 1) de todo el día" : item.short
    }

    /// Los tamaños de `semana.css`, con el ancho de la columna, la medida del reparto y el alto de la cápsula.
    private func lettering(cq: CGFloat, tall: CGFloat, h: CGFloat, chosen: Bool) -> (name: CGFloat, time: CGFloat, showsTime: Bool, low: Bool) {
        let low = h < 48
        if let pad = layout.pad, !low {
            // Las del dibujo; en un día apretado, lo que dé el alto.
            let name = max(14, min((capsule.clash == .over ? 19 : chosen ? 23 : 20) * pad, h * 0.21))
            let time = max(19, min((capsule.clash == .under ? 30 : chosen ? 50 : 34) * pad, h * 0.42))
            return (name, time, capsule.clash != .over && (column.isChosen || !item.isPast), low)
        }
        let base = chosen ? clamp(15, min(9.4 * cq, tall * 0.21, h * 0.27), 21) : clamp(14, min(12.4 * cq, tall * 0.2, h * 0.27), 18)
        let name = low ? clamp(14, min(10.5 * cq, h * 0.42), 17) : base
        // La que pregunta, ladeada, solo dice quién.
        if capsule.clash == .over { return (name, 26, layout.size == .small && !low, low) }
        var time = low ? clamp(16, min(15 * cq, h * 0.56), 24) : clamp(19, min(21 * cq, tall * 0.4, h * 0.42), 46)
        if capsule.clash == .under { time = clamp(19, min(18 * cq, h * 0.3), 38) }
        return (name, time, column.isChosen || layout.size == .small || !item.isPast, low)
    }

    @ViewBuilder private func textBody(name: CGFloat, time: CGFloat, showsTime: Bool, low: Bool) -> some View {
        let rect = capsule.rect
        let cq = column.frame.width / 100
        let h = rect.height
        let chosen = column.isChosen || layout.size == .small
        let weight = item.isPast ? theme.clockWeight : theme.titleWeight
        // Lo que viene de anoche dice cuándo acaba: «0:00» parecería que empieza ahí.
        let late = capsule.continues ? (item.to < 1440 ? "hasta \(WeekLayout.the(WeekLayout.clock(item.to)))" : "todo el día") : nil
        let showsTime = showsTime && late == nil
        let ends = isPointed && item.to < 1440 && late == nil ? WeekLayout.clock(item.to) : nil
        let shownEnd = chosen && !low ? ends : nil
            if low {
                HStack(alignment: .firstTextBaseline, spacing: min(7, 3 * cq)) {
                    if showsTime { clock(WeekLayout.clock(item.from), size: time, weight: weight) }
                    Text(item.short + (late.map { ", \($0)" } ?? "")).font(.app(name, 560)).tracking(-0.012 * name)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: max(rect.width - min(h * 0.6, 20), 20))
            } else {
                let isUnderOnPad = capsule.clash == .under && layout.pad != nil
                VStack(alignment: isUnderOnPad ? .leading : .center, spacing: 0) {
                    if showsTime {
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            clock(WeekLayout.clock(item.from), size: time, weight: weight)
                            if let shownEnd { clock("\u{2009}–\u{2009}\(shownEnd)", size: time, weight: weight) }
                        }
                        .lineLimit(1)
                        // El alto de CSS es menor que el de la letra: sin esto, encoge para caber.
                        .fixedSize()
                        .scaleEffect(fit(WeekLayout.clock(item.from) + (shownEnd.map { " – \($0)" } ?? ""), time, weight))
                        .frame(height: time)
                    }
                    if let pad = layout.pad {
                        Text(item.short).font(.app(name, 560)).tracking(-0.012 * name).lineLimit(1).fixedSize()
                            .scaleEffect(fitName(name))
                            .frame(height: name * 1.1)
                            .padding(.leading, isUnderOnPad ? 10 * pad : 0)
                    } else {
                        Text(item.short).font(.app(name, 560)).tracking(-0.012 * name).lineLimit(1).minimumScaleFactor(0.75)
                            .frame(height: name * 1.16)
                    }
                    if let late { Text(late).font(.app(max(14, name - 2), 540)).lineLimit(1).minimumScaleFactor(0.8) }
                    if let ends, !chosen, h > time + name * 1.16 + 24 {
                        Text("hasta \(WeekLayout.the(ends))").font(.app(14, 540)).lineLimit(1).frame(height: 17)
                    }
                }
                .frame(maxWidth: capsule.clash == .under ? nil : max(rect.width - 14, 20))
                // La de abajo del choque escribe abajo a la izquierda, donde no la tapan.
                .padding(.leading, capsule.clash == .under ? layout.pad.map { 26 * $0 } ?? h * 0.2 : 0)
                .padding(.bottom, capsule.clash == .under ? layout.pad.map { min(20 * $0, h * 0.14) } ?? h * 0.11 : 0)
                .frame(width: rect.width, height: h, alignment: capsule.clash == .under ? .bottomLeading : .center)
            }
    }

    /// Cuánto hay que encoger la hora para que quepa a lo ancho.
    private func fit(_ text: String, _ size: CGFloat, _ weight: Double) -> CGFloat {
        let width = TextFit.width(text, font: AppFont.ctFont(size, weight), tracking: -0.04 * size)
        return min(1, max(capsule.rect.width - 14, 20) / max(width, 1))
    }

    private func fitName(_ size: CGFloat) -> CGFloat {
        min(1, max(capsule.rect.width - 14, 20) / max(TextFit.width(item.short, font: AppFont.ctFont(size, 560), tracking: -0.012 * size), 1))
    }

    /// «15:30», con los dos puntos un poco subidos.
    private func clock(_ text: String, size: CGFloat, weight: Double) -> Text {
        let font = Font.app(size, weight)
        var result = AttributedString(text)
        result.font = font
        result.tracking = -0.04 * size
        // Tras la última letra no: la caja saldría más estrecha que el dibujo y la recortaría.
        if let last = result.characters.indices.last { result[last..<result.endIndex].tracking = 0 }
        var index = result.startIndex
        while index < result.endIndex {
            let next = result.index(afterCharacter: index)
            if result.characters[index] == ":" { result[index..<next].baselineOffset = 0.085 * size }
            index = next
        }
        return Text(result)
    }
}

// MARK: - Piezas

/// Sin adornos: desactivada no se apaga.
private struct Bare: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// El espaciado de CSS en cifras grandes, sin que la caja recorte la última.
private func tracked(_ text: String, _ font: Font, _ tracking: CGFloat) -> Text {
    var result = AttributedString(text, tracking: tracking)
    result.font = font
    return Text(result)
}

private struct WeekButtonStyle: ButtonStyle {
    var isPrimary: Bool
    var radius: CGFloat

    func makeBody(configuration: Configuration) -> some View { Chrome(isPrimary: isPrimary, radius: radius, configuration: configuration) }

    private struct Chrome: View {
        var isPrimary: Bool
        var radius: CGFloat
        var configuration: Configuration
        @Environment(\.theme) private var theme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
            configuration.label
                .foregroundStyle(isPrimary ? theme.ink : theme.over)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    ZStack {
                        if isPrimary { DropShadow(color: theme.shadowTone, radius: radius) }
                        shape.fill(isPrimary ? theme.paper : theme.veil2)
                    }
                }
                .contentShape(shape)
                .focusShape(shape)
                .modifier(WatchedFocus())
                .scaleEffect(reduceMotion ? 1 : configuration.isPressed ? 0.98 : isHovering ? 1.03 : 1)
                .animation(.springy, value: isHovering)
                .onHover { isHovering = $0 }
        }
    }
}

/// La barra no sube: se enciende donde se posa el personaje.
private struct Lit: ViewModifier {
    @Environment(\.piecePhase) private var phase

    func body(content: Content) -> some View {
        content
            .opacity(phase == .shown ? 1 : 0)
            .animation(phase == .leaving ? .easeOut(duration: 0.09) : .easeOut(duration: 0.3).delay(0.14), value: phase)
    }
}

private struct Rest: ViewModifier {
    var on: Bool
    func body(content: Content) -> some View {
        content.transformAnchorPreference(key: PersonaPlacementKey.self, value: .bounds) { if on { $0.rest = $1 } }
    }
}

private struct Interest: ViewModifier {
    var on: Bool
    func body(content: Content) -> some View {
        content.transformAnchorPreference(key: PersonaPlacementKey.self, value: .bounds) { if on { $0.interest.append($1) } }
    }
}

private extension View {
    func place(_ rect: CGRect) -> some View {
        frame(width: max(rect.width, 0), height: max(rect.height, 0)).position(x: rect.midX, y: rect.midY)
    }
}
