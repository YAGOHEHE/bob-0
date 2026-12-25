import AppKit
import NimbusCore
import SwiftUI

/// Hoy en vertical con los datos de cada foto de `vertical/final/png`, para ponerlos lado a lado: `--render … alto-hoy-`.
@MainActor enum TallTodayRenderCases {
    typealias F = RenderFixtures
    typealias R = TallRenderCases

    static func at(_ hour: Int, _ minute: Int, day: Int = 14) -> Date {
        F.calendar.date(from: DateComponents(year: 2026, month: 1, day: day, hour: hour, minute: minute))!
    }

    static func next(_ clock: String = "15:30", _ title: String = "Física", start: Date? = nil, when: String = "En 2 h 25 min", place: String = "Aula 12",
                     note: String = "Llueve al salir.", clash: String? = nil) -> NextCard {
        let start = start ?? at(15, 30)
        return NextCard(id: "next", clock: clock, title: title, lines: [[place, when.lowercasedFirst].filter { !$0.isEmpty }.joined(separator: ", "), note].filter { !$0.isEmpty },
                 tone: .yellow, start: start, end: start.addingTimeInterval(5400), countdown: when, place: place, note: note, clashLine: clash)
    }

    static func task(_ second: String = "Cabe antes de Física.", title: String = "Problemas del tema 7", running: Bool = false) -> TaskCard {
        TaskCard(id: "task", title: title, tone: .orange, lines: ["Para hoy a las 23:59.", second].filter { !$0.isEmpty }, minutes: 90, isRunning: running,
                 endsAt: running ? at(14, 35) : nil, startSeconds: 5400)
    }

    static func waiting(_ day: String = "el jueves", id: String = "mail:1") -> WaitingCard {
        WaitingCard(id: id, title: "¿Tutoría con García \(day) a las 16:00?", detail: "Choca con Grupo de estudio.", actionTitle: "Responder", action: .reply(mailID: "1"))
    }

    static let invitation = WaitingCard(id: "event:1", title: "Invitación: Reunión del grupo de prácticas", detail: "Mañana a las 16:00, sin responder. Choca con Grupo de estudio.",
                                        actionTitle: "Responder", action: .open(URL(string: "https://example.com")!))
    static let unsent = WaitingCard(id: "send:1", title: "No se ha enviado la respuesta a García",
                                    detail: "Ese correo pide la respuesta en otra dirección. Contesta desde Gmail. El texto está guardado.", actionTitle: "Reintentar", action: .retrySend, canDismiss: true)
    static let later = LaterCard(count: 1, clock: "18:00", title: "Entrenamiento", short: "Entreno", tone: .mint, until: "20:00", head: "18:00", foot: "Entrenamiento")
    static let history = TomorrowCard(id: "t", clock: "11:00", title: "Historia", place: "Aula 7", label: "Mañana, aula 7", tone: .mint, start: at(11, 0, day: 15))

    static func model(_ board: TodayBoard, now: Date? = nil, status: StatusPill? = nil, toast: Toast? = nil) -> WindowModel {
        let now = now ?? at(13, 5)
        return WindowModel(testing: R.model(now: now).app, now: now, today: board, status: status, toast: toast)
    }

