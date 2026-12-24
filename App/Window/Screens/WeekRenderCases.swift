import NimbusCore
import SwiftUI

/// Estados de Semana para `--render`. Todo inventado. Nombres: `semana-<tamaño>-<color|claro>-<estado>`.
@MainActor enum WeekRenderCases {
    typealias F = RenderFixtures

    /// El miércoles 14 de enero de 2026 a las 13:05: la semana de las capturas del prototipo.
    static let now = F.calendar.date(from: DateComponents(year: 2026, month: 1, day: 14, hour: 13, minute: 5))!

    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let start = F.calendar.date(byAdding: .day, value: day, to: F.calendar.startOfDay(for: now))!
        return F.calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start)!
    }

    static func input(_ snapshot: Snapshot? = nil, work: WorkBook? = nil, proposal: WeekPlan? = nil, sending: SendingState = .idle) -> BoardInput {
        let snapshot = snapshot ?? sample()
        var settings = AppSettings()
        settings.courses = SampleData.courses(now: now, calendar: F.calendar)
        let plan = DayPlanner().plan(snapshot, settings: settings, now: now, calendar: F.calendar)
        return BoardInput(snapshot: snapshot, plan: plan, settings: settings, work: work ?? SampleData.work, proposal: proposal, sending: sending,
                          now: now, calendar: F.calendar)
    }

    static func sample() -> Snapshot { SampleData.snapshot(now: now, calendar: F.calendar) }

    static func board(_ input: BoardInput) -> WeekBoard { BoardMaker().week(input) }

    static func proposed() -> WeekBoard { board(input(proposal: BoardMaker().plan(input()))) }

    static func reserved() -> WeekBoard {
        var work = SampleData.work
        work.reserved = BoardMaker().plan(input()).blocks
        return board(input(work: work))
    }

    private static func event(_ id: String, _ title: String, _ day: Int, _ from: (Int, Int), _ minutes: Int, place: String? = nil, response: DayEvent.Response = .accepted) -> DayEvent {
        let start = at(day, from.0, from.1)
        return DayEvent(id: id, title: title, start: start, end: start.addingTimeInterval(Double(minutes) * 60), response: response, location: place)
    }

    private static func allDay(_ id: String, _ title: String, _ day: Int, days: Int = 1) -> DayEvent {
        DayEvent(id: id, title: title, start: at(day, 0), end: at(day + days, 0), isAllDay: true, isBusy: false)
    }

    /// Doce cosas hoy, solapadas, con huecos; de todo el día; antes de las 8, pasadas las 22 y cruzando la medianoche.
    static func ugly() -> Snapshot {
        var snapshot = sample()
        snapshot.mails = snapshot.mails.filter { $0.id != "sample-mail" }
        snapshot.events = [
            event("u1", "Repaso temprano", 0, (7, 0), 30), event("u2", "Cálculo II", 0, (8, 30), 90), event("u3", "Tutoría", 0, (9, 30), 60),
            event("u4", "Historia", 0, (10, 0), 90), event("u5", "Café", 0, (11, 30), 10), event("u6", "Entrega de actas", 0, (11, 45), 5),
            event("u7", "Física", 0, (14, 0), 90), event("u8", "Programación", 0, (15, 30), 90), event("u9", "Seminario", 0, (16, 0), 60),
            event("u10", "Estadística", 0, (19, 0), 60), event("u11", "Entrenamiento", 0, (20, 0), 90), event("u12", "Llamada", 0, (22, 30), 45),
            allDay("d1", "Semana de exámenes parciales", 0), allDay("d2", "Cumpleaños de Sam", 0), allDay("d3", "Feria del libro universitario", 0),
            event("g", "Guardia de noche en la biblioteca", 1, (22, 0), 240),
            event("h", "Introducción a las ecuaciones diferenciales en derivadas parciales", 1, (9, 0), 120),
            allDay("d4", "Jornadas de puertas abiertas de la Facultad de Ciencias y Tecnología", 3),
            event("p", "Desayuno", -2, (6, 30), 45), event("q", "Seminario doctoral", -1, (23, 0), 59),
        ]
        snapshot.assignments = [
            Assignment(id: "v1", courseID: "c1", courseName: "Cálculo", title: "Problemas del tema 7", due: at(0, 23, 59)),
            Assignment(id: "v2", courseID: "c2", courseName: "Física", title: "Informe de laboratorio", due: at(0, 20)),
            Assignment(id: "v3", courseID: "c3", courseName: "Historia", title: "Lectura comentada de las fuentes primarias", due: at(3, 23, 59)),
            Assignment(id: "v4", courseID: "c3", courseName: "Historia", title: "Práctica 3 de Redes", due: at(4, 12)),
        ]
        return snapshot
    }

    static func unread() -> Snapshot {
        var snapshot = sample()
        snapshot.events = []
        snapshot.statuses[.calendar] = SourceStatus(state: .offline)
        return snapshot
    }

    static func empty() -> Snapshot {
        var snapshot = sample()
        snapshot.events = []
        snapshot.assignments = []
        snapshot.mails = []
        return snapshot
    }

    static func ask(in board: WeekBoard) -> (WeekItem, WeekAsk)? {
        guard let item = board.days.flatMap(\.items).first(where: { $0.kind == .asked }), let mailID = item.reference,
              let options = BoardMaker().reply(to: mailID, input())?.options, options.count >= 2,
              let proposed = options[0].at, let accepted = options[1].at else { return nil }
        return (item, WeekAsk(mailID: mailID, proposed: proposed, accepted: accepted))
    }

    static func view(_ week: WeekBoard, width: CGFloat, height: CGFloat, dark: Bool, preset: WeekPreset = WeekPreset(), status: StatusPill? = nil,
                     sending: SendingState = .idle) -> AnyView {
        let model = WindowModel(testing: F.model(), now: now, screen: .week, week: week, status: status, sending: sending)
        return AnyView(StageView(model: model)
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .environment(\.isRendering, true)
            .environment(\.weekPreset, preset)
            .renderAppearance(dark: dark))
    }

    static func all() -> [(name: String, view: AnyView)] {
        let sizes: [(String, CGFloat, CGFloat)] = [("pequena", 420, 600), ("mediana", 760, 600), ("grande", 1240, 780)]
        let low: [(String, CGFloat, CGFloat)] = [("minima", 400, 520), ("baja", 760, 520), ("ancha-baja", 1240, 650)]
        var cases: [(String, AnyView)] = []
        func add(_ state: String, _ week: WeekBoard, sizes: [(String, CGFloat, CGFloat)], preset: WeekPreset = WeekPreset(), status: StatusPill? = nil,
                 sending: SendingState = .idle) {
            for (size, width, height) in sizes {
                for dark in [true, false] {
                    cases.append(("semana-\(size)-\(dark ? "color" : "claro")-\(state)",
                                  view(week, width: width, height: height, dark: dark, preset: preset, status: status, sending: sending)))
                }
            }
        }

        let normal = board(input())
        add("normal", normal, sizes: sizes + low)
        add("planificada", proposed(), sizes: sizes + low)
        add("reservada", reserved(), sizes: sizes)
        if let (item, ask) = ask(in: normal) {
            // En Pequeña se llega desde el jueves, que es donde está.
            for (state, later) in [("choque", false), ("choque-antes", true)] {
                add(state, normal, sizes: [sizes[0]], preset: WeekPreset(day: 3, pick: .asking(item.id, later: later), ask: ask))
                add(state, normal, sizes: Array(sizes.dropFirst()), preset: WeekPreset(pick: .asking(item.id, later: later), ask: ask))
            }
        }
        let physics = normal.days[2].items.first { $0.title == "Física" }!
        add("pulsado", normal, sizes: sizes, preset: WeekPreset(pick: .item(physics.id), hover: physics.id))
        add("vence", normal, sizes: sizes, preset: WeekPreset(pick: .due(3)))
        add("jueves", normal, sizes: sizes, preset: WeekPreset(day: 3))
        add("sabado", normal, sizes: sizes, preset: WeekPreset(day: 5))
        add("lunes", normal, sizes: sizes, preset: WeekPreset(day: 0))
        if let block = reserved().days.flatMap(\.items).first(where: { $0.kind == .reserved }) {
            add("reserva-pulsada", reserved(), sizes: sizes, preset: WeekPreset(pick: .item(block.id)))
        }
        let crowded = board(input(ugly(), work: WorkBook()))
        add("lleno", crowded, sizes: sizes + low)
        add("lleno-manana", crowded, sizes: sizes, preset: WeekPreset(day: 3))
        if let long = crowded.days[3].items.first(where: { $0.title.hasPrefix("Introducción") }) {
            add("largo-pulsado", crowded, sizes: sizes + low, preset: WeekPreset(day: 3, pick: .item(long.id)))
        }
        add("sin-leer", board(input(unread())), sizes: sizes + low,
            status: StatusPill(text: "Sin conexión: no he podido leer Calendar.", actionTitle: "Reintentar", action: .retry))
        add("vacio", board(input(empty(), work: WorkBook())), sizes: sizes)
        add("enviando", board(input(sending: .holding(mailID: "sample-mail"))), sizes: sizes, sending: .holding(mailID: "sample-mail"))
        add("fallo", board(input(sending: .failed(mailID: "sample-mail", reason: ""))), sizes: sizes, sending: .failed(mailID: "sample-mail", reason: ""))
        add("ejemplo", normal, sizes: sizes, status: StatusPill(text: "Ejemplo", actionTitle: "Quitar", action: .leaveSample))
        return cases
    }
}
