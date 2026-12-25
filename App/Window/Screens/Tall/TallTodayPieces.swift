import NimbusCore
import NimbusWeather
import SwiftUI

// Las piezas de Hoy en vertical que comparten la pantalla y lo que va detrás de Bob-0.

/// «15:30» con los dos puntos subidos un 8,5 % del cuerpo.
struct TallClock: View, Animatable {
    var clock: String
    var size: CGFloat
    var weight: Double

    /// Entre dibujos la hora cambia de tamaño sin saltar.
    var animatableData: CGFloat {
        get { size }
        set { size = newValue }
    }

    var body: some View {
        let parts = clock.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            digits(parts.first ?? "")
            if parts.count == 2 {
                digits(":").offset(y: -0.085 * size)
                digits(parts[1])
            }
        }
        .fixedSize()
        .offset(y: AppFont.baselineShift(size, weight, width: 92, lineHeight: 1))
        .frame(height: size)
        .accessibilityElement(children: .ignore)
    }

    private func digits(_ text: String) -> some View {
        Text(AttributedString(text, tracking: -0.03 * size)).font(.app(size, weight, width: 92)).padding(.trailing, -0.03 * size)
    }

    static func width(_ clock: String, size: CGFloat, weight: Double) -> CGFloat {
        TextFit.width(clock, font: AppFont.ctFont(size, weight, width: 92), tracking: -0.03 * size)
    }

    /// Lo que hay que mover los minutos para que su primera cifra quede a plomo con el nombre, como el 5 del dibujo: el 7 se salía.
    static func plumb(_ minutes: String, size: CGFloat, weight: Double) -> CGFloat {
        let font = AppFont.ctFont(size, weight, width: 92)
        func bearing(_ text: String) -> CGFloat {
            guard let unit = text.utf16.first else { return 0 }
            var unichar = unit, glyph = CGGlyph(0)
            guard CTFontGetGlyphsForCharacters(font, &unichar, &glyph, 1) else { return 0 }
            return CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, nil, 1).minX
        }
        return bearing("5") - bearing(minutes)
    }
}

/// Renglones como `TallText`, con su alineación. Los dos puntos de una hora ya los sube la letra.
struct TallLines: View {
    var lines: [String]
    var size: CGFloat
    var weight: Double
    /// En em. Nil: el de la letra corrida.
    var tracking: CGFloat?
    /// En veces el tamaño.
    var lineHeight: CGFloat = 1
    var alignment = HorizontalAlignment.leading

    var body: some View { TallText(lines: lines, size: size, weight: weight, tracking: tracking, lineHeight: lineHeight, alignment: alignment) }
}

enum TallWrap {
    /// Un renglón que no cabe se parte por la coma; si no, por palabras.
    static func lines(_ lines: [String], size: CGFloat, weight: Double = 520, width: CGFloat) -> [String] {
        let font = AppFont.ctFont(size, weight)
        func fits(_ s: String) -> Bool { TextFit.width(s, font: font) <= width }
        return lines.flatMap { line -> [String] in
            if fits(line) { return [line] }
            if let comma = line.range(of: ", ") {
                let parts = [String(line[..<comma.lowerBound]) + ",", String(line[comma.upperBound...])]
                if parts.allSatisfy(fits) { return parts }
            }
            return TextFit.fit(line, size: size, min: size, lines: 3, extraLines: 3, weight: weight, width: width).lines
        }
    }
}

extension TallWrap {
    /// Con `most` renglones como mucho: cede el que más ocupa, que se corta, y los demás se dicen enteros.
    static func lines(_ lines: [String], size: CGFloat, width: CGFloat, most: Int) -> [String] {
        let wrapped = lines.map { self.lines([$0], size: size, width: width) }
        let total = wrapped.reduce(0) { $0 + $1.count }
        guard total > most, let i = wrapped.indices.max(by: { wrapped[$0].count < wrapped[$1].count }) else { return wrapped.flatMap { $0 } }
        let room = max(1, most - total + wrapped[i].count)
        let cut = TextFit.fit(lines[i], size: size, min: size, lines: room, extraLines: room, weight: 520, width: width).tidy(lines[i]).lines
        return Array((wrapped[..<i].flatMap { $0 } + cut + wrapped[(i + 1)...].flatMap { $0 }).prefix(most))
    }
}