    static func cases() -> [(name: String, board: TodayBoard, now: Date)] {
        let normal = TodayBoard(next: next(), task: task(), waiting: waiting(), later: later)
        let running = TodayBoard(next: next(when: "En 1 h 50 min"), task: task(running: true), waiting: waiting(), later: later)
        let full = LaterCard(count: 4, clock: "16:00", title: "Álgebra lineal", short: "Álgebra", tone: .mint, until: "20:00", head: "4 más", foot: "y dos choques", behind: [.mint, .yellow])
        return [
            ("alto-hoy-01", normal, at(13, 5)),
            ("alto-hoy-02", TodayBoard(next: next(when: "En 20 min"), task: task("Lleva 1 h 30 min."), waiting: waiting(), later: later), at(15, 10)),
            ("alto-hoy-03", TodayBoard(next: next(clash: "Choca con Álgebra lineal."), task: task(), waiting: waiting(), later: full,
                                       allWaiting: [waiting(), waiting(id: "mail:2"), waiting(id: "mail:3")]), at(13, 5)),
            ("alto-hoy-04", TodayBoard(next: next(), empty: "No queda nada pendiente.", tomorrow: history), at(13, 5)),
            ("alto-hoy-04b", TodayBoard(next: next(), task: task()), at(13, 5)),
            ("alto-hoy-05", TodayBoard(next: next("11:00", "Historia", start: at(11, 0, day: 15), when: "Mañana", place: "Aula 7", note: ""),
                                       task: task("Lleva 1 h 30 min."), waiting: waiting("mañana")), at(21, 30)),
            ("alto-hoy-06", running, at(13, 40)),
            ("alto-hoy-largos", TodayBoard(next: next("15:30", "Cálculo en varias variables"),
                                           task: task("Cabe antes de Cálculo.", title: "Informe de laboratorio de óptica"), waiting: waiting(),
                                           later: LaterCard(count: 1, clock: "18:00", title: "Presentación de Historia", short: "Presentación", tone: .mint, until: "20:00",
                                                            head: "18:00", foot: "Presentación de Historia")), at(13, 5)),
            ("alto-hoy-sin-hora", TodayBoard(task: task(""), waiting: waiting()), at(13, 5)),
            ("alto-hoy-noche-sin-nada", TodayBoard(next: next("11:00", "Historia", start: at(11, 0, day: 15), when: "Mañana", place: "Aula 7", note: ""),
                                                   empty: "No queda nada pendiente."), at(21, 30)),
            ("alto-hoy-solo-espera", TodayBoard(next: next(), waiting: waiting(), later: later), at(13, 5)),
            ("alto-hoy-ahora", TodayBoard(next: NextCard(id: "next", clock: "17:00", title: "Física", lines: ["Aula 12, acaba en 40 min"], isNow: true, tone: .yellow,
                                                         start: at(15, 30), end: at(17, 0), countdown: "Acaba en 40 min", place: "Aula 12"),
                                          task: task(), waiting: waiting(), later: later), at(16, 20)),
            ("alto-hoy-due-marcha", TodayBoard(next: next(when: "En 20 min"), task: task(running: true), waiting: waiting(), later: later), at(15, 10)),
            ("alto-hoy-due-solo", TodayBoard(next: next(when: "En 20 min"), empty: "No queda nada pendiente.", later: later), at(15, 10)),
            ("alto-hoy-due-tarea", TodayBoard(next: next(when: "En 20 min"), task: task(), later: later), at(15, 10)),
            ("alto-hoy-due-espera", TodayBoard(next: next(when: "En 20 min"), waiting: waiting(), later: later), at(15, 10)),
            // Lo que espera, con el detalle largo: una invitación que choca y una respuesta que no ha salido.
            ("alto-hoy-invitacion", TodayBoard(next: next(), task: task(), waiting: invitation, later: later), at(13, 5)),
            ("alto-hoy-no-enviada", TodayBoard(next: next(), task: task(running: false), waiting: unsent, later: later), at(13, 5)),
            ("alto-hoy-solo-no-enviada", TodayBoard(next: next(), waiting: unsent, later: later), at(13, 5)),
            ("alto-hoy-due-no-enviada", TodayBoard(next: next(when: "En 20 min"), task: task(), waiting: unsent, later: later), at(15, 10)),
            ("alto-hoy-marcha-larga", TodayBoard(next: next("15:30", "Introducción al procesamiento de señales", when: "En 1 h 50 min"), task: task(title: "Informe de laboratorio de óptica geométrica y ondulatoria", running: true),
                                                 waiting: waiting(), later: later), at(13, 40)),
            ("alto-hoy-vacio", TodayBoard(empty: "No he podido leer Classroom ni Gmail, así que no sé si queda algo."), at(13, 5)),
        ]
    }

