import NimbusCore
import NimbusWeather
import SwiftUI

// El tiempo: la ventana es una ventana. El cielo y el arco van detrás del personaje (`WeatherBackdrop`); aquí, lo de encima.
// Las medidas son las de `tiempo.css` y `tiempo.js`.

extension EnvironmentValues {
    /// Solo para `--render` y las pruebas: la pantalla en un estado concreto.
    @Entry var weatherPreview = WeatherPreview()
}

struct WeatherPreview {
    /// El minuto al que está el sol. Nil: ahora.
    var minute: Int?
    var showsPanel = false
    var search: CitySearch?
    /// Para medir el contraste: la pantalla sin sus letras.
    var hidesInk = false
}

/// Las caras de cada clima y de cada hora.
enum WeatherMood {
    static func night(_ m: Double, sunrise: Double, sunset: Double) -> Double {
        SkyMath.smooth(0, 1, (m - sunset + 5) / 70) + SkyMath.smooth(0, 1, (sunrise - 10 - m) / 45)
    }
    static func dusk(_ m: Double, sunrise: Double, sunset: Double) -> Double {
        max(SkyMath.clamp(1 - abs(m - sunset + 12) / 80), SkyMath.clamp(1 - abs(m - sunrise - 8) / 60))
    }
    /// Con sol o con nieve, media sonrisa. Los ojos no se entornan nunca: a medio cerrar parecen de preocupación.
    static func isContent(_ sky: Sky?, _ m: Double, sunrise: Double, sunset: Double) -> Bool {
        sky == .snow || sky == .clear && m > sunrise + 40 && m < sunset - 20
    }
    /// El reflejo del cielo sobre el cuerpo.
    static func reflection(_ sky: Sky?, dusk: Double, night: Double) -> Color {
        let hex: UInt32 = switch sky {
        case .clear: 0x8dbcf2
        case .partlyCloudy: 0xa3c0e0
        case .cloudy, nil: 0xaeb8c3
        case .rain: 0x8597a8
        case .storm: 0x66758c
        case .fog: 0xc4c8c6
        case .snow: 0xd3dde6
        }
        return PersonaPalette.RGB(hex).mixed(PersonaPalette.RGB(0xff9d5c), dusk * 0.8).mixed(PersonaPalette.RGB(0x46587f), min(night, 1) * 0.8).color
    }
}

