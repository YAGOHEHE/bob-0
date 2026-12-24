import NimbusCore
import NimbusWeather
import SwiftUI

/// Estados de la ventana para `--render`. Todo inventado.
/// `ventana-<tamaño>-<color|claro>-<estado>`: el día del ejemplo pasado por el modelo y las reglas de verdad.
/// `hoy-<tamaño>-<color|claro>-<estado>`: tableros a mano, para casos que con los datos cuesta provocar.
enum WindowRenderCases {
    typealias F = RenderFixtures

    static let next = NextCard(id: "n", clock: "15:30", title: "Física", lines: ["Aula 12, en 2 h 25 min", "Llueve al salir."])
    static let task = TaskCard(id: "t", title: "Problemas del tema 7", tone: .orange, lines: ["Para hoy a las 23:59.", "Cabe antes de Física."])
    static let waiting = WaitingCard(id: "w", title: "¿Tutoría con García el jueves a las 16:00?", detail: "Choca con Grupo\u{a0}de\u{a0}estudio.",
                                     actionTitle: "Responder", action: .reply(mailID: "m"))
    static let normal = TodayBoard(next: next, task: task, waiting: waiting)

    static var running: TaskCard {
        var t = task
        t.isRunning = true
        t.minutes = 90
        t.startSeconds = 90 * 60
        t.endsAt = F.now.addingTimeInterval(90 * 60)
        return t
    }

    static let long = TodayBoard(
        next: NextCard(id: "n", clock: "12:45", title: "Introducción a las ecuaciones diferenciales en derivadas parciales",
                       lines: ["Edificio de Ciencias, planta 3, aula magna Emmy Noether, en 2 h 25 min", "Llueve al salir."]),
        task: TaskCard(id: "t", title: "Informe final del laboratorio de termodinámica estadística con anexos", tone: .yellow,
                       lines: ["Para el domingo a las 23:59.", "Tienes 2 h 25 min antes de Introducción a las ecuaciones diferenciales."]),
        waiting: WaitingCard(id: "w", title: "Entrega Cuestionario de autoevaluación sobre métodos numéricos aplicados",
                             detail: "Vence hoy a las 23:59 y Classroom aún no la tiene.", actionTitle: "Abrir", action: .open(URL(string: "https://example.com")!)),
        moreWaiting: 3)

    static let sizes: [(String, CGFloat, CGFloat)] = [("pequena", 420, 600), ("mediana", 760, 600), ("grande", 1240, 780)]
    /// Miércoles a las 13:05, como en el prototipo.
    static let sampleNow = F.at(13, 5, day: 1)

    /// La ventana con el modelo de verdad y el día del ejemplo. `sample`: con la etiqueta «Ejemplo»; si no, como una cuenta conectada.
    @MainActor static func realModel(sample: Bool = false) -> WindowModel {
        var env = AppEnvironment.inert
        env.now = { sampleNow }
        env.calendar = { F.calendar }
        // Que un aviso no se vaya mientras se dibujan los demás casos.
        env.toastDuration = .seconds(3600)
        if sample {
            let app = AppModel(environment: env)
            app.showSample()
            return WindowModel(app: app)
        }
        env.workStore = SampleWork()
        var snapshot = SampleData.snapshot(now: sampleNow, calendar: F.calendar)
        snapshot.isSample = false
        var settings = AppSettings()
        settings.courses = SampleData.courses(now: sampleNow, calendar: F.calendar)
        let hours = (0..<24).map { h in
            HourForecast(time: F.at(h, day: 1), temperature: 19, code: h >= 17 ? 61 : 2, rainProbability: h >= 17 ? 80 : 5, precipitation: h >= 17 ? 1 : 0, isDay: h > 8 && h < 18)
        }
        let place = WeatherPlace(name: "Madrid", region: "", country: "España", latitude: 40.4, longitude: -3.7, timeZone: "Europe/Madrid")
        let forecast = Forecast(place: place, fetchedAt: sampleNow, hours: hours, days: [])
        return WindowModel(app: AppModel(testing: snapshot, plan: DayPlanner().plan(snapshot, settings: settings, now: sampleNow, calendar: F.calendar), settings: settings,
                                         connection: .connected, connectionError: nil, hasClientFile: true, isRefreshing: false,
                                         weather: WeatherState(place: place, forecast: forecast), environment: env))
    }

    private struct SampleWork: WorkStoring {
        func loadWork() -> WorkBook { SampleData.work }
        func save(_ w: WorkBook) throws {}
    }

    @MainActor static func stage(_ model: WindowModel, width: CGFloat, height: CGFloat, dark: Bool, adjusting: Bool = false) -> AnyView {
        AnyView(StageView(model: model)
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .environment(\.isRendering, true)
            .environment(\.showsAdjuster, adjusting)
            .renderAppearance(dark: dark))
    }