extension TextFit.Result {
    /// Lo cortado acaba en una palabra entera y con peso: ni «geomét…» ni «procesamiento de…».
    func tidy(_ text: String) -> Self {
        guard var last = lines.last, last.hasSuffix("…"), !text.hasSuffix("…") else { return self }
        let mark = CharacterSet(charactersIn: " ,;:.")
        let whole = Set(text.split(separator: " ").map { $0.trimmingCharacters(in: mark) })
        var words = last.dropLast().split(separator: " ").map(String.init)
        func isLoose(_ word: String) -> Bool { !whole.contains(word.trimmingCharacters(in: mark)) || word.count <= 3 && word.allSatisfy(\.isLowercase) }
        while words.count > 1, let word = words.last, isLoose(word) { words.removeLast() }
        last = words.joined(separator: " ").trimmingCharacters(in: mark) + "…"
        var out = self
        out.lines[out.lines.count - 1] = last
        return out
    }
}

extension TextFit {
    /// En un renglón, a su tamaño; lo que no cabe se corta.
    static func oneLine(_ text: String, size: CGFloat, width: CGFloat) -> String {
        fit(text, size: size, min: size, lines: 1, extraLines: 1, weight: 520, width: width).tidy(text).lines.first ?? text
    }

    /// Un detalle en un renglón, con la letra hasta 17; si ni así cabe, en dos. Solo entonces se corta.
    static func detail(_ text: String, size: CGFloat, width: CGFloat) -> Result {
        guard !text.isEmpty else { return Result(size: size, lines: []) }
        let floor = min(TallStage.smallestText, size)
        let one = fit(text, size: size, min: floor, lines: 1, extraLines: 1, weight: 520, width: width)
        guard one.lines.last?.hasSuffix("…") == true, !text.hasSuffix("…") else { return one }
        return fit(text, size: floor, min: floor, lines: 2, extraLines: 2, weight: 520, width: width).tidy(text)
    }
}

/// El cuerpo de Bob-0 como recorte, para la letra de dos colores de «te toca ya». Lo sigue fotograma a fotograma mientras se mueve.
private struct BobClip: ViewModifier {
    var persona: Persona
    /// Sin recorte: todo a la vista.
    var isOn: Bool
    @Environment(\.isRendering) private var isRendering

    func body(content: Content) -> some View {
        content.mask {
            if !isOn { Rectangle().transition(.identity) }
            else if isRendering { PersonaOutline(shape: persona.settledFrame().body).transition(.identity) }
            else {
                TimelineView(.animation(minimumInterval: 1 / 60, paused: !persona.isAnimating)) { _ in
                    let _ = persona.revision
                    PersonaOutline(shape: persona.frame().body)
                }
                .transition(.identity)
            }
        }
    }
}

private struct PersonaOutline: View {
    var shape: PersonaFrame.Body?

    var body: some View {
        Canvas { context, _ in
            guard let shape else { return }
            context.translateBy(x: shape.rect.midX, y: shape.rect.midY)
            context.rotate(by: .degrees(shape.rotation))
            let box = CGRect(x: -shape.rect.width / 2, y: -shape.rect.height / 2, width: shape.rect.width, height: shape.rect.height)
            context.fill(shape.outline(in: box), with: .color(.black))
        }
    }
}

extension View {
    func clippedToBob(_ persona: Persona, isOn: Bool) -> some View { modifier(BobClip(persona: persona, isOn: isOn)) }
}

/// Lo de encima o lo de debajo de una altura: la hora se dibuja en crema y en tinta mientras sube el amarillo.
struct HorizonClip: Shape {
    var y: CGFloat
    var isAbove: Bool

