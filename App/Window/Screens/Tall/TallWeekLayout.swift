import Foundation
import NimbusCore

// La colocación de Semana en vertical, sin vistas (`MEDIDAS.md`, apartado 4). En puntos del dibujo (834×1194): el alto es la
// semana, lo pasado arriba, Bob-0 marca hoy y lo que viene va sobre él.

struct TallWeekLayout: Equatable {
    /// Hasta dónde llega lo de encima de la barra.
    static let floor: CGFloat = 1084
    /// Las cápsulas empiezan aquí y acaban a 20 del borde.
    static let left: CGFloat = 136
    static let between: CGFloat = 16
    /// Más cosas en un día: se enseñan siete y «+N más».
    static let mostPerDay = 8

    struct Input: Equatable {
        /// El ancho de la ventana, en puntos del dibujo.
        var width: CGFloat = 834
        /// Lo que sobra de alto: baja a Bob-0 y a lo que viene.
        var extra: CGFloat = 0
        var days: [WeekDay] = []
        var nextMonday: WeekDay?
        /// Con propuesta, la tarjeta ocupa la esquina de arriba.
        var isProposing = false
        /// «Planificar» o «Quitar reservas».
        var hasButton = true
        var hasNotice = false
        /// El día que se ha tocado, si no es hoy.
        var chosen: Int?
    }

    enum Look: Equatable {
        /// La hora y el nombre, uno encima de otro.
        case stack(time: CGFloat, name: CGFloat)
        /// En una línea.
        case line(time: CGFloat, name: CGFloat)
        /// Solo un texto: quien pregunta, lo de todo el día, «Sin leer».
        case text(CGFloat)
    }

    enum Fill: Equatable {
        /// El color de la cosa.
        case tone
        /// Lo de un día pasado, apagado, sobre el fondo.
        case past
        /// Todo el día.
        case allDay
    }

    struct Cap: Equatable, Identifiable {
        var id: String
        /// El índice del día; 7, el lunes que viene.
        var day: Int
        /// Nil: la fila de un día pasado o una nota.
        var item: WeekItem?
        var text: String = ""
        var rect: CGRect
        var look: Look
        var fill = Fill.tone
        var angle: Double = 0
        /// Lo que tapa la que va encima: el texto se centra en lo que queda.
        var covered: CGFloat = 0
        /// Va encima de otra.
        var isOver = false
    }

    struct Label: Equatable, Identifiable {
        var id: Int { day }
        var day: Int
        var rect: CGRect
        var number: CGFloat
        /// Domingo en la fila del sábado: sobre el cuerpo.
        var isOnBody = false
    }

    struct Due: Equatable, Identifiable {
        var id: Int { day }
        var day: Int
        /// El punto de color empieza en `x`; `y` es el centro.
        var x: CGFloat, y: CGFloat
        var width: CGFloat
    }

    struct Resolve: Equatable, Identifiable {
        var id: String
        var day: Int
        var rect: CGRect
        /// Sobre cuál pregunta: la de quien escribe si la hay.
        var item: WeekItem
    }

    struct More: Equatable, Identifiable {
        var id: Int { day }
        var day: Int
        var ids: [String]
        var rect: CGRect
    }

    var cima: CGFloat = 112
    var caps: [Cap] = []
    var labels: [Label] = []
    var dues: [Due] = []
    var resolves: [Resolve] = []
    var mores: [More] = []
    var today: Int?
    /// Hasta dónde llega lo colocado.
    var bottom: CGFloat = 0
    /// Si no cabe: desde esta altura, lo de abajo se desliza bajo la cabeza.
    var scrollTop: CGFloat?
    /// El botón de arriba, la tarjeta de la propuesta y el aviso.
    var button = CGRect.zero
    var card = CGRect.zero
    var notice = CGRect.zero

    // MARK: - Cuánto mide cada fila

    struct Profile: Equatable {
        var today: CGFloat, todayClash: CGFloat
        /// Una cosa en su mitad, dos sin choque y un choque.
        var one: CGFloat, two: CGFloat, clash: CGFloat
        var saturday: CGFloat, sunday: CGFloat
        /// Sábado y domingo en la misma fila.
        var mergesWeekend = false
        /// Delante de cada día que viene (el primero, el segundo y los demás), del sábado y del domingo.
        var gaps: [CGFloat]
        var saturdayGap: CGFloat, sundayGap: CGFloat
        var resolveGap: CGFloat
        /// El día elegido.
        var chosen: CGFloat?

