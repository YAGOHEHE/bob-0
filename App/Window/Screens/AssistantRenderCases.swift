import NimbusAI
import NimbusCore
import SwiftUI

/// Estados del asistente para `--render`. Todo inventado. Nombres: `asistente-<tamaño>-<color|claro>-<estado>`.
@MainActor enum AssistantRenderCases {
    typealias F = RenderFixtures

    private static func at(_ h: Int, _ m: Int = 0, day: Int = 0) -> Date { F.at(h, m, day: day) }
    /// Martes, como las capturas del prototipo.
    static let now = at(13, 5)
    static let algebra = Course(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000a1")!, name: "Álgebra lineal", totalLessons: 32, doneLessons: 14,
                                suggestedDate: at(0, day: 48))

    static let mail = MailItem(id: "m", threadID: "t", fromName: "García", fromAddress: "garcia@example.com", subject: "Tutoría",
                               snippet: "¿Te viene bien el jueves a las 16:00 para la tutoría?", date: at(11, 20),
                               url: URL(string: "https://example.com"))

    static func snapshot(mails: [MailItem]? = nil, assignments: Bool = true) -> Snapshot {
        var s = F.snapshot(generatedAt: at(13, 2))
        s.events = [F.event("f", "Física", at(15, 30, day: 0), at(17, day: 0), "Aula 12"),
                    F.event("e", "Entrenamiento", at(18, day: 0), at(19, 30, day: 0)),
                    F.event("g", "Grupo de estudio", at(16, day: 2), at(17, 30, day: 2))]
        if assignments {
            s.assignments = [
                Assignment(id: "a", courseID: "1", courseName: "Cálculo", title: "Problemas del tema 7", due: at(23, 59, day: 0), state: .pending),
                Assignment(id: "b", courseID: "2", courseName: "Física", title: "Informe de laboratorio", due: at(23, 59, day: 1), state: .pending),
                Assignment(id: "c", courseID: "3", courseName: "Historia", title: "Ensayo sobre la Ilustración", due: at(23, 59, day: 4), state: .pending),
            ]
        }
        s.mails = mails ?? [mail]
        return s
    }

    @MainActor struct Setup {
        var mode = AssistantMode.ask("")
        var snapshot = AssistantRenderCases.snapshot()
        var sending = SendingState.idle
        var progress = 0.0
        var provider: AIProvider?
        var mailAllowed = true
        var status: StatusPill?
        var userName = ""
        var course = AssistantRenderCases.algebra
        /// Deja la escena como tiene que verse.
        var prepare: @MainActor (AssistantModel) -> Void = { _ in }
    }

    static func model(_ setup: Setup) -> WindowModel {
        var environment = AppEnvironment.inert
        environment.now = { now }
        environment.calendar = { F.calendar }
        let keys = MemoryAIKeys()
        environment.aiKeys = keys
        let store = AIStore(directory: nil)
        environment.aiStore = store
        if let provider = setup.provider {
            try? keys.save(APIKey("clave-inventada-7f3a"), for: provider)
            var config = store.config
            config.provider = provider
            config.allow(.mail, setup.mailAllowed, for: provider)
            store.config = config
        }
        var settings = AppSettings()
        settings.courses = [setup.course]
        settings.userName = setup.userName
        let planner = DayPlanner().plan(setup.snapshot, settings: settings, now: now, calendar: F.calendar)
        let app = AppModel(testing: setup.snapshot, plan: planner, settings: settings, connection: .connected, connectionError: nil, hasClientFile: true,
                           isRefreshing: false, environment: environment)
        let input = BoardInput(snapshot: setup.snapshot, plan: planner, settings: settings, now: now, calendar: F.calendar)
        let boards = BoardMaker()
        let window = WindowModel(testing: app, now: now, screen: .assistant, today: boards.today(input), courses: boards.courses(input),
                                 suggestions: boards.suggestions(input), status: setup.status, sending: setup.sending)
        window.assistantModel.enter(setup.mode)
        setup.prepare(window.assistantModel)
        window.preview(setup.mode)
        return window
    }