    var animatableData: CGFloat {
        get { y }
        set { y = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path(isAbove ? CGRect(x: rect.minX - 100, y: rect.minY - 100, width: rect.width + 200, height: max(0, y - rect.minY + 100))
            : CGRect(x: rect.minX - 100, y: y, width: rect.width + 200, height: max(0, rect.maxY + 100 - y)))
    }
}

/// Lo que aguanta el giro y lo comparten la pantalla y lo de detrás: el dibujo a la vista y el paso a «te toca ya».
@MainActor @Observable final class TallTodayState {
    /// El dibujo a la vista. Nil: el que toque, ya puesto.
    var drawing: TodayDrawing?
    var amberUp = false
    /// El color de la clase que lo levantó: al acabar baja con el suyo, no con el de lo siguiente.
    var amberTone: Tone?
    /// A quién de los que esperan se está mirando. Nil: al primero. Por su nombre y no por su turno: si llega otro, no cambia bajo el dedo.
    var waitingID: String?
    var isAdjusting = false
    @ObservationIgnored private var step: Task<Void, Never>?
    /// El dibujo al que se va o en el que se está.
    @ObservationIgnored private var target: TodayDrawing?

    func waiting(_ first: WaitingCard, _ all: [WaitingCard]) -> WaitingCard { all.first { $0.id == waitingID } ?? all.first ?? first }

    /// Al siguiente de los que esperan.
    func pass(_ all: [WaitingCard]) {
        guard !all.isEmpty else { return }
        let i = all.firstIndex { $0.id == waitingID } ?? 0
        waitingID = all[(i + 1) % all.count].id
    }

    func shown(_ real: TodayDrawing) -> TodayDrawing { drawing ?? real }
    func isAmberUp(_ real: TodayDrawing) -> Bool { drawing == nil ? real.kind == .due : amberUp }
    func amberTone(_ next: NextCard) -> Tone { drawing != nil && amberUp ? amberTone ?? next.tone : next.tone }

    /// Al cumplirse la media hora: primero sube el amarillo y luego Bob-0 se recoge. Al acabar, al revés.
    /// `animated: false`: ya puesto. Es lo que toca al abrir la app, al volver a ella y al girar.
    func go(to real: TodayDrawing, tone: Tone? = nil, animated: Bool, reduceMotion: Bool) {
        if real.kind == .due, amberTone != tone { withAnimation(animated && amberUp ? .easeInOut(duration: 0.4) : nil) { amberTone = tone } }
        if animated, target == real { return }
        target = real
        step?.cancel()
        let isDue = real.kind == .due
        func put() {
            if drawing != real { drawing = real }
            if amberUp != isDue { amberUp = isDue }
        }
        guard animated, let old = drawing else {
            // Ya puesto de verdad: al volver a Hoy, la hora se teñía poco a poco.
            var still = Transaction()
            still.disablesAnimations = true
            return withTransaction(still, put)
        }
        if reduceMotion { return withAnimation(.easeInOut(duration: 0.3), put) }
        guard (old.kind == .due) != isDue || amberUp != isDue else {
            // El bloque en marcha crece en 0,42 s; entre los demás dibujos, 0,6 s, como Bob-0.
            return withAnimation(.stage(old.isRunning != real.isRunning ? 0.42 : 0.6), put)
        }
        if isDue {
            withAnimation(.stage(0.45)) { amberUp = true }
            step = Task {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                withAnimation(.stage(0.55)) { drawing = real }
            }
        } else {
            withAnimation(.stage(0.55)) { drawing = real }
            step = Task {
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                withAnimation(.stage(0.45)) { amberUp = false }
            }
        }
    }
}

/// «Open-Meteo.com · CC BY 4.0», en pequeño junto al tiempo que hará.
struct CreditLinks: View {
    var isStacked = false
    var spacing: CGFloat = 4
    static let font: CGFloat = 17
    static var width: CGFloat { TextFit.width("\(WeatherCredit.source) · \(WeatherCredit.licence)", font: AppFont.ctFont(font, 520)) }

    /// Su `y` para que caiga en la misma línea base que el renglón `line` de un texto que empieza en `top`.
    static func y(below top: CGFloat, line: Int, size: CGFloat, lineHeight: CGFloat) -> CGFloat {
        top + CGFloat(line) * size * lineHeight + (size * lineHeight - 20) / 2 + 0.34 * (size - font)
    }

    /// Si, acabando en `end` y empezando en `top`, quedan a menos de 12 puntos del primer ojo (que mirando abajo baja un poco).
    static func isNear(_ pose: TallPose, end: CGFloat, top: CGFloat) -> Bool {
        let radius = pose.eye / 2, center = CGPoint(x: pose.eyes.x + radius, y: pose.eyes.y + pose.eye * 0.65)
        return hypot(max(0, center.x - end), max(0, top + 3 - center.y)) < radius + 12
    }

