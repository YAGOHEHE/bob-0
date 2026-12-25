import NimbusCore
import NimbusWeather
import SwiftUI

// Hoy: la composición de la lámina 1. Las medidas son las de `hoy.css`, calculadas en `TodayLayout`.

/// Dónde va cada pieza y con qué tamaños, según la ventana y lo que hay.
struct TodayLayout: Equatable {
    /// La pantalla entera: es a lo que se refieren los `cqw` y `cqh` del prototipo.
    var window: CGSize
    var size: StageSize
    var isLow: Bool
    var isRunning: Bool

    var clockSize: CGFloat
    /// La caja de la hora grande y de lo siguiente.
    var hour: CGRect
    /// La caja de la cabeza: su parte baja queda detrás de un bloque.
    var head: CGRect
    var task: CGRect?
    var waiting: CGRect?
    /// La tarjeta de quien espera ocupa el sitio de la tarea.
    var isWaitingBig = false
    var ask: CGRect?
    /// Donde se dice que no queda nada.
    var main: CGRect

    /// `hasAsk`: con la píldora de preguntar. En el iPad la lleva la barra de abajo y lo demás baja a su sitio.
    init(width w: CGFloat, height h: CGFloat, gap: CGFloat, hasTask: Bool, hasWaiting: Bool, isRunning: Bool, hasTwoLines: Bool, hasAsk: Bool = true) {
        let size = StageSize(w)
        let isLow = h <= (size == .large ? 690 : 575)
        let running = isRunning && hasTask
        window = CGSize(width: w, height: h)
        self.size = size
        self.isLow = isLow
        self.isRunning = running

        let m: CGFloat, padding: CGFloat, clock: CGFloat
        var cab: CGFloat, seg: CGFloat, pill: CGFloat
        var head: CGFloat // margen bajo la cabeza, en veces su ancho
        switch size {
        case .small:
            m = 10; padding = 12
            cab = min(0.37 * w, 0.26 * h)
            seg = isLow ? 70 : 80
            pill = 54
            var hour = isLow ? min(0.26 * w, 0.184 * h) : min(0.37 * w, 0.214 * h)
            if !hasWaiting || !hasTask { hour = min(0.38 * w, 0.27 * h) }
            if hasTwoLines { hour = min(0.35 * w, 0.202 * h) }
            clock = running ? 76 : hour
        case .medium:
            m = gap; padding = gap
            cab = min(0.376 * w, 286)
            seg = (isLow ? 188 : 212) - gap
            pill = 58
            clock = running ? min(0.12 * w, isLow && w >= 1000 ? 80 : 96) : isLow ? min(0.17 * w, 0.22 * h) : min(0.196 * w, 0.25 * h)
        case .large:
            m = gap + 4; padding = m
            cab = min(0.36 * w, 0.56 * h)
            seg = isLow ? min(0.33 * h, 220) : min(0.33 * h, 262)
            pill = isLow ? 58 : 66
            clock = running ? (isLow ? 80 : 120) : isLow ? min(0.16 * w, 0.24 * h) : min(0.18 * w, 0.285 * h)
        }
        head = -0.27
        // Sin píldora, ni su alto ni su junta.
        if !hasAsk { pill = -m }

        let inner = w - 2 * padding
        let bottom = h - padding
        clockSize = clock

        if running {
            let height: CGFloat = switch size {
            case .small: 0.56 * h
            case .medium: min(346, 0.58 * h) - gap
            case .large: 0.58 * h
            }
            let block = CGRect(x: padding, y: bottom - height, width: inner, height: height)
            let top = CGRect(x: padding, y: padding, width: inner, height: block.minY - m - padding)
            let column = size == .small ? inner : (inner - m) * (size == .large ? 1.4 / 2.4 : 420.0 / 718)
            hour = CGRect(x: padding, y: padding, width: column, height: top.height)
            cab = switch size {
            case .small: min(0.44 * w, 0.31 * h)
            case .medium: min(0.32 * w, 0.4 * h)
            case .large: isLow ? min(0.26 * w, 0.38 * h) : min(0.27 * w, 0.42 * h)
            }
            let x = size == .small ? top.maxX - 8 - cab : padding + column + m + (inner - column - m - cab) / 2
            self.head = CGRect(x: x, y: top.maxY + 0.27 * cab - 0.94 * cab, width: cab, height: 0.94 * cab)
            task = block
            main = block
            return
        }

        if size == .small {
            let askRect = CGRect(x: padding, y: bottom - pill, width: inner, height: pill)
            let paired = hasTask && hasWaiting
            // Con las dos cosas: tarea, quien espera y píldora. Si falta una, la que hay ocupa el sitio grande.
            let row = paired ? CGRect(x: padding, y: askRect.minY - m - seg, width: inner, height: seg) : nil
            let mainHeight = max(136, (paired ? 0.275 : 0.31) * h)
            let mainRect = CGRect(x: padding, y: (row?.minY ?? askRect.minY) - m - mainHeight, width: inner, height: mainHeight)
            let top = CGRect(x: padding, y: padding, width: inner, height: mainRect.minY - m - padding)
            hour = top
            self.head = CGRect(x: top.maxX - 8 - cab, y: top.maxY + 0.27 * cab - 0.94 * cab, width: cab, height: 0.94 * cab)
            main = mainRect
            task = hasTask ? mainRect : nil
            waiting = hasWaiting ? (row ?? mainRect) : nil
            isWaitingBig = hasWaiting && !hasTask
            ask = hasAsk ? askRect : nil
            return
        }

        let ratio: CGFloat = size == .large ? 1.4 / 2.4 : 420.0 / 718
        let left = (inner - m) * ratio, right = inner - m - left
        let rightX = padding + left + m
        let askRect = CGRect(x: rightX, y: bottom - pill, width: right, height: pill)
        let row = CGRect(x: rightX, y: askRect.minY - m - seg, width: right, height: seg)
        let mainRect = CGRect(x: padding, y: row.minY, width: left, height: seg + m + pill)
        hour = CGRect(x: padding, y: padding, width: left, height: row.minY - m - padding)
        main = mainRect
        task = hasTask ? mainRect : nil
        waiting = hasWaiting ? (hasTask ? row : mainRect) : nil
        isWaitingBig = hasWaiting && !hasTask
        ask = hasAsk ? askRect : nil

        // Sin nadie a la derecha, la cabeza baja hasta la píldora.
        var floor = hour.maxY
        if !(hasTask && hasWaiting) {
            floor = row.maxY
            if size == .large { cab = min(0.38 * w, 0.62 * h); head = -0.14 } else { cab = min(0.39 * w, 310); head = -0.17 }
        }
        self.head = CGRect(x: rightX + (right - cab) / 2, y: floor - head * cab - 0.94 * cab, width: cab, height: 0.94 * cab)
    }
}

