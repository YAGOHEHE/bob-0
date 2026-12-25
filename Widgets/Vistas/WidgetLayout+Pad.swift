import NimbusCore
import SwiftUI

/// Las composiciones del iPad, del dibujo `09-widgets-inicio`: medidas en los puntos que se ven (136, 300 × 136 y 300 × 300),
/// letra de 14 como poco y botones de 44. Donde no cabe todo, sobra una línea.
extension WidgetLayout {
    mutating func layoutPad() {
        switch state.content {
        case .say(let say): padSay(say)
        case .next(let event): padNext(event)
        case .free(let piece): padFree(piece)
        case .day(let caps): padDay(caps)
        case .waiting(let person): padWaiting(person)
        case .due(let task): padDue(task)
        case .countdown(let countdown): padCountdown(countdown)
        case .face(let say): padFace(say)
        case .sky(let sky): padSky(sky)
        case .ask(let questions): padAsk(questions)
        case .today(let today): padToday(today)
        case .course(let course, let canUndo): padCourse(course, canUndo: canUndo)
        case .week(let title, let columns): padWeek(title, columns)
        }
        if state.isSample { padBadge() }
    }

    /// Lo que baja lo de arriba para que la cápsula «Ejemplo» tenga su renglón y no roce nada.
    private var padTop: CGFloat { state.isSample ? 28 : 10 }
    /// Y encoge un poco la cifra, para no acercarse a lo de abajo.
    private var padFigureSize: CGFloat { state.isSample ? 50 : 56 }

    private mutating func padBadge() {
        let light = style.theme.isLight
        let ink = style.muted ? Color.white : light ? WidgetStyle.rgb(0x1d2140) : style.theme.softInk
        let fill = style.muted ? style.block : light ? WidgetStyle.rgb(0xdbe4fa) : style.theme.soft
        let text = label("Ejemplo", 14, 620, width: 120, ink: ink, under: style.muted ? [] : light ? [fill] : [.black, fill])
        let w = text.width / unit + 14
        marks.append(.box(rect(width - 6 - w, 3, w, 19), radius: 9.5 * unit, fill: .solid(fill), shadow: nil))
        put(text, x: width - 6 - w / 2, y: 12.5 - units(text) / 2, align: .center)
    }

    /// El renglón de «Leído a las…», abajo. Devuelve dónde empieza.
    @discardableResult
    private mutating func padRead(ink: Color, under: [Color], x: CGFloat = 12) -> CGFloat {
        guard let read = state.read else { return height - 12 }
        let line = label(read, 14, 540, width: width - 2 * x, ink: ink, under: under)
        let top = height - 8 - units(line)
        put(line, x: x, y: top)
        return top
    }

    /// Pegado a `bottom`. Devuelve dónde empieza.
    @discardableResult
    private mutating func padBottom(_ text: WidgetLabel, at bottom: CGFloat, x: CGFloat = 12) -> CGFloat {
        let top = bottom - units(text)
        put(text, x: x, y: top)
        return top
    }

    private mutating func padSay(_ say: SayPiece) {
        let shape = WidgetShape.of(state.kind), large = shape == .large, small = shape == .small
        backdrop = .fill(cue)
        let under = style.muted ? [] : cue.colors, ink = style.cueInk, room = width - 24
        var name = title(say.title, large ? 33 : small ? 18 : 24, width: room, ink: ink, under: under, floor: large ? 24 : small ? 14 : 19)
        if name.isCut { name = title(say.title, 16, width: room, lines: 3, ink: ink, under: under, floor: 14) }
        let top: CGFloat = large ? 40 : state.isSample ? 29 : 12, wanted: CGFloat = large ? 100 : small ? 42 : 46
        func detail(_ lines: Int) -> WidgetLabel? { say.detail.map { label($0, large ? 17 : 14, 540, width: room, lines: lines, ink: ink.opacity(0.85), under: under) } }
        func textTop(_ second: WidgetLabel?) -> CGFloat { height - 12 - units(name) - (second.map { units($0) + 3 } ?? 0) }
        // Los ojos se quedan con lo que sobre; si es muy poco, sobra un renglón. Antes que cortar la frase, uno más.
        var second = detail(2)
        if second?.isCut == true { second = detail(3) }
        if textTop(second) - 6 - top < 26 { second = detail(2) }
        if textTop(second) - 6 - top < 26 { second = detail(1) }
        if textTop(second) - 6 - top < 26 { second = nil }
        let e = max(14, min(wanted, (textTop(second) - 6 - top) / 1.07))
        eyes(left: 16, top: top, size: e, face: say.face)
        var bottom = height - 12
        if let second { bottom = padBottom(second, at: bottom) - 3 }
        padBottom(name, at: bottom)
    }