    var body: some View {
        let row = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: spacing))
        row {
            Link(destination: WeatherCredit.url) { Text(WeatherCredit.source).underline() }.frame(height: 20)
            if !isStacked { Text("·").accessibilityHidden(true).frame(height: 20) }
            Link(destination: WeatherCredit.licenceURL) { Text(WeatherCredit.licence).underline() }.frame(height: 20)
        }
        .font(.app(Self.font, 520))
        .buttonStyle(.plain)
        .fixedSize()
    }
}

/// El nombre de lo siguiente y sus renglones. Se dibuja dos veces en «te toca ya»: tinta sobre el amarillo y crema sobre Bob-0.
struct TallNext: View {
    var next: NextCard
    var layout: TallTodayLayout
    var stage: TallStage
    var color: Color
    var color2: Color
    var hasCredit = false
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack(alignment: .topLeading) {
            name
            lines.foregroundStyle(color2)
            if layout.name == .due, !next.countdown.isEmpty {
                let size = stage.font(56)
                TallLines(lines: [next.countdown], size: min(size, size * stage.pt(360) / max(1, TextFit.width(next.countdown, font: AppFont.ctFont(size, theme.titleWeight), tracking: -0.026 * size))),
                          weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
                    .foregroundStyle(color)
                    .offset(x: stage.x(52), y: stage.up(352))
            }
        }
    }

    private func open() { if let url = next.url { openURL(url) } }

    /// Dónde va, su tamaño y el ancho que tiene sin pisar los ojos ni lo de al lado.
    private var metrics: (x: CGFloat, y: CGFloat, size: CGFloat, width: CGFloat, floor: CGFloat) {
        switch layout.name {
        case .beside: (stage.x(52), stage.up(436), stage.font(100), stage.pt(386), stage.font(64))
        case .due: (stage.x(52), stage.up(436), stage.font(100), stage.pt(360), stage.font(64))
        case .under: (stage.x(52), stage.y(318), stage.font(112), stage.pt(308), stage.font(64))
        case .night: (stage.x(52), stage.y(318), stage.font(100), stage.pt(380), stage.font(64))
        case .expiry: (stage.x(51), stage.y(266), stage.font(72), stage.pt(440), stage.font(48))
        }
    }

    private var nameFit: TextFit.Result {
        let m = metrics
        let natural = TextFit.width(next.title, font: AppFont.ctFont(m.size, theme.titleWeight), tracking: -0.026 * m.size)
        let size = min(m.size, m.size * m.width / max(1, natural))
        if size >= m.floor { return TextFit.Result(size: size, lines: [next.title]) }
        return TextFit.fit(next.title, size: stage.font(52), min: stage.font(40), extraLines: 2, weight: theme.titleWeight, width: m.width,
                           height: stage.pt(104), tracking: -0.026, lineHeight: 50.0 / 52, prefersTwo: true).tidy(next.title)
    }

