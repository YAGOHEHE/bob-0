import NimbusCore
import SwiftUI

// Las medidas de Semana: las de `semana.css` y el reparto de `semana.js`. Todo puro: la vista solo pinta.

/// Qué día manda y, en Mediana, cuáles van anchos.
struct WeekDays: Equatable {
    var chosen: Int
    /// Tres índices.
    var open: [Int]

    init(today: Int) {
        chosen = today
        // Hoy y los dos que siguen; si la semana se acaba, los de antes.
        let start = min(max(today, 0), 4)
        open = [start, start + 1, start + 2]
    }

    mutating func choose(_ day: Int, today: Int) {
        guard (0..<7).contains(day), day != chosen else { return }
        chosen = day
        guard !open.contains(day) else { return }
        let others = open.filter { $0 != today }.sorted { (abs($0 - day), $0) < (abs($1 - day), $1) }
        var next = [today, day]
        for index in others + Array(0..<7) where next.count < 3 && !next.contains(index) { next.append(index) }
        open = next
    }
}

/// Lo que se enseña mientras se pregunta a qué hora contestar: la cápsula de quien pregunta, ya en la hora propuesta.
struct WeekPreview: Equatable {
    var itemID: String
    /// Minutos desde las 0:00. Nil: se queda en la suya y lo que chocaba cede.
    var from: Int?
}

struct WeekCapsule: Equatable, Identifiable {
    /// La reserva conserva su sitio al pasar de propuesta a reservada.
    var id: String
    var item: WeekItem
    /// Dentro de la columna de su día.
    var rect: CGRect
    enum Clash: Equatable {
        case none
        /// Las dos del prototipo: la de abajo y la que pregunta, ladeada encima.
        case under, over
        /// Se pisan sin que nadie pregunte: una tras otra, alternando el lado.
        case left, right
    }
    var clash = Clash.none
    /// De todo el día, en una tira arriba.
    var isStrip = false
    var isLoose = false
    var isCeded = false
    /// Cuántas de todo el día no tienen tira propia.
    var extra = 0
    /// Viene del día de antes: su hora no es la de empezar.
    var continues = false
}

struct WeekColumn: Equatable, Identifiable {
    var id: Int
    var day: WeekDay
    /// En la pantalla.
    var frame: CGRect
    var isFine: Bool
    var isChosen: Bool
    /// Todo lo de abajo, dentro de la columna.
    var header: CGRect
    var track: CGRect
    var foot: CGRect
    var capsules: [WeekCapsule] = []
    /// Lo que no cabe de ninguna manera, detrás de un «+3 más».
    var hidden: [WeekItem] = []
    var more: CGRect?
    /// «Libre», «Sin leer» o nada.
    var note: String?
}

struct WeekLayout: Equatable {
    static let gap: CGFloat = 9
    static let minHeight: CGFloat = 19
    static let unreadStrip: CGFloat = 36
    /// Lo que asoma la que pregunta por arriba y lo que deja debajo para «Resolver».
    static let peek: CGFloat = 26, below: CGFloat = 50

    var size: StageSize
    var isLow: Bool
    /// En el iPad apaisado, las medidas de su dibujo (1194×834) y a qué escala. Nil en el Mac.
    var pad: CGFloat?
    private var peek: CGFloat { pad.map { 38 * $0 } ?? Self.peek }
    private var below: CGFloat { pad.map { 68 * $0 } ?? Self.below }
    private var gap: CGFloat { pad.map { 12 * $0 } ?? Self.gap }
    var window: CGSize
    var margin: CGFloat
    var bar: CGRect
    var junction: CGFloat
    var numberSize: CGFloat, smallNumberSize: CGFloat
    var headerHeight: CGFloat
    /// En Pequeña: el ancho del número, y el de los botones.
    var side: CGFloat, buttonSide: CGFloat
    /// Los círculos de la tira de Pequeña.
    var letters: [CGRect] = []
    var columns: [WeekColumn] = []
    /// Puntos por minuto en los días que caben con holgura.
    var unit: CGFloat = 0
    /// Dónde va «Resolver», en la pantalla.
    var resolve: CGRect?
    var resolveItem: WeekItem?