    static let wideSize = CGSize(width: 1194, height: 834)
    static let mini = CGSize(width: 744, height: 1133)
    static let big = CGSize(width: 1024, height: 1366)

    static func all() -> [(name: String, view: AnyView)] {
        var out: [(String, AnyView)] = []
        for c in cases() {
            out.append((c.name, R.stage(model(c.board, now: c.now))))
            out.append((c.name + "-claro", R.stage(model(c.board, now: c.now), dark: false)))
        }
        let normal = cases()[0].board
        for (suffix, size) in [("mini", mini), ("13", big)] {
            for c in cases() where ["alto-hoy-01", "alto-hoy-02", "alto-hoy-06", "alto-hoy-largos"].contains(c.name) {
                out.append(("\(c.name)-\(suffix)", R.stage(model(c.board, now: c.now), size: size)))
            }
        }
        for c in cases() where !["alto-hoy-03", "alto-hoy-04b", "alto-hoy-ahora"].contains(c.name) {
            out.append((c.name.replacingOccurrences(of: "alto-", with: "apaisado-"), R.stage(model(c.board, now: c.now), size: wideSize)))
        }
        for (suffix, size) in [("mini", CGSize(width: mini.height, height: mini.width)), ("13", CGSize(width: big.height, height: big.width))] {
            for c in cases() where ["alto-hoy-01", "alto-hoy-02", "alto-hoy-05", "alto-hoy-06", "alto-hoy-largos"].contains(c.name) {
                out.append((c.name.replacingOccurrences(of: "alto-", with: "apaisado-") + "-\(suffix)", R.stage(model(c.board, now: c.now), size: size)))
            }
        }
        // La pantalla partida: un tercio, la mitad y dos tercios, apaisado y en vertical.
        for c in cases() {
            out.append((c.name.replacingOccurrences(of: "alto-", with: "partida-"), R.stage(model(c.board, now: c.now), size: CGSize(width: 375, height: 834))))
        }
        for (suffix, size) in [("claro", CGSize(width: 375, height: 834)), ("tercio-alta", CGSize(width: 320, height: 1210)), ("dos-tercios-alta", CGSize(width: 507, height: 1210)),
                               ("mitad", CGSize(width: 597, height: 834)), ("dos-tercios", CGSize(width: 807, height: 834)), ("mini", CGSize(width: 375, height: 744)),
                               ("13", CGSize(width: 440, height: 1032))] {
            for c in cases() where ["alto-hoy-01", "alto-hoy-06", "alto-hoy-04"].contains(c.name) {
                out.append((c.name.replacingOccurrences(of: "alto-", with: "partida-") + "-\(suffix)", R.stage(model(c.board, now: c.now), size: size, dark: suffix != "claro")))
            }
        }
        out.append(("alto-hoy-01-estado", R.stage(model(normal, status: StatusPill(text: "Ejemplo", actionTitle: "Quitar", action: .leaveSample),
                                                       toast: Toast(text: "Vuelve dentro de 3 horas.", undo: {})))))
        return out
    }