extension EnvironmentValues {
    /// Solo para `--render`: el ajuste de la cuenta, ya abierto.
    @Entry var showsAdjuster = false
    /// Solo para `--render`: como si el puntero estuviera encima de quien espera.
    @Entry var showsHover = false
}

// MARK: - La pantalla

struct TodayView: View {
    var model: WindowModel
    @State private var isShowingAdjuster = false
    @State private var putToSleep = false
    @State private var hasEntered = false
    /// Lo que había en el último cambio, para saber si algo se ha terminado o solo se aparta.
    @State private var shown: (task: String?, waiting: String?) = (nil, nil)
    @FocusState private var focus: TodayFocus?
    @Environment(\.piecePhase) private var phase
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.showsAdjuster) private var showsAdjuster
    @Environment(\.isPad) private var isPad
    @Environment(\.sharedToday) private var sharedToday

    private var board: TodayBoard { model.today }
    private var adjusting: Bool { showsAdjuster || isShowingAdjuster }
    /// Nada que hacer ni nadie esperando, y todo leído: el personaje se duerme.
    private var isQuiet: Bool { board.task == nil && board.waiting == nil && board.empty != nil && model.status == nil }

    var body: some View {
        GeometryReader { proxy in
            // El iPad apaisado y la pantalla partida estrecha tienen su propio dibujo, en `Tall/PadWideToday` y `Tall/PadNarrowToday`.
            if isPad, let sharedToday, PadWideToday.fits(proxy.size) {
                PadWideToday(model: model, state: sharedToday)
            } else if isPad, let sharedToday, PadNarrowTodayLayout.fits(proxy.size) {
                PadNarrowToday(model: model, state: sharedToday)
            } else {
                content(TodayLayout(width: proxy.size.width, height: proxy.size.height, gap: theme.gap, hasTask: board.task != nil, hasWaiting: board.waiting != nil,
                                    isRunning: board.task?.isRunning == true, hasTwoLines: (board.next?.lines.count ?? 0) > 1, hasAsk: !isPad))
            }
        }
        .task(id: isQuiet) {
            // Si se acaba de terminar lo último, antes sonríe.
            let wait = hasEntered ? 2100 : 500
            hasEntered = true
            guard isQuiet else { wake(); return }
            try? await Task.sleep(for: .milliseconds(wait))
            guard !Task.isCancelled else { return }
            putToSleep = true
            model.persona.sleep()
        }
        // Al irse, y no al desaparecer: 210 ms después el personaje ya es de la otra pantalla.
        .onChange(of: phase) { _, phase in
            guard phase == .leaving else { return }
            model.persona.content(false)
            wake()
        }
        .onChange(of: board.task?.isRunning) { _, running in if running != true { isShowingAdjuster = false } }
    }

    /// Solo si lo ha dormido esta pantalla.
    private func wake() {
        guard putToSleep else { return }
        putToSleep = false
        Task { await model.persona.wake() }
    }

    /// Hace algo que cambia los botones. Si se ha llegado con el teclado, el foco pasa al principal de lo que quede.
    private func keepingFocus(_ action: () -> Void) {
        let hadFocus = focus != nil
        action()
        if hadFocus { Task { focus = .main } }
    }

    private func content(_ layout: TodayLayout) -> some View {
        let taskID = board.task?.id, waitingID = board.waiting.map(Self.identity)
        let key = "\(layout.isRunning)|\(taskID ?? "")|\(waitingID ?? "")"
        let hasFallen = (shown.task != nil && shown.task != taskID) || (!layout.isRunning && shown.waiting != nil && shown.waiting != waitingID)
        let swap = TodaySwap(reduceMotion: reduceMotion, delay: hasFallen ? 0.2 : 0.09)

        return ZStack(alignment: .topLeading) {
            Button { model.ask() } label: { Color.clear.contentShape(Ellipse()).modifier(WatchedFocus()) }
                .buttonStyle(.plain)
                .focusShape(Ellipse())
                .accessibilityLabel("Hablar con \(model.app.settings.spokenCharacterName)")
                .personaSlot(.peek)
                // VoiceOver lee antes lo siguiente y lo que toca.
                .accessibilitySortPriority(-1)
                .place(layout.head)

            hour(layout, swap).piece(0).accessibilityElement(children: .contain).accessibilitySortPriority(3)

            if board.task == nil, board.waiting == nil, let empty = board.empty {
                nothing(empty, layout).piece(1).place(layout.main).transition(swap.nothing)
            }

            if let task = board.task, let rect = layout.task {
                TodayTaskCard(model: model, card: task, layout: layout, rect: rect, swap: swap, focus: $focus, keepingFocus: keepingFocus,
                              adjusting: adjusting) { isShowingAdjuster.toggle() }
                    .piece(0)
                    .accessibilitySortPriority(2)
                    .id(task.id)
                    .transition(swap.card(falling: layout.window.height - rect.minY + 30))
                    // Lo hecho cae por encima de lo que llega.
                    .zIndex(layout.isRunning ? 1 : 0.5)
            }

            if let card = board.waiting {
                // Dos maneras de irse: terminada, cae; si solo se aparta, se queda debajo del bloque que crece.
                ZStack(alignment: .topLeading) {
                    if !layout.isRunning, let rect = layout.waiting {
                        TodayWaitingCard(model: model, card: card, more: board.moreWaiting, layout: layout, rect: rect, swap: swap, focus: $focus,
                                         isMain: board.task == nil, keepingFocus: keepingFocus)
                            .transition(swap.aside)
                    }
                }
                .piece(1)
                .accessibilitySortPriority(1)
                .id(Self.identity(card))
                .transition(swap.card(falling: layout.window.height - (layout.waiting?.minY ?? layout.main.minY) + 30))
            }

            if !layout.isRunning, let rect = layout.ask {
                let large = layout.size == .large && !layout.isLow
                AskField(text: Bindable(model).todayQuestion, height: rect.height, fontSize: layout.size == .large ? 19 : 17,
                         leading: layout.size == .small ? 22 : layout.size == .large ? 30 : 24,
                         trailing: large ? 11 : layout.size == .large ? 7 : 9, button: layout.size == .large ? 44 : 40) { model.ask($0) }
                    .piece(2)
                    .place(rect)
                    .transition(swap.aside)
            }
        }
        .animation(isRendering || reduceMotion ? nil : .stage(0.42), value: key)
        .onChange(of: key, initial: true) { shown = (taskID, waitingID) }
    }

    /// El correo y su envío son la misma tarjeta: cambia lo que dice, no se va una y llega otra.
    private static func identity(_ card: WaitingCard) -> String {
        for prefix in ["mail:", "send:"] where card.id.hasPrefix(prefix) { return String(card.id.dropFirst(prefix.count)) }
        return card.id
    }

    // MARK: Lo siguiente

    private struct HourMetrics {
        var title: CGFloat, leading: CGFloat, line: CGFloat, lineHeight: CGFloat, left: CGFloat, bottom: CGFloat, gap: CGFloat
    }

    private func hourMetrics(_ layout: TodayLayout, height: CGFloat) -> HourMetrics {
        let low = layout.isLow
        switch layout.size {
        case .small:
            if layout.isRunning { return HourMetrics(title: 24, leading: 24, line: 16, lineHeight: 20, left: 16, bottom: 18, gap: 5) }
            let tight = board.task == nil || board.waiting == nil
            let title = tight ? min(42, 0.074 * height) : low ? 28 : min(36, 0.064 * height)
            return low && !tight ? HourMetrics(title: title, leading: title, line: 16, lineHeight: 19, left: 14, bottom: 10, gap: 3)
                       : HourMetrics(title: title, leading: title, line: 16, lineHeight: 20, left: 14, bottom: 13, gap: 5)
        case .medium:
            if layout.isRunning { return HourMetrics(title: 26, leading: 26, line: 17, lineHeight: 21, left: 26, bottom: 20, gap: 20) }
            return HourMetrics(title: 46, leading: 34, line: 17, lineHeight: 21, left: 28, bottom: low ? 22 : 30, gap: 20)
        case .large:
            if layout.isRunning {
                let title: CGFloat = low ? 26 : 32
                return HourMetrics(title: title, leading: title, line: 21, lineHeight: 27, left: 36, bottom: 26, gap: 28)
            }
            return low ? HourMetrics(title: 50, leading: 38, line: 18, lineHeight: 22, left: 38, bottom: 24, gap: 28)
                       : HourMetrics(title: 68, leading: 50, line: 21, lineHeight: 27, left: 38, bottom: 34, gap: 28)
        }
    }

    @ViewBuilder private func hour(_ layout: TodayLayout, _ swap: TodaySwap) -> some View {
        let rect = layout.hour
        let metrics = hourMetrics(layout, height: layout.window.height)
        if let next = board.next {
            nextCard(next, layout, metrics, swap)
        } else if model.status == nil && (board.task != nil || board.waiting != nil || board.empty != nil) {
            // Con algo sin leer no se dice: la cápsula de estado ya lo explica.
            FittedText(fit: TextFit.fit("Nada más con hora.", size: max(metrics.title, 30), min: 20, weight: theme.titleWeight,
                                        width: max(layout.head.minX - rect.minX - metrics.left - 8, 120), tracking: -0.025, lineHeight: 1.04),
                       weight: theme.titleWeight, tracking: -0.025, lineHeight: 1.04, isHeader: true)
                .foregroundStyle(theme.over)
                .padding(.leading, metrics.left)
                .padding(.bottom, metrics.bottom)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .place(rect)
        }
    }

    private func nextCard(_ next: NextCard, _ layout: TodayLayout, _ metrics: HourMetrics, _ swap: TodaySwap) -> some View {
        let rect = layout.hour
        let size = layout.size
        let lines = layout.isRunning ? [] : next.lines
        // La licencia de Open-Meteo pide el enlace junto a los datos. El ejemplo es inventado y no lo lleva.
        let credited = !lines.isEmpty && !model.isWeatherSample && model.app.eventWeather[next.id]?.note != nil
        let creditHeight: CGFloat = credited ? 16 : 0
        // Hasta donde empieza la cabeza.
        let available = max(layout.head.minX - rect.minX - metrics.left - 14, 120)

        let lineFont = AppFont.ctFont(metrics.line, 520)
        let linesWidth = lines.map { TextFit.width($0, font: lineFont) }.max() ?? 0
        let titleWidth = TextFit.width(next.title, font: AppFont.ctFont(metrics.title, 640), tracking: -0.025 * metrics.title)
        let inRow = size != .small && titleWidth + (lines.isEmpty ? 0 : metrics.gap + linesWidth) <= available

        // La hora encoge hasta un mínimo; lo de debajo tiene que caber en lo que deja.
        // Su borde de arriba es `k × tamaño + c`, como en el prototipo.
        let k: CGFloat = size == .small ? 0.2 : size == .medium ? 0.3 : 0.23
        let c: CGFloat = size == .small ? 4 : size == .medium ? 12 - theme.gap : 14 - theme.gap
        // Y las cifras no se meten debajo de la navegación.
        let clear = 46 - rect.minY
        let smallest = min(layout.clockSize, max(60, layout.clockSize * 0.55))
        let budget = rect.height - metrics.bottom - (layout.isRunning ? 30 + 0.86 * smallest : max((k + 0.86) * smallest + c, clear + 0.72 * smallest)) - 6

        let spacing = min(metrics.gap, 6)
        let floor = min(metrics.title, max(metrics.title * 0.55, 22))
        // Si el título no cabe entero, ceden los renglones de debajo.
        func arrange(_ lineSize: CGFloat, _ lineHeight: CGFloat, _ most: Int) -> (title: TextFit.Result, lines: [TextFit.Result], lineHeight: CGFloat) {
            // Todos al mismo tamaño: el del que más haya tenido que encoger.
            func fitted(_ size: CGFloat) -> [TextFit.Result] { lines.map { Self.keepingEnd($0, size: size, lines: most, width: inRow ? linesWidth + 1 : available) } }
            let fits = fitted(fitted(lineSize).map(\.size).min() ?? lineSize)
            let used = fits.reduce(0) { $0 + CGFloat($1.lines.count) * lineHeight } + creditHeight
            let title = inRow ? TextFit.Result(size: metrics.title, lines: [next.title])
                : TextFit.fit(next.title, size: metrics.title, min: floor, lines: titleWidth <= available ? 1 : 2, extraLines: 3, weight: 640,
                              extraMin: 16, width: available, height: max(budget - used - (lines.isEmpty ? 0 : spacing), floor * 1.02),
                              tracking: -0.025, lineHeight: 1.02)
            return (title, fits, lineHeight)
        }
        var arranged = arrange(metrics.line, metrics.lineHeight, 3)
        if arranged.title.lines.last?.hasSuffix("…") == true { arranged = arrange(13, 16, 2) }
        let (title, lineFits, lineHeight) = arranged
        let linesHeight = lineFits.reduce(0) { $0 + CGFloat($1.lines.count) * lineHeight } + creditHeight
        let titleLineHeight = inRow || (title.lines.count == 1 && titleWidth <= available) ? metrics.leading / metrics.title : 1.02
        let titleHeight = CGFloat(title.lines.count) * title.size * titleLineHeight
        let blockHeight = inRow ? max(titleHeight, linesHeight) : titleHeight + (lines.isEmpty ? 0 : spacing + linesHeight)

        // La hora, en su sitio; si lo de abajo la pisa, encoge y sube.
        var clock = layout.clockSize
        let clockLeft = layout.isRunning ? (size == .small ? 12 : size == .large ? 30 : 22) : clock * (size == .small ? 0.06 : 0.13)
        let lineTop = rect.height - metrics.bottom - blockHeight
        let fitting = layout.isRunning ? (lineTop - 38) / 0.86 : min((lineTop - 4 - c) / (k + 0.86), (lineTop - 4 - clear) / 0.72)
        clock = min(clock, max(fitting, 40))
        let widest = rect.width - clockLeft
        let natural = clockWidth(next.clock, size: clock)
        if natural > widest { clock *= widest / natural }
        let top = layout.isRunning ? max(min(rect.height - 1.62 * clock, lineTop - 0.86 * clock - 8), 30) : max(k * clock + c, clear - 0.14 * clock)

        return ZStack(alignment: .topLeading) {
            Color.clear
            ClockText(clock: next.clock, size: clock, weight: theme.clockWeight, ink: theme.over)
                // En marcha manda la cuenta, que va después y también lo pide.
                .personaSlot(.rest)
                // La letra cambia de golpe a su tamaño y lo que se anima es la escala, como en el prototipo.
                .transaction { $0.animation = nil }
                .modifier(ClockPlace(shown: clock, size: clock, x: rect.minX + clockLeft, y: rect.minY + top))
                .accessibilityLabel(next.isNow ? "Acaba a las \(next.clock)" : "A las \(next.clock)")

            let stack = inRow ? AnyLayout(HStackLayout(alignment: .bottom, spacing: metrics.gap)) : AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            stack {
                FittedText(fit: title, weight: 640, tracking: -0.025, lineHeight: titleLineHeight, isHeader: true)
                    .foregroundStyle(theme.over)
                    .onTapGesture { if let url = next.url { openURL(url) } }
                    .accessibilityActions { if let url = next.url { Button("Abrir") { openURL(url) } } }
                if !lines.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(lineFits.enumerated()), id: \.offset) { _, fit in
                            FittedText(fit: fit, weight: 520, lineHeight: lineHeight / fit.size)
                        }
                        if credited { weatherCredit.frame(height: creditHeight, alignment: .bottom) }
                    }
                    .foregroundStyle(theme.over2)
                    // `margin-bottom: -4px` del prototipo: la línea base queda a la altura de la del título.
                    .padding(.bottom, inRow ? (size == .large ? -6 : -4) : 0)
                }
            }
            .padding(.leading, metrics.left)
            .padding(.bottom, metrics.bottom)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .place(rect)
            .id(layout.isRunning)
            .transition(swap.line)
        }
    }

    private var weatherCredit: some View {
        HStack(spacing: 4) {
            Link(destination: WeatherCredit.url) { Text(WeatherCredit.source).underline() }
            Text("·").accessibilityHidden(true)
            Link(destination: WeatherCredit.licenceURL) { Text(WeatherCredit.licence).underline() }
        }
        .font(.app(12, 520))
        .buttonStyle(.plain)
        .lineLimit(1)
        .fixedSize()
        .help(WeatherCredit.changes)
    }

    /// «Edificio de Ciencias, planta 3, aula…, en 2 h 25 min»: si no cabe, cede el sitio y no cuánto falta.
    private static func keepingEnd(_ text: String, size: CGFloat, lines: Int, width: CGFloat) -> TextFit.Result {
        func fit(_ text: String) -> TextFit.Result { TextFit.fit(text, size: size, min: 13, lines: 1, extraLines: lines, weight: 520, width: width) }
        let whole = fit(text)
        guard whole.lines.last?.hasSuffix("…") == true, let comma = text.range(of: ", ", options: .backwards) else { return whole }
        var words = text[..<comma.lowerBound].split(separator: " ")
        while words.count > 1 {
            words.removeLast()
            let start = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ","))
            let shorter = fit("\(start)…, \(text[comma.upperBound...])")
            if shorter.lines.last?.hasSuffix("…") == false { return shorter }
        }
        return whole
    }

    private func clockWidth(_ clock: String, size: CGFloat) -> CGFloat {
        TextFit.width(clock, font: AppFont.ctFont(size, theme.clockWeight, width: 92), tracking: -0.03 * size)
    }

    private func nothing(_ text: String, _ layout: TodayLayout) -> some View {
        let rect = layout.main
        let size: CGFloat, left: CGFloat, bottom: CGFloat
        switch layout.size {
        case .small: (size, left, bottom) = (min(46, 0.11 * layout.window.width), 14, 16)
        case .medium: (size, left, bottom) = (min(50, 0.066 * layout.window.width), 28, 26)
        case .large: (size, left, bottom) = (min(84, 0.068 * layout.window.width), 38, 38)
        }
        return FittedText(fit: TextFit.fit(text, size: size, min: 22, lines: 2, extraLines: 5, weight: theme.titleWeight, width: rect.width - left - 12,
                                           height: rect.height - bottom, tracking: -0.026, lineHeight: 1.02),
                          weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02, isHeader: true)
            .foregroundStyle(theme.over)
            .padding(.leading, left)
            .padding(.bottom, bottom)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

private extension View {
    /// Coloca la vista en un rectángulo del escenario.
    func place(_ rect: CGRect) -> some View {
        // Lo que no quepa sobresale por la derecha: centrado, un texto largo sacaba la hora de la ventana.
        frame(width: max(rect.width, 0), height: max(rect.height, 0), alignment: .topLeading).position(x: rect.midX, y: rect.midY)
    }
}

/// Quién tiene el foco del teclado: el botón principal de lo que hay, u otro.
enum TodayFocus: Hashable { case main, other }

/// Cómo entra y sale cada cosa cuando algo se empieza, se deja o se termina. Los tiempos son los de `reparte` y `muda` del prototipo.
private struct TodaySwap {
    var reduceMotion: Bool
    /// Lo que llega espera a que caiga lo terminado.
    var delay: Double

    private static let quick = AnyTransition.opacity.animation(.easeOut(duration: 0.2))

    private var enter: AnyTransition {
        slide(90, .stage(0.44).delay(delay)).combined(with: .opacity.animation(.linear(duration: 0.04).delay(delay)))
    }

    /// `.offset(…).animation(…)` no hace caso de su animación si por fuera hay otra, y aquí la hay: la del bloque que cambia de forma.
    private func slide(_ y: CGFloat, _ animation: Animation) -> AnyTransition {
        .modifier(active: Slide(y: y, animation: animation), identity: Slide(y: 0, animation: animation))
    }

    private struct Slide: ViewModifier {
        var y: CGFloat
        var animation: Animation
        func body(content: Content) -> some View { content.offset(y: y).animation(animation, value: y) }
    }

    /// Una tarjeta entera: sube al llegar y, terminada, cae por el borde.
    func card(falling distance: CGFloat) -> AnyTransition {
        reduceMotion ? Self.quick : .asymmetric(insertion: enter, removal: slide(distance, .timingCurve(0.5, 0, 0.9, 0.6, duration: 0.3)))
    }

    /// Lo que se aparta mientras se hace algo.
    var aside: AnyTransition {
        reduceMotion ? Self.quick : .asymmetric(insertion: enter, removal: .opacity.animation(.linear(duration: 0.15).delay(0.15)))
    }

    /// El texto de un bloque que cambia de forma: el de antes se va de golpe y el nuevo sale cuando el bloque ya casi está.
    var text: AnyTransition {
        reduceMotion ? .asymmetric(insertion: Self.quick, removal: .identity)
            : .asymmetric(insertion: .opacity.animation(.timingCurve(0.25, 0.41, 0.67, 1, duration: 0.344).delay(0.076)), removal: .identity)
    }

    /// El mismo bloque, que dice otra cosa.
    var words: AnyTransition { .asymmetric(insertion: .opacity.animation(.linear(duration: reduceMotion ? 0.2 : 0.26)), removal: .identity) }

    /// Lo que va debajo de la hora.
    var line: AnyTransition {
        reduceMotion ? .identity : .asymmetric(insertion: .opacity.animation(.linear(duration: 0.252).delay(0.168)), removal: .identity)
    }

    var nothing: AnyTransition { .asymmetric(insertion: .opacity.animation(.linear(duration: 0.5).delay(0.26)), removal: .identity) }
}

/// Lleva la hora de un sitio y un tamaño a otros.
private struct ClockPlace: ViewModifier, Animatable {
    var shown: CGFloat
    /// El tamaño al que está dibujada.
    let size: CGFloat
    var x: CGFloat
    var y: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(shown, AnimatablePair(x, y)) }
        set { (shown, x, y) = (newValue.first, newValue.second.first, newValue.second.second) }
    }

    func body(content: Content) -> some View {
        content.scaleEffect(size > 0 ? shown / size : 1, anchor: .topLeading).offset(x: x, y: y)
            // Ya vienen animados de fuera.
            .transaction { $0.animation = nil }
    }
}