        static let roomy = Profile(today: 132, todayClash: 116, one: 110, two: 110, clash: 116, saturday: 66, sunday: 62,
                                   gaps: [24, 22, 22], saturdayGap: 20, sundayGap: 16, resolveGap: 10)
        static let lines = Profile(today: 110, todayClash: 98, one: 66, two: 78, clash: 92, saturday: 62, sunday: 58,
                                   gaps: [22, 22, 20], saturdayGap: 22, sundayGap: 14, resolveGap: 10)
        static let packed = Profile(today: 116, todayClash: 98, one: 60, two: 80, clash: 92, saturday: 66, sunday: 62, mergesWeekend: true,
                                    gaps: [26, 24, 24], saturdayGap: 20, sundayGap: 14, resolveGap: 14)
        static let tight = Profile(today: 110, todayClash: 98, one: 60, two: 60, clash: 80, saturday: 60, sunday: 60, mergesWeekend: true,
                                   gaps: [16, 14, 14], saturdayGap: 14, sundayGap: 10, resolveGap: 10)
    }

    // MARK: - Colocar

    init(_ input: Input) {
        let days = input.days
        guard days.count == 7, let today = days.firstIndex(where: \.isToday) else { return }
        let sunday = today == 6

        func build(_ profile: Profile) -> TallWeekLayout {
            var layout = TallWeekLayout()
            layout.place(input, today: today, profile: profile)
            layout.bottom = layout.lowest
            return layout
        }
        func fits(_ layout: TallWeekLayout) -> Bool { layout.bottom <= Self.floor + input.extra + 0.5 }

        /// Lo que sobra hasta la barra, a partes iguales entre las filas y luego entre los huecos.
        func grown(_ profile: Profile) -> TallWeekLayout? {
            var best: TallWeekLayout?, last = profile
            func tryNext(_ next: Profile) -> Bool {
                let layout = build(next)
                guard fits(layout) else { return false }
                (best, last) = (layout, next)
                return true
            }
            for step in stride(from: CGFloat(2), through: 40, by: 2) {
                var next = profile
                next.today = min(132, profile.today + step); next.todayClash = min(116, profile.todayClash + step)
                next.one = min(78, profile.one + step); next.two = min(92, profile.two + step); next.clash = min(98, profile.clash + step)
                next.saturday = min(66, profile.saturday + step)
                guard tryNext(next) else { break }
            }
            let rows = last
            for step in stride(from: CGFloat(1), through: 12, by: 1) {
                var next = rows
                next.gaps = rows.gaps.map { min(26, $0 + step) }
                next.saturdayGap = min(22, rows.saturdayGap + step); next.resolveGap = min(14, rows.resolveGap + step)
                guard tryNext(next) else { break }
            }
            return best
        }

        var chosen: TallWeekLayout
        if let day = input.chosen, day != today, day >= today, days.indices.contains(day) {
            var profile = Profile(today: 60, todayClash: 60, one: 60, two: 60, clash: 60, saturday: 62, sunday: 58,
                                  gaps: [18, 16, 16], saturdayGap: 16, sundayGap: 14, resolveGap: 10, chosen: 132)
            chosen = build(profile)
            if !fits(chosen) { profile.mergesWeekend = true; chosen = build(profile) }
        } else {
            chosen = build(.roomy)
            if fits(chosen) {
                // Con poco, hoy crece hasta 156 y los demás hasta 118.
                var grown = Profile.roomy
                for step in stride(from: CGFloat(24), through: 2, by: -2) {
                    grown.today = 132 + step
                    grown.one = min(118, 110 + step); grown.two = min(118, 110 + step); grown.clash = min(118, 116 + step)
                    let layout = build(grown)
                    if fits(layout) { chosen = layout; break }
                }
            } else {
                chosen = build(.lines)
                if !fits(chosen) || sunday {
                    chosen = build(.packed)
                    if fits(chosen) {
                        // Lo que sobre, para los choques y las filas de dos.
                        var roomier = Profile.packed
                        roomier.clash = 98; roomier.two = 90
                        let layout = build(roomier)
                        chosen = fits(layout) ? grown(roomier) ?? layout : grown(.packed) ?? chosen
                    } else {
                        chosen = build(.tight)
                        if fits(chosen) { chosen = grown(.tight) ?? chosen }
                    }
                }
            }
        }
        self = chosen
        if !fits(self) {
            // La cabeza no se mueve: se desliza lo de debajo de hoy; si hoy solo ya no cabe, todo lo de hoy también.
            let end = todayEnd
            scrollTop = end < Self.floor + input.extra - 180 ? end + 4 : cima + 232
        }
    }

