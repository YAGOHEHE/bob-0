import NimbusCore
import NimbusWeather
import SwiftUI

/// Los estados de Semana vertical para `--render`: los de las fotos 10 a 15, 10b y 11b, y los que no la tienen.
@MainActor enum TallWeekRenderCases {
    typealias F = RenderFixtures
    typealias T = TallRenderCases

    /// Un momento de la semana del 12 de enero de 2026.
    static func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        F.calendar.date(from: DateComponents(year: 2026, month: 1, day: day, hour: hour, minute: minute))!
    }

    /// El horario de las fotos, el mismo sea el día que sea: el ejemplo se corre con hoy.
    static func snapshot(now: Date = T.now) -> Snapshot {
        var snapshot = SampleData.snapshot(now: T.now, calendar: F.calendar)
        snapshot.isSample = false
        snapshot.generatedAt = now
        for source in Source.allCases { snapshot.statuses[source] = SourceStatus(state: .ok, lastSuccess: now) }
        return snapshot
    }

    private static func event(_ id: String, _ title: String, _ day: Int, _ from: (Int, Int), _ minutes: Int, place: String? = nil) -> DayEvent {
        let start = date(day, from.0, from.1)
        return DayEvent(id: id, title: title, start: start, end: start.addingTimeInterval(Double(minutes) * 60), location: place)
    }

    /// El jueves de la 11: siete cosas y dos choques.
    static func loaded() -> Snapshot {
        var s = snapshot()
        s.events += [event("j1", "Cálculo", 15, (9, 0), 90), event("j2", "Laboratorio de Física", 15, (12, 0), 120),
                     event("j3", "Álgebra lineal", 15, (14, 30), 60), event("j4", "Entrenamiento", 15, (18, 0), 90)]
        return s
    }

    /// Hoy de la 11b: quedan seis cosas y dos choques.
    static func fullToday() -> Snapshot {
        var s = snapshot()
        s.events += [event("h1", "Álgebra lineal", 14, (16, 0), 60), event("h2", "Repaso", 14, (18, 30), 60), event("h3", "Cena con Sam", 14, (20, 0), 90)]
        return s
    }

    /// Nombres larguísimos, doce cosas un día y varias de todo el día.
    static func crowded() -> Snapshot {
        var s = snapshot()
        s.events = WeekRenderCases.ugly().events
        s.assignments = WeekRenderCases.ugly().assignments
        s.mails = WeekRenderCases.ugly().mails
        return s
    }

    static func model(_ snapshot: Snapshot, now: Date = T.now, work: WorkBook? = nil) -> WindowModel {
        var env = AppEnvironment.inert
        env.now = { now }
        env.calendar = { F.calendar }
        env.toastDuration = .seconds(3600)
        env.workStore = Work(book: work ?? SampleData.work)
        var settings = AppSettings()
        settings.courses = T.courses(now: now)
        let model = WindowModel(app: AppModel(testing: snapshot, plan: DayPlanner().plan(snapshot, settings: settings, now: now, calendar: F.calendar),
                                              settings: settings, connection: .connected, connectionError: nil, hasClientFile: true, isRefreshing: false,
                                              weather: WeatherState(place: nil, forecast: nil), environment: env))
        model.go(.week)
        return model
    }

    private struct Work: WorkStoring {
        var book: WorkBook
        func loadWork() -> WorkBook { book }
        func save(_ w: WorkBook) throws {}
    }

    /// Un tablero hecho a mano: lo que no se consigue sin pulsar.
    private static func board(_ week: WeekBoard, preset: WeekPreset = WeekPreset(), sending: SendingState = .idle, dark: Bool = true,
                              size: CGSize = T.vertical, status: StatusPill? = nil) -> AnyView {
        let model = WindowModel(testing: F.model(), now: T.now, screen: .week, week: week, status: status, sending: sending)
        return AnyView(T.stage(model, size: size, dark: dark).environment(\.weekPreset, preset))
    }

    static func all() -> [(name: String, view: AnyView)] {
        var cases: [(String, AnyView)] = []
        func add(_ name: String, _ model: WindowModel, dark: Bool = true, size: CGSize = T.vertical) {
            cases.append((name, T.stage(model, size: size, dark: dark)))
        }
        let normal = model(snapshot()).week
        var notice = normal
        notice.line = "No se ha podido enviar. El texto está guardado."
        notice.shortLine = notice.line

        // Con el nombre de su foto.
        add("alto-semana-10", model(snapshot()))
        cases.append(("alto-semana-10b", board(notice)))
        add("alto-semana-11", model(loaded()))
        add("alto-semana-11b", model(fullToday()))
        add("alto-semana-12", monday())
        cases.append(("alto-semana-13", board(sundayBoard())))
        let proposing = model(snapshot())
        proposing.planWeek()
        add("alto-semana-14", proposing)
        add("alto-semana-15", model(snapshot()), dark: false)

        // Sin foto.
        add("alto-semana-largos", model(crowded()))
        var empty = snapshot()
        empty.events = []
        empty.assignments = []
        empty.mails = []
        add("alto-semana-vacia", model(empty, work: WorkBook()))
        add("alto-semana-sin-leer", model(WeekRenderCases.unread()))
        cases.append(("alto-semana-estado", board(normal, status: StatusPill(text: "Ejemplo", actionTitle: "Quitar", action: .leaveSample))))
        cases.append(("alto-semana-jueves", board(normal, preset: WeekPreset(day: 3))))
        if let physics = normal.days[2].items.first(where: { $0.title == "Física" }) {
            cases.append(("alto-semana-frase", board(normal, preset: WeekPreset(pick: .item(physics.id)))))
        }
        if let (item, ask) = WeekRenderCases.ask(in: WeekRenderCases.board(WeekRenderCases.input())) {
            cases.append(("alto-semana-pregunta", board(normal, preset: WeekPreset(pick: .asking(item.id, later: false), ask: ask))))
        }
        cases.append(("alto-semana-vence", board(normal, preset: WeekPreset(pick: .due(3)))))
        cases.append(("alto-semana-enviando", board(WeekRenderCases.board(WeekRenderCases.input(sending: .holding(mailID: "sample-mail"))),
                                                  sending: .holding(mailID: "sample-mail"))))
        add("alto-semana-reservada", { let m = model(snapshot()); m.planWeek(); m.reservePlan(); return m }())
        let planned = monday()
        planned.planWeek()
        add("alto-semana-lunes-planificada", planned)
        add("alto-semana-lunes-claro", monday(), dark: false)
        // Con García esperando: hay choque el jueves y las filas se aprietan.
        add("alto-semana-lunes-choque", model(snapshot(now: date(12, 8, 5)), now: date(12, 8, 5)))
        let claro = model(snapshot())
        claro.planWeek()
        add("alto-semana-planificada-claro", claro, dark: false)
        add("alto-semana-11b-claro", model(fullToday()), dark: false)
        add("alto-semana-largos-claro", model(crowded()), dark: false)
        add("alto-semana-mini", model(snapshot()), size: CGSize(width: 744, height: 1133))
        add("alto-semana-mini-lleno", model(fullToday()), size: CGSize(width: 744, height: 1133))
        add("alto-semana-13p", model(snapshot()), size: CGSize(width: 1024, height: 1366))
        let wide = CGSize(width: 1194, height: 834)
        add("apaisado-semana-planificada", { let m = model(snapshot()); m.planWeek(); return m }(), size: wide)
        add("apaisado-semana-largos", model(crowded()), size: wide)
        add("apaisado-semana-cargada", model(loaded()), size: wide)
        add("apaisado-semana-vacia", model(empty, work: WorkBook()), size: wide)
        add("apaisado-semana-lunes", monday(), size: wide)
        add("apaisado-semana-claro", model(snapshot()), dark: false, size: wide)
        add("apaisado-semana-mini", model(snapshot()), size: CGSize(width: 1133, height: 744))
        add("apaisado-semana-13p", model(snapshot()), size: CGSize(width: 1366, height: 1024))
        cases.append(("apaisado-semana-aviso", board(notice, size: wide)))
        cases.append(("apaisado-semana-estado", board(normal, size: wide, status: StatusPill(text: "Ejemplo", actionTitle: "Quitar", action: .leaveSample))))
        if let (item, ask) = WeekRenderCases.ask(in: WeekRenderCases.board(WeekRenderCases.input())) {
            cases.append(("apaisado-semana-pregunta", board(normal, preset: WeekPreset(pick: .asking(item.id, later: false), ask: ask), size: wide)))
        }
        return cases
    }

    /// El lunes 12 a las 8:05, antes de que escriba nadie.
    static func monday() -> WindowModel {
        let now = date(12, 8, 5)
        var s = snapshot(now: now)
        s.mails = []
        return model(s, now: now)
    }

    /// El domingo 18: seis días pasados y el lunes debajo.
    static func sundayBoard() -> WeekBoard {
        var s = snapshot()
        s.events = s.events.filter { $0.start >= date(12, 0) && $0.start < date(18, 0) }
        s.events += [event("e1", "Ensayo", 18, (17, 0), 90), event("e2", "Cálculo", 19, (9, 0), 90)]
        let now = date(18, 13, 5)
        var week = model(s, now: now).week
        week.line = nil
        week.shortLine = nil
        week.canPlan = false
        week.hasReservations = true
        return week
    }
}