/// «15:30», con los dos puntos subidos y, en marcha, latiendo.
private struct ClockText: View {
    var clock: String
    var size: CGFloat
    var weight: Double
    var ink: Color
    /// En veces el tamaño.
    var lineHeight: CGFloat = 1
    var beats = false
    /// La unidad, pequeña: «h». Y lo que se separa, en em suyos.
    var unit: String?
    var unitGap: CGFloat = 0.16
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let parts = clock.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            digits(parts[0])
            if parts.count == 2 {
                colon.offset(y: -0.085 * size)
                digits(parts[1])
            }
            if let unit {
                Text(unit).font(.app(size * 0.3, 620)).tracking(-0.02 * size * 0.3).padding(.leading, size * 0.3 * unitGap)
            }
        }
        .foregroundStyle(ink)
        .fixedSize()
        .offset(y: AppFont.baselineShift(size, weight, width: 92, lineHeight: lineHeight))
        .frame(height: size * lineHeight)
        .accessibilityElement(children: .ignore)
    }

    @ViewBuilder private var colon: some View {
        if beats && !isRendering && !reduceMotion {
            digits(":").hidden().overlay { Pulse { digits(":").fixedSize().foregroundStyle(ink) } }
        } else {
            digits(":")
        }
    }

    private func digits(_ text: String) -> some View {
        Text(AttributedString(text, tracking: -0.03 * size)).font(.app(size, weight, width: 92)).padding(.trailing, -0.03 * size)
    }
}