    private mutating func padNext(_ event: HourEvent) {
        let (ink, under) = tinted(event.tone)
        let clock = put(number(event.clock, 46, width: width - 24, ink: ink, under: under), x: 12 - 0.035 * 46, y: padTop)
        let when = WidgetText.when(event, now: state.now)
        // Una lectura antigua no quita el «Mañana» ni el «Acaba en».
        let both = state.read != nil && (event.day != nil || event.isNow)
        var y = padBottom(label(state.read ?? when, 14, 540, width: width - 24, ink: ink, under: under), at: height - (both ? 8 : 12))
        if both { y = padBottom(label(when, 14, 540, width: width - 24, ink: ink, under: under), at: y) }
        var name = title(event.title, 20, width: width - 24, ink: ink, under: under, floor: 16)
        if y - 2 - units(name) < clock.maxY / unit - 3 { name = title(event.title, 18, width: width - 24, lines: 1, ink: ink, under: under, floor: 14) }
        padBottom(name, at: y - 2)
    }

    /// Cifra grande arriba y dos renglones abajo.
    private mutating func padFigure(_ text: String, ink: Color, under: [Color]) {
        let read = padRead(ink: ink, under: under)
        padBottom(title(text, 17, width: width - 24, ink: ink, under: under, floor: 14), at: state.read == nil ? read : read - 1)
    }

    private mutating func padFree(_ piece: FreePiece) {
        let (ink, under) = tinted(.cream)
        switch piece {
        case .free(let until, let before):
            let span = WidgetText.span(until: until, now: state.now)
            bigNumber(span.number, unit: span.unit, size: padFigureSize, ink: ink, under: under, top: padTop)
            padFigure("libres antes de \(before)", ink: ink, under: under)
        case .busy(_, let clock, let after):
            put(number(clock, 46, width: width - 24, ink: ink, under: under), x: 12 - 0.035 * 46, y: padTop)
            padFigure("libre al acabar \(after)", ink: ink, under: under)
        case .say: return
        }
    }

    private mutating func padDue(_ task: DueTask) {
        let (ink, under) = tinted(task.tone)
        let left = WidgetText.due(task.due, now: state.now, calendar: state.calendar)
        bigNumber(left.number, unit: left.unit, size: padFigureSize, ink: ink, under: under, top: padTop)
        padFigure(task.title, ink: ink, under: under)
    }

    private mutating func padCountdown(_ countdown: WidgetState.Countdown) {
        let (ink, under) = tinted(.mint)
        bigNumber(countdown.number, unit: countdown.unit, size: padFigureSize, ink: ink, under: under, top: padTop)
        padFigure(countdown.title, ink: ink, under: under)
    }

    private mutating func padFace(_ say: SayPiece) {
        backdrop = .fill(cue)
        let under = style.muted ? [] : cue.colors, ink = style.cueInk
        eyes(left: 15, top: state.read == nil ? (state.isSample ? 31 : 24) : 12, size: state.read == nil ? 44 : 36, face: say.face)
        var bottom = padRead(ink: ink, under: under)
        if let detail = say.detail {
            bottom = padBottom(title(detail, 17, width: width - 24, lines: 1, ink: ink, under: under, floor: 14), at: bottom)
            padBottom(title(say.title, 17, width: width - 24, lines: 1, ink: ink, under: under, floor: 14), at: bottom)
        } else {
            padBottom(title(say.title, 17, width: width - 24, ink: ink, under: under, floor: 14), at: bottom)
        }
    }

    private mutating func padSky(_ sky: SkyPiece) {
        backdrop = .sky(sky)
        let ink: Color = style.muted ? .white : sky.darkInk ? WidgetStyle.rgb(0x1b1211) : .white
        let under = style.muted ? [] : [Self.color(sky.top), Self.color(sky.bottom)]
        let degrees = "\(sky.degrees)°".replacingOccurrences(of: "-", with: String(WidgetFit.untracked))
        put(number(degrees, padFigureSize, width: width - 24, ink: ink, under: under), x: 12 - 0.035 * padFigureSize, y: padTop)
        var bottom = height - 12
        // De dónde salen los datos. El ejemplo es inventado.
        if !state.isSample { bottom = padBottom(label("Open-Meteo", 14, 540, width: width - 24, ink: ink, under: under), at: height - 8) }
        padBottom(title(sky.line, 16, width: width - 24, ink: ink, under: under, floor: 14), at: bottom)
    }