    /// Preguntar en reposo (07), con cuatro, tres y textos largos.
    static func asking() -> [(name: String, view: AnyView)] {
        func window(_ suggestions: [Suggestion]) -> WindowModel {
            let window = WindowModel(testing: model(TodayBoard()).app, now: at(13, 5), today: TodayBoard(), suggestions: suggestions)
            window.askResting()
            return window
        }
        let four = [Suggestion(kind: .now, text: "¿Qué hago ahora?", tone: .orange),
                    Suggestion(kind: .course(UUID()), text: "¿Cuánto me falta de Álgebra lineal?", tone: .cream),
                    Suggestion(kind: .clash(day: at(12, 0, day: 15)), text: "¿Qué hago con lo del jueves?", tone: .pink),
                    Suggestion(kind: .plan, text: "Planifícame la semana", tone: .veil)]
        var long = four
        long[1].text = "¿Cuánto me falta de Introducción al procesamiento de señales?"
        let three = [four[0], four[2], four[3]]
        // Apaisado con el teclado fuera (26): lo libre son 406 de alto.
        let typing = AnyView(R.stage(window(four), size: CGSize(width: 1194, height: 406)).environment(\.renderFullSize, wideSize))
        // En vertical (06): 336 de teclado.
        func tall(_ suggestions: [Suggestion], _ full: CGSize = R.vertical, keyboard: CGFloat = 336, dark: Bool = true) -> AnyView {
            AnyView(R.stage(window(suggestions), size: CGSize(width: full.width, height: full.height - keyboard), dark: dark).environment(\.renderFullSize, full))
        }
        return [("alto-preguntar-06", tall(four)), ("alto-preguntar-06-claro", tall(four, dark: false)), ("alto-preguntar-06-tres", tall(three)),
                ("alto-preguntar-06-largas", tall(long)), ("alto-preguntar-06-mini", tall(four, mini, keyboard: 328)), ("alto-preguntar-06-13", tall(four, big, keyboard: 402)),
                ("apaisado-preguntar-teclado", typing), ("alto-preguntar-07", AnyView(R.stage(window(four)))), ("alto-preguntar-07-claro", AnyView(R.stage(window(four), dark: false))),
                ("alto-preguntar-07-tres", AnyView(R.stage(window(three)))), ("alto-preguntar-07-largas", AnyView(R.stage(window(long)))),
                ("alto-preguntar-07-mini", AnyView(R.stage(window(four), size: mini))), ("alto-preguntar-07-13", AnyView(R.stage(window(four), size: big)))]
    }