    init(width w: CGFloat, height h: CGFloat, gap themeGap: CGFloat, days: [WeekDay], selection: WeekDays, preview: WeekPreview? = nil, barSlot: CGRect? = nil) {
        let size = StageSize(w)
        let isLow = h <= 575
        self.size = size
        self.isLow = isLow
        window = CGSize(width: w, height: h)

        var m = themeGap, barHeight: CGFloat = 68, num: CGFloat = 92, num2: CGFloat = 42, header: CGFloat = 69, pie: CGFloat = 20, junta: CGFloat = 12
        var side: CGFloat = 0, buttonSide: CGFloat = 0
        switch size {
        case .small:
            m = 12; barHeight = isLow ? 56 : 62; pie = 22
            // En `semana.css` estas medidas salen del ancho del día, sin los márgenes; los botones, del de la ventana.
            num = isLow ? 88 : min(112, 0.27 * (w - 24)); side = min(126, 0.31 * (w - 24)); buttonSide = min(126, 0.31 * w)
        case .medium:
            if isLow { num = 76; num2 = 38; header = 58; barHeight = 58 }
        case .large:
            m = themeGap + 4; barHeight = 76; num = min(150, 0.19 * h); num2 = min(60, 0.08 * h); header = min(112, 0.145 * h); pie = 24; junta = 16
            if isLow { num = 76; num2 = 38; header = 58; barHeight = 58 }
        }
        if barSlot != nil && size == .large && !isLow {
            let k = min(w / 1194, h / 834)
            pad = k
            m = 20; num = 156 * k; num2 = 62 * k; header = 174 * k - 54; pie = 24; junta = 14 * k
        }
        margin = m
        junction = junta
        numberSize = num
        smallNumberSize = num2
        headerHeight = header
        self.side = side
        self.buttonSide = buttonSide
        bar = barSlot ?? CGRect(x: m, y: h - m - barHeight, width: w - 2 * m, height: barHeight)

        guard days.count == 7 else { return }
        let top: CGFloat = size == .small ? (isLow ? 108 : 118) : 54
        let area = CGRect(x: m, y: top, width: w - 2 * m, height: max(bar.minY - (pad.map { 34 * $0 } ?? (size == .small ? 12 : 13)) - top, 0))

        if size == .small {
            letters = (0..<7).map { CGRect(x: m + CGFloat($0) * (area.width - 42) / 6, y: 54, width: 42, height: 42) }
        }

        // MARK: Los anchos

        var frames = [CGRect?](repeating: nil, count: 7)
        var fine = [Bool](repeating: false, count: 7)
        if size == .small {
            frames[selection.chosen] = area
        } else {
            for i in 0..<7 { fine[i] = size == .medium && !selection.open.contains(i) }
            let weights = (0..<7).map { fine[$0] ? 0 : $0 == selection.chosen ? 1.46 : 1.0 }
            let fixed = CGFloat(fine.filter { $0 }.count) * 44
            let each = (area.width - fixed - 6 * junta) / CGFloat(weights.reduce(0, +))
            var x = area.minX
            for i in 0..<7 {
                let width = fine[i] ? 44 : each * CGFloat(weights[i])
                frames[i] = CGRect(x: x, y: area.minY, width: width, height: area.height)
                x += width + junta
            }
        }

        for i in 0..<7 {
            guard let frame = frames[i] else { continue }
            let day = days[i]
            let headerRect: CGRect, track: CGRect, foot: CGRect
            if size == .small {
                headerRect = CGRect(x: 0, y: 4, width: side, height: num * 0.74 + 18 + 24 * 0.8)
                track = CGRect(x: side + 14, y: 4, width: frame.width - side - 14, height: max(frame.height - 4 - pie - 10, 0))
                foot = CGRect(x: side + 14, y: frame.height - pie, width: frame.width - side - 14, height: pie)
            } else {
                let spaceAbove: CGFloat = pad.map { 14 * $0 } ?? (size == .large ? 20 : 13), spaceBelow: CGFloat = pad.map { 16 * $0 } ?? (size == .large ? 14 : 9)
                headerRect = CGRect(x: 0, y: 0, width: frame.width, height: header)
                track = CGRect(x: 0, y: header + spaceAbove, width: frame.width, height: max(frame.height - header - spaceAbove - pie - spaceBelow, 0))
                foot = CGRect(x: 0, y: frame.height - pie, width: frame.width, height: pie)
            }
            columns.append(WeekColumn(id: i, day: Self.previewed(day, preview), frame: frame, isFine: fine[i], isChosen: i == selection.chosen,
                                      header: headerRect, track: track, foot: foot))
        }

        place(all: days.map { Self.previewed($0, preview) }, preview: preview)
        for i in columns.indices {
            let before = columns[i].id > 0 ? days[columns[i].id - 1] : nil
            for n in columns[i].capsules.indices {
                let item = columns[i].capsules[n].item
                // El lunes no se ve el día de antes: decir hasta cuándo es cierto en los dos casos.
                columns[i].capsules[n].continues = !item.isAllDay && item.from == 0 && (before == nil || before!.items.contains { $0.id == item.id && $0.to == 1440 })
            }
        }

        let isEmptyWeek = days.allSatisfy { $0.items.isEmpty && $0.isKnown }
        for i in columns.indices {
            let day = columns[i].day
            // Lo que no viene de Calendar (un correo, una reserva) no cuenta como haber leído el día.
            if Self.isUnread(day) { columns[i].note = "Sin leer" }
            guard day.items.isEmpty else { continue }
            if !day.isKnown { continue }
            else if columns[i].isChosen || (isEmptyWeek && !columns[i].isFine && !day.isPast) { columns[i].note = "Libre" }
        }

        // La salida del choque, justo debajo.
        for column in columns where !column.isFine {
            guard let asked = column.capsules.first(where: { $0.clash == .over && !$0.isCeded }), preview == nil else { continue }
            let under = column.capsules.filter { $0.clash == .over || $0.clash == .under }.map(\.rect.maxY).max() ?? asked.rect.maxY
            let height: CGFloat = pad.map { max(44, 54 * $0) } ?? (size == .medium ? 36 : 40)
            let width = pad.map { 135.4 * $0 } ?? TextFit.width("Resolver", font: AppFont.ctFont(size == .medium ? 15 : 16, 620)) + (size == .medium ? 34 : 40)
            let y = min(column.frame.minY + under + (pad.map { 14 * $0 } ?? 9), column.frame.minY + column.track.maxY - height)
            resolve = CGRect(x: column.frame.minX + column.track.midX - width / 2, y: y, width: width, height: height)
            resolveItem = asked.item
            break
        }
    }