struct WeatherView: View {
    var model: WindowModel
    @State private var ownHand = WeatherHand()
    /// En el iPad la comparte con la talla vertical: girar no pierde la hora arrastrada.
    @Environment(\.sharedWeatherHand) private var sharedHand
    private var hand: WeatherHand { sharedHand ?? ownHand }
    @State private var grab: CGFloat?
    /// El anillo del sol solo sale si se ha llegado con el teclado: no al abrir la ventana ni al arrastrarlo.
    @State private var usesKeyboard = false
    @State private var isOverSun = false
    @State private var showsPanel = false
    /// El panel se ha abierto para escribir una ciudad, y no para usar la ubicación.
    @State private var startsWriting = true
    @State private var isRetrying = false
    @State private var putToSleep = false
    @Environment(\.weatherPreview) private var preview
    @Environment(\.stageShift) private var shift
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.piecePhase) private var phase
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Focus?

    private enum Focus: Hashable { case sun, place }

    var body: some View {
        GeometryReader { proxy in
            let size = CGSize(width: proxy.size.width, height: proxy.size.height + shift)
            Group {
                if case .ready(let ready) = model.weatherBoard {
                    day(ready, size)
                } else {
                    nothing(model.weatherBoard, size)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .coordinateSpace(.named("weather"))
            .offset(y: -shift)
        }
        .onAppear(perform: enter)
        .onChange(of: model.weatherState) { model.rememberWeather() }
        // Al irse, y no al desaparecer: 210 ms después el personaje ya es de la otra pantalla.
        .onChange(of: phase) { _, phase in if phase == .leaving { leave() } }
        .onChange(of: reduceMotion || isRendering, initial: true) { _, still in hand.isInstant = still }
        .onDisappear {
            // En el iPad, girarlo cambia de talla: el sol y la búsqueda siguen en la otra.
            guard sharedHand == nil || model.screen != .weather else { return }
            hand.stop()
            model.citySearch.cancel()
        }
    }

    private var isPanelShown: Bool { showsPanel || preview.showsPanel }
    private var agentName: String { model.app.settings.agentName.isEmpty ? "Bob-0" : model.app.settings.agentName }

    private func enter() {
        model.rememberWeather()
        hand.isInstant = reduceMotion || isRendering
        // Con una hora ya arrastrada (se ha girado el iPad), se queda.
        if case .ready(let ready) = model.weatherBoard, sharedHand?.chosen == nil, sharedHand?.isHere != true { hand.arrive(ready.today) }
        sharedHand?.isHere = true
        // Y el panel que estuviera abierto, también.
        if let writing = sharedHand?.panelWriting { openPanel(writing: writing) }
    }

    private func leave() {
        hand.stop()
        // Al cambiar de pantalla, el sol vuelve al reloj.
        sharedHand?.reset()
        sharedHand?.isHere = false
        sharedHand?.panelWriting = nil
        model.citySearch.cancel()
        showsPanel = false
        model.escape = nil
        model.persona.tint = nil
        model.persona.content(false)
        wake()
    }

    private func wake() {
        guard putToSleep else { return }
        putToSleep = false
        Task { await model.persona.wake() }
    }

    // MARK: El día

    private func shownMinute(_ today: WeatherToday) -> Double {
        preview.minute.map(Double.init) ?? hand.minute(today)
    }

    @ViewBuilder private func day(_ ready: WeatherBoard.Ready, _ size: CGSize) -> some View {
        let today = ready.today
        let layout = WeatherLayout(width: size.width, height: size.height, gap: theme.gap, themeRadius: theme.radius, shift: shift,
                                   sunrise: today.sunrise, sunset: today.sunset, first: today.first, last: today.last)
        let m = shownMinute(today)
        // La hora que se dice: en pasos de cinco, y la de ahora en cuanto se está al lado.
        let spoken = abs(m - Double(today.now)) < 3 ? today.now : Int((m / 5).rounded()) * 5
        let sky = today.sky(at: spoken)
        let degrees = today.temperature(at: spoken).map { "\(String($0).replacingOccurrences(of: "-", with: "−"))°" }
        let phrase = today.phrase(at: spoken)
        let isNow = spoken == today.now
        let scene = sky.map { makeScene($0, at: m, today, layout, place: ready.place) }
        let ink = WeatherInk(isDark: scene?.usesDarkInk ?? false, isLightLook: scheme != .dark, isBlue: sky == .clear || sky == .partlyCloudy)
        let when = isNow ? ready.readAt ?? "Ahora" : WeatherToday.clock(spoken)

        let widest = (today.first...today.last).lazy.filter { $0 % 60 == 0 }.compactMap { today.temperature(at: $0) } + [today.temperature(at: today.now)].compactMap { $0 }
        let ratio = widest.map { TextFit.width("\($0)°".replacingOccurrences(of: "-", with: "−"), font: SkyText.tabular(AppFont.ctFont(100, theme.clockWeight, width: 92)), tracking: -3) / 100 }.max() ?? 1.44
        let (numbers, headline) = fitDice(phrase, ratio: ratio, layout)
        let digits = degrees.map { digitsLine($0, layout, numbers) }
        let headlineLines = headlineTexts(headline, layout, numbers)
        let diceTop = numbers.base + layout.diceTopGap
        let chip = chipText(when, sky, isNow: isNow, isOld: ready.readAt != nil, layout, numbers)
        let chipTop = diceTop + (layout.size == .small ? max(60, CGFloat(headline.lines.count) * headline.size * 1.11) : CGFloat(headline.lines.count) * layout.headlineLine) + layout.diceGap

        let texts = headlineLines.map { line in
            CGRect(x: line.x, y: line.baseline - line.size * 0.8, width: TextFit.width(line.text, font: AppFont.ctFont(line.size, theme.titleWeight)), height: line.size)
        }
        let marks = layout.marks(planRows(today, large: layout.size == .large), now: Double(spoken), numbers: numbers,
                                 avoiding: [CGRect(x: layout.placeLeft, y: layout.placeTop, width: 180, height: 42)] + texts)

        ZStack(alignment: .topLeading) {
            Color.clear
                .preference(key: StageChromeKey.self, value: StageChrome(
                    backdrop: backdrop(scene, ink, at: m, sky: sky, today, layout, numbers, headline),
                    ink: ink.glassText, veil: ink.navVeil, glass: ink.navGlass, glassScheme: ink.isPale ? .light : .dark))

            // Arrastrar por la propia línea.
            Color.clear
                .contentShape(arcShape(layout))
                .gesture(arcDrag(today, layout))
                .accessibilityHidden(true)

            // Encima de la línea: el arco pasa por detrás de la cabeza.
            head(layout)

            if !preview.hidesInk {
                Group {
                    if let digits { SkyTextCanvas(lines: [digits], ink: ink.sky, isDarkInk: ink.isDark) }
                }
                .opacity(isPanelShown ? 0.16 : 1)
                .piece(0)
                SkyTextCanvas(lines: headlineLines, ink: ink.sky, isDarkInk: ink.isDark)
                    .opacity(isPanelShown ? 0.16 : 1)
                    .piece(1)
            }

            // Lo que se dice, para VoiceOver.
            Color.clear
                .frame(width: max(numbers.box.width, 120), height: max(chipTop - numbers.box.minY, 40))
                .accessibilityElement()
                .accessibilityLabel(summary(when, degrees: today.temperature(at: spoken), sky: sky, phrase: phrase, place: ready.place))
                .accessibilityAddTraits(.isHeader)
                .accessibilitySortPriority(8)
                .position(x: numbers.x + max(numbers.box.width, 120) / 2, y: (numbers.box.minY + chipTop) / 2)
                .allowsHitTesting(false)

            chipView(chip, isNow: isNow, today, layout, ink)
                .offset(x: numbers.x, y: chipTop)
                .piece(1)
                .accessibilitySortPriority(7)

            ForEach(marks) { mark in planMark(mark, today, layout, ink) }

            sunControl(today, layout, m: m, value: summary(when, degrees: today.temperature(at: spoken), sky: sky, phrase: phrase, place: nil), ink)

            sheet(ready, layout, ink).piece(2)

            placeButton(ready.place, layout, ink)
        }
        .task(id: moodKey(sky, m, today)) { await react(sky, m, today) }
        .onChange(of: today.dayStart, initial: true) { hand.dayChanged(to: today) }
    }

    private func makeScene(_ sky: Sky, at m: Double, _ today: WeatherToday, _ layout: WeatherLayout, place: WeatherPlace) -> SkyScene {
        let isDay = today.isDay(at: m)
        let point = layout.point(m)
        var sun = point
        if !today.hasSunTimes && !isDay {
            sun = CGPoint(x: point.x, y: layout.height * 2)
        } else if m > Double(today.sunset) {
            sun = CGPoint(x: layout.x1 + (m - Double(today.sunset)) * 0.3, y: layout.horizon + (m - Double(today.sunset)) * 1.2)
        } else if m < Double(today.sunrise) {
            sun = CGPoint(x: layout.x0 - (Double(today.sunrise) - m) * 0.3, y: layout.horizon + (Double(today.sunrise) - m) * 1.2)
        }
        return SkyScene(sky: sky, minute: m, sunAltitude: today.altitude(at: m), sun: sun, moon: isDay ? nil : point,
                        moonPhase: Astronomy.moonPhase(today.date(at: m)))
    }

    private func backdrop(_ scene: SkyScene?, _ ink: WeatherInk, at m: Double, sky: Sky?, _ today: WeatherToday, _ layout: WeatherLayout,
                          _ numbers: WeatherLayout.Numbers, _ headline: TextFit.Result) -> WeatherBackdrop {
        let rise = Double(today.sunrise), set = Double(today.sunset)
        let night = min(1, WeatherMood.night(m, sunrise: rise, sunset: set))
        let dusk = WeatherMood.dusk(m, sunrise: rise, sunset: set) * (sky == .clear || sky == .partlyCloudy ? 1 : 0.35)
        // Sin Metal no hay más que un degradado, y donde es de noche todo el día no hay sol: entonces lo dice el punto.
        let isSeen = (sky == .clear || sky == .partlyCloudy) && SkyGPU.shared != nil
        let point = layout.point(m)
        let arcs = layout.arcs()
        let day = m <= set
        let headlineWidth = headline.lines.map { TextFit.width($0, font: AppFont.ctFont(headline.size, theme.titleWeight)) }.max() ?? 0
        let n = numbers.size
        let lightWidth = max(1.5 * n, headlineWidth)
        let filter = WeatherBackdrop.Filter(
            centre: CGPoint(x: numbers.x + lightWidth * 0.52, y: numbers.box.minY + n * 0.59),
            size: CGSize(width: max(lightWidth * 2.08, layout.size == .small ? layout.width * 1.3 : 0), height: n * 2.3),
            opacity: ink.isDark ? 0 : WeatherContrast.filter(sky, dusk: dusk, night: night))
        return WeatherBackdrop(
            scene: scene, transition: hand.isMoving ? 0 : 1.2, ink: ink, filter: filter,
            arcs: .init(day: arcs.day, night: arcs.night, dayOpacity: day ? 0.42 : 0.16,
                        nightOpacity: day ? 0.3 * SkyMath.smooth(0, 1, (m - set + 90) / 90) : 0.4),
            sun: .init(point: point, isSeen: isSeen, hole: isSeen ? (layout.size == .large ? 46 : 34) : 24),
            sheet: layout.sheet, sheetRadius: layout.sheetRadius)
    }

    // MARK: Letras

    private func digitsLine(_ text: String, _ layout: WeatherLayout, _ numbers: WeatherLayout.Numbers) -> SkyText {
        let n = numbers.size
        let font = AppFont.ctFont(n, theme.clockWeight, width: 92)
        // Lo que cada cifra deja en blanco a su izquierda, para que empiece donde la frase.
        let ink: CGFloat = text.first == "1" ? -0.09 : text.first == "−" ? -0.05 : -0.055
        // La línea base de una caja de CSS de alto 1 puesta a `base - 0,88 n`.
        let baseline = numbers.base - 0.88 * n + n / 2 + (CTFontGetAscent(font) - CTFontGetDescent(font)) / 2
        return SkyText(text: text, size: n, weight: theme.clockWeight, width: 92, tracking: -0.03, x: numbers.x + ink * n, baseline: baseline, isTabular: true)
    }

    /// Una frase de más renglones empuja las cifras hacia arriba, no la cápsula contra los días.
    private func fitDice(_ phrase: String?, ratio: CGFloat, _ layout: WeatherLayout) -> (WeatherLayout.Numbers, TextFit.Result) {
        let numbers = layout.numbers(ratio: ratio)
        let headline = headlineFit(phrase, layout, numbers)
        let extra = layout.extraHeadline(lines: headline.lines.count, size: headline.size)
        guard extra > 0 else { return (numbers, headline) }
        let raised = layout.numbers(ratio: ratio, extra: extra)
        return (raised, headlineFit(phrase, layout, raised))
    }

    private func headlineFit(_ phrase: String?, _ layout: WeatherLayout, _ numbers: WeatherLayout.Numbers) -> TextFit.Result {
        guard let phrase else { return TextFit.Result(size: layout.headlineSize, lines: []) }
        if layout.size == .small {
            let long = phrase.count > 26
            return TextFit.fit(phrase, size: long ? 24 : 27, min: 19, lines: 2, extraLines: 3, weight: theme.titleWeight,
                               width: layout.headlineWidth(numbers, lines: 2), tracking: -0.025, lineHeight: 1.11)
        }
        let room = layout.headlineWidth(numbers, lines: 1)
        return TextFit.fit(phrase, size: layout.headlineSize, min: layout.size == .large ? 34 : 25, lines: 1, extraLines: 2, weight: theme.titleWeight,
                           width: room, tracking: -0.025, lineHeight: 1.12)
    }

    private func headlineTexts(_ fit: TextFit.Result, _ layout: WeatherLayout, _ numbers: WeatherLayout.Numbers) -> [SkyText] {
        let line = layout.size == .small ? fit.size * 1.11 : fit.lines.count > 1 ? fit.size * 1.12 : layout.headlineLine
        let font = AppFont.ctFont(fit.size, theme.titleWeight)
        let top = numbers.base + layout.diceTopGap
        return fit.lines.enumerated().map { i, text in
            SkyText(text: text, size: fit.size, weight: theme.titleWeight, tracking: -0.025, x: numbers.x,
                    baseline: top + CGFloat(i) * line + line / 2 + (CTFontGetAscent(font) - CTFontGetDescent(font)) / 2)
        }
    }

    private func summary(_ when: String, degrees: Int?, sky: Sky?, phrase: String?, place: WeatherPlace?) -> String {
        let t = degrees.map { "\($0) \(abs($0) == 1 ? "grado" : "grados")" }
        let head = [when, t, sky?.label.lowercased()].compactMap { $0 }.joined(separator: ", ")
        let parts = [place.map { "El tiempo en \($0.name)" }, head, phrase?.replacingOccurrences(of: "\u{a0}", with: " ")]
        return parts.compactMap { $0 }.joined(separator: ". ")
    }

    /// «14:30, nubes y claros». Si no cabe junto a la cabeza, lo que se sabe solo aquí: la hora si no es la de ahora, y si no el cielo.
    private func chipText(_ when: String, _ sky: Sky?, isNow: Bool, isOld: Bool, _ layout: WeatherLayout, _ numbers: WeatherLayout.Numbers) -> String {
        guard let sky else { return when }
        let whole = "\(when), \(sky.label.lowercased())"
        guard layout.size == .small else { return whole }
        let room = layout.head.minX - numbers.x - 4 - (isNow ? 26 : 13 + 8 + 4 + TextFit.width("Ahora", font: AppFont.ctFont(14, 620)) + 20)
        if TextFit.width(whole, font: AppFont.ctFont(15, 520)) <= room { return whole }
        return isNow && !isOld ? sky.label : when
    }

    private func chipView(_ text: String, isNow: Bool, _ today: WeatherToday, _ layout: WeatherLayout, _ ink: WeatherInk) -> some View {
        let height = layout.chipHeight
        let font: CGFloat = layout.size == .small ? 15 : layout.size == .large ? 19 : 16
        let padding: CGFloat = layout.size == .small ? 13 : layout.size == .large ? 19 : 15
        let button: CGFloat = layout.size == .small ? 24 : layout.size == .large ? 32 : 26
        let inset = (height - button) / 2
        return HStack(spacing: layout.size == .small ? 8 : 12) {
            Text(text).font(.app(font, 520)).opacity(preview.hidesInk ? 0 : 1)
            if !isNow {
                Button { hand.go(to: Double(today.now), today); focused = .sun } label: {
                    Text("Ahora")
                        .font(.app(font - (layout.size == .large ? 2 : 1), 620))
                        .foregroundStyle(ink.onGlassText)
                        .padding(.horizontal, layout.size == .small ? 10 : 13)
                        .frame(height: button)
                        .background(ink.glassText, in: Capsule(style: .circular))
                        .contentShape(Capsule(style: .circular))
                }
                .buttonStyle(.plain)
                .focusShape(Capsule(style: .circular))
                .accessibilityLabel("Volver a ahora")
            }
        }
        .lineLimit(1)
        .fixedSize()
        .foregroundStyle(ink.glassText)
        .padding(.leading, padding)
        .padding(.trailing, isNow ? padding : inset)
        .frame(height: height)
        .background(SkyGlass(ink: ink, radius: height / 2))
    }

    // MARK: Planes

    private func planRows(_ today: WeatherToday, large: Bool) -> [(id: String, title: String, detail: String, minute: Double)] {
        today.plans.filter { $0.end > today.first && $0.start < today.last }.map { plan in
            let m = max(plan.start, today.first)
            let sky = today.sky(at: m - m % 60)
            let wet = sky == .rain || sky == .storm || sky == .snow || sky == .fog
            let detail = plan.isReserved ? "" : wet ? sky!.label.lowercased() : today.temperature(at: m).map { "\($0)°".replacingOccurrences(of: "-", with: "−") } ?? ""
            return (plan.id, WeatherToday.short(plan.title, limit: large ? 34 : 24), detail, Double(m))
        }
    }

    @ViewBuilder private func planMark(_ mark: WeatherLayout.PlanMark, _ today: WeatherToday, _ layout: WeatherLayout, _ ink: WeatherInk) -> some View {
        let plan = today.plans.first { $0.id == mark.id }
        let start = plan?.start ?? Int(mark.minute), isReserved = plan?.isReserved == true
        Button { hand.go(to: mark.minute, today); model.persona.look(at: mark.point) } label: {
            PlanDot(ink: ink.sky, isHollow: isReserved)
                .scaleEffect(mark.isPast ? 0.7 : 1)
                .opacity(mark.isCovered ? 0 : mark.isPast ? 0.55 : 1)
                .frame(width: 34, height: 34)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusShape(Circle())
        // Detrás de la cabeza, el clic es para ella.
        .allowsHitTesting(!mark.isCovered)
        .accessibilityLabel([mark.title, isReserved ? "reservado" : "", "\(start / 60 == 1 ? "a la" : "a las") \(WeatherToday.clock(start))", mark.detail].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilitySortPriority(5)
        .position(mark.point)
        .piece(1)

        if let box = mark.label {
            // El letrero repite el punto: para el teclado y VoiceOver ya está el punto.
            Button { hand.go(to: mark.minute, today); model.persona.look(at: mark.point) } label: {
                HStack(spacing: 3) {
                    Text(mark.title).font(.app(layout.planLabelSize, 660))
                    if !mark.detail.isEmpty { Text(" " + mark.detail).font(.app(layout.planLabelSize, 520)) }
                }
                .opacity(preview.hidesInk ? 0 : 1)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(ink.glassText)
                .frame(width: box.width, height: box.height)
                .background(SkyGlass(ink: ink, radius: box.height / 2))
                .contentShape(Capsule(style: .circular))
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            .focusable(false)
            .position(x: box.midX, y: box.midY)
            .piece(1)
        }
    }

    // MARK: El sol

    private func arcShape(_ layout: WeatherLayout) -> Path {
        let arcs = layout.arcs()
        var line = Path()
        line.addLines(arcs.day)
        if arcs.night.count > 1 { line.addLines(arcs.night) }
        return line.strokedPath(StrokeStyle(lineWidth: 44, lineCap: .round))
    }

    private func arcDrag(_ today: WeatherToday, _ layout: WeatherLayout) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("weather"))
            .onChanged { value in
                usesKeyboard = false
                focused = .sun
                let minute = layout.minute(x: value.location.x)
                // Un clic lleva el sol; a partir de ahí, va pegado al puntero.
                if value.translation == .zero { hand.go(to: minute, today, duration: 0.26) } else { hand.drag(to: minute, today) }
            }
            .onEnded { value in
                if value.translation == .zero { hand.drag(to: layout.minute(x: value.location.x), today) }
                hand.release(today)
            }
    }

    /// Se puede coger: el anillo lo dice al señalarlo y al llegar con el teclado.
    private func ring(_ ink: WeatherInk) -> some View {
        let isFocused = focused == .sun && usesKeyboard
        let isShown = isFocused || isOverSun || grab != nil
        return Circle().strokeBorder(theme.isLight && isFocused ? theme.focus : ink.sky, lineWidth: isFocused ? 3 : 2)
            .opacity(isFocused ? 1 : isShown ? 0.8 : 0)
            .animation(.easeOut(duration: 0.25), value: isOverSun)
    }

    private static let hourKeys: Set<KeyEquivalent> = [.leftArrow, .rightArrow, .upArrow, .downArrow, .pageUp, .pageDown, .home, .end]

    private func sunDrag(_ today: WeatherToday, _ layout: WeatherLayout, m: Double) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("weather"))
            .onChanged { value in
                let offset = grab ?? layout.point(m).x - value.startLocation.x
                grab = offset
                hand.drag(to: layout.minute(x: value.location.x + offset), today)
                usesKeyboard = false
                focused = .sun
            }
            .onEnded { _ in
                hand.release(today)
                grab = nil
            }
    }

    private func sunControl(_ today: WeatherToday, _ layout: WeatherLayout, m: Double, value: String, _ ink: WeatherInk) -> some View {
        Circle().fill(Color.white.opacity(0.001))
            .overlay { ring(ink) }
            .frame(width: 48, height: 48)
            .contentShape(Circle().inset(by: -10))
            .focusable()
            .focusEffectDisabled()
            .focused($focused, equals: .sun)
            .onHover { isOverSun = $0 }
            #if os(macOS)
            .pointerStyle(grab == nil ? .grabIdle : .grabActive)
            #endif
            .onChange(of: focused) { _, new in
                #if os(macOS)
                let isKey = NSApp.currentEvent?.type == .keyDown
                usesKeyboard = isKey && new == .sun
                #else
                // Con el dedo no hay evento que mirar: el anillo sale con la primera flecha (`onKeyPress`).
                if new != .sun { usesKeyboard = false }
                #endif
            }
            // Lo que mira la cabeza cuando nadie mueve el ratón.
            .personaSlot(.rest)
            .onKeyPress(keys: Self.hourKeys, phases: [.down, .repeat]) { press in
                usesKeyboard = true
                key(press.key, today)
                return .handled
            }
            .gesture(sunDrag(today, layout, m: m))
            .simultaneousGesture(TapGesture(count: 2).onEnded { hand.go(to: Double(today.now), today) })
            .accessibilityElement()
            .accessibilityLabel("Hora del día")
            .accessibilityValue(value)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: hand.step(15, today)
                case .decrement: hand.step(-15, today)
                @unknown default: break
                }
            }
            .accessibilitySortPriority(6)
            .position(layout.point(m))
    }

    private func key(_ key: KeyEquivalent, _ today: WeatherToday) {
        switch key {
        case .rightArrow, .upArrow: hand.step(15, today)
        case .leftArrow, .downArrow: hand.step(-15, today)
        case .pageUp: hand.step(60, today)
        case .pageDown: hand.step(-60, today)
        case .home: hand.go(to: Double(today.first), today, duration: 0.2)
        case .end: hand.go(to: Double(today.last), today, duration: 0.2)
        default: break
        }
    }

    // MARK: La cabeza y el ánimo

    private func head(_ layout: WeatherLayout) -> some View {
        Button { model.ask() } label: { Color.clear.contentShape(Ellipse()) }
            .buttonStyle(.plain)
            .focusShape(Ellipse())
            .accessibilityLabel("Hablar con \(agentName)")
            .accessibilitySortPriority(1)
            .personaSlot(.peek)
            .frame(width: layout.head.width, height: layout.head.height)
            .position(x: layout.head.midX, y: layout.head.midY)
    }

    private struct Mood: Equatable {
        var sky: Sky?
        var isAsleep: Bool
        var dusk: Int
        var night: Int
    }

    private func moodKey(_ sky: Sky?, _ m: Double, _ today: WeatherToday) -> Mood {
        let rise = Double(today.sunrise), set = Double(today.sunset)
        let dusk = WeatherMood.dusk(m, sunrise: rise, sunset: set), night = WeatherMood.night(m, sunrise: rise, sunset: set)
        return Mood(sky: sky, isAsleep: night > 0.9, dusk: Int(dusk * 5), night: Int(min(night, 1) * 5))
    }

    private func react(_ sky: Sky?, _ m: Double, _ today: WeatherToday) async {
        guard phase != .leaving, model.screen == .weather else { return }
        let rise = Double(today.sunrise), set = Double(today.sunset)
        let mood = moodKey(sky, m, today)
        model.persona.tint = WeatherMood.reflection(sky, dusk: Double(mood.dusk) / 5, night: Double(mood.night) / 5)
        if mood.isAsleep {
            if !isRendering { try? await Task.sleep(for: .milliseconds(650)) }
            guard !Task.isCancelled, !model.persona.isAsleep else { return }
            putToSleep = true
            if isRendering { model.persona.fallAsleep(over: 0) } else { model.persona.sleep() }
            return
        }
        if model.persona.isAsleep { await model.persona.wake() }
        putToSleep = false
        guard model.screen == .weather else { return }
        model.persona.content(WeatherMood.isContent(sky, m, sunrise: rise, sunset: set))
        // Con lluvia o tormenta mira al cielo.
        if sky == .storm || sky == .rain { model.persona.look(at: CGPoint(x: 0, y: 0), for: 2) }
    }

    // MARK: La lámina de los días

    private func sheet(_ ready: WeatherBoard.Ready, _ layout: WeatherLayout, _ ink: WeatherInk) -> some View {
        let rect = layout.sheet
        let large = layout.size == .large, small = layout.size == .small
        let glyph: CGFloat = small ? 26 : large ? 42 : 32
        let name: CGFloat = small ? 14 : large ? 18 : 15
        let high: CGFloat = small ? 20 : large ? 33 : 24
        let nameLine: CGFloat = small ? 18 : large ? 23 : 19
        let highLine: CGFloat = small ? 23 : large ? 37 : 27
        let row: CGFloat = large ? 68 : 52
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                // Como `space-around`: el mismo aire a los dos lados de cada día.
                ForEach(ready.days) { day in
                    Spacer(minLength: 0)
                    HStack(spacing: small ? (layout.width < 420 ? 4 : 6) : large ? 16 : 11) {
                        if let sky = day.sky { SkyGlyph(sky: sky, size: glyph, cloud: ink.cloud, sun: ink.sun, water: ink.water) }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(day.name).font(.app(name, 520)).minimumScaleFactor(0.75).frame(height: nameLine)
                            if let t = day.high {
                                Text("\(t)°".replacingOccurrences(of: "-", with: "−")).font(.app(high, 640)).tracking(-0.02 * high).frame(height: highLine)
                            }
                        }
                    }
                    .lineLimit(1)
                    .opacity(preview.hidesInk ? 0 : 1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel([day.name, day.sky?.label.lowercased(), day.high.map { "máxima \($0) \(abs($0) == 1 ? "grado" : "grados")" }].compactMap { $0 }.joined(separator: ", "))
                    Spacer(minLength: 0)
                }
            }
            .frame(height: row)
            .padding(.horizontal, small ? (layout.width < 420 ? 4 : 7) : large ? 24 : 14)
            Spacer(minLength: 0)
            credit(layout, ink).opacity(preview.hidesInk ? 0 : 1)
                .padding(.bottom, large ? 16 : small ? 9 : 11)
        }
        .padding(.top, small ? 12 : large ? 18 : 14)
        .frame(width: rect.width, height: rect.height)
        .foregroundStyle(ink.glassText)
        .background(SkyGlass(ink: ink, radius: layout.sheetRadius, head: layout.head.offsetBy(dx: -rect.minX, dy: -rect.minY),
                             behind: theme.body))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Próximos días")
        .accessibilitySortPriority(3)
        .position(x: rect.midX, y: rect.midY)
    }

    /// La licencia pide el enlace junto a los datos. Con el ejemplo no hay datos de nadie.
    @ViewBuilder private func credit(_ layout: WeatherLayout, _ ink: WeatherInk) -> some View {
        let size: CGFloat = layout.size == .large ? 14 : layout.size == .small ? 12 : 13
        if model.isWeatherSample {
            Text("Tiempo de ejemplo, inventado y sin red.").font(.app(size, 520))
        } else {
            HStack(spacing: 4) {
                Link(destination: WeatherCredit.url) { Text(WeatherCredit.text).underline(color: ink.glassText.opacity(0.45)) }
                Text("·").accessibilityHidden(true)
                Link(destination: WeatherCredit.licenceURL) { Text(WeatherCredit.licence).underline(color: ink.glassText.opacity(0.45)) }
            }
            .font(.app(size, 520))
            .buttonStyle(.plain)
            .foregroundStyle(ink.glassText)
            .help(WeatherCredit.changes)
        }
    }

    // MARK: Dónde

    private func placeButton(_ place: WeatherPlace?, _ layout: WeatherLayout, _ ink: WeatherInk) -> some View {
        let large = layout.size == .large, small = layout.size == .small
        let height: CGFloat = small ? 32 : large ? 42 : 36
        let font: CGFloat = small ? 16 : large ? 19 : 17
        let searching = !model.isWeatherSample && model.app.placeChoice.mode == .automatic && model.app.isLocating
        // La flecha, solo si lo que se ve es de donde está el Mac.
        let automatic = searching || model.isShowingMyLocation
        let name = searching ? "Buscando…" : place?.name ?? "Elegir sitio"
        return ZStack(alignment: .topLeading) {
            if isPanelShown {
                Color.clear.contentShape(Rectangle()).onTapGesture { closePanel() }.accessibilityHidden(true)
                WeatherPanel(model: model, search: preview.search ?? model.citySearch, maxHeight: layout.height - layout.placeTop - 12, startsWriting: startsWriting) { closePanel() }
                    .environment(\.theme, theme.onSky)
                    .offset(x: layout.placeLeft, y: layout.placeTop)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.6, anchor: .topLeading).combined(with: .opacity))
            } else {
                Button { openPanel() } label: {
                    HStack(spacing: 7) {
                        if automatic { LocationArrow().fill(ink.glassText).frame(width: 14, height: 14) }
                        Text(name).font(.app(font, 620)).tracking(-0.01 * font).lineLimit(1).truncationMode(.tail)
                            .frame(maxWidth: layout.width * 0.42)
                            .fixedSize()
                            .opacity(preview.hidesInk ? 0 : 1)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).opacity(0.75)
                    }
                    .foregroundStyle(ink.glassText)
                    .padding(.leading, large ? 20 : small ? 14 : 16)
                    .padding(.trailing, large ? 15 : small ? 11 : 12)
                    .frame(height: height)
                    .background(SkyGlass(ink: ink, radius: height / 2))
                    .contentShape(Capsule(style: .circular))
                }
                .buttonStyle(.plain)
                .focusShape(Capsule(style: .circular))
                .focused($focused, equals: .place)
                .accessibilityLabel("\(searching ? "Buscando tu ubicación" : name + (automatic ? ", tu ubicación" : "")). Cambiar de ciudad")
                .accessibilitySortPriority(9)
                .offset(x: layout.placeLeft, y: layout.placeTop)
            }
        }
        .frame(width: layout.width, height: layout.height, alignment: .topLeading)
        .allowsHitTesting(true)
        .animation(isRendering || reduceMotion ? nil : .stage(0.3), value: isPanelShown)
    }

    private func openPanel(writing: Bool = true) {
        startsWriting = writing
        showsPanel = true
        sharedHand?.panelWriting = writing
        // Esc cierra el panel esté donde esté el foco, y la siguiente ya sale de la pantalla.
        model.escape = { closePanel(); return true }
    }

    private func closePanel() {
        // Cerrarlo a propósito lo deja en blanco; salir de la pantalla, no.
        model.citySearch.clear()
        showsPanel = false
        sharedHand?.panelWriting = nil
        model.escape = nil
        focused = .place
    }

    // MARK: Sin sitio, leyendo o sin datos

    /// Lo que se dice sin datos. Lo usa también la talla vertical del iPad.
    static func message(_ board: WeatherBoard) -> (String, String?, WeatherPlace?, Bool) {
        switch board {
        case .noPlace: ("¿De dónde quieres el tiempo?", "Aún no has elegido sitio. Elige una ciudad o usa tu ubicación.", nil, false)
        case .loading(let p): ("Leyendo el tiempo de \(p.name).", nil, p, false)
        case .failed(let p, let message, let canRetry): ("No tengo el tiempo de \(p.name).", message, p, canRetry)
        case .ready: ("", nil, nil, false)
        }
    }

    @ViewBuilder private func nothing(_ board: WeatherBoard, _ size: CGSize) -> some View {
        let layout = WeatherLayout(width: size.width, height: size.height, gap: theme.gap, themeRadius: theme.radius, shift: shift,
                                   sunrise: 420, sunset: 1140, first: 420, last: 1380)
        let ink = WeatherInk(isDark: false, isLightLook: scheme != .dark)
        let (title, detail, place, retry) = Self.message(board)
        let large = layout.size == .large, small = layout.size == .small
        let pad: CGFloat = small ? 20 : large ? 36 : 26, top: CGFloat = small ? 18 : large ? 28 : 22
        let fit = TextFit.fit(title, size: small ? 28 : large ? 48 : 34, min: 22, lines: 2, extraLines: 3, weight: theme.titleWeight,
                              width: layout.sheet.width - 2 * pad, tracking: -0.025, lineHeight: 1.06)
        let line: CGFloat = large ? 19 : 16, button: CGFloat = large ? 50 : 42
        let detailLines = detail.map { TextFit.fit($0, size: line, min: line, lines: 3, weight: 520, width: layout.sheet.width - 2 * pad, lineHeight: 1.25) }
        let hasButtons = retry || board == .noPlace
        // La lámina mide lo que lleva: sin nada que pulsar no queda un hueco vacío.
        let titleHeight = CGFloat(fit.lines.count) * fit.size * 1.06
        let detailHeight: CGFloat = detailLines.map { 8 + CGFloat($0.lines.count) * line * 1.25 } ?? 0
        let buttonsHeight: CGFloat = hasButtons ? 20 + button : 0
        let height: CGFloat = 2 * top + titleHeight + detailHeight + buttonsHeight
        let rect = CGRect(x: layout.sheet.minX, y: layout.sheet.maxY - height, width: layout.sheet.width, height: height)
        let cab = min(layout.head.width, rect.minY * 0.55)
        let headBox = CGRect(x: layout.head.maxX - cab, y: rect.minY - 0.675 * cab, width: cab, height: 0.94 * cab)

        ZStack(alignment: .topLeading) {
            Color.clear.preference(key: StageChromeKey.self, value: StageChrome(
                backdrop: WeatherBackdrop(scene: nil, ink: ink, sheet: rect, sheetRadius: layout.sheetRadius), ink: ink.glassText, veil: ink.navVeil, glass: ink.navGlass, glassScheme: ink.isPale ? .light : .dark))
            head(WeatherLayoutHead.replacing(layout, head: headBox))
            VStack(alignment: .leading, spacing: 8) {
                FittedText(fit: fit, weight: theme.titleWeight, tracking: -0.025, lineHeight: 1.06, isHeader: true)
                if let detailLines { FittedText(fit: detailLines, weight: 520, lineHeight: 1.25) }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    if case .noPlace = board {
                        Button("Usar mi ubicación") { Task { await model.useMyLocation() }; openPanel(writing: false) }
                            .buttonStyle(.pill(.normal, height: button, padding: small ? 16 : nil))
                        Button("Buscar ciudad") { openPanel() }
                            .buttonStyle(.pill(.veil, height: button, padding: small ? 16 : nil))
                    }
                    if retry {
                        Button(isRetrying ? "Leyendo…" : "Reintentar") {
                            guard !isRetrying else { return }
                            isRetrying = true
                            Task {
                                await model.retryWeather()
                                isRetrying = false
                            }
                        }
                        .buttonStyle(.pill(.normal, height: button))
                    }
                }
                .environment(\.theme, theme.onGlass(ink))
            }
            .padding(.horizontal, pad)
            .padding(.vertical, top)
            .frame(width: rect.width, height: rect.height, alignment: .topLeading)
            .foregroundStyle(ink.glassText)
            .background(SkyGlass(ink: ink, radius: layout.sheetRadius, head: headBox.offsetBy(dx: -rect.minX, dy: -rect.minY), behind: theme.body))
            .position(x: rect.midX, y: rect.midY)
            .piece(1)
            placeButton(place, layout, ink)
        }
        .task {
            model.persona.tint = WeatherMood.reflection(nil, dusk: 0, night: 0)
            model.persona.content(false)
        }
    }
}