    private init() {}

    private var todayEnd: CGFloat {
        guard let today else { return cima }
        return max(caps.filter { $0.day == today }.map(\.rect.maxY).max() ?? cima + 232,
                   resolves.filter { $0.day == today }.map(\.rect.maxY).max() ?? 0)
    }

    private struct Columns {
        var left: CGFloat, full: CGFloat, half: CGFloat
        var right: CGFloat { left + half + TallWeekLayout.between }
    }

    private mutating func place(_ input: Input, today: Int, profile: Profile) {
        self.today = today
        let width = input.width
        let full = width - 20 - Self.left
        let columns = Columns(left: Self.left, full: full, half: (full - Self.between) / 2)

        // La cima: 48 y 78 por cada día pasado, con 112 como mínimo (con propuesta, 204).
        cima = max(input.isProposing ? 204 : 112, 48 + 78 * CGFloat(today)) + input.extra

        // Arriba a la derecha.
        button = CGRect(x: width - 20 - 206, y: 44, width: 206, height: 68)
        card = CGRect(x: width - 20 - 440, y: 44, width: 440, height: 146)
        notice = today == 0 ? CGRect(x: width - 20 - 206 - 16 - 262, y: 44, width: 262, height: 68)
            : CGRect(x: width - 218, y: input.hasButton ? 122 : 44, width: 198, height: 68)

        pastRows(input, columns: columns, today: today)

        labels.append(Label(day: today, rect: CGRect(x: 18, y: cima, width: 118, height: 200), number: 176))
        if !input.days[today].dues.isEmpty { dues.append(Due(day: today, x: 208, y: cima + 213, width: 250)) }
        var y = placeToday(input.days[today], index: today, columns: columns, profile: profile)

        if today == 6 {
            // En domingo, debajo de hoy, lo primero del lunes.
            if let monday = input.nextMonday {
                let top = max(y + 22, Self.floor + input.extra - 124)
                _ = block(monday, index: 7, at: top, columns: columns, profile: profile, height: 118)
            }
            return
        }

        var upcoming = 0
        var index = today + 1
        while index < 7 {
            let day = input.days[index]
            if index == 5, profile.mergesWeekend, input.chosen != 5, input.chosen != 6, mergesWeekend(input.days[5], input.days[6]) {
                y = weekendRow(input.days, at: y + profile.saturdayGap, columns: columns, height: profile.saturday)
                break
            }
            let gap = index == 6 ? profile.sundayGap : index == 5 ? profile.saturdayGap : profile.gaps[min(upcoming, profile.gaps.count - 1)]
            // Con un choque en hoy, lo que sigue va más junto.
            let tight = profile.mergesWeekend && !resolves.filter({ $0.day == today }).isEmpty
            let height: CGFloat? = index == 5 ? profile.saturday : index == 6 ? profile.sunday : nil
            y = block(day, index: index, at: y + (tight && index < 5 ? min(gap, 22) : gap), columns: columns,
                      profile: input.chosen == index ? Self.opened(profile) : profile, height: input.chosen == index ? nil : height)
            upcoming += 1
            index += 1
        }
    }

    private static func opened(_ profile: Profile) -> Profile {
        var open = profile
        if let height = profile.chosen { (open.one, open.two, open.clash) = (height, height, height) }
        return open
    }