    private mutating func padDay(_ caps: [DayCap]) {
        backdrop = .ground
        let past = Array(caps.filter { $0.end <= state.now }.suffix(2))
        let next = Array(caps.filter { $0.end > state.now }.prefix(2))
        let top: CGFloat = state.isSample ? 29 : 11
        let tall = height - top - 11 - (state.read == nil ? 0 : 16)
        var x: CGFloat = 11
        for _ in past {
            marks.append(.box(rect(x, top, 32, tall), radius: 16 * unit, fill: .solid(style.veil), shadow: nil))
            x += 39
        }
        let each = (width - 11 - x - 8 * CGFloat(next.count - 1)) / CGFloat(max(1, next.count))
        let alone = next.count == 1
        for cap in next {
            var fill = paint(cap.tone)
            if fill.sheen != nil { fill.sheen = .white.opacity(0.4); fill.sheenDepth = 0.4 }
            let ink = style.ink(cap.tone), under = style.muted ? [] : fill.colors
            marks.append(.box(rect(x, top, each, tall), radius: min(30, each / 2) * unit, fill: fill, shadow: style.shadow))
            var clock = number(cap.clock, alone ? 46 : 30, width: each - 14, ink: ink, under: under)
            clock.lineHeight = 1.05
            func name(_ lines: Int) -> WidgetLabel {
                label(cap.title, alone ? 20 : 16, 600, width: each - 16, lines: lines, floor: 14, tracking: -0.02, ink: ink, under: under)
            }
            var text = name(2)
            if units(clock) + units(text) > tall - 4 { text = name(1) }
            let y = top + (tall - units(clock) - units(text)) / 2
            put(clock, x: x + each / 2, y: y, align: .center)
            put(text, x: x + each / 2, y: y + units(clock), align: .center)
            x += each + 8
        }
        padRead(ink: style.over2, under: ground)
    }

    private mutating func padWaiting(_ person: WaitingPerson) {
        let (ink, under) = tinted(person.tone)
        let top: CGFloat = state.isSample ? 27 : 11
        var question = title(person.title, 23, width: width - 28, lines: 1, ink: ink, under: under, floor: 18)
        if question.isCut { question = title(person.title, 19, width: width - 28, ink: ink, under: under, floor: 15) }
        put(question, x: 14, y: top)
        let buttonTop = height - 11 - 44
        // El detalle, solo si queda sitio sobre el botón.
        let detail = label(person.detail, 15, 540, width: width - 28, floor: 14, ink: ink, under: under)
        if top + units(question) + 2 + units(detail) <= buttonTop { put(detail, x: 14, y: top + units(question) + 2) }

        let name = label(person.button, 16, 620, width: width - 160, tracking: -0.01, ink: style.buttonInk, under: [style.button])
        let w = name.width / unit + 40, frame = rect(14, buttonTop, w, 44)
        var inside: [WidgetMark] = [.box(frame, radius: 22 * unit, fill: .solid(style.button), shadow: nil)]
        put(name, x: 14 + w / 2, y: buttonTop + 22 - units(name) / 2, align: .center, into: &inside)
        taps.append(WidgetTap(frame: frame, action: .link(person.link), spoken: person.button, marks: inside))

        let notes = [person.more > 0 ? "y \(person.more) más" : nil, state.read].compactMap { $0 }
            .map { label($0, 14, 540, width: width - 28 - w - 10, ink: ink, under: under) }
        var y = buttonTop + 22 - notes.map(units).reduce(0, +) / 2
        for note in notes {
            put(note, x: width - 14, y: y, align: .trailing)
            y += units(note)
        }
    }