    private static let sent = SentData(summary: "3 tareas y 2 eventos", lines: ([
        (.task, ["título": "Problemas del tema 7", "asignatura": "Cálculo", "plazo": "2027-01-12 23:59"]),
        (.task, ["título": "Informe de laboratorio", "asignatura": "Física", "plazo": "2027-01-13 23:59"]),
        (.task, ["título": "Ensayo sobre la Ilustración", "asignatura": "Historia", "plazo": "2027-01-16 23:59"]),
        (.event, ["título": "Física", "inicio": "2027-01-12 15:30", "fin": "2027-01-12 17:00"]),
        (.event, ["título": "Entrenamiento", "inicio": "2027-01-12 18:00", "fin": "2027-01-12 19:30"]),
    ] as [(ContextPack.Kind, [String: String])]).map { SentData.line($0.0, $0.1, now: now, calendar: F.calendar) }, raw: "<datos>\n{\"id\":\"T1\",\"plazo\":\"2027-01-13 23:59\",\"tipo\":\"tarea\",\"título\":\"Problemas del tema 7\"}\n</datos>")

    private static let shortReply = AIReply(text: "Empieza por Cálculo. El tema 7 se entrega hoy y te da tiempo antes de Física.", sent: sent, costUSD: 0.0041)
    private static let longReply = AIReply(text: "Lo primero es el tema 7 de Cálculo, que se entrega hoy a las 23:59 y todavía no figura como entregado en Classroom, así que yo lo cerraría antes de Física. Después queda el informe de laboratorio, para mañana, y el ensayo de Historia tiene hasta el sábado: con dos ratos de hora y media el jueves y el viernes llegas sin apuros, siempre que la tutoría con García no se alargue.", sent: sent, costUSD: 0.012)
    private static let proposing = AIReply(text: "Te propongo un rato para el informe.", proposals: [
        .calendarBlock(title: "Informe de laboratorio", start: at(10, day: 2), end: at(11, 30, day: 2), forID: "b"),
        .draftReply(mailID: "m", text: "Hola, García: me viene mejor a las 17:30."),
        .markDone(.task, id: "a"),
    ], sent: sent, costUSD: 0.006)