    private mutating func pastRows(_ input: Input, columns: Columns, today: Int) {
        for i in 0..<today {
            let day = input.days[i]
            let y = 44 + 78 * CGFloat(i)
            // Al lado de la tarjeta, 222; del botón o del aviso, 456; debajo, todo el ancho.
            var width = columns.full
            if i == 0 && (input.hasButton || input.isProposing || input.hasNotice) { width = columns.full - 222 }
            if i == 1 && ((input.hasButton && today < 3) || input.hasNotice) { width = columns.full - 222 }
            if i < 2 && input.isProposing { width = columns.full - 456 }
            // Lo de todo el día, entero: en la fila hay sitio.
            let names = day.items.map { $0.isAllDay ? $0.title : $0.short }
            let text = names.isEmpty ? (day.isKnown ? "Libre" : "Sin leer") : names.joined(separator: ", ")
            caps.append(Cap(id: "past:\(i)", day: i, text: text, rect: CGRect(x: columns.left, y: y, width: width, height: 68), look: .text(23), fill: .past))
            labels.append(Label(day: i, rect: CGRect(x: 14, y: y, width: 104, height: 68), number: 36))
        }
    }

    // MARK: Las piezas de un día

    /// Una o dos cosas sin choque, o las que se pisan.
    private enum Slot {
        case items([WeekItem])
        case clash([WeekItem])
        case more([WeekItem])

        /// Tres o más que se pisan no caben en una mitad.
        var isWide: Bool { if case .clash(let items) = self { items.count > 2 } else { false } }
    }

    /// Lo que se enseña de un día: más de ocho, siete y el resto contado.
    private static func shown(_ items: [WeekItem]) -> (shown: [WeekItem], hidden: [WeekItem]) {
        guard items.count > mostPerDay else { return (items, []) }
        let keep = Set(items.enumerated().sorted { ($0.element.isPast ? 1 : 0, $0.offset) < ($1.element.isPast ? 1 : 0, $1.offset) }
            .prefix(mostPerDay - 1).map(\.element.id))
        return (items.filter { keep.contains($0.id) }, items.filter { !keep.contains($0.id) })
    }

    /// Los choques, enteros; lo demás, de dos en dos como mucho (tres: una arriba y dos debajo).
    private static func slots(_ items: [WeekItem], groups: [[WeekItem]], pairs: Bool) -> [Slot] {
        var slots: [Slot] = [], run: [WeekItem] = []
        func flush() {
            if !pairs { slots += run.map { .items([$0]) } }
            else {
                if run.count % 2 == 1 { slots.append(.items([run.removeFirst()])) }
                while !run.isEmpty { slots.append(.items(Array(run.prefix(2)))); run.removeFirst(2) }
            }
            run = []
        }
        var done = Set<String>()
        for item in items where !done.contains(item.id) {
            if let group = groups.first(where: { $0.contains { $0.id == item.id } }) {
                flush()
                let members = group.filter { member in items.contains { $0.id == member.id } }
                slots.append(members.count > 1 ? .clash(members) : .items(members))
                done.formUnion(members.map(\.id))
            } else {
                run.append(item)
            }
        }
        flush()
        return slots
    }