    /// El día tal y como quedaría con lo que se está preguntando.
    static func previewed(_ day: WeekDay, _ preview: WeekPreview?) -> WeekDay {
        guard let preview, let from = preview.from, let i = day.items.firstIndex(where: { $0.id == preview.itemID }) else { return day }
        var day = day
        let length = day.items[i].to - day.items[i].from
        day.items[i].from = from
        day.items[i].to = min(1440, from + length)
        day.items[i].clashes = false
        for j in day.items.indices where j != i { day.items[j].clashes = day.items.indices.contains { k in k != j && k != i && Self.overlap(day.items[j], day.items[k]) } }
        return day
    }

    static func isUnread(_ day: WeekDay) -> Bool { !day.isKnown && !day.items.contains { $0.kind == .event } }

    static func overlap(_ a: WeekItem, _ b: WeekItem) -> Bool { !a.isAllDay && !b.isAllDay && a.from < b.to && b.from < a.to }

    // MARK: - El reparto

    /// Una pieza de la columna: una cápsula, o las dos que se pisan cuando alguien pregunta.
    private struct Unit {
        var items: [WeekItem]
        var from: Int
        var to: Int
        var isPair = false
        /// Lo que asoma y lo que deja debajo, si son dos.
        var extra: CGFloat = 0
        /// Los minutos que se dibujan. Más de cinco horas no se alargan: dejarían sin sitio a lo demás.
        var length: CGFloat { CGFloat(min(to - from, 300)) }
        var isPast: Bool { items.allSatisfy(\.isPast) }
    }

    private static func units(_ items: [WeekItem], extra: CGFloat) -> [Unit] {
        var timed = items.filter { !$0.isAllDay }
        var units: [Unit] = []
        // Quien pregunta y choca se junta con lo primero que pisa.
        for asked in timed where asked.kind == .asked && asked.clashes {
            guard timed.contains(where: { $0.id == asked.id }),
                  let other = timed.first(where: { $0.id != asked.id && $0.kind != .asked && overlap($0, asked) }) else { continue }
            units.append(Unit(items: [other, asked], from: min(other.from, asked.from), to: max(other.to, asked.to), isPair: true, extra: extra))
            timed.removeAll { $0.id == other.id || $0.id == asked.id }
        }
        units += timed.map { Unit(items: [$0], from: $0.from, to: $0.to) }
        return units.sorted { ($0.from, $0.to, $0.items[0].id) < ($1.from, $1.to, $1.items[0].id) }
    }

