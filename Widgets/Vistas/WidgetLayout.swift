import NimbusCore
import SwiftUI

/// En qué aparato se dibuja. En el iPad el sistema enseña el widget algo encogido (se hace a 155 y se ve a 136) y se toca
/// con el dedo: tiene sus composiciones, en `WidgetLayout+Pad`.
enum WidgetMetrics {
    case mac, pad
    #if os(macOS)
    static let current = WidgetMetrics.mac
    #else
    static let current = WidgetMetrics.pad
    #endif
}

/// Las doce composiciones. Las medidas son las del catálogo (`estilo.css`, 170 y 364 de alto) y salen multiplicadas
/// por la escala del widget; el ancho, el que haya.
struct WidgetLayout {
    var backdrop = WidgetBackdrop.ground
    var marks: [WidgetMark] = []
    var taps: [WidgetTap] = []

    let state: WidgetState
    let style: WidgetStyle
    let size: CGSize
    let metrics: WidgetMetrics
    /// Puntos por unidad del catálogo. En el iPad, por punto de los que se ven en pantalla.
    let unit: CGFloat
    let width: CGFloat, height: CGFloat

    init(_ state: WidgetState, style: WidgetStyle, size: CGSize? = nil, metrics: WidgetMetrics = .current) {
        var state = state
        // Un ejemplo no es de ninguna hora, y en el iPad no hay sitio para decir las dos cosas.
        if metrics == .pad, state.isSample { state.read = nil }
        self.state = state
        self.style = style
        let shape = WidgetShape.of(state.kind)
        let size = size ?? (metrics == .pad ? shape.padSize : shape.size)
        self.size = size
        self.metrics = metrics
        unit = metrics == .pad ? (shape == .large ? size.width / 300 : size.height / 136) : (shape == .large ? size.width / 364 : size.height / 170)
        width = size.width / unit
        height = size.height / unit

        if metrics == .pad {
            layoutPad()
            return
        }
        switch state.content {
        case .say(let say): layoutSay(say)
        case .next(let event): layoutNext(event)
        case .free(let piece): layoutFree(piece)
        case .day(let caps): layoutDay(caps)
        case .waiting(let person): layoutWaiting(person)
        case .due(let task): layoutDue(task)
        case .countdown(let countdown): layoutCountdown(countdown)
        case .face(let say): layoutFace(say)
        case .sky(let sky): layoutSky(sky)
        case .ask(let questions): layoutAsk(questions)
        case .today(let today): layoutToday(today)
        case .course(let course, let canUndo): layoutCourse(course, canUndo: canUndo)
        case .week(let title, let columns): layoutWeek(title, columns)
        }
        if state.isSample { badge() }
    }