    private mutating func placeToday(_ day: WeekDay, index: Int, columns: Columns, profile: Profile) -> CGFloat {
        var y = cima + 242
        let left = day.items.filter { !$0.isPast || $0.isAllDay }
        let (shown, hidden) = Self.shown(left)
        for item in shown.filter(\.isAllDay) {
            caps.append(allDay(item, day: index, rect: CGRect(x: columns.left, y: y, width: columns.full, height: 60)))
            y += 70
        }
        // Por hora: lo que se está preguntando puede haber cambiado de sitio.
        let timed = shown.filter { !$0.isAllDay }.sorted { ($0.from, $0.to, $0.id) < ($1.from, $1.to, $1.id) }
        let groups = day.clashGroups
        let clashes = timed.contains { item in groups.contains { $0.contains { $0.id == item.id } } }

        guard !timed.isEmpty else {
            if left.isEmpty {
                // Vacío no siempre es libre. Va sobre el cuerpo: se pinta como lo de todo el día.
                let text = day.isKnown ? "Libre" : "Sin leer"
                caps.append(Cap(id: "note:\(index)", day: index, text: text, rect: CGRect(x: columns.left, y: y, width: columns.full, height: profile.today),
                                look: .text(32), fill: .allDay))
                return y + profile.today
            }
            return y - 10
        }

        if timed.count <= 3 && !clashes && hidden.isEmpty {
            let width = (columns.full - Self.between * CGFloat(timed.count - 1)) / CGFloat(timed.count)
            for (n, item) in timed.enumerated() {
                let rect = CGRect(x: columns.left + CGFloat(n) * (width + Self.between), y: y, width: width, height: profile.today)
                caps.append(cap(item, day: index, rect: rect, today: true))
            }
            return y + profile.today
        }

        // Dos mitades que se llenan por orden de hora.
        var slots = Self.slots(timed, groups: groups, pairs: false)
        if !hidden.isEmpty { slots.append(.more(hidden)) }
        let height = clashes ? profile.todayClash : max(60, profile.todayClash - 18)
        var i = 0, bottom = y
        while i < slots.count {
            if i > 0 { y = bottom + (profile.clash < 92 ? 8 : 10) }
            let nextIsWide: Bool = i + 1 < slots.count ? slots[i + 1].isWide : false
            if slots[i].isWide || nextIsWide {
                bottom = wideRow(slots[i], day: index, at: y, height: height, columns: columns, profile: profile)
                i += 1
                continue
            }
            let row = Array(slots[i..<min(i + 2, slots.count)])
            // La que queda sola va a todo lo ancho, en una línea.
            if row.count == 1, i > 0, case .items(let items) = row[0] {
                caps.append(cap(items[0], day: index, rect: CGRect(x: columns.left, y: y, width: columns.full, height: 60), today: true))
                return y + 60
            }
            var rowBottom = y
            var asks: [(Int, [WeekItem])] = []
            for (side, slot) in row.enumerated() {
                let x = side == 0 ? columns.left : columns.right
                let rect = CGRect(x: x, y: y, width: columns.half, height: height)
                switch slot {
                case .items(let items): caps.append(cap(items[0], day: index, rect: rect, today: true))
                case .clash(let items): clash(items, day: index, rect: rect, side: side, today: true); asks.append((side, items))
                case .more(let items): mores.append(More(day: index, ids: items.map(\.id), rect: CGRect(x: x, y: y, width: columns.half, height: 44)))
                }
                rowBottom = max(rowBottom, y + height)
            }
            bottom = resolve(asks, day: index, under: rowBottom, gap: profile.mergesWeekend || height < 100 ? 20 : profile.resolveGap, columns: columns)
            i += 2
        }
        return bottom
    }

    /// Una fila de hoy para una sola cosa: el choque de tres o más, o la que se queda sola antes de él. Devuelve dónde acaba.
    private mutating func wideRow(_ slot: Slot, day: Int, at y: CGFloat, height: CGFloat, columns: Columns, profile: Profile) -> CGFloat {
        let whole = CGRect(x: columns.left, y: y, width: columns.full, height: height)
        let half = CGRect(x: columns.left, y: y, width: columns.half, height: height)
        switch slot {
        case .items(let items):
            caps.append(cap(items[0], day: day, rect: whole, today: true))
            return whole.maxY
        case .clash(let items):
            let side = slot.isWide ? 1 : 0
            clash(items, day: day, rect: slot.isWide ? whole : half, side: side, today: true)
            let gap: CGFloat = profile.mergesWeekend || height < 100 ? 20 : profile.resolveGap
            return resolve([(side, items)], day: day, under: whole.maxY, gap: gap, columns: columns)
        case .more(let items):
            mores.append(More(day: day, ids: items.map(\.id), rect: CGRect(x: columns.left, y: y, width: columns.half, height: 44)))
            return y + 44
        }
    }