    private static func isCrowded(_ units: [Unit]) -> Bool { units.count > 5 }
    private static func strips(_ units: [Unit]) -> Int { isCrowded(units) ? 1 : 2 }

    /// Entre lo seguido, casi nada; donde hay media hora libre, se ve. Solo hace falta en los días llenos.
    private static func gaps(_ units: [Unit], _ gap: CGFloat) -> [CGFloat] {
        guard units.count > 1 else { return [] }
        guard isCrowded(units) else { return Array(repeating: gap, count: units.count - 1) }
        var end = units[0].to
        return units.dropFirst().map { unit in
            let free = unit.from - end
            end = max(end, unit.to)
            return free >= 30 ? 13 : 3
        }
    }

    private mutating func place(all days: [WeekDay], preview: WeekPreview?) {
        let ceiling: CGFloat = switch size { case .small: 1.06; case .medium: 1.1; case .large: pad.map { 1.58 * $0 } ?? 1.45 }
        let extra = peek + below, gap = gap
        let timed = days.flatMap(\.items).filter { !$0.isAllDay }
        let quarter = 15
        let first = min(540, (timed.map(\.from).min() ?? 540) / quarter * quarter)
        let last = max(1170, timed.map(\.to).max() ?? 1170)
        // Los ratos en que nadie tiene nada ocupan menos.
        var scale: [CGFloat] = [0]
        for t in stride(from: first, to: last, by: quarter) {
            scale.append(scale[scale.count - 1] + (timed.contains { $0.from < t + quarter && $0.to > t } ? 1 : 0.28))
        }
        func position(_ minute: Int, _ height: CGFloat) -> CGFloat {
            let i = max(0, min(CGFloat(minute - first) / CGFloat(quarter), CGFloat(scale.count - 1)))
            let b = Int(i)
            let next = b + 1 < scale.count ? scale[b + 1] : scale[b]
            return (scale[b] + (next - scale[b]) * (i - CGFloat(b))) / scale[scale.count - 1] * height
        }

        // Arriba, lo de todo el día, si el día tiene además horas.
        var strips: [Int: CGFloat] = [:]
        var lists: [Int: [Unit]] = [:]
        for i in columns.indices {
            let items = columns[i].day.items
            lists[i] = Self.units(items, extra: extra)
            let allDay = items.filter(\.isAllDay).count
            strips[i] = lists[i]!.isEmpty ? 0 : CGFloat(min(allDay, Self.strips(lists[i]!))) * 28
            // Sitio arriba para «Sin leer».
            if Self.isUnread(columns[i].day) && !items.isEmpty { strips[i]! += Self.unreadStrip }
        }
        // La misma medida en todos los días que no van llenos. Con Pequeña y días escondidos, se mide con toda la semana.
        let trackHeight = columns.first?.track.height ?? 0
        var unit = ceiling
        for day in days {
            let units = Self.units(day.items, extra: extra)
            guard !units.isEmpty, !Self.isCrowded(units) else { continue }
            let allDay = day.items.filter(\.isAllDay).count
            let room = trackHeight - CGFloat(min(allDay, 2)) * 28 - Self.gaps(units, gap).reduce(0, +) - units.reduce(0) { $0 + $1.extra }
            unit = min(unit, max(room, 0) / max(units.reduce(0) { $0 + $1.length }, 1))
        }
        self.unit = unit

        for i in columns.indices {
            var column = columns[i]
            let track = column.track
            let top = strips[i] ?? 0
            let height = max(track.height - top, 0)
            var units = lists[i] ?? []

            let allDay = column.day.items.filter(\.isAllDay)
            if units.isEmpty {
                // Solo cosas de todo el día: se reparten la columna.
                let most = max(1, Int((track.height + 6) / (Self.minHeight + 6)))
                let shown = allDay.count > most ? most - 1 : allDay.count
                column.hidden = Array(allDay.dropFirst(shown))
                if !column.hidden.isEmpty { column.more = CGRect(x: track.minX, y: track.maxY - Self.minHeight, width: track.width, height: Self.minHeight) }
                let room = track.height - (column.hidden.isEmpty ? 0 : Self.minHeight + 6)
                let each = (room - CGFloat(max(shown - 1, 0)) * 6) / CGFloat(max(shown, 1))
                for (n, item) in allDay.prefix(shown).enumerated() {
                    column.capsules.append(WeekCapsule(id: item.id, item: item, rect: CGRect(x: track.minX, y: track.minY + CGFloat(n) * (each + 6), width: track.width, height: each)))
                }
                columns[i] = column
                continue
            }
            let allDayTop = Self.isUnread(column.day) ? Self.unreadStrip : 0
            // Caben dos tiras, y una en un día lleno; la última dice cuántas más hay.
            let shown = min(allDay.count, Self.strips(units))
            for (n, item) in allDay.prefix(shown).enumerated() {
                column.capsules.append(WeekCapsule(id: item.id, item: item, rect: CGRect(x: track.minX, y: track.minY + allDayTop + CGFloat(n) * 28, width: track.width, height: 24),
                                                   isStrip: true, extra: n == shown - 1 ? allDay.count - shown : 0))
            }

            // Si ni con lo mínimo caben, se quedan las que aún no han pasado y el resto se cuenta.
            let most = max(1, Int((height + 3) / (Self.minHeight + 3)))
            var overflow = false
            if units.count > most {
                overflow = true
                let keep = units.enumerated().sorted { ($0.element.isPast ? 1 : 0, $0.offset) < ($1.element.isPast ? 1 : 0, $1.offset) }.prefix(max(most - 1, 0)).map(\.offset)
                column.hidden += units.enumerated().filter { !keep.contains($0.offset) }.flatMap(\.element.items)
                units = units.enumerated().filter { keep.contains($0.offset) }.map(\.element)
            }

            let gaps = Self.gaps(units, gap)
            let gapTotal = gaps.reduce(0, +)
            let room = height - (overflow ? Self.minHeight + 3 : 0)
            func heights(_ u: CGFloat) -> [CGFloat] { units.map { max(Self.minHeight, $0.length * u) + $0.extra } }
            var u = unit
            var spacing = gaps
            if heights(u).reduce(0, +) + gapTotal > room {
                var low: CGFloat = 0, high = u
                for _ in 0..<30 {
                    let middle = (low + high) / 2
                    if heights(middle).reduce(0, +) + gapTotal > room { high = middle } else { low = middle }
                }
                u = low
                let used = heights(u).reduce(0, +)
                if used + gapTotal > room {
                    // Ceden primero las juntas de lo seguido: el hueco libre tiene que seguir viéndose.
                    let tight = gaps.map { $0 <= 3 ? 1 : $0 }
                    let total = tight.reduce(0, +)
                    spacing = used + total <= room || total == 0 ? tight : tight.map { $0 * max(room - used, 0) / total }
                }
            }
            let tall = heights(u)

            var tops: [CGFloat] = []
            var floor: CGFloat = 0
            for (n, entry) in units.enumerated() {
                let ideal = (position(entry.from, room) + position(entry.to, room)) / 2 - (tall[n] - entry.extra) / 2 - (entry.isPair ? peek : 0)
                let t = max(n == 0 ? 0 : floor + spacing[n - 1], min(room - tall[n], ideal))
                tops.append(t)
                floor = t + tall[n]
            }
            var roof = room
            for n in units.indices.reversed() {
                tops[n] = max(0, min(tops[n], roof - tall[n]))
                roof = tops[n] - (n > 0 ? spacing[n - 1] : 0)
            }

            var side = false
            var reach = -1
            for (n, entry) in units.enumerated() {
                let y = track.minY + top + tops[n]
                if entry.isPair {
                    for item in entry.items {
                        let isAsked = item.kind == .asked
                        let offset = CGFloat(item.from - entry.from) * u
                        let h = max(Self.minHeight, CGFloat(min(item.to - item.from, 300)) * u)
                        var rect = CGRect(x: track.minX, y: y + peek + offset, width: track.width, height: h)
                        if column.isFine {
                            // En la columna estrecha no hay sitio para ladear nada: media cada una.
                            rect.size.height = (tall[n] - 3) / 2
                            rect.origin.y = y + (isAsked ? rect.height + 3 : 0)
                        } else if let pad {
                            // Las medidas del dibujo: la que pregunta es casi redonda.
                            rect = isAsked ? CGRect(x: track.minX + 0.365 * track.width, y: y + offset, width: 0.642 * track.width, height: min(h, 88 * pad))
                                : CGRect(x: track.minX, y: rect.minY, width: 0.94 * track.width, height: h)
                        } else if isAsked {
                            // Asoma un poco de su columna. En Pequeña, detrás de la columna está el borde de la ventana.
                            rect = CGRect(x: track.minX + 0.42 * track.width, y: y + offset, width: (size == .small ? 0.57 : 0.62) * track.width, height: h)
                        } else {
                            rect.size.width = 0.91 * track.width
                        }
                        column.capsules.append(WeekCapsule(id: Self.key(item), item: item, rect: rect, clash: column.isFine ? .none : isAsked ? .over : .under,
                                                           isLoose: Self.isLoose(item, preview), isCeded: preview?.itemID != nil && preview?.from == nil && !isAsked
                                                           && entry.items.contains { $0.id == preview?.itemID }))
                    }
                } else {
                    let item = entry.items[0]
                    var rect = CGRect(x: track.minX, y: y, width: track.width, height: tall[n])
                    var clash = WeekCapsule.Clash.none
                    let next = n + 1 < units.count ? units[n + 1] : nil
                    let overlaps = entry.from < reach || next.map { $0.from < entry.to } == true
                    if item.clashes && overlaps && !column.isFine {
                        side.toggle()
                        clash = side ? .left : .right
                        rect.size.width = 0.88 * track.width
                        if !side { rect.origin.x += 0.12 * track.width }
                    }
                    column.capsules.append(WeekCapsule(id: Self.key(item), item: item, rect: rect, clash: clash, isLoose: Self.isLoose(item, preview)))
                }
                reach = max(reach, entry.to)
            }
            if overflow {
                column.more = CGRect(x: track.minX, y: track.maxY - Self.minHeight, width: track.width, height: Self.minHeight)
            }
            // Orden de lectura: por hora.
            column.capsules.sort { ($0.item.isAllDay ? 0 : 1, $0.item.from, $0.item.to, $0.id) < ($1.item.isAllDay ? 0 : 1, $1.item.from, $1.item.to, $1.id) }
            columns[i] = column
        }
    }