    private mutating func padAsk(_ questions: [QuestionPiece]) {
        backdrop = .ground
        // Una pregunta que no cabe entera se quita: nunca puntos suspensivos. Antes, se prueba con la letra mínima.
        let room = width - 22
        func measure(_ size: CGFloat) -> [(QuestionPiece, CGFloat)] {
            Array(questions.prefix(2)).map { ($0, WidgetFit.width($0.text, size: points(size), weight: 600) / unit + 10) }
        }
        func total(_ chips: [(QuestionPiece, CGFloat)]) -> CGFloat { chips.map(\.1).reduce(0, +) + 7 * CGFloat(max(0, chips.count - 1)) }
        var size: CGFloat = 15
        var chips = measure(size)
        if total(chips) > room { size = 14; chips = measure(size) }
        while !chips.isEmpty, total(chips) > room { chips.removeLast() }
        let spare = chips.isEmpty ? 0 : (room - total(chips)) / CGFloat(chips.count)
        let alone = chips.isEmpty
        let chip: CGFloat = state.read != nil || state.isSample ? 44 : 47
        // Con «Ejemplo», la cápsula baja para no quedar debajo.
        let pillTop: CGFloat = state.isSample ? 28 : 11
        let pill: CGFloat = alone ? height - 11 - pillTop : state.read != nil ? 46 : (state.isSample ? 72 : 70) - pillTop
        marks.append(.box(rect(11, pillTop, width - 22, pill), radius: min(pill / 2, 56) * unit, fill: cue, shadow: style.shadow))
        let e: CGFloat = alone ? 46 : 27
        eyes(left: 30, top: pillTop + (pill - e * 1.07) / 2, size: e)
        let left = 30 + 2.38 * e + 16
        let prompt = label("Pregúntame algo", alone ? 24 : 20, 600, width: width - 22 - left, lines: alone ? 2 : 1, floor: 15,
                           tracking: -0.02, ink: style.cueInk, under: style.muted ? [] : cue.colors)
        put(prompt, x: left, y: pillTop + (pill - units(prompt)) / 2)

        var x: CGFloat = 11
        let chipTop = pillTop + pill + 8
        for (question, natural) in chips {
            let w = natural + spare, frame = rect(x, chipTop, w, chip)
            var inside: [WidgetMark] = [.box(frame, radius: chip / 2 * unit, fill: .solid(style.veil), shadow: nil)]
            let text = label(question.text, size, 600, width: w - 8, ink: style.over, under: style.muted ? [] : ground + [style.veil])
            put(text, x: x + w / 2, y: chipTop + (chip - units(text)) / 2, align: .center, into: &inside)
            taps.append(WidgetTap(frame: frame, action: .link(.question(question.key)), spoken: question.text, marks: inside))
            x += w + 7
        }
        if !alone { padRead(ink: style.over2, under: ground) }
    }