    static func all() -> [(name: String, view: AnyView)] {
        var cases: [(String, AnyView)] = []
        let main: [(String, CGFloat, CGFloat)] = [("pequena", 420, 600), ("mediana", 760, 600), ("grande", 1240, 780)]
        let low: [(String, CGFloat, CGFloat)] = [("minima", 400, 520), ("baja", 760, 520), ("ancha-baja", 1240, 650)]

        func add(_ state: String, _ setup: Setup, sizes: [(String, CGFloat, CGFloat)] = main) {
            for (size, width, height) in sizes {
                for dark in [true, false] {
                    let window = model(setup)
                    let view = StageView(model: window)
                        .frame(width: width, height: height)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .environment(\.isRendering, true)
                        .environment(\.previewProgress, setup.progress)
                        .renderAppearance(dark: dark)
                    cases.append(("asistente-\(size)-\(dark ? "color" : "claro")-\(state)", AnyView(view)))
                }
            }
        }

        add("pregunta", Setup(), sizes: main + low)
        add("pregunta-curso-largo", Setup(course: Course(id: algebra.id, name: "Formación: Huertos, Abonos, Semillas y Riego", totalLessons: 32,
                                                          doneLessons: 14, suggestedDate: algebra.suggestedDate)), sizes: main + low)
        add("pregunta-con-ia", Setup(provider: .claude))
        add("pregunta-vacia", Setup(snapshot: snapshot(mails: [], assignments: false)))
        add("ahora", Setup { $0.show(.now) }, sizes: main + low)
        add("choque", Setup { a in if let s = a.window.suggestions.first(where: { if case .clash = $0.kind { true } else { false } }) { a.show(s.kind) } })
        add("plan", Setup { $0.show(.plan) }, sizes: main + low)
        add("curso", Setup { $0.show(.course(algebra.id)) }, sizes: main + low)
        add("ia", Setup { $0.ask("¿Me da tiempo a ir al gimnasio?") }, sizes: main + low)
        add("clave", Setup { $0.ask("¿Me da tiempo?"); $0.choose(.claude) }, sizes: main + low)
        add("clave-mala", Setup { $0.ask("¿Me da tiempo?"); $0.choose(.minimax); $0.preview(keyProblem: "Esa clave no es válida. No se ha guardado.") })
        add("mi-ia", Setup(provider: .claude) { $0.step = .myAI })
        add("piensa", Setup(provider: .claude) { $0.preview(.thinking, asked: "¿Me da tiempo a ir al gimnasio antes de la entrega?") })
        add("respuesta", Setup(provider: .claude) { $0.preview(.answer, reply: shortReply) }, sizes: main + low)
        add("respuesta-larga", Setup(provider: .claude) { $0.preview(.answer, reply: longReply) }, sizes: main + low)
        add("propuestas", Setup(provider: .claude) { $0.preview(.answer, reply: proposing) }, sizes: main + low)
        add("enviado-a-ia", Setup(provider: .claude) { $0.preview(.sent, reply: shortReply) }, sizes: main + low)
        add("tal-cual", Setup(provider: .claude) { $0.preview(.sent, reply: shortReply); $0.showsRaw = true })
        add("sin-conexion", Setup(provider: .claude) { $0.preview(.failure(.offline)) })
        add("sin-saldo", Setup(provider: .claude) { $0.preview(.failure(.noCredit)) })
        add("tope", Setup(provider: .claude) { $0.preview(.failure(.capReached(5))) })

        let reply = AssistantMode.reply(mailID: "m", at: nil)
        add("carta", Setup(mode: reply), sizes: main + low)
        add("carta-borrador", Setup(mode: reply, provider: .claude), sizes: main + low)
        add("carta-ia", Setup(mode: reply, provider: .claude) { a in a.preview(aiText: "Hola, García: el jueves a las 17:30 me viene perfecto.", for: "m") })
        add("carta-su-correo", Setup(mode: reply) { $0.showsTheirMail = true })
        var other = mail
        other.subject = "Apuntes de la práctica de laboratorio y reparto de las partes del informe final"
        other.fromName = "María de los Ángeles Fernández-Villaverde"
        other.snippet = "Hola, te paso los apuntes. Cuando puedas dime qué parte del informe quieres hacer y si te encargas de las gráficas, que yo ya he empezado con la introducción y el montaje."
        add("carta-a-mano", Setup(mode: reply, snapshot: snapshot(mails: [other])), sizes: main + low)
        add("carta-larga", Setup(mode: reply) { a in
            if let draft = a.window.draft(for: "m") {
                a.write("Hola, García:\n\nEl jueves a las 16:00 tengo grupo de estudio y acabo a las 17:30. ¿Te viene bien a esa hora?\n\nSi no, puedo el viernes por la mañana, antes de clase, o el lunes a cualquier hora a partir de las doce.\n\nGracias.", in: draft)
            }
        })
        add("carta-redactando", Setup(mode: reply, provider: .claude) { $0.previewDrafting() })
        add("carta-lo-mio", Setup(mode: reply, provider: .claude) { a in
            if let d = a.window.draft(for: "m") { a.write("Hola, García: mejor el viernes.", in: d); a.choose(d.options[1], in: d) }
        }, sizes: main + low)
        add("correo-ido", Setup(mode: .reply(mailID: "x", at: nil)))
        add("enviando", Setup(mode: reply, sending: .holding(mailID: "m"), progress: 0.55) { $0.preview(secondsLeft: 3) }, sizes: main + low)
        add("saliendo", Setup(mode: reply, sending: .sending(mailID: "m"), progress: 1))
        add("enviado", Setup(mode: reply, sending: .sent(mailID: "m")) { $0.preview(sentDetail: "Le has propuesto a García el jueves a las 17:30.", at: at(17, 30, day: 2)) }, sizes: main + low)
        add("fallo", Setup(mode: reply, sending: .failed(mailID: "m", reason: "")), sizes: main + low)
        add("fallo-con-motivo", Setup(mode: reply, sending: .failed(mailID: "m", reason: "No hay conexión. No ha salido nada.")), sizes: main + low)
        add("no-se-sabe", Setup(mode: reply, sending: .unsure(mailID: "m")), sizes: main + low)
        add("sin-permiso", Setup(mode: reply, sending: .needsPermission(mailID: "m")), sizes: main + low)

        add("saludo-dormido", Setup(mode: .greeting(.sameDay)) { $0.window.persona.fallAsleep(over: 0) })
        add("saludo", Setup(mode: .greeting(.sameDay)) { $0.isAwake = true }, sizes: main + low)
        add("saludo-novedades", Setup(mode: .greeting(.newDay(hour: 9)), userName: "Alex") { a in
            a.windowOpened(lastSeen: at(8))
            a.preview(memory: GreetingNews.Memory(tasks: ["a"], invitations: []))
            a.isAwake = true
        }, sizes: main + low)
        var long = snapshot(mails: [other])
        long.assignments[0].title = "Problemas resueltos del tema 7: integrales impropias y series numéricas"
        long.assignments[0].courseName = "Ampliación de cálculo diferencial e integral"
        long.events[0] = F.event("f", "Seminario de introducción a la mecánica de los medios continuos", at(15, 30), at(17), "Aula 12")
        add("ahora-largo", Setup(snapshot: long) { $0.show(.now) }, sizes: main + low)
        add("pregunta-larga", Setup(snapshot: long), sizes: main + low)
        add("ejemplo", Setup(status: StatusPill(text: "Ejemplo", actionTitle: "Quitar", action: .leaveSample)), sizes: main + low)
        // MiniMax: primero la web, luego la clave.
        add("minimax-web", Setup { $0.ask("¿Me da tiempo?"); $0.choose(.minimax) }, sizes: main + low)
        for (name, server) in [("io", MiniMaxServer.international), ("china", .china)] {
            add("minimax-clave-\(name)", Setup { $0.ask("¿Me da tiempo?"); $0.choose(.minimax); $0.choose(server) }, sizes: main + low)
        }
        add("minimax-no-reconoce", Setup { a in
            a.ask("¿Me da tiempo?"); a.choose(.minimax); a.choose(MiniMaxServer.international)
            a.settings.draft = "clave-inventada-0000"
            a.settings.previewRejected(.international)
        }, sizes: main + low)
        add("minimax-guardada-no-vale", Setup(provider: .minimax) { $0.preview(.failure(.keyNotRecognized(.international))) }, sizes: main + low)
        add("minimax-sin-saldo", Setup(provider: .minimax) { $0.preview(.failure(.noBalance)) }, sizes: main + low)
        add("minimax-cuota", Setup(provider: .minimax) { $0.preview(.failure(.planQuota)) }, sizes: main + low)
        add("mirando-llavero", Setup { $0.preview(.reading) }, sizes: main + low)

        // La respuesta va a otra dirección, o ya se había contestado.
        var detour = mail
        detour.replyTo = ["respuestas@secretaria-docente.example.edu"]
        let elsewhere = snapshot(mails: [detour])
        let pressSend: @MainActor (AssistantModel) -> Void = { a in if let d = a.window.draft(for: "m") { a.send(d) } }
        add("carta-desvio", Setup(mode: reply, snapshot: elsewhere), sizes: main + low)
        add("carta-desvio-aviso", Setup(mode: reply, snapshot: elsewhere, prepare: pressSend), sizes: main + low)
        var detourPlain = detour
        detourPlain.snippet = other.snippet
        detourPlain.subject = other.subject
        add("carta-desvio-a-mano", Setup(mode: reply, snapshot: snapshot(mails: [detourPlain]), prepare: { a in
            if let d = a.window.draft(for: "m") { a.write("Hola, García: me encargo de las gráficas.", in: d); a.send(d) }
        }), sizes: main + low)
        var mine = mail
        mine.id = "mio"
        mine.isLastFromMe = true
        mine.date = at(12)
        add("carta-contestado-aviso", Setup(mode: reply, snapshot: snapshot(mails: [mail, mine]), prepare: pressSend), sizes: main + low)
        add("enviando-desvio", Setup(mode: reply, snapshot: elsewhere, sending: .holding(mailID: "m"), progress: 0.55) { $0.preview(secondsLeft: 3) }, sizes: main + low)

        add("aviso", Setup(mode: reply, status: StatusPill(text: "No he podido leer Classroom ni Gmail.", actionTitle: "Reintentar", action: .retry)))
        return cases
    }
}