private enum WeatherLayoutHead {
    static func replacing(_ layout: WeatherLayout, head: CGRect) -> WeatherLayout {
        var copy = layout
        copy.head = head
        return copy
    }
}

/// El punto de un plan. Al señalarlo crece; lo reservado aquí va hueco.
private struct PlanDot: View {
    var ink: Color
    var isHollow: Bool
    @State private var isHovering = false

    var body: some View {
        Group {
            if isHollow { Circle().strokeBorder(ink, lineWidth: 2.5) } else { Circle().fill(ink) }
        }
        .frame(width: 10, height: 10)
        .scaleEffect(isHovering ? 1.3 : 1)
        .animation(.springy, value: isHovering)
        .frame(width: 34, height: 34)
        .contentShape(Circle())
        .onHover { isHovering = $0 }
    }
}

extension Theme {
    /// Sobre el cielo la sombra es de noche azul, no del verde del fondo de Color.
    var onSky: Theme {
        var theme = self
        theme.shadowTone = Color(.sRGB, red: 0.024, green: 0.063, blue: 0.118, opacity: 0.5)
        return theme
    }

    /// Los botones de encima del cristal: con la tinta del cristal, que el oscuro de siempre no se vería.
    func onGlass(_ ink: WeatherInk) -> Theme {
        var theme = self
        theme.button = ink.glassText
        theme.buttonInk = ink.onGlassText
        theme.over = ink.glassText
        theme.veil = ink.glassText.opacity(0.14)
        return theme
    }
}