    /// Un día que viene. Izquierda, lo que empieza antes de las 14:00; derecha, el resto. Devuelve dónde acaba.
    private mutating func block(_ day: WeekDay, index: Int, at top: CGFloat, columns: Columns, profile: Profile, height fixed: CGFloat?) -> CGFloat {
        var y = top
        let weekend = fixed != nil
        let (shown, hidden) = Self.shown(day.items)
        let whole = shown.filter(\.isAllDay)
        for item in whole {
            let height = weekend ? fixed! : min(max(profile.one, 62), 66)
            caps.append(allDay(item, day: index, rect: CGRect(x: columns.left, y: y, width: columns.full, height: height)))
            y += height + 10
        }
        let timed = shown.filter { !$0.isAllDay }.sorted { ($0.from, $0.to, $0.id) < ($1.from, $1.to, $1.id) }
        let groups = day.clashGroups
        var sides: [[Slot]] = [timed.filter { $0.from < 840 }, timed.filter { $0.from >= 840 }].map { Self.slots($0, groups: groups, pairs: true) }
        // Un choque a caballo de las 14:00 va entero donde empieza.
        for group in groups where group.first!.from < 840 && group.contains(where: { $0.from >= 840 }) {
            let ids = Set(group.map(\.id))
            sides = [timed.filter { $0.from < 840 || ids.contains($0.id) }, timed.filter { $0.from >= 840 && !ids.contains($0.id) }]
                .map { Self.slots($0, groups: groups, pairs: true) }
        }
        if !hidden.isEmpty { sides[sides[1].count <= sides[0].count ? 1 : 0].append(.more(hidden)) }

        let rows = max(sides[0].count, sides[1].count)
        var firstRow: CGFloat = weekend ? fixed! : profile.one
        var bottom = y
        /// Dónde queda libre la izquierda para lo que vence: centro.
        var free: CGFloat?
        var lastResolve: (center: CGFloat, sides: Set<Int>)?
        for row in 0..<rows {
            if row > 0 { y = bottom + 10 }
            let slots = [0, 1].map { row < sides[$0].count ? sides[$0][row] : nil }
            var height: CGFloat = 0
            for slot in slots {
                switch slot {
                case .items(let items): height = max(height, items.count > 1 ? profile.two : profile.one)
                case .clash: height = max(height, profile.clash)
                case .more: height = max(height, 44)
                case nil: break
                }
            }
            if row == 0 { firstRow = max(height, whole.isEmpty ? 0 : firstRow) }
            var asks: [(Int, [WeekItem])] = []
            for side in 0..<2 {
                guard let slot = slots[side] else { continue }
                let x = side == 0 ? columns.left : columns.right
                switch slot {
                case .items(let items):
                    var x = x
                    for (item, width) in zip(items, Self.widths(items, in: columns.half, height: height)) {
                        caps.append(cap(item, day: index, rect: CGRect(x: x, y: y, width: width, height: height)))
                        x += width + Self.between
                    }
                case .clash(let items):
                    // Si la otra mitad está libre, tres se reparten el ancho entero.
                    let isWide: Bool = slot.isWide && slots[1 - side] == nil
                    let room = isWide ? CGRect(x: columns.left, y: y, width: columns.full, height: height) : CGRect(x: x, y: y, width: columns.half, height: height)
                    clash(items, day: index, rect: room, side: side)
                    asks.append((side, items))
                case .more(let items):
                    mores.append(More(day: index, ids: items.map(\.id), rect: CGRect(x: x, y: y, width: columns.half, height: 44)))
                }
            }
            if slots[0] == nil, slots[1]?.isWide != true, free == nil { free = y + min(height, 60) / 2 }
            // Con los de hoy puestos, «Resolver» de los demás va un poco más arriba.
            let gap = profile.mergesWeekend && resolves.contains { $0.day == today } ? 12 : profile.resolveGap
            bottom = resolve(asks, day: index, under: y + height, gap: gap, columns: columns)
            lastResolve = asks.isEmpty ? nil : (y + height + gap + 30, Set(asks.map(\.0)))
        }

        if rows == 0 {
            if !whole.isEmpty { bottom = y - 10 }
            else if day.items.isEmpty && !day.isKnown {
                caps.append(Cap(id: "note:\(index)", day: index, text: "Sin leer", rect: CGRect(x: columns.left, y: y, width: columns.full, height: firstRow),
                                look: .text(23), fill: .allDay))
                bottom = y + firstRow
            } else {
                bottom = y + firstRow
            }
        }

        if !day.dues.isEmpty {
            var center: CGFloat
            if rows == 0 && whole.isEmpty && day.isKnown { center = y + firstRow / 2 }
            else if let free { center = free }
            else if let lastResolve, !lastResolve.sides.contains(0) { center = lastResolve.center }
            else { center = bottom + 24; bottom += 46 }
            dues.append(Due(day: index, x: 166, y: center, width: columns.half - 30))
        }

        let tall = rows > 1 || (!whole.isEmpty && rows > 0)
        let height = tall ? bottom - top - 10 : firstRow
        labels.append(Label(day: index, rect: CGRect(x: 14, y: top, width: 104, height: height),
                            number: weekend && index < 7 ? 42 : height >= 100 ? 54 : height >= 96 ? 46 : 44))
        return bottom
    }