    private var name: some View {
        let m = metrics, fit = nameFit
        let two = fit.lines.count > 1
        // En un renglón y más pequeño, la base no se mueve: sigue pegado a lo que va debajo. Con los renglones al lado, centrado con ellos.
        let drop = (m.size - fit.size) * (layout.name == .under || layout.name == .night ? 0.5 : 0.86)
        return TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: two ? 50.0 / 52 : 1.02)
            .foregroundStyle(color)
            // Antes de colocarlo: si no, lo que se toca se queda en la esquina.
            .contentShape(Rectangle())
            .onTapGesture { open() }
            .accessibilityAddTraits(.isHeader)
            .accessibilityActions { if next.url != nil { Button("Abrir") { open() } } }
            // En dos renglones, donde en el dibujo de los nombres largos.
            .offset(x: m.x, y: two ? m.y + stage.pt(layout.name == .beside || layout.name == .due ? 4 : 0) : m.y + drop)
    }

    /// Los renglones de debajo del nombre, o de al lado: qué dicen, dónde empiezan y su letra. El tiempo que hará, el último.
    static func detail(_ next: NextCard, _ layout: TallTodayLayout, _ stage: TallStage, hasCredit: Bool) -> (lines: [String], origin: CGPoint, size: CGFloat, height: CGFloat)? {
        guard layout.name != .night, layout.name != .expiry else { return nil }
        let isUnder = layout.name == .under
        let all = layout.name == .due ? next.dueLines : next.tallLines
        let size = stage.font(isUnder ? 29 : 27), small = stage.font(22), height: CGFloat = isUnder ? 38.0 / 29 : 35.0 / 27
        let x = stage.x(isUnder ? 376 : 54), y = isUnder ? stage.y(342) : stage.up(546)
        // Junto a la cabeza hay menos sitio que junto al cuerpo.
        let width = isUnder ? stage.size.width - x - stage.x(20) : layout.name == .due ? min(stage.pt(392), creditLimit(layout, stage) - x - stage.pt(12)) : stage.pt(392)
        /// Los renglones que ocupa, con el del enlace si va debajo.
        func rows(_ lines: [String], _ size: CGFloat) -> Int {
            let ends = lines.map { x + TextFit.width($0, font: AppFont.ctFont(size, 520)) }
            return lines.count + (hasCredit && creditPlace(ends: ends, layout, stage) == .below ? 1 : 0)
        }
        let wrapped = TallWrap.lines(all, size: size, width: width)
        if rows(wrapped, size) <= 2 { return (wrapped, CGPoint(x: x, y: y), size, height) }
        // Tres no caben con la letra entera: ni encima del bloque ni, junto al nombre, encima de lo de después.
        var tight = TallWrap.lines(all, size: small, width: width)
        if rows(tight, small) > 3, all.count > 1 {
            tight = [TextFit.oneLine(all.dropLast().joined(separator: ", "), size: small, width: width), all[all.count - 1]]
        }
        // Junto al nombre, centrado con él.
        return (tight, CGPoint(x: x, y: isUnder ? stage.y(376) - CGFloat(rows(tight, small)) * small * height / 2 : y), small, height)
    }

    /// Dónde cabe el enlace de Open-Meteo: tras el último renglón; en dos, a su lado (junto a la cabeza); o debajo.
    enum CreditPlace { case after, stacked, below }

    /// `ends`: hasta dónde llega cada renglón.
    static func creditPlace(ends: [CGFloat], _ layout: TallTodayLayout, _ stage: TallStage) -> CreditPlace {
        let limit = creditLimit(layout, stage)
        if (ends.last ?? 0) + 14 + CreditLinks.width <= limit { return .after }
        return layout.name == .due && (ends.suffix(2).max() ?? 0) + 14 + CreditLinks.width * 0.6 <= limit ? .stacked : .below
    }

    /// Hasta los ojos, hasta su cabeza o hasta el margen.
    private static func creditLimit(_ layout: TallTodayLayout, _ stage: TallStage) -> CGFloat {
        layout.name == .under ? stage.right(814) : stage.mid(layout.name == .due ? 416 : 500)
    }

    /// Si lo que dice del tiempo es de Open-Meteo y no de ejemplo.
    static func hasCredit(_ next: NextCard, _ model: WindowModel) -> Bool {
        !next.note.isEmpty && next.clashLine == nil && !model.isWeatherSample && model.app.eventWeather[next.id]?.note != nil
    }

    @ViewBuilder private var lines: some View {
        switch layout.name {
        case .beside, .due, .under:
            if let detail = Self.detail(next, layout, stage, hasCredit: hasCredit) {
                TallLines(lines: detail.lines, size: detail.size, weight: 520, lineHeight: detail.height).offset(x: detail.origin.x, y: detail.origin.y)
            }
        case .night:
            TallLines(lines: [next.countdown], size: stage.font(46), weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
                .foregroundStyle(color)
                .offset(x: stage.x(452), y: stage.y(327))
            TallLines(lines: TallWrap.lines([next.place, next.clashLine ?? ""].filter { !$0.isEmpty }, size: stage.font(27), width: stage.size.width - stage.x(474)),
                      size: stage.font(27), weight: 520, lineHeight: 35.0 / 27)
                .offset(x: stage.x(454), y: stage.y(377))
        case .expiry:
            TallLines(lines: Array(next.tallLines.prefix(1)), size: stage.font(25), weight: 520, lineHeight: 32.0 / 25)
                .offset(x: stage.x(52), y: stage.y(350))
        }
    }
}