    /// Lo demás del asistente con el teclado apaisado: 406 de alto, a ventana entera y partida.
    static func typing() -> [(name: String, view: AnyView)] {
        typealias A = AssistantRenderCases
        let reply = AssistantMode.reply(mailID: "m", at: nil)
        let reply2 = AIReply(text: "Empieza por Cálculo. El tema 7 se entrega hoy y te da tiempo antes de Física.", sent: SentData(summary: "", lines: [], raw: ""), costUSD: 0)
        let proposing = AIReply(text: "El jueves, tras Historia. Tienes libre hasta las 16:00, y el informe se entrega ese mismo día.", proposals: [
            .calendarBlock(title: "Informe de laboratorio", start: A.now.addingTimeInterval(48 * 3600), end: A.now.addingTimeInterval(49.5 * 3600), forID: "b"),
        ], sent: SentData(summary: "", lines: [], raw: ""), costUSD: 0)
        var three = proposing
        three.proposals += [.draftReply(mailID: "m", text: "Hola, García: me viene mejor a las 17:30."), .markDone(.task, id: "a")]
        let states: [(String, A.Setup)] = [
            ("pregunta", A.Setup()), ("carta", A.Setup(mode: reply)), ("carta-su-correo", A.Setup(mode: reply) { $0.showsTheirMail = true }),
            ("carta-fallo", A.Setup(mode: reply, sending: .failed(mailID: "m", reason: "No hay conexión. No ha salido nada."))),
            ("ahora", A.Setup { $0.show(.now) }), ("curso", A.Setup { $0.show(.course(A.algebra.id)) }),
            ("respuesta", A.Setup(provider: .claude) { $0.preview(.answer, reply: reply2) }),
            ("clave", A.Setup { $0.ask("¿Me da tiempo?"); $0.choose(.claude) }),
            ("propuesta", A.Setup(provider: .claude) { $0.preview(.answer, reply: proposing) }), ("propuestas", A.Setup(provider: .claude) { $0.preview(.answer, reply: three) }),
        ]
        let sizes = [("", CGSize(width: 1194, height: 406)), ("-dos-tercios", CGSize(width: 790, height: 406)), ("-media", CGSize(width: 590, height: 406)), ("-tercio", CGSize(width: 375, height: 406))]
        // En vertical y sin teclado: la 25 y la carta.
        let more: [(String, A.Setup)] = [
            ("respuesta-tres", A.Setup(provider: .claude) { $0.preview(.answer, reply: three) }), ("respuesta-curso", A.Setup { $0.show(.course(A.algebra.id)) }),
            ("respuesta-ia", A.Setup { $0.ask("¿Me da tiempo a ir al gimnasio?") }), ("respuesta-clave", A.Setup { $0.ask("¿Me da tiempo?"); $0.choose(.claude) }),
            ("respuesta-piensa", A.Setup(provider: .claude) { $0.preview(.thinking, asked: "¿Me da tiempo a ir al gimnasio antes de la entrega?") }),
            ("respuesta-enviando", A.Setup(mode: reply, sending: .holding(mailID: "m"), progress: 0.55) { $0.preview(secondsLeft: 3) }),
            ("respuesta-enviado", A.Setup(mode: reply, sending: .sent(mailID: "m")) { $0.preview(sentDetail: "Le has propuesto a García el jueves a las 17:30.", at: A.now) }),
            ("respuesta-fallo", A.Setup(mode: reply, sending: .failed(mailID: "m", reason: "No hay conexión. No ha salido nada."))),
            ("respuesta-carta-ia", A.Setup(mode: reply, provider: .claude) { a in a.preview(aiText: "Hola, García: el jueves a las 17:30 me viene perfecto.", for: "m") }),
            ("respuesta-saludo", A.Setup(mode: .greeting(.sameDay)) { $0.isAwake = true }),
        ]
        // Con el teclado, a 858.
        func short(_ setup: A.Setup) -> AnyView {
            AnyView(R.stage(A.model(setup), size: CGSize(width: 834, height: 858)).environment(\.renderFullSize, R.vertical))
        }
        let tall: [(String, A.Setup)] = more + [("respuesta-25", A.Setup(provider: .claude) { $0.preview(.answer, reply: proposing) }), ("respuesta-carta", A.Setup(mode: reply)),
                                         ("respuesta-ahora", A.Setup { $0.show(.now) })]
        return tall.map { ("alto-" + $0.0, R.stage(A.model($0.1))) } + tall.map { ("teclado-alto-" + $0.0, short($0.1)) } + states.flatMap { name, setup in
            sizes.map { ("teclado-\(name)\($0.0)", AnyView(R.stage(A.model(setup), size: $0.1).environment(\.renderFullSize, wideSize))) }
        }
    }

    /// El dibujo 08: la app caduca en dos días.
    static func expiring() -> [(name: String, view: AnyView)] {
        let board = TodayBoard(next: next(), task: task(""), waiting: waiting(), later: later)
        let expiry = NimbusCore.Expiry(at(13, 5, day: 16))
        func view(_ size: CGSize = R.vertical, dark: Bool = true) -> AnyView {
            AnyView(R.stage(model(board), size: size, dark: dark).environment(\.padExpiry, expiry))
        }
        return [("alto-hoy-caduca", view()), ("alto-hoy-caduca-claro", view(dark: false)), ("alto-hoy-caduca-mini", view(mini)),
                ("partida-hoy-caduca", view(CGSize(width: 375, height: 834))), ("partida-hoy-caduca-claro", view(CGSize(width: 375, height: 834), dark: false)),
                ("partida-hoy-caduca-tercio-alta", view(CGSize(width: 320, height: 1210))),
                ("apaisado-hoy-caduca", view(wideSize)), ("apaisado-hoy-caduca-claro", view(wideSize, dark: false))]
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