    // MARK: Piezas

    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x * unit, y: y * unit, width: w * unit, height: h * unit) }

    /// La letra nunca baja de 12 puntos; en el iPad, de 14 de los que se ven.
    func points(_ size: CGFloat) -> CGFloat { max(metrics == .pad ? 14 * unit : 12, size * unit) }

    /// Un texto partido para ese ancho, todavía sin colocar. `floor` en unidades del catálogo.
    func label(_ text: String, _ size: CGFloat, _ weight: Double, width limit: CGFloat, lines: Int = 1, floor: CGFloat? = nil,
                       tracking: CGFloat = 0, lineHeight: CGFloat = 1.25, ink: Color, under: [Color]) -> WidgetLabel {
        let fit = WidgetFit.fit(text, size: points(size), floor: floor.map(points) ?? (metrics == .pad ? points(size * 0.8) : nil), lines: lines, weight: weight, width: limit * unit, tracking: tracking)
        return WidgetLabel(lines: fit.lines, size: fit.size, weight: weight, tracking: tracking, lineHeight: lineHeight, ink: ink, under: under, isCut: fit.isCut)
    }

    func title(_ text: String, _ size: CGFloat = 20, width limit: CGFloat, lines: Int = 2, ink: Color, under: [Color], floor: CGFloat? = nil) -> WidgetLabel {
        label(text, size, style.titleWeight, width: limit, lines: lines, floor: floor, tracking: -0.022, lineHeight: 1.08, ink: ink, under: under)
    }

    /// Una hora o una cifra: encoge lo que haga falta, pero entera.
    func number(_ text: String, _ size: CGFloat, width limit: CGFloat, ink: Color, under: [Color]) -> WidgetLabel {
        let fitted = WidgetFit.whole(text, size: size * unit, weight: style.numberWeight, width: limit * unit, tracking: -0.045)
        return WidgetLabel(lines: [text], size: fitted, weight: style.numberWeight, tracking: -0.045, lineHeight: 0.9, ink: ink, under: under, isAccent: true)
    }

    /// Coloca el texto con su esquina de arriba a la izquierda (o el centro, o la derecha, según `align`) y devuelve dónde ha quedado.
    @discardableResult
    mutating func put(_ label: WidgetLabel, x: CGFloat, y: CGFloat, align: HorizontalAlignment = .leading, into list: inout [WidgetMark]) -> CGRect {
        var label = label
        let w = label.width.rounded(.up)
        let left = x * unit - (align == .center ? w / 2 : align == .trailing ? w : 0)
        label.align = align
        label.frame = CGRect(x: left, y: y * unit, width: w, height: label.height)
        list.append(.text(label))
        return label.frame
    }

    @discardableResult
    mutating func put(_ label: WidgetLabel, x: CGFloat, y: CGFloat, align: HorizontalAlignment = .leading) -> CGRect {
        var list = marks
        let frame = put(label, x: x, y: y, align: align, into: &list)
        marks = list
        return frame
    }

    func units(_ label: WidgetLabel) -> CGFloat { label.height / unit }

    /// Los ojos solos, con su borde izquierdo, su borde de arriba y el diámetro.
    mutating func eyes(left: CGFloat, top: CGFloat, size e: CGFloat, face: WidgetFace = .open) {
        marks.append(.head(WidgetHead(box: rect(left, top, 2.38 * e, 1.07 * e), hasBody: false, face: face)))
    }

    var ground: [Color] { style.muted ? [] : style.ground }

    func paint(_ tone: Tone) -> WidgetFill {
        if style.muted { return .solid(style.block) }
        let p = style.theme.paint(tone)
        return WidgetFill(stops: [.init(color: p.top, location: 0), .init(color: p.middle, location: 0.58), .init(color: p.bottom, location: 1)],
                          angle: style.theme.tilt, sheen: style.theme.isLight ? style.theme.sheen : nil)
    }

    var cue: WidgetFill {
        // Apagado, el mismo oscuro translúcido de la cabeza.
        if style.muted { return .solid(WidgetStyle.rgb(0x18202c, 0.42)) }
        // `cueL -40 %, cue 60 %`: en el borde ya va un 40 % del camino.
        let top = mix(style.cueLightHex, style.cueHex, 0.4), bottom = WidgetStyle.rgb(style.cueHex)
        return WidgetFill(stops: [.init(color: top, location: 0), .init(color: bottom, location: 0.6), .init(color: bottom, location: 1)], angle: style.theme.tilt)
    }

    func mix(_ a: UInt32, _ b: UInt32, _ k: Double) -> Color {
        func part(_ shift: UInt32) -> Double { (Double(a >> shift & 255) * (1 - k) + Double(b >> shift & 255) * k) / 255 }
        return Color(.sRGB, red: part(16), green: part(8), blue: part(0))
    }

    /// Fondo del widget de un color, y con qué se escribe encima.
    mutating func tinted(_ tone: Tone) -> (ink: Color, under: [Color]) {
        let fill = paint(tone)
        backdrop = .fill(fill)
        return (style.ink(tone), style.muted ? [] : fill.colors)
    }

    var footnoteRoom: CGFloat { state.read == nil ? 0 : 17 }

    /// El renglón menor que se añade abajo cuando lo leído ya tiene un rato.
    private mutating func footnote(ink: Color, under: [Color], x: CGFloat = 16) {
        guard let read = state.read else { return }
        put(label(read, 12.5, 540, width: width - 2 * x, ink: ink, under: under), x: x, y: height - 12 - 15.6)
    }

    private mutating func badge() {
        // En Claro, opaca: blanca sobre blanco no se vería.
        let light = style.theme.isLight
        let ink = style.muted ? Color.white : light ? WidgetStyle.rgb(0x1d2140) : style.theme.softInk
        let fill = style.muted ? style.block : light ? WidgetStyle.rgb(0xdbe4fa) : style.theme.soft
        let text = label("Ejemplo", 12.5, 620, width: 120, ink: ink, under: style.muted ? [] : light ? [fill] : [.black, fill])
        let w = text.width / unit + 14
        marks.append(.box(rect(width - 7 - w, 2.5, w, 17), radius: 8.5 * unit, fill: .solid(fill), shadow: nil))
        put(text, x: width - 7 - w / 2, y: 11 - units(text) / 2, align: .center)
    }

    // MARK: Sin datos

    /// Todo el widget es el cuerpo de Bob-0, con los ojos dentro.
    private mutating func layoutSay(_ say: SayPiece) {
        let large = size.height > 200, small = size.width < 200
        backdrop = .fill(cue)
        let under = style.muted ? [] : cue.colors, ink = style.cueInk
        eyes(left: 18, top: large ? 34 : small ? 16 : 22, size: large ? 104 : small ? 44 : 56, face: say.face)
        let room = width - 32
        let detail = say.detail.map { label($0, large ? 17 : 14, 540, width: room, lines: 2, floor: 12.5, ink: ink.opacity(0.85), under: under) }
        let detailTop = height - 16 - (detail.map(units) ?? 0)
        if let detail { put(detail, x: 16, y: detailTop) }
        // En el mediano, un renglón si cabe: con dos se acerca a los ojos.
        var text = title(say.title, large ? 33 : small ? 20 : 25, width: room, lines: large || small ? 2 : 1, ink: ink, under: under, floor: large ? 24 : small ? 16 : 20)
        if text.isCut { text = title(say.title, 20, width: room, lines: small ? 3 : 2, ink: ink, under: under, floor: 16) }
        put(text, x: 16, y: detailTop - (detail == nil ? 0 : 6) - units(text))
    }

    // MARK: 1 y 2

    /// La cifra enorme baja un poco para dejar sitio a la cápsula «Ejemplo».
    private var numberTop: CGFloat { state.isSample ? 22 : 16 }

    private mutating func layoutNext(_ event: HourEvent) {
        let (ink, under) = tinted(event.tone)
        put(number(event.clock, 58, width: width - 28, ink: ink, under: under), x: 16 - 0.035 * 58, y: numberTop)
        let when = WidgetText.when(event, now: state.now)
        // Una lectura antigua no puede quitar el «Mañana» ni el «Acaba en»: la hora se leería mal.
        let both = state.read != nil && (event.day != nil || event.isNow)
        let last = label(state.read ?? when, both ? 12.5 : 14, 540, width: width - 32, floor: 12.5, ink: ink, under: under)
        var y = height - 16 - units(last)
        put(last, x: 16, y: y)
        if both {
            let line = label(when, 14, 540, width: width - 32, floor: 12.5, ink: ink, under: under)
            y -= units(line)
            put(line, x: 16, y: y)
        }
        var name = title(event.title, 25, width: width - 32, lines: both ? 1 : 2, ink: ink, under: under, floor: 18)
        if both && name.isCut { name = title(event.title, state.isSample ? 18 : 20, width: width - 32, ink: ink, under: under, floor: 18) }
        put(name, x: 16, y: numberTop + 52.2 + 9)
    }

    private mutating func layoutFree(_ piece: FreePiece) {
        let (ink, under) = tinted(.cream)
        let text: String
        switch piece {
        case .free(let until, let before):
            let span = WidgetText.span(until: until, now: state.now)
            bigNumber(span.number, unit: span.unit, size: 78, ink: ink, under: under)
            text = "libres antes de \(before)"
        case .busy(_, let clock, let after):
            put(number(clock, 58, width: width - 28, ink: ink, under: under), x: 16 - 0.035 * 58, y: numberTop)
            text = "libre al acabar \(after)"
        case .say: return
        }
        var name = title(text, width: width - 32, ink: ink, under: under)
        // Como en el catálogo, «libres antes» arriba y «de …» debajo, si cabe.
        if case .free(_, let before) = piece {
            let tail = title("de \(before)", width: width - 32, lines: 1, ink: ink, under: under)
            if !tail.isCut && tail.size == name.size { name.lines = ["libres antes"] + tail.lines; name.isCut = false }
        }
        bottom(name, ink: ink, under: under)
    }

    private mutating func bottomTitle(_ text: String, ink: Color, under: [Color]) {
        bottom(title(text, width: width - 32, ink: ink, under: under), ink: ink, under: under)
    }

    private mutating func bottom(_ label: WidgetLabel, ink: Color, under: [Color]) {
        put(label, x: 16, y: height - 16 - footnoteRoom - units(label) + (state.read == nil ? 0 : 3))
        footnote(ink: ink, under: under)
    }

    /// La cifra enorme con la unidad pequeña al lado, en la misma línea base. Sin unidad, una palabra.
    mutating func bigNumber(_ value: String, unit name: String?, size base: CGFloat, ink: Color, under: [Color], top: CGFloat? = nil) {
        let numberTop = top ?? self.numberTop
        guard let name else {
            let word = number(value, metrics == .pad ? base : base == 78 && value.allSatisfy(\.isNumber) ? 78 : 64, width: width - 28, ink: ink, under: under)
            put(word, x: 16 - 0.035 * 64, y: numberTop)
            return
        }
        let small = base * 0.3, gap = small * 0.22
        var tail = WidgetLabel(lines: [name], size: points(small), weight: 620, tracking: -0.02, lineHeight: 0.9, ink: ink, under: under)
        let digits = number(value, base, width: width - 30 - tail.width / unit - gap, ink: ink, under: under)
        let frame = put(digits, x: 16 - 0.035 * base, y: numberTop)
        tail.frame = CGRect(x: frame.maxX + gap * unit, y: frame.minY + digits.baseline - tail.baseline, width: tail.width.rounded(.up), height: tail.height)
        marks.append(.text(tail))
    }

    // MARK: 3. Tu día

    private mutating func layoutDay(_ caps: [DayCap]) {
        backdrop = .ground
        let past = Array(caps.filter { $0.end <= state.now }.suffix(2))
        let next = Array(caps.filter { $0.end > state.now }.prefix(2))
        let tall = height - 28 - (state.read == nil ? 0 : 18)
        var x: CGFloat = 14
        for _ in past {
            marks.append(.box(rect(x, 14, 40, tall), radius: 20 * unit, fill: .solid(style.veil), shadow: nil))
            x += 49
        }
        let each = (width - 14 - x - 9 * CGFloat(next.count - 1)) / CGFloat(max(1, next.count))
        // Con uno solo sobra sitio: lo que queda, en grande.
        let alone = next.count == 1
        for cap in next {
            var fill = paint(cap.tone)
            if fill.sheen != nil { fill.sheen = .white.opacity(0.4); fill.sheenDepth = 0.4 }
            let ink = style.ink(cap.tone), under = style.muted ? [] : fill.colors
            marks.append(.box(rect(x, 14, each, tall), radius: min(44, each / 2) * unit, fill: fill, shadow: style.shadow))
            let clock = number(cap.clock, alone ? 58 : 36, width: each - 14, ink: ink, under: under)
            var big = clock
            big.lineHeight = 1.05
            let name = label(cap.title, alone ? 25 : 18, 600, width: each - 16, lines: 2, floor: alone ? 18 : 14, tracking: -0.02, ink: ink, under: under)
            let top = 14 + (tall - units(big) - units(name)) / 2
            put(big, x: x + each / 2, y: top, align: .center)
            put(name, x: x + each / 2, y: top + units(big), align: .center)
            x += each + 9
        }
        if state.read != nil { footnote(ink: style.over2, under: ground) }
    }

    // MARK: 4. Alguien te espera

    private mutating func layoutWaiting(_ person: WaitingPerson) {
        let (ink, under) = tinted(person.tone)
        var question = title(person.title, 29, width: width - 32, ink: ink, under: under, floor: 21)
        var gap: CGFloat = 8
        // Antes de cortar, tres renglones más pequeños: lo que se pierde es el día y la hora.
        if question.isCut {
            question = title(person.title, 22, width: width - 32, lines: 3, ink: ink, under: under, floor: 21)
            gap = 6
        }
        put(question, x: 16, y: 16)
        let detailTop = 16 + units(question) + gap
        let detail = label(person.detail, 15, 540, width: width - 32, lines: detailTop + 38 <= 112 ? 2 : 1, floor: 12.5, ink: ink, under: under)
        put(detail, x: 16, y: detailTop)

        let name = label(person.button, 15, 620, width: width - 160, tracking: -0.01, ink: style.buttonInk, under: [style.button])
        let w = name.width / unit + 34, frame = rect(16, height - 16 - 36, w, 36)
        var inside: [WidgetMark] = [.box(frame, radius: 18 * unit, fill: .solid(style.button), shadow: nil)]
        put(name, x: 16 + w / 2, y: height - 34 - units(name) / 2, align: .center, into: &inside)
        taps.append(WidgetTap(frame: frame, action: .link(person.link), spoken: person.button, marks: inside))

        let notes = [person.more > 0 ? "y \(person.more) más" : nil, state.read].compactMap { $0 }
        var y = height - 34 - CGFloat(notes.count) * 15.6 / 2
        for note in notes {
            put(label(note, 12.5, 540, width: width - 32 - w - 12, ink: ink, under: under), x: width - 16, y: y, align: .trailing)
            y += 15.6
        }
    }

    // MARK: 5 y 6

    private mutating func layoutDue(_ task: DueTask) {
        let (ink, under) = tinted(task.tone)
        let left = WidgetText.due(task.due, now: state.now, calendar: state.calendar)
        bigNumber(left.number, unit: left.unit, size: 78, ink: ink, under: under)
        bottomTitle(task.title, ink: ink, under: under)
    }

    private mutating func layoutCountdown(_ countdown: WidgetState.Countdown) {
        let (ink, under) = tinted(.mint)
        bigNumber(countdown.number, unit: countdown.unit, size: 78, ink: ink, under: under)
        bottomTitle(countdown.title, ink: ink, under: under)
    }

    // MARK: 7 y 8

    private mutating func layoutFace(_ say: SayPiece) {
        backdrop = .fill(cue)
        let under = style.muted ? [] : cue.colors, ink = style.cueInk
        eyes(left: 18.5, top: 30 - footnoteRoom / 2, size: 56, face: say.face)
        let lines = [say.title, say.detail].compactMap { $0 }.map { title($0, width: width - 32, lines: 1, ink: ink, under: under, floor: 14) }
        var y = height - 16 - footnoteRoom + (state.read == nil ? 0 : 3) - lines.map(units).reduce(0, +)
        // Una sola frase larga ocupa los dos renglones.
        if lines.count == 1 { bottomTitle(say.title, ink: ink, under: under); return }
        for line in lines {
            put(line, x: 16, y: y)
            y += units(line)
        }
        footnote(ink: ink, under: under)
    }

    private mutating func layoutSky(_ sky: SkyPiece) {
        backdrop = .sky(sky)
        let ink: Color = style.muted ? .white : sky.darkInk ? WidgetStyle.rgb(0x1b1211) : .white
        let under = style.muted ? [] : [Self.color(sky.top), Self.color(sky.bottom)]
        let degrees = "\(sky.degrees)°".replacingOccurrences(of: "-", with: String(WidgetFit.untracked))
        put(number(degrees, 78, width: width - 28, ink: ink, under: under), x: 16 - 0.035 * 78, y: numberTop)
        let line = title(sky.line, width: width - 32, ink: ink, under: under, floor: 14)
        // De dónde salen los datos. Pulsar el widget abre la pantalla Tiempo, que lleva los enlaces. El ejemplo es inventado.
        var bottom = height - 16
        if !state.isSample {
            let credit = label("Open-Meteo", 12, 540, width: width - 32, ink: ink, under: under)
            bottom = height - 10 - units(credit)
            put(credit, x: 16, y: bottom)
        }
        put(line, x: 16, y: bottom - units(line))
    }

    static func color(_ parts: [Double]) -> Color {
        let p = parts.count == 3 && parts.allSatisfy(\.isFinite) ? parts.map { min(1, max(0, $0)) } : [0.25, 0.31, 0.5]
        return Color(.sRGB, red: p[0], green: p[1], blue: p[2])
    }

    // MARK: 9. Pregúntame

    private mutating func layoutAsk(_ questions: [QuestionPiece]) {
        backdrop = .ground
        // Una pregunta que no cabe entera se quita: nunca puntos suspensivos.
        var chips = Array(questions.prefix(2)).map { ($0, WidgetFit.width($0.text, size: points(15), weight: 600) / unit + 24) }
        let room = width - 28
        while !chips.isEmpty, chips.map(\.1).reduce(0, +) + 9 * CGFloat(chips.count - 1) > room { chips.removeLast() }
        let spare = chips.isEmpty ? 0 : (room - chips.map(\.1).reduce(0, +) - 9 * CGFloat(chips.count - 1)) / CGFloat(chips.count)
        // Sin preguntas que ofrecer, la cápsula ocupa todo el alto, sin renglón de lectura.
        let alone = chips.isEmpty
        let chip: CGFloat = state.read == nil ? 49 : 42
        let pill: CGFloat = alone ? height - 28 : state.read == nil ? 84 : 68
        marks.append(.box(rect(14, 14, width - 28, pill), radius: min(pill / 2, 56) * unit, fill: cue, shadow: style.shadow))
        let e: CGFloat = alone ? 52 : 36
        eyes(left: 38, top: 14 + (pill - e) / 2, size: e)
        let left = 38 + 2.38 * e + 18
        let prompt = label("Pregúntame algo", alone ? 26 : 22, 600, width: alone ? width - 30 - left : width - 28 - 24 - 104 - 14,
                           lines: alone ? 2 : 1, floor: 16, tracking: -0.02, ink: style.cueInk, under: style.muted ? [] : cue.colors)
        put(prompt, x: left, y: 14 + (pill - units(prompt)) / 2)

        var x: CGFloat = 14
        for (question, natural) in chips {
            let w = natural + spare, frame = rect(x, 14 + pill + 9, w, chip)
            var inside: [WidgetMark] = [.box(frame, radius: min(25, chip / 2) * unit, fill: .solid(style.veil), shadow: nil)]
            let text = label(question.text, 15, 600, width: w - 16, ink: style.over, under: style.muted ? [] : ground + [style.veil])
            put(text, x: x + w / 2, y: 14 + pill + 9 + (chip - units(text)) / 2, align: .center, into: &inside)
            taps.append(WidgetTap(frame: frame, action: .link(.question(question.key)), spoken: question.text, marks: inside))
            x += w + 9
        }
        if !alone { footnote(ink: style.over2, under: ground) }
    }

    // MARK: 10. Hoy

    private mutating func layoutToday(_ today: WidgetState.Today) {
        backdrop = .ground
        let nothing = today.task == nil && today.person == nil
        let column: CGFloat = 188
        switch today.hour {
        case .event(let event):
            put(number(event.clock, 106, width: width - 34, ink: style.over, under: ground), x: 18 - 0.035 * 106, y: 18)
            var name = title(event.title, 33, width: column, ink: style.over, under: ground, floor: 24)
            // Con dos renglones de título y el de la lectura debajo, el título baja de cuerpo.
            if state.read != nil && name.lines.count > 1 { name = title(event.title, 26, width: column, ink: style.over, under: ground, floor: 24) }
            let top = 18 + 95.4 + 12
            put(name, x: 18, y: top)
            let when = WidgetText.when(event, now: state.now)
            let full = event.place.map { "\($0), \(when.prefix(1).lowercased() + when.dropFirst())" } ?? when
            func small(_ text: String) -> WidgetLabel {
                label(text, 16, 540, width: column, lines: name.lines.count > 1 || state.read != nil ? 1 : 2, floor: 12.5, ink: style.over2, under: ground)
            }
            // Si no cabe, se quita el sitio, nunca el cuándo.
            let line = small(full).isCut ? small(when) : small(full)
            let lineTop = top + units(name) + 5
            put(line, x: 18, y: lineTop)
            if let read = state.read {
                put(label(read, 12.5, 540, width: column, ink: style.over2, under: ground), x: 18, y: lineTop + units(line))
            }
        case .say(let say):
            let name = title(say.title, 33, width: width - 36, ink: style.over, under: ground, floor: 24)
            put(name, x: 18, y: 22)
            if let detail = state.read ?? say.detail {
                put(label(detail, 16, 540, width: width - 36, lines: 2, floor: 12.5, ink: style.over2, under: ground), x: 18, y: 22 + units(name) + 6)
            }
        case nil: break
        }

        let both = today.task != nil && today.person != nil, top = height - 14 - 126
        let taskBox = today.task.map { _ in rect(14, top, both ? 196 : width - 28, 126) }
        let personWidth: CGFloat = both ? 131 : width - 28, personLeft = width - 14 - personWidth
        let personBox = today.person.map { _ in rect(personLeft, top, personWidth, 126) }

        let head: CGFloat = nothing ? 176 : 142
        let box = nothing ? rect(182, 190, head, head * 0.94) : rect(width - 12 - head, 113, head, head * 0.94)
        marks.append(.head(WidgetHead(box: box, hasBody: true, face: nothing ? (today.empty?.face ?? .happy) : .open,
                                      gaze: nothing ? .zero : CGPoint(x: -1, y: 0.45),
                                      holes: style.muted ? [taskBox, personBox].compactMap { $0 } : [], holeRadius: 26 * unit)))
        if nothing {
            guard let empty = today.empty else { return }
            let text = title(empty.title, 22, width: 156, lines: 3, ink: style.over, under: ground, floor: 16)
            put(text, x: 18, y: height - 20 - units(text))
            return
        }

        if let task = today.task, let taskBox {
            let w = taskBox.width / unit
            let fill = paint(task.tone), ink = style.ink(task.tone), under = style.muted ? [] : fill.colors
            marks.append(.box(taskBox, radius: 26 * unit, fill: fill, shadow: style.shadow))
            let name = title(task.title, 25, width: w - 32, ink: ink, under: under, floor: 18)
            put(name, x: 30, y: top + 15)
            let due = task.due.map { WidgetText.deadline($0, now: state.now, calendar: state.calendar) } ?? "Sin fecha"
            let line = label(due, 14, 540, width: w - 32, floor: 12.5, ink: ink, under: under)
            put(line, x: 30, y: top + 126 - 15 - units(line))
        }
        if let person = today.person, let personBox {
            let fill = paint(person.tone), ink = style.ink(person.tone), under = style.muted ? [] : fill.colors
            var inside: [WidgetMark] = [.box(personBox, radius: 26 * unit, fill: fill, shadow: style.shadow)]
            if both {
                let name = title(person.short, 20, width: personWidth - 28, lines: 3, ink: ink, under: under, floor: 14)
                put(name, x: personLeft + 16, y: top + 15, into: &inside)
            } else {
                // Con todo el ancho caben la pregunta y el renglón, como en el bloque de la entrega.
                let name = title(person.title, 25, width: personWidth - 32, ink: ink, under: under, floor: 18)
                put(name, x: personLeft + 16, y: top + 15, into: &inside)
                let line = label(person.detail, 14, 540, width: personWidth - 32, floor: 12.5, ink: ink, under: under)
                put(line, x: personLeft + 16, y: top + 126 - 15 - units(line), into: &inside)
            }
            taps.append(WidgetTap(frame: personBox, action: .link(person.link), spoken: person.title, marks: inside))
        }
    }

    // MARK: 11. Curso

    private mutating func layoutCourse(_ course: CoursePiece, canUndo: Bool) {
        let fill = style.muted ? WidgetFill.solid(.clear) : .solid(style.theme.paper)
        backdrop = .fill(fill)
        let under = style.muted ? [] : fill.colors, ink = style.paperInk
        // Sin saber cuántas lecciones son, «0 de 0» no dice nada.
        var used: CGFloat = 16
        if course.total > 0 {
            let done = number("\(course.done)", 88, width: 130, ink: ink, under: under)
            let frame = put(done, x: 16 - 0.035 * 88, y: 16)
            var total = label("de \(course.total)", 17, 620, width: 90, tracking: -0.01, lineHeight: 0.9, ink: style.paperInk2, under: under)
            total.frame = CGRect(x: frame.maxX + 9 * unit, y: frame.minY + done.baseline - total.baseline, width: total.width.rounded(.up), height: total.height)
            marks.append(.text(total))
            used = total.frame.maxX / unit
        }
        let finished = course.done >= course.total
        let room = width - 16 - used - 12
        // En un plan manda lo que toca; el nombre va en la voz.
        let next = finished ? nil : course.next
        var heading = next.map { step($0, width: room, ink: ink, under: under) } ?? title(course.name, 25, width: room, ink: ink, under: under)
        // Un nombre que no cabe se queda en lo de antes de los dos puntos.
        if next == nil, heading.isCut, BoardText.head(course.name) != course.name {
            heading = title(BoardText.head(course.name), 25, width: room, ink: ink, under: under)
        }
        // Con «Ejemplo» baja, pero sin llegar al botón.
        let bottom = put(heading, x: width - 16, y: state.isSample ? min(26, 73.5 - units(heading)) : 17, align: .trailing).maxY / unit
        // Con tres renglones o más, el botón baja lo que haga falta para no quedar pegado; el hilo deja 6 como mucho.
        let drop = heading.lines.count > 2 ? min(6, max(0, bottom + 7.5 - 74)) : 0

        if finished && !canUndo {
            let word = title(course.total > 0 ? "Terminado" : "Sin lecciones", 20, width: 150, lines: 1, ink: ink, under: under)
            put(word, x: width - 16, y: 92 - units(word) / 2, align: .trailing)
        } else {
            let text = canUndo ? "Deshacer" : course.isPlan ? "Sesión hecha" : "Lección hecha"
            let name = label(text, 15, 620, width: 160, tracking: -0.01, ink: style.buttonInk, under: [style.button])
            let w = name.width / unit + 34, button = rect(width - 16 - w, 74 + drop, w, 36)
            var inside: [WidgetMark] = [.box(button, radius: 18 * unit, fill: .solid(style.button), shadow: nil)]
            put(name, x: width - 16 - w / 2, y: 92 + drop - units(name) / 2, align: .center, into: &inside)
            taps.append(WidgetTap(frame: button, action: .lesson(course.id, undo: canUndo), spoken: "\(text), \(course.name)", marks: inside))
        }

        // El hilo: un punto en cada extremo y, en medio, lo hecho.
        let y = height - 16 - 18, length = width - 32 - 18
        let share = course.total > 0 ? min(1, max(0, CGFloat(course.done) / CGFloat(course.total))) : 0
        marks.append(.box(rect(25, y + 6, length, 6), radius: 3 * unit, fill: .solid(style.thread.opacity(0.2)), shadow: nil))
        if share > 0 { marks.append(.box(rect(25, y + 6, length * share, 6), radius: 3 * unit, fill: .solid(style.thread), shadow: nil)) }
        for x in [16, width - 34] { marks.append(.box(rect(x, y, 18, 18), radius: 9 * unit, fill: .solid(style.thread), shadow: nil)) }
    }

    /// El paso que toca, entero: dos renglones; si no cabe, tres más pequeños; después sin el paréntesis y, con las
    /// cifras de tres números dejando poco sitio, cuatro pequeños. Más alto pisaría el botón.
    private func step(_ text: String, width room: CGFloat, ink: Color, under: [Color]) -> WidgetLabel {
        func fitted(_ text: String) -> WidgetLabel {
            let two = title(text, 25, width: room, ink: ink, under: under)
            return two.isCut ? title(text, 17, width: room, lines: 3, ink: ink, under: under, floor: 15) : two
        }
        var whole = fitted(text), bare = text
        if whole.isCut {
            let short = text.replacingOccurrences(of: #" ?\([^)]*\)?"#, with: "", options: .regularExpression)
            if !short.isEmpty { (whole, bare) = (fitted(short), short) }
        }
        return whole.isCut ? title(bare, 13, width: room, lines: 4, ink: ink, under: under, floor: 13) : whole
    }

    // MARK: 12. Semana

    private mutating func layoutWeek(_ phrase: String, _ columns: [NimbusCore.WeekColumn]) {
        backdrop = .ground
        put(title(phrase, 25, width: width - 28, lines: 1, ink: style.over, under: ground, floor: 17), x: 14, y: 16)
        let tall: CGFloat = state.read == nil ? 96 : 84, bottom = height - 14 - (state.read == nil ? 0 : 19)
        let w = (width - 28 - 8 * CGFloat(columns.count - 1)) / CGFloat(columns.count)
        var x: CGFloat = 14
        for column in columns {
            let load = column.load.isFinite ? min(1, max(0, column.load)) : 0
            // Lo menos, un círculo.
            let h = max(w, tall * (0.42 + 0.58 * load))
            let plain = column.isPast || load == 0
            var fill = plain ? WidgetFill.solid(style.veil) : paint(column.tone)
            if !plain && fill.sheen != nil { fill.sheen = .white.opacity(0.4); fill.sheenDepth = 0.4 }
            let ink = plain ? style.over : style.ink(column.tone)
            let under = style.muted ? [] : plain ? ground + [style.veil] : fill.colors
            marks.append(.box(rect(x, bottom - h, w, h), radius: min(21, w / 2) * unit, fill: fill, shadow: plain ? nil : style.shadow))
            var letter = label(column.letter, 16, 640, width: w, ink: ink, under: under)
            let top = bottom - 9 - units(letter)
            // Hoy: la letra dentro de un círculo del color del texto.
            if column.isToday {
                marks.append(.box(rect(x + w / 2 - 12.5, top + units(letter) / 2 - 12.5, 25, 25), radius: 12.5 * unit,
                                  fill: .solid(style.muted ? style.button : ink), shadow: nil))
                letter.ink = style.muted ? style.buttonInk : plain ? style.ground[1] : fill.stops[1].color
                letter.under = [style.muted ? style.button : ink]
            }
            put(letter, x: x + w / 2, y: top, align: .center)
            x += w + 8
        }
        if state.read != nil { footnote(ink: style.over2, under: ground, x: 14) }
    }
}