/// La cápsula de después, apoyada detrás de la cabeza.
struct TallLaterPill: View {
    var later: LaterCard
    var y: CGFloat
    var end: CGFloat
    var stage: TallStage
    /// Sobre el amarillo la sombra es marrón.
    var isOverAmber = false
    var action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        let size = stage.font(23)
        let footWidth = measure(later.foot, size)
        // Nombre largo: crece a la izquierda hasta 296 y la letra baja a 20; si aún no, el corto.
        let width = min(296, max(262, footWidth / stage.k + 36))
        let footSize = footWidth <= stage.pt(width - 36) ? size : stage.font(20)
        let fits = measure(later.foot, footSize) <= stage.pt(width - 28)
        let foot = fits || later.isFull ? later.foot : later.short
        // Lo que ocupa girada 8°: solo se alarga el tramo recto.
        let box = (width - 104) * 0.9903 + 104
        let center = CGPoint(x: stage.mid(end - box / 2), y: stage.up(y + 52))

        ZStack {
            ForEach(Array(later.behind.enumerated()), id: \.offset) { i, tone in
                Capsule(style: .circular).fill(fill(tone))
                    .frame(width: stage.pt(i == 0 ? 240 : 244), height: stage.pt(104))
                    .rotationEffect(.degrees(i == 0 ? -3 : 13))
                    .position(x: stage.mid((i == 0 ? 626 : 694) - (813.5 - end)), y: stage.up(y + (i == 0 ? -6 : 2) + 52))
                    .accessibilityHidden(true)
            }
            Button(action: action) {
                VStack(spacing: 0) {
                    let head = stage.font(40)
                    TallLines(lines: [later.head], size: head, weight: theme.titleWeight, tracking: -0.04, lineHeight: 1).padding(.trailing, -0.04 * head)
                    TallLines(lines: [clipped(foot, footSize, stage.pt(width - 24))], size: footSize, weight: 560, tracking: -0.012, lineHeight: 1.1)
                }
                .foregroundStyle(theme.paint(.cream).ink)
                .padding(.bottom, stage.pt(10))
                .frame(width: stage.pt(width), height: stage.pt(104))
                .background { background }
                .contentShape(Capsule(style: .circular))
                .modifier(WatchedFocus())
            }
            .buttonStyle(.plain)
            .rotationEffect(.degrees(8))
            .position(center)
            .accessibilityLabel("Después, \(later.head), \(later.foot). Ver la semana")
        }
    }

    private func measure(_ text: String, _ size: CGFloat) -> CGFloat { TextFit.width(text, font: AppFont.ctFont(size, 560), tracking: -0.012 * size) }

    private func clipped(_ text: String, _ size: CGFloat, _ width: CGFloat) -> String {
        guard measure(text, size) > width else { return text }
        var shown = text
        while shown.count > 2, measure(shown + "…", size) > width { shown = String(shown.dropLast()).trimmingCharacters(in: .whitespaces) }
        return shown + "…"
    }

    private func fill(_ tone: Tone) -> LinearGradient {
        let paint = theme.paint(tone)
        return LinearGradient(colors: [paint.top, paint.middle, paint.bottom], startPoint: .top, endPoint: .bottom)
    }

    @ViewBuilder private var background: some View {
        let shadow = isOverAmber ? Color(.sRGB, red: 96 / 255, green: 54 / 255, blue: 0, opacity: 0.62)
            : theme.isLight ? theme.paint(.cream).shadow : Color(.sRGB, red: 0, green: 46 / 255, blue: 37 / 255, opacity: 0.6)
        ZStack {
            DropShadow(color: shadow, radius: stage.pt(52))
            if theme.isLight {
                // En Claro, con más color para que no se pierda en el cielo.
                Capsule(style: .circular).fill(LinearGradient(colors: [Color(.sRGB, red: 0.84, green: 0.90, blue: 1), Color(.sRGB, red: 0.70, green: 0.81, blue: 0.98)],
                                                              startPoint: .top, endPoint: .bottom))
            } else {
                PaintFill(paint: theme.paint(.cream), shape: Capsule(style: .circular))
            }
        }
    }
}

/// El color de la clase en «te toca ya». `isAlone`: sin bloques debajo se cierra por abajo.
struct TallAmber: View {
    var paint: Theme.Paint
    var stage: TallStage
    var isAlone: Bool

