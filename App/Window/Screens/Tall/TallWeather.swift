import NimbusCore
import NimbusWeather
import SwiftUI

// Tiempo en vertical (`MEDIDAS.md`, apartado 6): el borde de la cabeza es el día. El cielo lo pinta el escenario
// (`.stageChrome`), la colocación está en `TallWeatherLayout.swift` y la hora arrastrada va en la mano compartida.

struct TallWeather: View {
    var model: WindowModel
    var stage: TallStage
    @State private var ownHand = WeatherHand()
    @Environment(\.sharedWeatherHand) private var sharedHand
    /// Por dónde va el dedo, y a cuánto del centro del sol lo ha cogido.
    @State private var grip: (at: DayHalves.Grip, offset: CGSize)?
    @State private var showsPanel = false
    @State private var startsWriting = true
    @State private var isRetrying = false
    @Environment(\.theme) private var theme
    @Environment(\.weatherPreview) private var preview
    @Environment(\.piecePhase) private var phase
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hand: WeatherHand { sharedHand ?? ownHand }
    private var isPanelShown: Bool { showsPanel || preview.showsPanel }
    /// Con el teclado abierto el dibujo no se encoge: solo el panel cuenta con él.
    private var page: TallStage {
        var page = stage
        page.size = stage.full
        return page
    }
    private static let space = "tall-weather"