    private mutating func padToday(_ today: WidgetState.Today) {
        backdrop = .ground
        let nothing = today.task == nil && today.person == nil
        // Hasta donde empieza la cabeza.
        let column: CGFloat = 156, boxTop = height - 12 - 106
        switch today.hour {
        case .event(let event):
            let size: CGFloat = state.isSample ? 86 : 92
            put(number(event.clock, size, width: width - 30, ink: style.over, under: ground), x: 13 - 0.035 * size, y: state.isSample ? 25 : 12)
            let top: CGFloat = 103
            // Con el renglón de la lectura, el título va en uno.
            var name = title(event.title, 28, width: column, lines: 1, ink: style.over, under: ground, floor: 24)
            if name.isCut && state.read == nil { name = title(event.title, 22, width: column, ink: style.over, under: ground, floor: 18) }
            put(name, x: 16, y: top)
            let when = WidgetText.when(event, now: state.now)
            let full = event.place.map { "\($0), \(when.prefix(1).lowercased() + when.dropFirst())" } ?? when
            func small(_ text: String) -> WidgetLabel { label(text, 15, 540, width: column, floor: 14, ink: style.over2, under: ground) }
            let line = small(full).isCut ? small(when) : small(full)
            let lineTop = top + units(name) + 2
            put(line, x: 16, y: lineTop)
            if let read = state.read { put(label(read, 14, 540, width: column, ink: style.over2, under: ground), x: 16, y: lineTop + units(line)) }
        case .say(let say):
            let name = title(say.title, 28, width: width - 32, ink: style.over, under: ground, floor: 20)
            put(name, x: 16, y: 26)
            if let detail = state.read ?? say.detail {
                put(label(detail, 15, 540, width: column, lines: 2, floor: 14, ink: style.over2, under: ground), x: 16, y: 26 + units(name) + 6)
            }
        case nil: break
        }

        let both = today.task != nil && today.person != nil
        let taskBox = today.task.map { _ in rect(12, boxTop, both ? 159 : width - 24, 106) }
        let personWidth: CGFloat = both ? 109 : width - 24, personLeft = width - 12 - personWidth
        let personBox = today.person.map { _ in rect(personLeft, boxTop, personWidth, 106) }

        let head: CGFloat = nothing ? 145 : 112
        let box = nothing ? rect(150, 156, head, head * 0.94) : rect(width - 12 - head, 92, head, head * 0.94)
        marks.append(.head(WidgetHead(box: box, hasBody: true, face: nothing ? (today.empty?.face ?? .happy) : .open,
                                      gaze: nothing ? .zero : CGPoint(x: -1, y: 0.45),
                                      holes: style.muted ? [taskBox, personBox].compactMap { $0 } : [], holeRadius: 23 * unit)))
        if nothing {
            guard let empty = today.empty else { return }
            padBottom(title(empty.title, 20, width: 128, lines: 4, ink: style.over, under: ground, floor: 14), at: height - 16, x: 16)
            return
        }

        if let task = today.task, let taskBox {
            let w = taskBox.width / unit
            let fill = paint(task.tone), ink = style.ink(task.tone), under = style.muted ? [] : fill.colors
            marks.append(.box(taskBox, radius: 23 * unit, fill: fill, shadow: style.shadow))
            put(title(task.title, 20, width: w - 28, ink: ink, under: under, floor: 15), x: 26, y: boxTop + 12)
            let due = task.due.map { WidgetText.deadline($0, now: state.now, calendar: state.calendar) } ?? "Sin fecha"
            padBottom(label(due, 15, 560, width: w - 28, floor: 14, ink: ink, under: under), at: boxTop + 106 - 12, x: 26)
        }
        if let person = today.person, let personBox {
            let fill = paint(person.tone), ink = style.ink(person.tone), under = style.muted ? [] : fill.colors
            var inside: [WidgetMark] = [.box(personBox, radius: 23 * unit, fill: fill, shadow: style.shadow)]
            if both {
                let name = title(person.short, 17, width: personWidth - 22, lines: 3, ink: ink, under: under, floor: 14)
                put(name, x: personLeft + 12, y: boxTop + 12, into: &inside)
            } else {
                let name = title(person.title, 20, width: personWidth - 28, ink: ink, under: under, floor: 15)
                put(name, x: personLeft + 14, y: boxTop + 12, into: &inside)
                let line = label(person.detail, 15, 540, width: personWidth - 28, floor: 14, ink: ink, under: under)
                put(line, x: personLeft + 14, y: boxTop + 106 - 12 - units(line), into: &inside)
            }
            taps.append(WidgetTap(frame: personBox, action: .link(person.link), spoken: person.title, marks: inside))
        }
    }