    /// Dos en media fila, a partes iguales; si a un nombre no le queda aire a los lados, le cede el otro (foto 12, miércoles).
    static func widths(_ items: [WeekItem], in room: CGFloat, height: CGFloat) -> [CGFloat] {
        guard items.count == 2 else { return items.map { _ in room } }
        let half = (room - between) / 2
        guard case .stack(_, let size) = look(CGSize(width: half, height: height), today: false, clashed: false) else { return [half, half] }
        let texts = items.map { TextFit.width($0.short, font: AppFont.ctFont(size, 560), tracking: -0.012 * size) }
        guard let n = texts.firstIndex(where: { $0 + 36 > half }), texts[1 - n] + 36 <= half else { return [half, half] }
        let wide = room - between - max(137, texts[1 - n] + 36)
        return n == 0 ? [wide, room - between - wide] : [room - between - wide, wide]
    }

    /// El botón de «Resolver» bajo cada mitad con choque. Devuelve dónde acaba la fila.
    private mutating func resolve(_ asks: [(Int, [WeekItem])], day: Int, under: CGFloat, gap: CGFloat, columns: Columns) -> CGFloat {
        for (side, items) in asks {
            let x = side == 0 ? columns.left : columns.right
            let rect: CGRect
            if asks.count > 1 {
                rect = CGRect(x: side == 0 ? x + 61 : x + 73, y: under + gap, width: 210, height: 60)
            } else {
                rect = CGRect(x: side == 0 ? x : x + columns.half - 264, y: under + gap, width: 264, height: 60)
            }
            let item = items.first { $0.kind == .asked } ?? items[items.count - 1]
            resolves.append(Resolve(id: "resolve:\(Self.key(item))", day: day, rect: rect, item: item))
        }
        return asks.isEmpty ? under : under + gap + 60
    }

    /// Las que se pisan: la segunda, montada y girada; la de quien pregunta, ladeada encima.
    private mutating func clash(_ items: [WeekItem], day: Int, rect: CGRect, side: Int, today: Bool = false) {
        let scale = rect.width / 331, height = rect.height
        if items.count == 2, let asked = items.first(where: { $0.kind == .asked }), let other = items.first(where: { $0.id != asked.id }) {
            let m: (under: CGFloat, x: CGFloat, width: CGFloat, height: CGFloat, y: CGFloat, angle: Double, covered: CGFloat) =
                height <= 92 ? (190, 167, 164, 92, 4, 4, 0) : height < 110 ? (210, 185, 146, 90, 4, 5, 30) : (240, 191, 140, height - 30, 6, 6, 40)
            var first = cap(other, day: day, rect: CGRect(x: rect.minX, y: rect.minY, width: m.under * scale, height: height), today: today, clashed: true)
            first.covered = height <= 92 ? 20 : m.covered
            caps.append(first)
            var second = cap(asked, day: day, rect: CGRect(x: rect.minX + m.x * scale, y: rect.minY + m.y, width: m.width * scale, height: min(m.height, height)),
                             today: today, clashed: true)
            second.look = .text(24)
            second.text = asked.title
            second.angle = m.angle
            second.isOver = true
            caps.append(second)
        } else if items.count == 2 {
            let m: (under: CGFloat, x: CGFloat, width: CGFloat, y: CGFloat, angle: Double, covered: CGFloat) =
                side == 0 ? (186, 164, 167, height > 95 ? 5 : 6, 3, 14) : (190, 169, 162, 4, 4, 20)
            var first = cap(items[0], day: day, rect: CGRect(x: rect.minX, y: rect.minY, width: m.under * scale, height: height), today: today, clashed: true)
            first.covered = m.covered
            caps.append(first)
            var second = cap(items[1], day: day, rect: CGRect(x: rect.minX + m.x * scale, y: rect.minY + m.y, width: m.width * scale, height: height),
                             today: today, clashed: true)
            second.angle = m.angle
            second.isOver = true
            caps.append(second)
        } else {
            // Tres o más encadenadas: montadas una sobre otra.
            let width = rect.width / (1 + CGFloat(items.count - 1) * 0.82)
            for (n, item) in items.enumerated() {
                var one = cap(item, day: day, rect: CGRect(x: rect.minX + CGFloat(n) * width * 0.82, y: rect.minY + (n % 2 == 1 ? 5 : 0), width: width, height: height),
                              today: today, clashed: true)
                one.angle = n % 2 == 1 ? 3 : 0
                one.isOver = n > 0
                caps.append(one)
            }
        }
    }