// MARK: - Lo que toca

private struct TodayTaskCard: View {
    var model: WindowModel
    var card: TaskCard
    var layout: TodayLayout
    var rect: CGRect
    var swap: TodaySwap
    var focus: FocusState<TodayFocus?>.Binding
    var keepingFocus: (() -> Void) -> Void
    var adjusting: Bool
    var toggleAdjuster: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL

    var body: some View {
        // El fondo viaja de una forma a otra; el texto nace ya en su sitio.
        ZStack(alignment: .topLeading) {
            BlockBackground(tone: card.tone).place(rect)
            if layout.isRunning {
                face(running).place(rect).transition(swap.text)
            } else {
                face(resting).personaSlot(.interest).place(rect).transition(swap.text)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Lo que toca")
    }

    private func face(_ content: some View) -> some View {
        content
            .foregroundStyle(theme.paint(card.tone).ink)
            .frame(width: rect.width, height: rect.height, alignment: .topLeading)
            .contentShape(RoundedRectangle(cornerRadius: theme.radius, style: .circular))
            .contextMenu {
                if let url = card.url { Button("Abrir") { openURL(url) } }
                if !card.isRunning { Button("Hecho") { afterMenu { keepingFocus { model.finishTask(card.id) } } } }
            }
    }

    private var ink2: Color { theme.paint(card.tone).ink2 }

    /// En Grande el aire del botón no cambia aunque la ventana sea baja.
    private static func buttonPadding(_ size: StageSize) -> CGFloat? { size == .large ? 36 : nil }

    private var title: some ViewModifier { OpenAction(url: card.url) }

    private var resting: some View {
        let size = layout.size, low = layout.isLow
        let left: CGFloat, top: CGFloat, max: CGFloat, floor: CGFloat
        let w = layout.window.width, h = layout.window.height
        let line: CGFloat, lineHeight: CGFloat, bottom: CGFloat, button: CGFloat
        let edge: CGSize, padding = Self.buttonPadding(size)
        switch size {
        case .small:
            (left, top, max, floor) = (22, low ? 16 : 20, low ? 29 : min(39, 0.096 * w, 0.067 * h), 20)
            (line, lineHeight, bottom, edge, button) = (16, low ? 20 : 21, low ? 15 : 18, CGSize(width: 16, height: 16), low ? 46 : 50)
        case .medium:
            (left, top, max, floor) = (28, 28, min(52, 0.07 * w), 24)
            (line, lineHeight, bottom, edge, button) = (18, 24, 26, CGSize(width: 22, height: 22), 58)
        case .large:
            (left, top, max, floor) = (38, low ? 28 : 38, low ? min(60, 0.095 * h) : min(82, 0.068 * w), 28)
            (line, lineHeight, bottom, edge, button) = low ? (19, 25, 28, CGSize(width: 32, height: 24), 58) : (21, 29, 36, CGSize(width: 32, height: 32), 66)
        }

        let buttonWidth = PillButtonStyle.width("Empezar", height: button, padding: padding)
        let linesWidth = Swift.max(rect.width - left - buttonWidth - edge.width - 10, 110)
        // Si el título no cabe entero, ceden los renglones de abajo.
        func arrange(_ line: CGFloat, _ lineHeight: CGFloat) -> (title: TextFit.Result, lines: [TextFit.Result], lineHeight: CGFloat) {
            // Todos los renglones al mismo tamaño: el del que más haya tenido que encoger.
            func fitted(_ size: CGFloat) -> [TextFit.Result] { card.lines.map { TextFit.fit($0, size: size, min: 13, lines: 2, extraLines: 3, weight: 520, width: linesWidth) } }
            let fits = fitted(fitted(line).map(\.size).min() ?? line)
            let linesHeight = fits.reduce(0) { $0 + CGFloat($1.lines.count) * lineHeight }
            let room = rect.height - top - bottom - linesHeight - 4
            let title = TextFit.fit(card.title, size: max, min: Swift.max(max * 0.62, floor), lines: 2, extraLines: 4, weight: theme.titleWeight,
                                    extraMin: floor * 0.75, width: rect.width - left - 20, height: room, tracking: -0.026, lineHeight: 1, prefersTwo: true)
            return (title, fits, lineHeight)
        }
        var arranged = arrange(line, lineHeight)
        if arranged.title.lines.last?.hasSuffix("…") == true { arranged = arrange(14, 17) }
        let (fit, fits, spacing) = arranged

        return ZStack(alignment: .topLeading) {
            FittedText(fit: fit, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1, isHeader: true)
                .modifier(title)
                .padding(.leading, left)
                .padding(.top, top)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(fits.enumerated()), id: \.offset) { _, f in FittedText(fit: f, weight: 520, lineHeight: spacing / f.size) }
            }
            .foregroundStyle(ink2)
            .padding(.leading, left)
            .padding(.bottom, bottom)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)

            Button("Empezar") { keepingFocus { model.startTask(card.id) } }
                .buttonStyle(.pill(height: button, padding: padding))
                .focused(focus, equals: .main)
                .accessibilityLabel("Empezar: \(card.title)")
                .makesPersonaSmile()
                .padding(.trailing, edge.width)
                .padding(.bottom, edge.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
    }

    // MARK: En marcha

    private var secondsLeft: Int {
        guard let endsAt = card.endsAt else { return card.startSeconds }
        return Swift.max(0, Int(endsAt.timeIntervalSince(model.now).rounded(.up)))
    }

    private static func duration(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    private var running: some View {
        let size = layout.size, low = layout.isLow
        let minutes = (secondsLeft + 59) / 60
        let clock = String(format: "%d:%02d", minutes / 60, minutes % 60)
        let left: CGFloat, top: CGFloat, titleSize: CGFloat, titleLeft: CGFloat, titleBottom: CGFloat, button: CGFloat
        let edge: CGSize, padding = Self.buttonPadding(size)
        var q: CGFloat
        let w = layout.window.width, h = layout.window.height
        switch size {
        case .small:
            q = min(0.42 * w, 0.295 * h)
            (left, top, titleLeft) = (18, 14, 22)
            (titleSize, titleBottom, button, edge) = (min(27, 0.066 * w), 88, 50, CGSize(width: 16, height: 16))
        case .medium:
            q = min(0.3 * w, 0.41 * h)
            (left, top, titleLeft) = (22, q * 0.02 + 14, 28)
            (titleSize, titleBottom, button, edge) = (min(34, 0.045 * w), 30, 58, CGSize(width: 22, height: 22))
        case .large:
            q = low ? 0.37 * h : min(0.28 * w, 0.45 * h)
            (left, top, titleLeft) = (30, 22, 38)
            (titleSize, titleBottom, button, edge) = low ? (36, 36, 58, CGSize(width: 32, height: 24)) : (44, 44, 66, CGSize(width: 32, height: 32))
        }
        let natural = TextFit.width(clock, font: AppFont.ctFont(q, theme.clockWeight, width: 92), tracking: -0.03 * q)
            + TextFit.width("h", font: AppFont.ctFont(q * 0.3, 620)) + q * 0.05
        if natural > rect.width - 2 * left { q *= (rect.width - 2 * left) / natural }
        let digitsWidth = Swift.min(natural, rect.width - 2 * left)

        let small = size == .small
        let buttonsWidth = PillButtonStyle.width("Dejarlo", height: button, padding: padding) + PillButtonStyle.width("Hecho", height: button, padding: padding) + 10
        let titleWidth = small ? rect.width - titleLeft - 16 : rect.width - titleLeft - buttonsWidth - edge.width - 16
        let fit = TextFit.fit(card.title, size: titleSize, min: Swift.min(titleSize, 19), lines: 2, extraLines: 3, weight: theme.titleWeight,
                              width: titleWidth, height: rect.height - titleBottom - (top + q * 0.84) - 14, tracking: -0.026, lineHeight: 1.05)
        let besideDigits = rect.width - left - digitsWidth - edge.width - 12

        return ZStack(alignment: .topLeading) {
            Button(action: toggleAdjuster) {
                ClockText(clock: clock, size: q, weight: theme.clockWeight, ink: theme.paint(card.tone).ink, lineHeight: 0.95, beats: true,
                          unit: "h", unitGap: size == .small ? 0.08 : 0.16)
                    .personaSlot(.rest)
                    .contentShape(Rectangle())
                    .modifier(WatchedFocus())
            }
            .buttonStyle(.plain)
            .focusShape(RoundedRectangle(cornerRadius: 16, style: .circular))
            .accessibilityLabel("Quedan \(Self.duration(minutes))")
            .accessibilityHint("Cambia tu cálculo")
            .padding(.leading, left)
            .padding(.top, top)

            if adjusting {
                adjuster(minutes: card.minutes)
                    .frame(width: small ? rect.width - titleLeft - 16 : Swift.max(besideDigits, 170), alignment: .leading)
                    .padding(.leading, small ? titleLeft : rect.width - edge.width - Swift.max(besideDigits, 170))
                    .padding(.top, small ? top + q * 0.9 : top + q * 0.28)
            }

            if !(adjusting && small) {
                FittedText(fit: fit, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.05, isHeader: true)
                    .modifier(title)
                    .padding(.leading, titleLeft)
                    .padding(.bottom, titleBottom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }

            HStack(spacing: 10) {
                Button("Dejarlo") { keepingFocus { model.leaveTask() } }
                    .buttonStyle(.pill(.soft, height: button, padding: padding, fills: small))
                    .focused(focus, equals: .other)
                Button("Hecho") { keepingFocus { model.finishTask(card.id) } }
                    .buttonStyle(.pill(height: button, padding: padding, fills: small))
                    .focused(focus, equals: .main)
                    .makesPersonaSmile()
            }
            .padding(.horizontal, edge.width)
            .padding(.bottom, edge.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
    }

    /// El cálculo de la persona, de 15 en 15.
    private func adjuster(minutes: Int?) -> some View {
        let current = minutes ?? (card.startSeconds + 59) / 60
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button("\u{2212}15") { model.setMinutes(Swift.max(current - 15, 15), task: card.id) }
                    .buttonStyle(.pill(.soft))
                    .disabled(current <= 15)
                    .accessibilityLabel("Quitar 15 minutos")
                Button("+15") { model.setMinutes(current + 15, task: card.id) }
                    .buttonStyle(.pill(.soft))
                    .accessibilityLabel("Sumar 15 minutos")
            }
            Text(minutes.map { "Tu cálculo: \(Self.duration($0))" } ?? "¿Cuánto calculas?")
                .font(.app(14, 560))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(ink2)
        }
    }
}

/// El título abre la tarea donde esté.
private struct OpenAction: ViewModifier {
    var url: URL?
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content
            .onTapGesture { if let url { openURL(url) } }
            .accessibilityActions { if let url { Button("Abrir") { openURL(url) } } }
    }
}

// MARK: - Quien espera

private struct TodayWaitingCard: View {
    var model: WindowModel
    var card: WaitingCard
    var more: Int
    var layout: TodayLayout
    var rect: CGRect
    var swap: TodaySwap
    var focus: FocusState<TodayFocus?>.Binding
    /// Su botón es el principal de la pantalla: no hay tarea.
    var isMain: Bool
    var keepingFocus: (() -> Void) -> Void
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @Environment(\.showsHover) private var showsHover
    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    /// Con la cuenta atrás en marcha, los segundos que quedan de verdad.
    private var detail: String {
        let left = model.outbox.secondsLeft
        guard card.action == .undoSend, left > 0 else { return card.detail }
        return "\(left == 1 ? "Queda" : "Quedan") \(left) s."
    }

    /// Los avisos del envío se parten como en el prototipo: «Enviando la respuesta | a García», «No se ha enviado | la respuesta a García».
    private var title: String {
        card.title.replacingOccurrences(of: "Enviando la respuesta ", with: "Enviando\u{a0}la\u{a0}respuesta ")
            .replacingOccurrences(of: " la respuesta a ", with: " la\u{a0}respuesta a\u{a0}")
    }

    private var mailID: String? { if case .reply(let id) = card.action { id } else { nil } }

    private struct Metrics {
        var title: CGFloat, floor: CGFloat, leading: CGFloat, left: CGFloat, top: CGFloat
        var detail: CGFloat, detailLine: CGFloat, button: CGFloat, buttonFont: CGFloat?, buttonPadding: CGFloat?
    }

    private var metrics: Metrics {
        let low = layout.isLow, big = layout.isWaitingBig
        let window = layout.window.width
        switch layout.size {
        case .small:
            if big { return Metrics(title: min(32, 0.08 * window), floor: 19, leading: 1.05, left: 22, top: 20, detail: 16, detailLine: 24, button: 50, buttonFont: nil, buttonPadding: nil) }
            return Metrics(title: min(18, 0.045 * window), floor: 15, leading: 1.16, left: 22, top: 0, detail: 0, detailLine: 0, button: 46, buttonFont: 16, buttonPadding: 18)
        case .medium:
            if big { return Metrics(title: min(39, 0.0515 * window), floor: 24, leading: 1.05, left: 28, top: 28, detail: 18, detailLine: 24, button: 58, buttonFont: nil, buttonPadding: nil) }
            return Metrics(title: min(25, 0.034 * window), floor: 17, leading: 1.08, left: 24, top: low ? 20 : 24, detail: 16, detailLine: 21, button: low ? 42 : 46, buttonFont: nil, buttonPadding: nil)
        case .large:
            if big { return Metrics(title: min(64, 0.0515 * window), floor: 30, leading: 1.05, left: 38, top: 38, detail: 21, detailLine: 29, button: 66, buttonFont: nil, buttonPadding: nil) }
            return Metrics(title: low ? 28 : min(36, 0.0295 * window), floor: 21, leading: 1.06, left: 32, top: low ? 24 : 32, detail: low ? 16 : 18, detailLine: low ? 21 : 23, button: low ? 46 : 52, buttonFont: low ? 17 : 18, buttonPadding: low ? 22 : 26)
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            BlockBackground(tone: .pink).place(rect)
            face
                .id(card.title + card.actionTitle)
                .transition(swap.words)
                .personaSlot(.interest)
                .place(rect)
                // De la tarjeta pequeña a la grande.
                .id(layout.isWaitingBig)
                .transition(swap.text)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Espera tu respuesta")
        .accessibilityActions {
            if card.canDismiss { Button("Ya está") { model.dismiss(card) } }
            if let mailID { Button("Luego") { model.snooze(mailID) } }
        }
    }

    private var face: some View {
        let m = metrics
        return Group { if layout.size == .small && !layout.isWaitingBig { row(m) } else { column(m) } }
            .foregroundStyle(theme.paint(.pink).ink)
            .frame(width: rect.width, height: rect.height, alignment: .topLeading)
            .overlay(alignment: extrasAlignment) { extras }
            .contentShape(RoundedRectangle(cornerRadius: theme.radius, style: .circular))
            .onHover { isHovering = $0 }
            .contextMenu {
                if card.canDismiss { Button("Ya está") { afterMenu { model.dismiss(card) } } }
                if let mailID { Button("Luego") { afterMenu { model.snooze(mailID) } } }
            }
    }

    private func mainButton(_ m: Metrics) -> some View {
        Button(card.actionTitle) { keepingFocus { model.act(on: card) } }
            .buttonStyle(.pill(.soft, height: m.button, fontSize: m.buttonFont, padding: m.buttonPadding))
            .focused(focus, equals: isMain ? .main : .other)
    }

    private func buttonWidth(_ m: Metrics) -> CGFloat {
        PillButtonStyle.width(card.actionTitle, height: m.button, fontSize: m.buttonFont, padding: m.buttonPadding)
    }

    /// Pequeña y con tarea: una fila, título y botón.
    private func row(_ m: Metrics) -> some View {
        let button = min(buttonWidth(m), rect.width * 0.45)
        let fit = TextFit.fit(title, size: m.title, min: 14, lines: 2, extraLines: 4, weight: theme.titleWeight,
                              width: rect.width - m.left - button - 16 - 8 - (more > 0 ? 42 : 0), height: rect.height - 12, tracking: -0.026, lineHeight: m.leading,
                              prefersTwo: true)
        return HStack(spacing: 8) {
            FittedText(fit: fit, weight: theme.titleWeight, tracking: -0.026, lineHeight: m.leading, isHeader: true)
            Spacer(minLength: 0)
            if more > 0 { count }
            mainButton(m).frame(maxWidth: button)
        }
        .padding(.leading, m.left)
        .padding(.trailing, 16)
        .frame(maxHeight: .infinity)
        .accessibilityHint(detail)
    }

    private func column(_ m: Metrics) -> some View {
        let size = layout.size, big = layout.isWaitingBig
        let ink2 = theme.paint(.pink).ink2
        // Dónde va el botón, y el detalle: debajo del título o al pie, junto al botón.
        let detailAtBottom = big || size == .large
        let buttonLeft = size == .medium && !big
        let edgeX: CGFloat, edgeY: CGFloat, detailBottom: CGFloat
        switch size {
        case .small: (edgeX, edgeY, detailBottom) = (16, 16, 24)
        case .medium: (edgeX, edgeY, detailBottom) = big ? (22, 22, 26) : (m.left, layout.isLow ? 16 : 22, 0)
        case .large: (edgeX, edgeY, detailBottom) = big ? (32, 32, 36) : (28, layout.isLow ? 20 : 28, layout.isLow ? 32 : 42)
        }

        // Con «+2» arriba a la derecha, el título le deja sitio.
        let titleRight: CGFloat = more > 0 && extrasAlignment == .topTrailing ? 48 : size == .small ? 16 : 14
        let buttonTop = rect.height - edgeY - m.button
        var detailWidth = detailAtBottom ? rect.width - m.left - buttonWidth(m) - edgeX - 12 : rect.width - m.left - 14
        if big && size != .small { detailWidth = min(detailWidth, m.detail * 11.5) }
        detailWidth = max(detailWidth, 100)
        let detailFit = TextFit.fit(detail, size: m.detail, min: 13, lines: detailAtBottom ? 3 : 1, extraLines: detailAtBottom ? 4 : 2, weight: 520, width: detailWidth)
        let room = detailAtBottom ? min(buttonTop, rect.height - detailBottom - CGFloat(detailFit.lines.count) * m.detailLine) - m.top - (size == .small ? 2 : 8)
                                  : buttonTop - m.top - 8 - CGFloat(detailFit.lines.count) * detailFit.size * 1.3
        let fit = TextFit.fit(title, size: m.title, min: m.floor, lines: 2, extraLines: 4, weight: theme.titleWeight,
                                extraMin: m.floor * 0.8, width: rect.width - m.left - titleRight, height: room, tracking: -0.026, lineHeight: m.leading,
                                prefersTwo: true)
        let titleBottom = m.top + CGFloat(fit.lines.count) * fit.size * m.leading
        // El prototipo lo deja en 86; con un título más largo, baja.
        let under = max(titleBottom + 8, size != .medium ? 0 : layout.isLow ? 80 : 86)
        let underHeight = CGFloat(detailFit.lines.count) * detailFit.size * 1.3
        let underTop = min(under, buttonTop - 2 - underHeight)

        return ZStack(alignment: .topLeading) {
            FittedText(fit: fit, weight: theme.titleWeight, tracking: -0.026, lineHeight: m.leading, isHeader: true)
                .padding(.leading, m.left)
                .padding(.top, m.top)

            if detailAtBottom {
                FittedText(fit: detailFit, weight: 520, lineHeight: m.detailLine / detailFit.size)
                    .foregroundStyle(ink2)
                    .padding(.leading, m.left)
                    .padding(.bottom, detailBottom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            } else {
                FittedText(fit: detailFit, weight: 520, lineHeight: 1.3)
                    .foregroundStyle(ink2)
                    .padding(.leading, m.left)
                    .padding(.top, underTop)
            }

            mainButton(m)
                .padding(.leading, buttonLeft ? edgeX : 0)
                .padding(.trailing, buttonLeft ? 0 : edgeX)
                .padding(.bottom, edgeY)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: buttonLeft ? .bottomLeading : .bottomTrailing)
        }
    }

    // MARK: Cuántas más, «Luego» y «Ya está»

    private var extrasAlignment: Alignment { layout.size == .medium && !layout.isWaitingBig ? .bottomTrailing : .topTrailing }

    /// Lo que no está en el prototipo y los datos de verdad piden. En un menú, que sale al señalar o con el teclado: sueltos,
    /// «Luego» y «Ya está» tapaban el botón en los anchos intermedios.
    @ViewBuilder private var extras: some View {
        // En la fila de Pequeña no hay sitio: quedan en el menú contextual y en VoiceOver, y la cuenta va junto al botón.
        if layout.size != .small || layout.isWaitingBig {
            let medium = extrasAlignment == .bottomTrailing
            // Casi transparente para que el teclado lo siga encontrando.
            let hidden: Double = isRendering ? 0 : 0.001
            let visible = isHovering || isFocused || showsHover
            HStack(spacing: 6) {
                if card.canDismiss || mailID != nil { options.opacity(visible ? 1 : hidden) }
                if more > 0 { count }
            }
            .fixedSize()
            .padding(.trailing, medium ? 16 : 12)
            .padding(medium ? .bottom : .top, medium ? (layout.isLow ? 26 : 34) : 10)
            .animation(isRendering ? nil : .easeOut(duration: 0.15), value: visible)
        }
    }

    private var options: some View {
        Menu {
            if let mailID { Button("Luego") { model.snooze(mailID) } }
            if card.canDismiss { Button("Ya está") { model.dismiss(card) } }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(theme.softInk)
                .frame(width: 32, height: 22)
                .background(theme.soft, in: Capsule(style: .circular))
                .contentShape(Capsule(style: .circular))
                .focusShape(Capsule(style: .circular))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .focused($isFocused)
        .accessibilityLabel("Más opciones")
    }

    private var count: some View {
        Text("+\(more)")
            .font(.app(13, 660))
            .foregroundStyle(theme.paint(.pink).ink2)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(theme.soft, in: Capsule(style: .circular))
            .accessibilityLabel(more == 1 ? "Espera 1 cosa más" : "Esperan \(more) cosas más")
    }
}