    var body: some View {
        let s = page
        ZStack(alignment: .topLeading) {
            if case .ready(let ready) = model.weatherBoard {
                day(ready, s)
            } else {
                nothing(model.weatherBoard, s)
            }
        }
        .frame(width: s.size.width, height: s.size.height, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        // La cabeza tiene justo la forma del día: recta, cúpula y recta.
        .personaTall(s.bob(top: DayEdge.shoulder - DayEdge.rise, cx: DayEdge.centre, left: DayEdge.halfWidth, curve: DayEdge.rise,
                           eyes: DayEdge.eyes(lookingAt: astroNow)))
        .onAppear(perform: enter)
        .onChange(of: model.weatherState) { model.rememberWeather() }
        .onChange(of: phase) { _, phase in if phase == .leaving { leave() } }
        .onChange(of: reduceMotion || isRendering, initial: true) { _, still in hand.isInstant = still }
        // Al girar, lo que se busca sigue en la otra talla.
        .onDisappear { if model.screen != .weather { model.citySearch.cancel() } }
    }

    private func enter() {
        model.rememberWeather()
        hand.isInstant = reduceMotion || isRendering
        // Con una hora ya arrastrada (se ha girado el iPad), se queda.
        if case .ready(let ready) = model.weatherBoard, hand.chosen == nil, !hand.isHere { hand.arrive(ready.today) }
        hand.isHere = true
        if let writing = hand.panelWriting { openPanel(writing: writing) }
    }

    private func leave() {
        hand.reset()
        model.citySearch.cancel()
        showsPanel = false
        hand.panelWriting = nil
        hand.isHere = false
        model.escape = nil
        model.persona.tint = nil
        model.persona.content(false)
    }

    /// Mira al sol. Por debajo de los ojos, casi de frente (dibujos 31 y 32): si no, se le caerían encima de las cifras.
    private func gazePoint(_ astro: CGPoint, _ s: TallStage) -> CGPoint {
        let level: CGFloat = 396, below = astro.y - level
        return screen(CGPoint(x: astro.x, y: level + below * (below > 0 ? 0.3 : 1.19)), s)
    }

    // MARK: Del dibujo a la ventana y vuelta

    private func screen(_ p: CGPoint, _ s: TallStage) -> CGPoint { CGPoint(x: s.mid(p.x), y: s.up(p.y)) }
    private func design(_ p: CGPoint, _ s: TallStage) -> CGPoint {
        CGPoint(x: DayEdge.centre + (p.x - s.size.width / 2) / s.k, y: TallStage.designFloor - (s.floor - p.y) / s.k)
    }
    private func screen(_ r: CGRect, _ s: TallStage) -> CGRect {
        CGRect(origin: screen(r.origin, s), size: CGSize(width: s.pt(r.width), height: s.pt(r.height)))
    }
    private func path(_ points: [CGPoint], _ s: TallStage) -> Path {
        var path = Path()
        path.addLines(points.map { screen($0, s) })
        return path
    }

    // MARK: El momento que se enseña

    private var astroNow: CGPoint {
        if case .ready(let ready) = model.weatherBoard { moment(ready.today).astro } else { CGPoint(x: DayEdge.centre, y: 0) }
    }

    private struct Moment {
        var halves: DayHalves
        var bounds: ClosedRange<Double>
        var m: Double
        /// La hora que se dice: en pasos de cinco, y la de ahora en cuanto se está al lado.
        var spoken: Int
        var half: DayHalves.Half
        var isNow: Bool
        var sky: Sky?
        var temperature: Int?
        var phrase: String?
        /// Dónde está el sol o la luna, en el dibujo.
        var astro: CGPoint
    }

    private func moment(_ today: WeatherToday) -> Moment {
        let halves = DayHalves(sunrise: Double(today.sunrise), sunset: Double(today.sunset),
                               night: today.night.map { Double($0.start)...Double($0.end) })
        let bounds = halves.range(now: Double(today.now))
        let m = preview.minute.map(Double.init) ?? hand.minute(today, in: bounds)
        let spoken = abs(m - Double(today.now)) < 3 ? today.now : Int((m / 5).rounded()) * 5
        let half = halves.half(at: m)
        // Fuera de hoy, lo que se sabe es lo de la noche.
        let night = (0..<1440).contains(spoken) ? nil : today.night
        return Moment(halves: halves, bounds: bounds, m: m, spoken: spoken, half: half, isNow: spoken == today.now,
                      // Sin ese dato, el cielo se queda como está: un gris liso parecería otra cosa.
                      sky: night.map { $0.sky(at: spoken) ?? today.nowSky } ?? today.sky(at: spoken),
                      temperature: night.map { $0.temperature(at: spoken) } ?? today.temperature(at: spoken),
                      phrase: night.map { $0.phrase(at: spoken) } ?? today.phrase(at: spoken),
                      astro: DayEdge.point(halves.fraction(m, in: half)))
    }

    // MARK: El día

    @ViewBuilder private func day(_ ready: WeatherBoard.Ready, _ s: TallStage) -> some View {
        let today = ready.today, now = moment(today)
        let scene = now.sky.map { makeScene($0, now, today, s) }
        let ink = WeatherInk(isDark: scene?.usesDarkInk ?? false, isLightLook: theme.isLight, isBlue: now.sky == .clear || now.sky == .partlyCloudy)
        let digits = digits(now.temperature, s)
        let headline = headline(now.phrase ?? (now.temperature == nil ? "No tengo esa\u{a0}hora" : nil), s)
        let layout = place(today, now, digits: digits, headline: headline, s)
        // Mientras el sol llega, al entrar, la cápsula ya dice «Ahora»: el botón no sale para irse enseguida.
        let when = now.isNow || hand.isArriving ? ready.readAt ?? "Ahora" : WeatherToday.clock(now.spoken)
        let summary = summary(when, now, place: ready.place)

        Color.clear
            .preference(key: StageChromeKey.self, value: StageChrome(
                backdrop: backdrop(scene, now, ink, s),
                ink: ink.glassText, veil: ink.navVeil, glass: ink.navGlass, glassScheme: ink.isPale ? .light : .dark))
            .allowsHitTesting(false)

        TallEyes(model: model, rect: s.onBody(246, 308, 332, 162)).accessibilitySortPriority(1)

        // El borde: tocarlo lleva ahí. Arrastrar, solo el sol o la luna.
        Color.clear
            .contentShape(path(DayEdge.segment(from: 0, to: 1), s).strokedPath(StrokeStyle(lineWidth: max(44, s.pt(44)), lineCap: .round)))
            .gesture(SpatialTapGesture(coordinateSpace: .named(Self.space)).onEnded { tap(at: $0.location, today, now, s) })
            .accessibilityHidden(true)

        // La noche y el día se cruzan.
        ZStack(alignment: .topLeading) {
            line(now, today, s)
                .id(now.half)
                .transition(.opacity)
        }
        .animation(isRendering ? nil : .easeInOut(duration: 0.4), value: now.half)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .tallPiece(0, still: true)

        // A dónde miran los ojos.
        Color.clear.frame(width: 2, height: 2).personaSlot(.rest).position(gazePoint(now.astro, s)).allowsHitTesting(false)

        if let dawn = layout.dawn { dawnDot.position(screen(dawn, s)).accessibilityHidden(true).tallPiece(1) }
        ForEach(layout.marks) { mark in planDot(mark, today, now, s) }
        ForEach(layout.marks) { mark in if let label = mark.label { planLabel(mark, label, today, now, ink, s) } }
        if let rain = layout.rain { rainPill(rain, today, now, s) }
        ForEach(layout.notes) { note in noteLabel(note, ink, s) }

        astro(today, now, s)
        knob(today, now, summary: summary, s)

        Group {
            if let digits { digits.path.fill(theme.eye).tallPiece(0, still: true) }
            if let headline { headlineView(headline).offset(x: headline.origin.x, y: headline.origin.y).tallPiece(1) }
        }
        .opacity(isPanelShown ? 0.16 : preview.hidesInk ? 0 : 1)
        .accessibilityHidden(true)

        // Lo que se dice, para VoiceOver.
        Color.clear
            .frame(width: s.pt(560), height: s.pt(440))
            .accessibilityElement()
            .accessibilityLabel(summary)
            .accessibilityAddTraits(.isHeader)
            .accessibilitySortPriority(8)
            .position(screen(CGPoint(x: DayEdge.centre, y: 710), s))
            .allowsHitTesting(false)

        sheet(ready, ink, s).tallPiece(2)
        chip(when, now, today, ink, s).tallPiece(1)
        placeButton(ready.place, ink, s)
            .task(id: mood(now, today)) { await react(now, today) }
            .onChange(of: today.dayStart, initial: true) { hand.dayChanged(to: today) }
    }

    private func makeScene(_ sky: Sky, _ now: Moment, _ today: WeatherToday, _ s: TallStage) -> SkyScene {
        // El sol asoma 14 por detrás de la cabeza. Con sol a la vista lo pinta el halo del dibujo, y la luna, esta pantalla, delante:
        // el del cielo queda fuera para que no haya dos.
        let isDrawn = now.half == .night || sky == .clear || sky == .partlyCloudy
        let sun = !isDrawn ? screen(CGPoint(x: now.astro.x, y: now.astro.y - 14), s) : CGPoint(x: -s.size.width, y: s.size.height * 2)
        return SkyScene(sky: sky, minute: now.m < 0 ? now.m + 1440 : now.m.truncatingRemainder(dividingBy: 1440),
                        sunAltitude: today.altitude(at: now.m), sun: sun, moon: nil, moonPhase: Astronomy.moonPhase(today.date(at: now.m)))
    }

    private func backdrop(_ scene: SkyScene?, _ now: Moment, _ ink: WeatherInk, _ s: TallStage) -> WeatherBackdrop {
        // Con sol a la vista, el halo del dibujo, detrás de la cabeza.
        let isSunny = now.half == .day && (now.sky == .clear || now.sky == .partlyCloudy)
        // De noche y lloviendo, el velo del dibujo, que ya oscurece arriba.
        let veil: WeatherBackdrop.Veil? = theme.isLight || scene == nil ? nil : isWet(now.sky) ? .rain : now.half == .night ? .night : nil
        return WeatherBackdrop(
            scene: scene, transition: hand.isMoving ? 0 : 1.2, ink: ink, topShade: ink.isPale || veil != nil ? 0 : s.y(140),
            // Con lluvia o nublado se aclara menos, que no parezca despejado.
            wash: theme.isLight ? (now.half == .night ? 0.45 : isSunny ? 1 : 0.6) : 0,
            halo: isSunny ? .init(point: screen(CGPoint(x: now.astro.x, y: now.astro.y - 14), s), radius: s.pt(260), isWarm: theme.isLight) : nil,
            veil: veil)
    }

    // MARK: Cifras y frase

    private struct Digits {
        var path: Path
        /// Lo que ocupan las cifras y el grado, en el dibujo: los letreros no los pisan.
        var boxes: [CGRect]
    }

    private func digits(_ temperature: Int?, _ s: TallStage) -> Digits? {
        guard let temperature else { return nil }
        let text = "\(temperature)°".replacingOccurrences(of: "-", with: "−")
        func glyphs(_ t: String, _ size: CGFloat) -> Path {
            GlyphPath.make(t, font: AppFont.ctFont(size, theme.clockWeight, width: 92), tracking: -0.03 * size)
        }
        var size: CGFloat = 372
        let natural = glyphs(text, size).boundingRect.width
        // Con signo o tres cifras, encoge hasta caber en 560.
        if natural > 560 { size *= 560 / natural }
        let raw = glyphs(text, size), ink = raw.boundingRect
        let left = min(199, 422 - ink.width / 2)
        let font = AppFont.ctFont(size, theme.clockWeight, width: 92)
        let baseline = 478 + 372 / 2 + (CTFontGetAscent(font) - CTFontGetDescent(font)) / 2
        let move = CGAffineTransform(translationX: left - ink.minX, y: baseline)
        let number = glyphs(String(text.dropLast()), size).applying(move).boundingRect
        let all = raw.applying(move).boundingRect
        let degree = CGRect(x: number.maxX, y: all.minY, width: all.maxX - number.maxX, height: all.height * 0.42)
        let onScreen = raw.applying(move)
            .applying(CGAffineTransform(a: s.k, b: 0, c: 0, d: s.k, tx: s.mid(0), ty: s.up(0)))
        return Digits(path: onScreen, boxes: [number, degree])
    }

    private struct Headline {
        var lines: [String]
        var size: CGFloat
        var lineHeight: CGFloat
        var origin: CGPoint
        /// Lo que ocupa cada renglón, en el dibujo.
        var boxes: [CGRect]
    }

    private func headline(_ phrase: String?, _ s: TallStage) -> Headline? {
        guard let phrase else { return nil }
        let width: CGFloat = 560
        func measure(_ text: String, _ size: CGFloat) -> CGFloat {
            TextFit.width(text, font: AppFont.ctFont(size, theme.titleWeight), tracking: -0.026 * size)
        }
        var found: (lines: [String], size: CGFloat)?
        for size in stride(from: CGFloat(56), through: 44, by: -2) {
            if let lines = TallHeadline.split(phrase, width: width, measure: { measure($0, size) }) {
                found = (lines, size)
                break
            }
        }
        if found == nil {
            let fit = TextFit.fit(phrase, size: 44, min: 34, lines: 3, weight: theme.titleWeight, width: width, tracking: -0.026, lineHeight: 1.07)
            found = (fit.lines, fit.size)
        }
        guard let found else { return nil }
        let lineHeight: CGFloat = 60 / 56
        let height = CGFloat(found.lines.count) * found.size * lineHeight
        // Con un tercer renglón sube para no meterse bajo los días.
        let top = min(810, 936 - height)
        let row = found.size * lineHeight
        return Headline(lines: found.lines, size: s.pt(found.size), lineHeight: lineHeight, origin: screen(CGPoint(x: 134, y: top), s),
                        boxes: found.lines.enumerated().map { i, line in
                            // Un poco de aire a la derecha: el letrero de un plan puede quedar a su lado.
                            CGRect(x: 134, y: top + CGFloat(i) * row + 10, width: measure(line, found.size) + 10, height: row - 14)
                        })
    }

    private func headlineView(_ headline: Headline) -> some View {
        TallText(lines: headline.lines, size: headline.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: headline.lineHeight)
            .foregroundStyle(theme.eye)
    }

    // MARK: Planes, lluvia y letreros

    private struct Mark: Identifiable {
        var id: String
        var title: String
        var detail: String
        var minute: Double
        var start: Int
        var point: CGPoint
        var isPast: Bool
        var isCovered: Bool
        var isReserved: Bool
        var label: DayLabels.Spot?
        /// En el letrero no cabe todo: el nombre entero antes que cortado con su tiempo.
        var isShort = false
    }
    private struct Rain {
        var minute: Int
        var spot: DayLabels.Spot
    }
    private struct Note: Identifiable {
        var id: String
        var title: String
        var detail: String
        var spot: DayLabels.Spot
    }
    private struct Placed {
        var marks: [Mark]
        var rain: Rain?
        var notes: [Note]
        var dawn: CGPoint?
    }

    private static func clockPair(_ title: String, _ detail: String) -> CGFloat {
        let tracking = TallText.small * 23
        return TextFit.width(title, font: AppFont.ctFont(23, 660), tracking: tracking)
            + (detail.isEmpty ? 0 : 9 + TextFit.width(detail, font: AppFont.ctFont(23, 520), tracking: tracking)) + 40
    }

    private func isWet(_ sky: Sky?) -> Bool { sky == .rain || sky == .storm || sky == .snow }

    private func wetSpells(_ today: WeatherToday, _ now: Moment) -> [ClosedRange<Double>] {
        if now.half == .night, let night = today.night {
            return stride(from: night.start, to: night.end, by: 1).reduce(into: []) { out, m in
                guard isWet(night.sky(at: m)) else { return }
                if let last = out.last, last.upperBound >= Double(m) { out[out.count - 1] = last.lowerBound...Double(m + 1) }
                else { out.append(Double(m)...Double(m + 1)) }
            }
        }
        return today.rainSpells.map { Double($0.start)...Double($0.end) }
    }

    private func place(_ today: WeatherToday, _ now: Moment, digits: Digits?, headline: Headline?, _ s: TallStage) -> Placed {
        let span = now.halves.span(now.half)
        let marks: [Mark] = today.plans.compactMap { plan in
            let minute = max(Double(plan.start), span.lowerBound)
            // En la noche, solo lo que empieza en ella: lo que se alarga desde el día ya se ha dicho.
            guard Double(plan.end) > span.lowerBound, Double(plan.start) < span.upperBound,
                  now.half == .day || Double(plan.start) >= span.lowerBound else { return nil }
            let hour = Int(minute) - Int(minute) % 60
            let sky = (0..<1440).contains(hour) ? today.sky(at: hour) : today.night?.sky(at: hour)
            let temperature = (0..<1440).contains(Int(minute)) ? today.temperature(at: Int(minute)) : today.night?.temperature(at: Int(minute))
            let detail = plan.isReserved ? "" : sky.map { isWet($0) || $0 == .fog } == true ? sky!.label.lowercased()
                : temperature.map { "\($0)°".replacingOccurrences(of: "-", with: "−") } ?? ""
            let point = DayEdge.point(now.halves.fraction(minute, in: now.half))
            return Mark(id: plan.id, title: WeatherToday.short(plan.title, limit: 24), detail: detail, minute: minute, start: plan.start, point: point,
                        isPast: minute <= Double(now.spoken) + 20, isCovered: hypot(point.x - now.astro.x, point.y - now.astro.y) < 34,
                        isReserved: plan.isReserved)
        }

        // Las cápsulas de arriba, en el dibujo.
        let top = design(CGPoint(x: 0, y: s.y(46) + s.touch(60)), s).y + 12
        let left = design(CGPoint(x: TallStage.margin, y: 0), s).x, right = design(CGPoint(x: s.size.width - TallStage.margin, y: 0), s).x
        var labels = DayLabels(margins: left...right, heights: top...944, taken: [CGRect(x: 250, y: 312, width: 324, height: 154)])
        labels.taken += digits?.boxes ?? []
        labels.taken += headline?.boxes ?? []
        labels.taken.append(CGRect(x: now.astro.x - 26, y: now.astro.y - 26, width: 52, height: 52))
        let dots = marks.map(\.point)

        var rain: Rain?
        if let start = now.halves.rainStart(wetSpells(today, now), in: now.half, after: now.m) {
            let minute = Int(start)
            let dot = DayEdge.point(now.halves.fraction(start, in: now.half))
            let width = TextFit.width(WeatherToday.clock(minute), font: AppFont.ctFont(23, 660)) + 15 + 22 + 9 + 20
            if let spot = labels.place(dot: dot, width: width, canLeave: false) ?? labels.place(dot: dot, width: width) {
                rain = Rain(minute: minute, spot: spot)
            }
        }

        // Como mucho dos letreros: ceden los pasados y luego los más lejanos.
        var placed = marks, room = 2
        for i in placed.indices.filter({ !placed[$0].isPast }).sorted(by: { placed[$0].minute < placed[$1].minute }) where room > 0 {
            let others = dots.enumerated().filter { $0.offset != i }.map(\.element)
            let whole = Self.clockPair(placed[i].title, placed[i].detail)
            if var spot = labels.place(dot: placed[i].point, width: whole, others: others) {
                let short = Self.clockPair(placed[i].title, "")
                if spot.rect.width < whole - 0.5, short <= spot.rect.width {
                    if spot.rect.minX < placed[i].point.x { spot.rect.origin.x = spot.rect.maxX - short }
                    spot.rect.size.width = short
                    placed[i].isShort = true
                }
                placed[i].label = spot
                room -= 1
            }
        }

        // De noche, la mínima y el amanecer.
        var notes: [Note] = [], dawn: CGPoint?
        if now.half == .night, let night = today.night {
            let sunriseDot = CGPoint(x: DayEdge.centre + DayEdge.halfWidth, y: 912)
            dawn = sunriseDot
            func note(_ id: String, _ title: String, _ detail: String, _ dot: CGPoint) {
                guard room > 0, let spot = labels.place(dot: dot, width: Self.clockPair(title, detail), canLeave: false) else { return }
                notes.append(Note(id: id, title: title, detail: detail, spot: spot))
                room -= 1
            }
            note("amanece", "Amanece", WeatherToday.clock(night.end), sunriseDot)
            if let low = night.low, let at = night.lowAt {
                let dot = DayEdge.point(now.halves.fraction(Double(at), in: .night))
                if Double(at) > now.m + 20 { note("minima", "Mínima", "\(low)°".replacingOccurrences(of: "-", with: "−"), dot) }
                placed.append(Mark(id: "minima-punto", title: "", detail: "", minute: Double(at), start: at, point: dot,
                                   isPast: Double(at) <= Double(now.spoken), isCovered: hypot(dot.x - now.astro.x, dot.y - now.astro.y) < 40,
                                   isReserved: false))
            }
        }
        return Placed(marks: placed, rain: rain, notes: notes, dawn: dawn)
    }

    // MARK: El borde, el sol y la luna

    private static func rgb(_ hex: UInt32, _ alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255, opacity: alpha)
    }
    /// Un resplandor que cae como el desenfoque de CSS: `(sitio, opacidad)`.
    private static func glow(_ hex: UInt32, _ stops: [(Double, Double)]) -> [Gradient.Stop] {
        stops.map { .init(color: rgb(hex, $0.1), location: $0.0) }
    }
    private var water: Color { Self.rgb(theme.isLight ? 0x2776c0 : 0xa9d4f2) }