    static func key(_ item: WeekItem) -> String {
        item.kind == .reserved || item.kind == .proposed ? "work:\(item.reference ?? item.id)" : item.id
    }

    private func allDay(_ item: WeekItem, day: Int, rect: CGRect) -> Cap {
        Cap(id: "\(day):\(item.id)", day: day, item: item, text: item.title, rect: rect, look: .text(rect.width > 400 ? 25 : 24), fill: .allDay)
    }

    private func cap(_ item: WeekItem, day: Int, rect: CGRect, today: Bool = false, clashed: Bool = false) -> Cap {
        Cap(id: "\(day):\(Self.key(item))", day: day, item: item, text: item.short, rect: rect, look: Self.look(rect.size, today: today, clashed: clashed))
    }

    /// Las letras salen del tamaño de la cápsula.
    static func look(_ size: CGSize, today: Bool, clashed: Bool) -> Look {
        let w = size.width, h = size.height
        if h < 80 && w >= 300 { return h <= 62 ? .line(time: 30, name: 24) : .line(time: 32, name: 25) }
        if clashed {
            if h >= 110 { return w >= 200 ? .stack(time: 46, name: 25) : .stack(time: 38, name: 22) }
            if h >= 96 { return today ? .stack(time: 36, name: w >= 175 ? 22 : 20) : .stack(time: 38, name: 22) }
            return .stack(time: 34, name: 21)
        }
        if w >= 600 && h >= 140 { return .stack(time: 64, name: 32) }
        if today && h >= 104 && w >= 300 { return .stack(time: 50, name: 27) }
        if h >= 105 { return w >= 200 ? .stack(time: 46, name: h >= 130 && w < 220 ? 24 : 25) : .stack(time: 38, name: 22) }
        if h >= 96 { return .stack(time: 38, name: 22) }
        if h >= 88 { return .stack(time: 34, name: 21) }
        return .stack(time: 32, name: 20)
    }

    // MARK: Sábado y domingo en una fila

    private func mergesWeekend(_ saturday: WeekDay, _ sunday: WeekDay) -> Bool {
        saturday.items.count <= 1 && saturday.dues.isEmpty && sunday.items.count <= 1 && (sunday.items.isEmpty || sunday.dues.isEmpty)
    }

    private mutating func weekendRow(_ days: [WeekDay], at y: CGFloat, columns: Columns, height: CGFloat) -> CGFloat {
        for (side, index) in [5, 6].enumerated() {
            let day = days[index]
            let x = side == 0 ? columns.left : columns.right + 110
            let width = side == 0 ? columns.half : columns.half - 110
            labels.append(Label(day: index, rect: CGRect(x: side == 0 ? 14 : columns.right + 7, y: y, width: 104, height: height), number: 42, isOnBody: side == 1))
            let rect = CGRect(x: x, y: y, width: width, height: height)
            if let item = day.items.first {
                var one = item.isAllDay ? allDay(item, day: index, rect: rect) : cap(item, day: index, rect: rect)
                if !item.isAllDay { one.look = .stack(time: 28, name: 19) }
                caps.append(one)
            } else if !day.isKnown {
                caps.append(Cap(id: "note:\(index)", day: index, text: "Sin leer", rect: rect, look: .text(23), fill: .allDay))
            } else if !day.dues.isEmpty {
                dues.append(Due(day: index, x: side == 0 ? 166 : columns.right + 127, y: y + height / 2, width: width - 30))
            }
        }
        return y + height
    }

    /// Lo que ocupa todo, hasta lo más bajo.
    private var lowest: CGFloat {
        // Por partes: en una sola expresión, el compilador tardaba cuatro minutos.
        var all: [CGFloat] = caps.map(\.rect.maxY)
        all += resolves.map(\.rect.maxY)
        all += mores.map(\.rect.maxY)
        all += dues.map { (due: Due) -> CGFloat in due.y + 22 }
        all += labels.map(\.rect.maxY)
        return all.max() ?? 0
    }
}