    private mutating func padCourse(_ course: CoursePiece, canUndo: Bool) {
        let fill = style.muted ? WidgetFill.solid(.clear) : .solid(style.theme.paper)
        backdrop = .fill(fill)
        let under = style.muted ? [] : fill.colors, ink = style.paperInk
        var used: CGFloat = 14
        if course.total > 0 {
            let done = number("\(course.done)", 76, width: 108, ink: ink, under: under)
            let frame = put(done, x: 12 - 0.035 * 76, y: 10)
            var total = label("de \(course.total)", 17, 620, width: 80, tracking: -0.01, lineHeight: 0.9, ink: style.paperInk2, under: under)
            total.frame = CGRect(x: frame.maxX + 7 * unit, y: frame.minY + done.baseline - total.baseline, width: total.width.rounded(.up), height: total.height)
            marks.append(.text(total))
            used = total.frame.maxX / unit
        }
        let finished = course.done >= course.total
        let room = width - 14 - used - 10
        let next = finished ? nil : course.next
        var heading: WidgetLabel
        if let next {
            heading = title(next, 19, width: room, ink: ink, under: under, floor: 16)
            if heading.isCut { heading = title(next, 14, width: room, lines: state.isSample ? 2 : 3, ink: ink, under: under, floor: 14) }
        } else {
            heading = title(course.name, 20, width: room, ink: ink, under: under, floor: 15)
            if heading.isCut, BoardText.head(course.name) != course.name { heading = title(BoardText.head(course.name), 20, width: room, ink: ink, under: under, floor: 15) }
        }
        // Entre «Ejemplo» y el botón: en dos renglones, justo; en uno, algo más abajo por la tilde.
        let top: CGFloat = !state.isSample ? 10 : heading.lines.count > 1 ? 26.6 : 30.2
        let bottom = put(heading, x: width - 14, y: top, align: .trailing).maxY / unit

        if finished && !canUndo {
            let word = title(course.total > 0 ? "Terminado" : "Sin lecciones", 20, width: 150, lines: 1, ink: ink, under: under)
            put(word, x: width - 14, y: 78 - units(word) / 2, align: .trailing)
        } else {
            let text = canUndo ? "Deshacer" : course.isPlan ? "Sesión hecha" : "Lección hecha"
            let name = label(text, 16, 620, width: 160, tracking: -0.01, ink: style.buttonInk, under: [style.button])
            let w = max(136, name.width / unit + 30)
            // Entre el título y el hilo: 46 de alto si caben, 44 si el título baja mucho.
            let y = min(height - 33 - 44, max(43, bottom + 3)), h = min(46, height - 33 - y)
            let button = rect(width - 12 - w, y, w, h)
            var inside: [WidgetMark] = [.box(button, radius: h / 2 * unit, fill: .solid(style.button), shadow: nil)]
            put(name, x: width - 12 - w / 2, y: y + h / 2 - units(name) / 2, align: .center, into: &inside)
            taps.append(WidgetTap(frame: button, action: .lesson(course.id, undo: canUndo), spoken: "\(text), \(course.name)", marks: inside))
        }

        let y = height - 31, length = width - 40
        let share = course.total > 0 ? min(1, max(0, CGFloat(course.done) / CGFloat(course.total))) : 0
        marks.append(.box(rect(20, y + 5, length, 6), radius: 3 * unit, fill: .solid(style.thread.opacity(0.2)), shadow: nil))
        if share > 0 { marks.append(.box(rect(20, y + 5, length * share, 6), radius: 3 * unit, fill: .solid(style.thread), shadow: nil)) }
        for x in [12, width - 28] { marks.append(.box(rect(x, y, 16, 16), radius: 8 * unit, fill: .solid(style.thread), shadow: nil)) }
    }

    private mutating func padWeek(_ phrase: String, _ columns: [NimbusCore.WeekColumn]) {
        backdrop = .ground
        put(title(phrase, 21, width: width - 28, lines: 1, ink: style.over, under: ground, floor: 15), x: 14, y: state.isSample ? 27 : 11)
        let footnote: CGFloat = state.read == nil ? 0 : 16
        let tall = (state.isSample ? 70 : 84) - footnote, bottom = height - 11 - footnote
        let w = (width - 24 - 7.5 * CGFloat(columns.count - 1)) / CGFloat(columns.count)
        var x: CGFloat = 12
        for column in columns {
            let load = column.load.isFinite ? min(1, max(0, column.load)) : 0
            let h = max(min(w + 3, tall), tall * (0.42 + 0.58 * load))
            let plain = column.isPast || load == 0
            var fill = plain ? WidgetFill.solid(style.veil) : paint(column.tone)
            if !plain && fill.sheen != nil { fill.sheen = .white.opacity(0.4); fill.sheenDepth = 0.4 }
            let ink = plain ? style.over : style.ink(column.tone)
            let under = style.muted ? [] : plain ? ground + [style.veil] : fill.colors
            marks.append(.box(rect(x, bottom - h, w, h), radius: min(17, w / 2) * unit, fill: fill, shadow: plain ? nil : style.shadow))
            var letter = label(column.letter, 15, 640, width: w, ink: ink, under: under)
            let top = bottom - 8 - units(letter)
            if column.isToday {
                marks.append(.box(rect(x + w / 2 - 12, top + units(letter) / 2 - 12, 24, 24), radius: 12 * unit,
                                  fill: .solid(style.muted ? style.button : ink), shadow: nil))
                letter.ink = style.muted ? style.buttonInk : plain ? style.ground[1] : fill.stops[1].color
                letter.under = [style.muted ? style.button : ink]
            }
            put(letter, x: x + w / 2, y: top, align: .center)
            x += w + 7.5
        }
        padRead(ink: style.over2, under: ground, x: 14)
    }
}