    @MainActor static func all() -> [(name: String, view: AnyView)] {
        var cases: [(String, AnyView)] = [("letra-muestra", AnyView(FontSample()))]
        let real: [(String, Bool, (WindowModel) -> Void)] = [
            ("hoy", false, { _ in }),
            ("empezar", false, { $0.startTask() }),
            ("hecho", false, { $0.startTask(); $0.finishTask() }),
            ("ejemplo", true, { _ in }),
            ("ejemplo-hecho", true, { $0.finishTask() }),
        ]
        for (size, width, height) in sizes {
            for dark in [true, false] {
                for (state, sample, act) in real {
                    let model = realModel(sample: sample)
                    act(model)
                    cases.append(("ventana-\(size)-\(dark ? "color" : "claro")-\(state)", stage(model, width: width, height: height, dark: dark)))
                }
            }
        }
        let low: [(String, CGFloat, CGFloat)] = [("minima", 400, 520), ("baja", 760, 520), ("ancha-baja", 1240, 650)]

        func add(_ state: String, _ board: TodayBoard, sizes: [(String, CGFloat, CGFloat)], status: StatusPill? = nil, toast: Toast? = nil,
                 sending: SendingState = .idle, adjusting: Bool = false) {
            for (size, width, height) in sizes {
                for dark in [true, false] {
                    let model = WindowModel(testing: F.model(), now: F.now, today: board, status: status, toast: toast, sending: sending)
                    cases.append(("hoy-\(size)-\(dark ? "color" : "claro")-\(state)", stage(model, width: width, height: height, dark: dark, adjusting: adjusting)))
                }
            }
        }

        var t = normal
        add("normal", t, sizes: sizes + low)
        t.task = running
        add("empezar", t, sizes: sizes + low)
        add("ajuste", t, sizes: sizes, adjusting: true)
        t = normal
        t.waiting = nil
        add("sin-espera", t, sizes: sizes + low)
        t = normal
        t.task = nil
        add("sin-tarea", t, sizes: sizes + low)
        t.waiting = nil
        t.empty = "No queda nada pendiente."
        add("sin-nada", t, sizes: sizes)
        t.next = nil
        t.empty = "No he podido leer Classroom ni Gmail."
        add("sin-leer", t, sizes: sizes, status: StatusPill(text: "No he podido leer Classroom ni Gmail.", actionTitle: "Reintentar", action: .retry))
        t = normal
        t.next = nil
        add("sin-proximo", t, sizes: sizes)
        t = normal
        t.waiting = WaitingCard(id: "w", title: "Enviando la respuesta a García", detail: "Quedan 4 s.", actionTitle: "Deshacer", action: .undoSend, canDismiss: false)
        add("enviando", t, sizes: sizes, sending: .holding(mailID: "m"))
        t.waiting = WaitingCard(id: "w", title: "No se ha enviado la respuesta a García", detail: "El texto está guardado.", actionTitle: "Reintentar", action: .retrySend)
        add("fallo", t, sizes: sizes, sending: .failed(mailID: "m", reason: ""))
        add("largos", long, sizes: sizes + low)
        var busy = long
        busy.task?.isRunning = true
        busy.task?.endsAt = F.now.addingTimeInterval(45 * 60)
        busy.task?.startSeconds = 45 * 60
        add("largos-empezar", busy, sizes: sizes + low)
        t = normal
        t.task = TaskCard(id: "t2", title: "Informe de laboratorio", tone: .yellow, lines: ["Para mañana a las 23:59.", "Lleva 2 h."])
        add("hecho", t, sizes: sizes, toast: Toast(text: "Problemas del tema 7, hecho.", undo: {}))
        add("ejemplo", normal, sizes: sizes, status: StatusPill(text: "Ejemplo", actionTitle: "Quitar", action: .leaveSample))
        add("estado-largo", normal, sizes: sizes, status: StatusPill(text: "No he podido leer Classroom ni Gmail.", actionTitle: "Reintentar", action: .retry))
        return cases + SizeRenderCases.all()
    }
}

/// La letra en sus extremos, para ver que el peso y el ancho cambian de verdad.
private struct FontSample: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach([400.0, 520, 650, 800], id: \.self) { weight in
                HStack(spacing: 28) {
                    ForEach([100.0, 85], id: \.self) { width in
                        Text("15:30 Física \(Int(weight))/\(Int(width))").font(.app(36, weight, width: width)).frame(width: 340, alignment: .leading)
                    }
                }
            }
        }
        .padding(24)
        .foregroundStyle(.black)
        .background(.white)
    }
}