    var body: some View {
        let radius = stage.pt(44), bottom = isAlone ? radius : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: radius, style: .circular)
        ZStack {
            UpShadow(radius: radius, stage: stage)
            PaintFill(paint: paint, shape: shape)
            TopLight(shape: shape, stage: stage)
        }
    }
}

/// Lo que va detrás de Bob-0: la cápsula de después y, en «te toca ya», el color de la clase con su letra en tinta.
struct TallTodayBehind: View {
    var model: WindowModel
    var stage: TallStage
    var state: TallTodayState
    /// «Avísame mañana» cambia también lo de detrás, y en el momento.
    @AppStorage(PadExpiry.key) private var mutedDay = ""
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.padExpiry) private var padExpiry
    @Environment(\.isRendering) private var isRendering

    var body: some View {
        let board = model.today
        let real = board.drawing(now: model.now, calendar: model.calendar)
        let amberUp = state.isAmberUp(real)
        let _ = mutedDay
        let expiring = PadExpiry.notice(padExpiry, isRendering: isRendering, now: model.now, calendar: model.calendar) != nil
        let layout = TallTodayLayout(board: board, drawing: state.shown(real), expiring: expiring)
        ZStack(alignment: .topLeading) {
            if amberUp, let next = board.next {
                let paint = theme.paint(state.amberTone(next))
                // Ya puesto, hasta el bloque de debajo; subiendo, hasta donde estará.
                let end = layout.amber == nil ? TallTodayLayout.amberEnd(board, now: model.now, calendar: model.calendar) : layout
                let rect = TallAmber.rect(end, stage)
                let top = stage.y(36), height = rect.maxY - top
                TallAmber(paint: paint, stage: stage, isAlone: end.isAmberAlone)
                    .padPlace(CGRect(x: rect.minX, y: top, width: rect.width, height: height))
                    // Sube entero desde detrás de Bob-0; con «Reducir movimiento», aparece.
                    .transition(reduceMotion ? .opacity : .offset(y: height))
                    .accessibilityHidden(true)
                // Desde que sube: el cuerpo de 01 la tapa y, al recogerse, la descubre ya en tinta.
                if layout.amber != nil || layout.name == .beside {
                    TallNext(next: next, layout: layout, stage: stage, color: paint.ink, color2: paint.ink2, hasCredit: TallNext.hasCredit(next, model))
                        .accessibilityHidden(true)
                        .id(next.id)
                        .transition(.blockFace)
                }
            }
            if let later = board.later, let y = layout.pillY {
                TallLaterPill(later: later, y: y, end: layout.pillEnd, stage: stage, isOverAmber: amberUp) { model.go(.week) }
                    .accessibilitySortPriority(2.5)
            }
        }
        .animation(isRendering ? nil : reduceMotion ? .easeInOut(duration: 0.3) : .stage(0.6), value: expiring)
        .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
    }
}

extension TallAmber {
    /// Ya puesto, hasta el bloque de debajo; subiendo, hasta donde estará. Sin bloques se cierra por abajo; con ellos, se mete por detrás del primero.
    static func rect(_ layout: TallTodayLayout, _ stage: TallStage) -> CGRect {
        let block = layout.amber ?? .init(y: 36, height: 762)
        return stage.block(block.y, block.height + (layout.isAmberAlone ? 0 : 60))
    }
}

extension TallTodayLayout {
    /// El dibujo al que va el amarillo, aunque aún no esté puesto.
    static func amberEnd(_ board: TodayBoard, now: Date, calendar: Calendar) -> TallTodayLayout {
        TallTodayLayout(board: board, drawing: board.drawing(now: now, calendar: calendar), expiring: false)
    }

    var isAmberAlone: Bool { amber != nil && task == nil && waiting == nil }
    /// El nombre de lo siguiente va encima de Bob-0; si no, sobre el fondo.
    var isNameOnBody: Bool { name == .beside || name == .due }

    init(board: TodayBoard, drawing: TodayDrawing, expiring: Bool) {
        self.init(drawing: drawing, hasTask: board.task != nil, hasWaiting: board.waiting != nil, hasLater: board.later != nil,
                  hasTomorrow: board.tomorrow != nil, expiring: expiring)
    }
}