    private func line(_ now: Moment, _ today: WeatherToday, _ s: TallStage) -> some View {
        let color = Self.rgb(theme.isLight ? 0x1d2140 : 0xfff8ea)
        let rain = now.halves.rain(wetSpells(today, now), in: now.half, from: now.m)
        return ZStack(alignment: .topLeading) {
            // Opaca y apagada entera: a trozos, donde se solapan saldría un punto más claro.
            path(DayEdge.segment(from: 0, to: 1, steps: 360), s).stroke(color, style: StrokeStyle(lineWidth: s.pt(2.4), lineCap: .round, lineJoin: .round))
                .compositingGroup()
                .opacity(theme.isLight ? 0.32 : 0.6)
            ForEach(Array(rain.enumerated()), id: \.offset) { _, run in
                path(DayEdge.segment(from: run.lowerBound, to: run.upperBound), s)
                    .stroke(water, style: StrokeStyle(lineWidth: s.pt(11), lineCap: .round, lineJoin: .round))
            }
        }
    }

    @ViewBuilder private func astro(_ today: WeatherToday, _ now: Moment, _ s: TallStage) -> some View {
        let at = screen(now.astro, s)
        Group {
            if now.half == .night {
                MoonDisc(phase: Astronomy.moonPhase(today.date(at: now.m))).frame(width: s.pt(110), height: s.pt(110))
            } else if now.sky != .clear && now.sky != .partlyCloudy {
                ZStack {
                    Circle().fill(RadialGradient(stops: Self.glow(0xe2ecf6, [(0.38, 0.17), (0.45, 0.14), (0.58, 0.08), (0.71, 0.035), (0.84, 0.012), (1, 0)]),
                                                 center: .center, startRadius: 0, endRadius: s.pt(76)))
                        .frame(width: s.pt(152), height: s.pt(152))
                    Circle().fill(Self.rgb(0xf1f6fb, 0.26)).frame(width: s.pt(58), height: s.pt(58))
                    Circle().fill(Self.rgb(0xf1f6fb)).frame(width: s.pt(44), height: s.pt(44))
                }
            }
        }
        .position(at)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .tallPiece(0, still: true)
    }