    private static func key(_ item: WeekItem) -> String {
        item.kind == .reserved || item.kind == .proposed ? "work:\(item.reference ?? item.id)" : item.id
    }

    private static func isLoose(_ item: WeekItem, _ preview: WeekPreview?) -> Bool {
        item.kind == .proposed || (preview?.itemID == item.id && preview?.from != nil)
    }

    // MARK: - Lo que se escribe

    static func clock(_ minutes: Int) -> String {
        let m = minutes % 1440
        return "\(m / 60):\(String(format: "%02d", m % 60))"
    }

    /// «Vence el ensayo» → «Ensayo»: lo que cabe en la columna estrecha.
    static func dueWord(_ short: String) -> String {
        var words = short.split(separator: " ").map(String.init)
        if words.first?.hasPrefix("Vence") == true { words.removeFirst() }
        if let first = words.first, ["el", "la", "los", "las"].contains(first.lowercased()) { words.removeFirst() }
        let word = words.joined(separator: " ")
        return word.prefix(1).uppercased() + word.dropFirst()
    }

    /// «las 17:30», «la 1:00».
    static func the(_ clock: String) -> String { (clock.hasPrefix("1:") ? "la " : "las ") + clock }

    /// Lo que se lee al pie de un día. Lo vencido, en pasado.
    static func dueLabel(_ due: DueMark, more: Int, fits: (String) -> Bool) -> String {
        let isLate = due.phrase.contains(", venció ")
        var full = due.short
        if isLate {
            if full.hasPrefix("Vencen") { full = "Vencieron" + full.dropFirst(6) } else if full.hasPrefix("Vence") { full = "Venció" + full.dropFirst(5) }
        }
        let tail = more > 0 ? " +\(more)" : ""
        if fits(full + tail) { return full + tail }
        // Antes que cortar una palabra, se cuentan.
        if more > 0 { return "\(isLate ? "Vencieron" : "Vencen") \(more + 1)" }
        return dueWord(due.short)
    }

    static func list(_ names: [String]) -> String {
        names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " y " + names[names.count - 1]
    }

    /// Los días en que cae la propuesta, para decirlos donde no se ven: «hoy, mañana y el viernes».
    static func proposedDays(_ days: [WeekDay]) -> String {
        let today = days.firstIndex(where: \.isToday)
        let names = days.enumerated().filter { $0.element.items.contains { $0.kind == .proposed } }.map { index, day in
            if index == today { return "hoy" }
            if index == (today ?? -9) + 1 { return "mañana" }
            return "el \(day.long)"
        }
        return list(names)
    }
}