    private func tap(at point: CGPoint, _ today: WeatherToday, _ now: Moment, _ s: TallStage) {
        let m = now.halves.minute(DayEdge.fraction(near: design(point, s)), in: now.half)
        let clock = Double(today.now)
        hand.go(to: abs(m - clock) < 8 ? clock : (m / 5).rounded() * 5, today, duration: 0.26, in: now.bounds)
    }

    private func drag(_ today: WeatherToday, _ now: Moment, _ s: TallStage) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.space))
            .onChanged { value in
                // El sol no salta al dedo: guarda la distancia a la que se ha cogido.
                let start = design(value.startLocation, s), finger = design(value.location, s)
                let last = grip ?? (at: .init(half: now.half, fraction: now.halves.fraction(now.m, in: now.half)),
                                    offset: CGSize(width: now.astro.x - start.x, height: now.astro.y - start.y))
                let p = CGPoint(x: finger.x + last.offset.width, y: finger.y + last.offset.height)
                let next = now.halves.drag(from: last.at, to: p)
                grip = (next, last.offset)
                hand.drag(to: now.halves.minute(next.fraction, in: next.half), today, in: now.bounds)
            }
            .onEnded { _ in
                hand.release(today, in: now.bounds)
                grip = nil
            }
    }

    private static let hourKeys: Set<KeyEquivalent> = [.leftArrow, .rightArrow, .upArrow, .downArrow]

    /// El sol o la luna: lo único que se arrastra.
    private func knob(_ today: WeatherToday, _ now: Moment, summary: String, _ s: TallStage) -> some View {
        Circle().fill(Color.white.opacity(0.001))
            .frame(width: max(64, s.pt(64)), height: max(64, s.pt(64)))
            .contentShape(Circle())
            .focusable()
            .focusEffectDisabled()
            .onKeyPress(keys: Self.hourKeys, phases: [.down, .repeat]) { press in
                hand.step(press.key == .rightArrow || press.key == .upArrow ? 15 : -15, today, in: now.bounds)
                return .handled
            }
            .gesture(drag(today, now, s))
            .accessibilityElement()
            .accessibilityLabel(now.half == .night ? "Hora de la noche, la luna" : "Hora del día, el sol")
            .accessibilityValue(summary)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: hand.step(15, today, in: now.bounds)
                case .decrement: hand.step(-15, today, in: now.bounds)
                @unknown default: break
                }
            }
            .accessibilityAction(named: "Volver a ahora") { hand.go(to: Double(today.now), today, in: now.bounds) }
            .accessibilitySortPriority(6)
            .position(screen(now.astro, s))
    }

    private var dawnDot: some View {
        ZStack {
            // `0 0 20px 3px`, alrededor de 26.
            Circle().fill(RadialGradient(stops: Self.glow(0xffbe6e, [(0.325, 0.28), (0.4, 0.22), (0.5, 0.144), (0.6, 0.085), (0.7, 0.044), (0.8, 0.02), (0.9, 0.008), (1, 0)]),
                                         center: .center, startRadius: 0, endRadius: page.pt(40)))
                .frame(width: page.pt(80), height: page.pt(80))
            Circle().fill(Self.rgb(theme.isLight ? 0xf2a01e : 0xffd07a)).frame(width: page.pt(26), height: page.pt(26))
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private func planDot(_ mark: Mark, _ today: WeatherToday, _ now: Moment, _ s: TallStage) -> some View {
        let size = s.pt(mark.isPast ? 14 : 20)
        let dot = ZStack {
            // La sombra de `.pt`; en Claro, un aro de tinta.
            Circle().fill(RadialGradient(stops: Self.glow(0x081426, [(0.5, 0.24), (0.6, 0.15), (0.7, 0.085), (0.8, 0.04), (0.9, 0.015), (1, 0)]),
                                         center: .center, startRadius: 0, endRadius: size))
                .frame(width: size * 2, height: size * 2).offset(y: s.pt(1))
            if theme.isLight {
                Circle().fill(Self.rgb(0x1d2140)).frame(width: size * 1.3, height: size * 1.3)
                Circle().fill(mark.isPast ? Self.rgb(0xc4cfe6) : .white).frame(width: size, height: size)
            } else if mark.isReserved {
                Circle().strokeBorder(Self.rgb(0xfff5e4), lineWidth: s.pt(4)).frame(width: size, height: size)
            } else {
                Circle().fill(Self.rgb(0xfff5e4)).frame(width: size, height: size)
            }
        }
        .opacity(mark.isCovered ? 0 : mark.isPast && !theme.isLight ? 0.6 : 1)
        Group {
            if mark.title.isEmpty {
                dot.accessibilityHidden(true)
            } else {
                Button { hand.go(to: mark.minute, today, in: now.bounds) } label: {
                    dot.frame(width: 44, height: 44).contentShape(Circle()).modifier(WatchedFocus())
                }
                .buttonStyle(.plain)
                // Con el sol encima, el dedo es para él.
                .allowsHitTesting(!mark.isCovered)
                .accessibilityLabel([mark.title, mark.isReserved ? "reservado" : "",
                                     "\(mark.start / 60 == 1 ? "a la" : "a las") \(WeatherToday.clock(mark.start))", mark.detail]
                    .filter { !$0.isEmpty }.joined(separator: ", "))
                .accessibilitySortPriority(5)
            }
        }
        .position(screen(mark.point, s))
        .tallPiece(1)
    }

    /// Fuera, en cristal; dentro, sobre el cuerpo.
    @ViewBuilder private func pill(_ title: String, _ detail: String, _ spot: DayLabels.Spot, _ ink: WeatherInk, _ s: TallStage) -> some View {
        let r = screen(spot.rect, s), font = s.font(23)
        HStack(spacing: s.pt(9)) {
            Text(title).font(.app(font, 660)).truncationMode(.tail)
            if !detail.isEmpty { Text(detail).font(.app(font, 520)).layoutPriority(1) }
        }
        .tracking(TallText.small * font)
        .lineLimit(1)
        .padding(.horizontal, s.pt(16))
        .frame(width: r.width, height: r.height)
        .foregroundStyle(spot.isOutside ? ink.glassText : theme.eye)
        .background {
            if spot.isOutside { glass(ink, r.height / 2) } else { Capsule(style: .circular).fill(TallColors(theme).fill2) }
        }
    }

    private func planLabel(_ mark: Mark, _ spot: DayLabels.Spot, _ today: WeatherToday, _ now: Moment, _ ink: WeatherInk, _ s: TallStage) -> some View {
        let r = screen(spot.rect, s)
        // El letrero repite el punto: para el teclado y VoiceOver ya está el punto.
        return Button { hand.go(to: mark.minute, today, in: now.bounds) } label: {
            pill(mark.title, mark.isShort ? "" : mark.detail, spot, ink, s).contentShape(Capsule(style: .circular))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityHidden(true)
        .position(x: r.midX, y: r.midY)
        .tallPiece(1)
    }

    private func noteLabel(_ note: Note, _ ink: WeatherInk, _ s: TallStage) -> some View {
        let r = screen(note.spot.rect, s)
        return pill(note.title, note.detail, note.spot, ink, s)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(note.id == "amanece" ? "Amanece a las \(note.detail)" : "Mínima de la noche, \(note.detail.dropLast()) grados")
            .accessibilitySortPriority(4)
            .position(x: r.midX, y: r.midY)
            .tallPiece(1)
    }

    private func rainPill(_ rain: Rain, _ today: WeatherToday, _ now: Moment, _ s: TallStage) -> some View {
        let r = screen(rain.spot.rect, s), clock = WeatherToday.clock(rain.minute)
        return Button { hand.go(to: Double(rain.minute), today, in: now.bounds) } label: {
            HStack(spacing: s.pt(9)) {
                RainMarks().stroke(style: StrokeStyle(lineWidth: s.pt(3), lineCap: .round)).frame(width: s.pt(22), height: s.pt(24))
                Text(clock).font(.app(s.font(23), 660)).tracking(TallText.small * s.font(23))
            }
            .lineLimit(1)
            .padding(.leading, s.pt(15))
            .padding(.trailing, s.pt(20))
            .frame(width: r.width, height: r.height)
            .foregroundStyle(theme.isLight ? .white : Self.rgb(0x10263a))
            .background(water, in: Capsule(style: .circular))
            .contentShape(Capsule(style: .circular))
            .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Lluvia a \(rain.minute / 60 % 24 == 1 ? "la" : "las") \(clock)")
        .accessibilitySortPriority(4)
        .position(x: r.midX, y: r.midY)
        .tallPiece(1)
    }

    // MARK: Arriba

    private func chip(_ when: String, _ now: Moment, _ today: WeatherToday, _ ink: WeatherInk, _ s: TallStage) -> some View {
        let height = s.touch(60), font = s.font(23), button = s.touch(48)
        let text = now.sky.map { "\(when), \($0.label.lowercased())" } ?? when
        let isNow = now.isNow || hand.isArriving
        // Lo que deja la cápsula del sitio.
        let room = s.size.width - 2 * TallStage.margin - 16 - placeWidth(model.weatherState.place, s)
        return HStack(spacing: s.pt(14)) {
            Text(text).font(.app(font, 520)).tracking(TallText.small * font).lineLimit(1).minimumScaleFactor(0.75)
            if !isNow {
                Button { hand.go(to: Double(today.now), today, in: now.bounds) } label: {
                    Text("Ahora")
                        .font(.app(s.font(21), 620))
                        .foregroundStyle(ink.onGlassText)
                        .padding(.horizontal, s.pt(18))
                        .frame(height: button)
                        .background(ink.glassText, in: Capsule(style: .circular))
                        .contentShape(Capsule(style: .circular))
                        .modifier(WatchedFocus())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityLabel("Volver a ahora")
            }
        }
        .foregroundStyle(ink.glassText)
        .padding(.leading, s.pt(26))
        .padding(.trailing, isNow ? s.pt(26) : (height - button) / 2)
        .frame(height: height)
        .background(glass(ink, height / 2))
        .accessibilityElement(children: .contain)
        .accessibilitySortPriority(7)
        .frame(maxWidth: room, alignment: .trailing)
        .frame(width: s.size.width - 2 * TallStage.margin, alignment: .trailing)
        .offset(x: TallStage.margin, y: s.y(46))
        .opacity(isPanelShown ? 0 : preview.hidesInk ? 0 : 1)
    }

    private var isSearchingLocation: Bool { !model.isWeatherSample && model.app.placeChoice.mode == .automatic && model.app.isLocating }

    private func placeName(_ place: WeatherPlace?) -> String { isSearchingLocation ? "Buscando…" : place?.name ?? "Elegir sitio" }

    private func placeWidth(_ place: WeatherPlace?, _ s: TallStage) -> CGFloat {
        let arrow = isSearchingLocation || model.isShowingMyLocation ? s.pt(24) : 0
        let name = TextFit.width(placeName(place), font: AppFont.ctFont(s.font(25), 620))
        return min(s.pt(412), name + arrow + s.pt(28 + 8 + 24 + 22))
    }

    @ViewBuilder private func placeButton(_ place: WeatherPlace?, _ ink: WeatherInk, _ s: TallStage) -> some View {
        let height = s.touch(60), top = s.y(46)
        let automatic = isSearchingLocation || model.isShowingMyLocation
        let name = placeName(place)
        if isPanelShown {
            Color.clear.contentShape(Rectangle()).onTapGesture { closePanel() }.accessibilityHidden(true)
            WeatherPanel(model: model, search: preview.search ?? model.citySearch, maxHeight: stage.size.height - top - 12,
                         startsWriting: startsWriting) { closePanel() }
                .environment(\.theme, theme.onSky)
                .offset(x: TallStage.margin, y: top)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.6, anchor: .topLeading).combined(with: .opacity))
        } else {
            Button { openPanel() } label: {
                HStack(spacing: s.pt(8)) {
                    if automatic { LocationArrow().fill(ink.glassText).frame(width: s.pt(16), height: s.pt(16)) }
                    Text(name).font(.app(s.font(25), 620)).tracking(-0.2).lineLimit(1).truncationMode(.tail)
                        .opacity(preview.hidesInk ? 0 : 1)
                    ChevronDown().stroke(style: StrokeStyle(lineWidth: s.pt(2.6), lineCap: .round, lineJoin: .round))
                        .frame(width: s.pt(24), height: s.pt(24)).opacity(0.8)
                }
                .foregroundStyle(ink.glassText)
                .padding(.leading, s.pt(28))
                .padding(.trailing, s.pt(22))
                .frame(maxWidth: placeWidth(place, s) + 4)
                .frame(height: height)
                .background(glass(ink, height / 2))
                .contentShape(Capsule(style: .circular))
                .modifier(WatchedFocus())
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("\(isSearchingLocation ? "Buscando tu ubicación" : name + (automatic ? ", tu ubicación" : "")). Cambiar de ciudad")
            .accessibilitySortPriority(9)
            .offset(x: TallStage.margin, y: top)
            .tallPiece(1)
        }
    }

    private func openPanel(writing: Bool = true) {
        startsWriting = writing
        showsPanel = true
        hand.panelWriting = writing
        model.escape = { closePanel(); return true }
    }

    private func closePanel() {
        model.citySearch.clear()
        showsPanel = false
        hand.panelWriting = nil
        model.escape = nil
    }

    /// El cristal de las cápsulas. En Claro, el de su foto: más blanco, sin canto y con sombra.
    @ViewBuilder private func glass(_ ink: WeatherInk, _ radius: CGFloat) -> some View {
        if theme.isLight {
            RoundedRectangle(cornerRadius: radius, style: .circular).fill(reduceTransparency ? ink.solidGlass : Color.white.opacity(0.78))
                .background { BoxShadow(color: BoxShadow.navy.opacity(0.5), radius: radius, y: 10, blur: 22, isHollow: true) }
                .accessibilityHidden(true)
        } else {
            SkyGlass(ink: ink, radius: radius)
        }
    }

    // MARK: La lámina de los días

    private func sheet(_ ready: WeatherBoard.Ready, _ ink: WeatherInk, _ s: TallStage) -> some View {
        let rect = s.block(950, 134)
        let text = theme.isLight ? Self.rgb(0x1d2140) : theme.eye
        let shape = RoundedRectangle(cornerRadius: s.pt(36), style: .circular)
        return ZStack(alignment: .top) {
            HStack(spacing: 0) {
                ForEach(ready.days) { day in
                    HStack(spacing: s.pt(12)) {
                        if let sky = day.sky {
                            SkyGlyph(sky: sky, size: s.pt(46), cloud: theme.isLight ? Self.rgb(0xafc0de) : Self.rgb(0xfff5e4),
                                     sun: Self.rgb(theme.isLight ? 0xf2a01e : 0xffd07a), water: water, isTall: true)
                        }
                        VStack(alignment: .leading, spacing: s.pt(1)) {
                            TallText(day.name, size: s.font(21), weight: 520, tracking: TallText.small, lineHeight: 25.0 / 21)
                            if let t = day.high {
                                TallText("\(t)°".replacingOccurrences(of: "-", with: "−"), size: s.font(37), weight: 640, tracking: -0.02, lineHeight: 39.0 / 37)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel([day.name, day.sky?.label.lowercased(), day.high.map { "máxima \($0) \(abs($0) == 1 ? "grado" : "grados")" }]
                        .compactMap { $0 }.joined(separator: ", "))
                }
            }
            .frame(height: s.pt(76))
            .padding(.horizontal, s.pt(10))
            .padding(.top, s.pt(14))
            credit(text, s).frame(height: max(44, s.pt(44))).offset(y: min(s.pt(86), rect.height - max(44, s.pt(44))))
        }
        .opacity(preview.hidesInk ? 0 : 1)
        .frame(width: rect.width, height: rect.height, alignment: .top)
        .foregroundStyle(text)
        .background {
            ZStack {
                if theme.isLight { BoxShadow(color: .black.opacity(0.5), radius: s.pt(36), inset: 16) }
                shape.fill(theme.isLight ? Color.white : TallColors(theme).fill)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Próximos días")
        .accessibilitySortPriority(3)
        .position(x: rect.midX, y: rect.midY)
    }

    /// La licencia pide el enlace junto a los datos. Con el ejemplo no hay datos de nadie.
    @ViewBuilder private func credit(_ text: Color, _ s: TallStage) -> some View {
        let color = theme.isLight ? Self.rgb(0x4d5676) : text
        let font = Font.app(s.font(17), 520)
        if model.isWeatherSample {
            Text("Tiempo de ejemplo, inventado y sin red.").font(font).foregroundStyle(color)
        } else {
            HStack(spacing: s.pt(3.4)) {
                Link(destination: WeatherCredit.url) { underlined(WeatherCredit.text, color, s) }
                Text("·").accessibilityHidden(true)
                Link(destination: WeatherCredit.licenceURL) { underlined(WeatherCredit.licence, color, s) }
            }
            .font(font)
            .tracking(-0.12)
            .lineLimit(1)
            .buttonStyle(.plain)
            .foregroundStyle(color)
        }
    }

    /// Con la raya por debajo de las letras, como en el dibujo.
    private func underlined(_ text: String, _ color: Color, _ s: TallStage) -> some View {
        Text(text)
            .overlay(alignment: .bottom) { Rectangle().fill(color.opacity(0.7)).frame(height: s.pt(1.5)).offset(y: s.pt(1.5)) }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
    }

    // MARK: Sin sitio, leyendo o sin datos

    @ViewBuilder private func nothing(_ board: WeatherBoard, _ s: TallStage) -> some View {
        let ink = WeatherInk(isDark: false, isLightLook: theme.isLight)
        let (title, detail, place, retry) = WeatherView.message(board)
        let width = s.pt(560), height = s.touch(68)
        let fit = TextFit.fit(title, size: s.pt(56), min: s.pt(40), lines: 3, weight: theme.titleWeight, width: width, tracking: -0.026, lineHeight: 1.07)
        let small = s.font(23)
        let detailFit = detail.map { TextFit.fit($0, size: small, min: small, lines: 4, weight: 520, width: width, lineHeight: 1.3) }

        Color.clear
            .preference(key: StageChromeKey.self, value: StageChrome(
                backdrop: WeatherBackdrop(scene: nil, ink: ink), ink: ink.glassText, veil: ink.navVeil, glass: ink.navGlass,
                glassScheme: ink.isPale ? .light : .dark))
            .allowsHitTesting(false)

        TallEyes(model: model, rect: s.onBody(246, 308, 332, 162))

        VStack(alignment: .leading, spacing: s.pt(16)) {
            FittedText(fit: fit, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.07, isHeader: true)
            if let detailFit { FittedText(fit: detailFit, weight: 520, lineHeight: 1.3) }
            HStack(spacing: 12) {
                if case .noPlace = board {
                    Button("Usar mi ubicación") { Task { await model.useMyLocation() }; openPanel(writing: false) }
                        .buttonStyle(.pill(.normal, height: height))
                    Button("Buscar ciudad") { openPanel() }.buttonStyle(.pill(.veil, height: height))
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
                    .buttonStyle(.pill(.normal, height: height))
                }
            }
            .padding(.top, s.pt(8))
            .environment(\.theme, onBody)
        }
        .foregroundStyle(theme.eye)
        .frame(width: width, alignment: .leading)
        .opacity(isPanelShown ? 0.16 : 1)
        .offset(x: s.mid(134), y: s.up(520))
        .tallPiece(1)

        placeButton(place, ink, s)
            .task {
                model.persona.tint = WeatherMood.reflection(nil, dusk: 0, night: 0)
                model.persona.content(false)
            }
    }

    /// Los botones de encima del cuerpo, con la tinta de los ojos.
    private var onBody: Theme {
        var t = theme
        t.button = theme.eye
        t.buttonInk = TallColors(theme).fill
        t.over = theme.eye
        t.veil = TallColors(theme).fill2
        return t
    }

    // MARK: VoiceOver y ánimo

    private func summary(_ when: String, _ now: Moment, place: WeatherPlace) -> String {
        let t = now.temperature.map { "\($0) \(abs($0) == 1 ? "grado" : "grados")" }
        let head = [when, t, now.sky?.label.lowercased()].compactMap { $0 }.joined(separator: ", ")
        return ["El tiempo en \(place.name)", head, now.phrase?.replacingOccurrences(of: "\u{a0}", with: " ")].compactMap { $0 }.joined(separator: ". ")
    }

    private struct Mood: Equatable {
        var sky: Sky?
        var night: Bool
        /// Cuánto hay de atardecer, en quintos.
        var dusk: Int
    }

    private func mood(_ now: Moment, _ today: WeatherToday) -> Mood {
        let isNight = now.half == .night
        // Lloviendo no se ve atardecer.
        let dusk = isNight || isWet(now.sky) ? 0 : WeatherMood.dusk(now.m, sunrise: Double(today.sunrise), sunset: Double(today.sunset))
        return Mood(sky: now.sky, night: isNight, dusk: Int((dusk * 5).rounded(.down)))
    }

    private func react(_ now: Moment, _ today: WeatherToday) async {
        guard phase != .leaving, model.screen == .weather else { return }
        let mood = mood(now, today)
        model.persona.tint = WeatherMood.reflection(now.sky, dusk: Double(mood.dusk) / 5, night: mood.night ? 1 : 0)
        // Aquí los ojos no se cierran de noche: miran a la luna.
        if model.persona.isAsleep { await model.persona.wake() }
        model.persona.content(!mood.night && WeatherMood.isContent(now.sky, now.m, sunrise: Double(today.sunrise), sunset: Double(today.sunset)))
    }
}

/// La luna con la fase del día, velada por su propio brillo.
private struct MoonDisc: View {
    var phase: Double

    var body: some View {
        Canvas { context, size in
            // El lienzo mide 110 del dibujo; la luna, 74.
            let unit = size.width / 110, r = 37 * unit
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            context.fill(Path(ellipseIn: CGRect(origin: .zero, size: size)),
                         with: .radialGradient(Gradient(stops: [(0.67, 0.28), (0.745, 0.17), (0.82, 0.09), (0.89, 0.035), (1, 0)].map {
                                                   .init(color: Color(.sRGB, red: 0.77, green: 0.84, blue: 1, opacity: $0.1), location: $0.0)
                                               }),
                                               center: c, startRadius: 0, endRadius: size.width / 2))
            context.translateBy(x: c.x, y: c.y)
            context.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)), with: .color(Color(.sRGB, red: 0.196, green: 0.243, blue: 0.376)))
            context.rotate(by: .degrees(24))
            let side: CGFloat = phase > 0.5 ? -1 : 1, k = r * cos(2 * .pi * phase)
            var lit = Path()
            let steps = 40
            lit.addLines((0...steps).map { i in
                let t = CGFloat.pi * CGFloat(i) / CGFloat(steps)
                return CGPoint(x: side * r * sin(t), y: -r * cos(t))
            } + (0...steps).reversed().map { i in
                let t = CGFloat.pi * CGFloat(i) / CGFloat(steps)
                return CGPoint(x: side * k * sin(t), y: -r * cos(t))
            })
            lit.closeSubpath()
            context.fill(lit, with: .color(Color(.sRGB, red: 0.992, green: 0.973, blue: 0.918)))
        }
    }
}

/// Las cuatro gotas de la cápsula de lluvia, en una caja de 22×24.
private struct RainMarks: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        for (x0, y0, x1, y1) in [(7.0, 3.0, 4.5, 10.0), (14, 3, 11.5, 10), (10, 14, 7.5, 21), (17, 14, 14.5, 21)] {
            p.move(to: CGPoint(x: x0, y: y0))
            p.addLine(to: CGPoint(x: x1, y: y1))
        }
        return p.applying(CGAffineTransform(scaleX: rect.width / 22, y: rect.height / 24))
    }
}

private struct ChevronDown: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addLines([CGPoint(x: 6, y: 9.5), CGPoint(x: 12, y: 15.5), CGPoint(x: 18, y: 9.5)])
        return p.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}
