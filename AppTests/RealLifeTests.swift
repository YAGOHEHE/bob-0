import AppKit
import NimbusCore
import NimbusGoogle
import NimbusWeather
import SwiftUI
import Testing

private typealias G = FakeGoogle

private func calendar(_ zone: String) -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: zone)!
    c.locale = Locale(identifier: "es_ES")
    return c
}
private let madrid = calendar("Europe/Madrid")

/// «2026-12-23 13:05», en Madrid.
private func at(_ s: String, _ cal: Calendar = madrid) -> Date {
    let n = s.split { !$0.isNumber }.map { Int($0)! }
    return cal.date(from: DateComponents(year: n[0], month: n[1], day: n[2], hour: n[3], minute: n[4]))!
}

/// La app entera sobre el servidor de mentira y una carpeta temporal.
@MainActor private final class Life {
    let google = FakeGoogle()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bob-vida-\(UUID().uuidString)")
    var now: Date
    var cal = madrid
    var shown: [Notice] = []
    var opened: [URL] = []
    var needsSetup = 0
    var store: FileStore { FileStore(directory: folder) }
    private(set) var app: AppModel!
    private(set) var window: WindowModel!

    init(_ now: String) { self.now = at(now) }

    func environment() -> AppEnvironment {
        var env = AppEnvironment(auth: google, reader: google.reader)
        env.store = store
        env.workStore = store
        env.widgetStore = FileStore(directory: folder.appendingPathComponent("grupo"))
        env.now = { [weak self] in self?.now ?? .distantPast }
        env.calendar = { [weak self] in self?.cal ?? madrid }
        env.showNotice = { [weak self] notice, _ in self?.shown.append(notice); return .expired }
        env.openURL = { [weak self] in self?.opened.append($0) }
        env.weatherReader = google.weatherReader
        env.weatherStore = WeatherStore(directory: folder, reader: google.weatherReader)
        return env
    }
    /// Abre la app: lo que hace `AppDelegate`, sin ventanas.
    func open() {
        app = AppModel(environment: environment())
        window = WindowModel(app: app)
        app.onNeedsSetup = { [weak self] in self?.needsSetup += 1 }
    }
    func start() async {
        if app == nil { open() }
        await app.startAndWait()
        await settle()
    }
    func settle() async {
        await app.noticeTask?.value
        for _ in 0..<5 { await Task.yield() }
        window.setInSight(true)
        window.setInSight(false)
    }
    func go(to time: String) async {
        now = at(time, cal)
        await app.tick()
        await settle()
    }
    var pill: String { window.status?.text ?? "" }

    /// Todo lo que se lee en la ventana, para buscar frases rotas.
    var everything: [String] {
        let t = window.today, w = window.week
        var all: [String?] = [t.next?.title, t.task?.title, t.waiting?.title, t.waiting?.detail, t.empty, w.line, window.status?.text]
        all += (t.next?.lines ?? []) + (t.task?.lines ?? [])
        all += w.days.flatMap { d in d.items.flatMap { [$0.phrase, $0.short, $0.title] } + d.dues.flatMap { [$0.phrase, $0.short] } }
        all += window.courses.map(\.phrase) + window.suggestions.map(\.text)
        for s in window.suggestions { let a = window.answer(s.kind); all += [a.text, a.detail] + a.buttons.map(\.title) + a.stones.map(\.bottom) }
        all += shown.flatMap { [$0.title, $0.detail] }
        if let p = app.plan { all += [p.headline, p.detail] + p.attention.flatMap { [$0.title, $0.detail] } }
        return all.compactMap { $0 }
    }
    deinit { try? FileManager.default.removeItem(at: folder) }
}

/// Una cuenta de estudiante como las de verdad.
private func student(_ g: FakeGoogle, today: String = "2026-12-23") {
    func d(_ offset: Int, _ time: String) -> Date { madrid.date(byAdding: .day, value: offset, to: at("\(today) \(time)"))! }
    g.calendars = [
        ["id": "yo@example.com", "summary": "yo@example.com", "selected": true, "primary": true],
        ["id": "clases@group.calendar.google.com", "summary": "Clases 1.º B", "selected": true],
        ["id": "es.spain#holiday@group.v.calendar.google.com", "summary": "Festivos en España", "selected": true],
        ["id": "coursera@import.calendar.google.com", "summary": "Coursera", "description": "https://www.coursera.org/calendar", "selected": true],
        ["id": "viejo@group.calendar.google.com", "summary": "Viejo"],
    ]
    var mine: [G.JSON] = [
        G.event("solapa", "Tutoría con Ana", d(0, "10:00"), d(0, "11:00"), answer: "accepted"),
        G.event("meet", "Repaso en línea", d(0, "11:30"), d(0, "12:30"), answer: "needsAction", ["location": "https://meet.google.com/abc", "hangoutLink": "https://meet.google.com/abc"]),
        G.event("cancelada", "Reunión anulada", d(0, "12:00"), d(0, "13:00"), ["status": "cancelled"]),
        G.event("rechazada", "Fiesta que no", d(0, "12:30"), d(0, "13:30"), answer: "declined"),
        G.event("sintitulo", nil, d(0, "13:00"), d(0, "14:00")),
        G.event("bogota", "Llamada con Bogotá", d(0, "15:00"), d(0, "15:30"), zone: "America/Bogota"),
        G.event("cena", "Cena 🎄 con la clase", d(0, "23:00"), d(1, "01:30")),
        G.allDay("vacaciones", "Vacaciones de Navidad", "2026-12-23", "2027-01-08", ["transparency": "transparent"]),
        G.event("casa", "Casa", d(0, "00:00"), d(1, "00:00"), ["eventType": "workingLocation"]),
        ["id": "roto", "status": "cancelled"],
    ]
    // La misma invitación en el calendario del grupo.
    mine.append(G.event("examen", "Examen final", d(5, "09:00"), d(5, "11:00"), answer: "needsAction"))
    g.events["yo@example.com"] = mine
    var classes: [G.JSON] = [G.event("examen", "Examen final", d(5, "09:00"), d(5, "11:00"))]
    for n in -10...14 where (2...6).contains(madrid.component(.weekday, from: d(n, "12:00"))) {
        classes.append(G.event("calc_\(n)", "Cálculo I (Grupo B)", d(n, "09:00"), d(n, "10:30"), series: "calc", ["location": "Aula 204, Facultad de Ciencias, planta 2"]))
        classes.append(G.event("fis_\(n)", "Física", d(n, "16:00"), d(n, "17:30"), series: "fis"))
        classes.append(G.event("lab_\(n)", "Laboratorio", d(n, "17:00"), d(n, "19:00"), series: "lab"))
    }
    g.events["clases@group.calendar.google.com"] = classes
    g.events["es.spain#holiday@group.v.calendar.google.com"] = [G.allDay("nav", "Navidad", "2026-12-25", "2026-12-26", ["transparency": "transparent"]),
                                                                 G.allDay("ano", "Año Nuevo", "2027-01-01", "2027-01-02", ["transparency": "transparent"])]
    g.events["coursera@import.calendar.google.com"] = [G.event("cs1", "Week 3 Quiz due", d(0, "20:59"), d(0, "20:59"), zone: "UTC"),
                                                        G.event("cs2", "Programming Assignment 2 due", d(4, "08:59"), d(4, "09:59"), zone: "UTC")]

    g.courses = [["id": "101", "name": "Cálculo I (Grupo B)"], ["id": "202", "name": "Física"], ["id": "303", "name": "Historia del mundo contemporáneo"], ["id": "404", "name": "Sin tareas"]]
    var calc: [G.JSON] = [G.work("hoyya", "Cuestionario de la mañana", due: d(0, "08:00")), G.work("hoy", "Problemas del tema 7", due: d(0, "23:59")),
                          G.work("manana", "Entrega 3: integrales", due: d(1, "08:30")), G.work("vieja5", "Ejercicios atrasados", due: d(-5, "23:59")),
                          G.work("vieja1", "Ficha de derivadas", due: d(-1, "23:59"))]
    calc += (1...15).map { G.work("antigua\($0)", "Tarea antigua \($0)", due: d(-20 - $0 * 3, "23:59")) }
    var fis: [G.JSON] = [G.work("inf", "Informe de laboratorio", due: d(2, "23:59")), G.work("entregada", "Práctica 1", due: d(0, "20:00")), G.work("nota", "Práctica 0", due: d(1, "20:00")),
                         G.work("vacia", "  ", due: d(6, "12:00"))]
    fis += (1...8).map { G.work("mat\($0)", "Material del tema \($0)", due: nil) }
    let his: [G.JSON] = (1...8).map { G.work("h\($0)", "Comentario de texto \($0)", due: d(6 + $0, "23:59"), noTime: true) }
    g.work = ["101": calc, "202": fis, "303": his]
    func sub(_ id: String, _ state: String) -> G.JSON { ["id": "s\(id)", "courseWorkId": id, "state": state] }
    func subs(_ list: [G.JSON]) -> [G.JSON] {
        list.map { w in
            let id = w["id"] as! String
            return sub(id, id == "entregada" ? "TURNED_IN" : id == "nota" ? "RETURNED" : "CREATED")
        }
    }
    g.submissions = ["101": subs(calc), "202": subs(fis), "303": subs(his)]

    var threads: [G.JSON] = []
    func add(_ id: String, _ date: Date, from: String?, _ subject: String?, _ snippet: String = "", labels: [String] = ["INBOX", "UNREAD", "CATEGORY_PERSONAL"], headers: [String: String] = [:]) {
        threads.append(G.thread(id, [G.message("m-\(id)", from: from, subject: subject, snippet: snippet, at: date, labels: labels, headers: headers)]))
    }
    add("tutoria", d(0, "07:40"), from: "\"García López, Marta\" <marta@example.com>", "Tutoría", "¿Te viene bien el lunes a las 16:00 para la tutoría?")
    add("sinasunto", d(0, "07:30"), from: "=?UTF-8?B?546L5Lyf?= <wang@example.com>", nil, "你好，明天见")
    add("arabe", d(-1, "21:00"), from: "محمد علي <mo@example.com>", "مراجعة الرياضيات", "مرحبا")
    add("emoji", d(-1, "20:00"), from: "🎄 Lucía <lucia@example.com>", "🎉🎉 ¡Fiesta! 🎉🎉", "Vente &lt;3 &amp; trae algo")
    add("clase", d(-1, "19:00"), from: "\"Google Classroom\" <no-reply@classroom.google.com>", "Nueva tarea: Informe", labels: ["INBOX", "UNREAD", "CATEGORY_UPDATES", "IMPORTANT"])
    for n in 0..<45 {
        add("clase\(n)", d(-1, "18:30").addingTimeInterval(Double(-n) * 5400), from: "\"Google Classroom\" <no-reply@classroom.google.com>", "Nueva tarea \(n)", labels: ["INBOX", "UNREAD", "CATEGORY_UPDATES"])
    }
    add("banco", d(-1, "18:00"), from: "Avisos <notificaciones@banco.example>", "Recibo", labels: ["INBOX", "UNREAD", "CATEGORY_UPDATES", "IMPORTANT"])
    // Un hilo largo que acaba contigo, y otro que acaba en la otra persona.
    var long: [G.JSON] = []
    for n in 0..<60 {
        let isMine = n % 2 == 1, date = d(-3, "10:00").addingTimeInterval(Double(n) * 600)
        long.append(G.message("l\(n)", from: isMine ? "yo@example.com" : "Pablo <pablo@example.com>", subject: "Re: Trabajo en grupo", at: date,
                              to: isMine ? "pablo@example.com" : "yo@example.com", labels: isMine ? ["SENT"] : ["INBOX"]))
    }
    threads.append(G.thread("largo", long))
    for n in 0..<190 {
        add("boletin\(n)", d(0, "07:00").addingTimeInterval(Double(-n) * 3600), from: "Tienda \(n) <hola@tienda\(n).example>", "Rebajas \(n) 🔥 <b>50%</b>", labels: ["INBOX", "UNREAD", "CATEGORY_PROMOTIONS"],
            headers: ["List-Unsubscribe": "<https://tienda.example>"])
    }
    add("secretaria", d(-6, "09:00"), from: "Secretaría <secretaria@example.com>", "Falta un papel de tu matrícula", "Tráelo antes del viernes.")
    func date(_ t: G.JSON) -> Int {
        let messages = t["messages"] as! [G.JSON]
        return messages.map { Int($0["internalDate"] as! String)! }.max()!
    }
    g.threads = threads.sorted { date($0) > date($1) }
    g.weather = G.forecast(now: d(0, "12:00"), rain: 16...20)
}

/// Lo que delata una frase mal armada.
private func broken(_ s: String) -> Bool {
    s.contains("\n") || s.contains("  ") || s.contains("de el ") || s.contains("??") || s.contains("..") || s.contains(", .") || s.contains(" Sin título.") || s.contains("con Sin título")
        || s.contains("\u{200B}") || s.contains("\u{202E}") || s.contains("Https://") || s.range(of: #"a las 1:\d\d"#, options: .regularExpression) != nil
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct RealLifeTests {
    // MARK: Primer uso

    @Test func primerUsoDePrincipioAFin() async throws {
        let l = Life("2026-12-23 08:30")
        l.google.account = .notConnected
        await l.start()
        #expect(l.window.screen == .start && l.needsSetup == 1)
        student(l.google)
        l.google.delay = 0.02
        let connecting = Task { await l.app.connect() }
        while !l.app.isRefreshing { try await Task.sleep(for: .milliseconds(5)) }
        await Task.yield(); await Task.yield()
        // Leyendo por primera vez: lo dice, y no enseña un Hoy vacío.
        #expect(l.window.screen == .start && l.pill == "Leyendo. La primera vez tarda un poco.")
        await connecting.value
        await l.settle()
        #expect(l.window.screen == .today && l.pill.isEmpty && l.window.today.task != nil)
    }

    @Test func cuentaVacia() async {
        let l = Life("2026-12-23 08:30")
        await l.start()
        #expect(l.window.screen == .today && l.pill.isEmpty)
        #expect(l.window.today.empty == "No queda nada pendiente.")
        #expect(l.window.week.days.count == 7 && l.window.week.days.allSatisfy { $0.items.isEmpty && $0.isKnown })
        #expect(l.window.courses.isEmpty && !l.window.suggestions.isEmpty)
    }

    /// «No queda nada» solo si se ha leído todo; y si falta algo, la cápsula dice qué y qué hacer.
    @Test func unaFuenteQueFallaSeDice() async {
        func life(_ change: (FakeGoogle) -> Void) async -> Life {
            let l = Life("2026-12-23 08:30")
            change(l.google)
            await l.start()
            return l
        }
        var l = await life { $0.on("classroom.googleapis.com", G.disabled("Classroom")) }
        #expect(l.window.today.empty == "No he podido leer Classroom." && l.window.status?.action == .enableAPIs)
        l = await life { $0.scopes.remove(.gmail) }
        #expect(l.window.today.empty == "No he podido leer Gmail." && l.window.status?.action == .reconnect)
        l = await life { $0.on("googleapis.com", FakeGoogle.Reply(error: .notConnectedToInternet)) }
        #expect(l.window.today.empty == "No he podido leer Calendar, Classroom ni Gmail." && l.window.status?.action == .retry)
        #expect(l.window.screen == .today)
        // Vuelve la red: al minuto se lee.
        l.google.on("googleapis.com", nil)
        await l.go(to: "2026-12-23 08:31")
        #expect(l.window.today.empty == "No queda nada pendiente." && l.pill.isEmpty)
        // Ningún calendario marcado: todas las pantallas dicen lo mismo, y no que haya fallado.
        l = await life { $0.calendars = [["id": "yo@example.com", "summary": "yo", "primary": true]] }
        #expect(l.window.today.empty == SourceStatus.noCalendars && l.window.week.line == SourceStatus.noCalendars)
        #expect(l.window.answer(.plan).text == SourceStatus.noCalendars)
    }

    // MARK: Un día de verdad

    @Test func elDiaDeEstudiante() async throws {
        let l = Life("2026-12-23 08:30")
        student(l.google)
        await l.start()
        #expect(l.pill.isEmpty)
        let s = try #require(l.app.snapshot)
        #expect(s.assignments.count == 40)
        #expect(!s.events.contains { ["Reunión anulada", "Casa"].contains($0.title) })
        #expect(s.events.filter { $0.title == "Examen final" }.count == 1, "la misma cita en dos calendarios es una")
        #expect(l.window.week.days[2].items.contains { $0.title == "Fiesta que no" } == false)

        // Primero, lo que aún llega a tiempo: no el cuestionario que venció a las 8:00.
        #expect(l.window.today.task?.title == "Problemas del tema 7")
        #expect(l.window.today.next?.title == "Cálculo I (Grupo B)")
        #expect(l.window.today.waiting?.title == "¿Tutoría con Marta el lunes a las 16:00?")
        // A Bogotá se le llama a la hora de aquí.
        #expect(l.window.week.days[2].items.first { $0.title == "Llamada con Bogotá" }?.from == 15 * 60)

        // Al pie de hoy, lo que aún se puede entregar.
        #expect(l.window.week.days[2].dues.map(\.phrase) == ["Problemas del tema 7, para hoy a las 23:59.", "Cuestionario de la mañana, venció hoy a las 8:00."])

        // La bandeja llena de boletines no esconde el correo de hace seis días.
        let mails = l.app.plan!.attention.filter { $0.kind == .mail }.map(\.title)
        #expect(mails.contains("Secretaría"))
        #expect(!mails.contains { $0.contains("Classroom") || $0.contains("Avisos") || $0.contains("Tienda") || $0.contains("Pablo") })
        #expect(mails.contains("王伟") && mails.contains("محمد علي"))

        #expect(l.everything.filter(broken) == [])
        // Lo de Coursera se ve, pero ni choca ni ocupa.
        #expect(l.window.week.days[2].items.first { $0.title == "Week 3 Quiz due" }?.phrase == "Week 3 Quiz due, hoy a las 20:59.")
        // Un enlace no es un sitio.
        #expect(l.window.week.days[2].items.first { $0.title == "Repaso en línea" }?.phrase.hasSuffix(" En línea.") == true)
        await l.go(to: "2026-12-23 11:10")
        #expect(l.window.today.next?.lines == ["En línea, en 20 min"])
    }

    @Test func loQueLlegaATiempoVaAntesQueLoVencido() async {
        let l = Life("2026-12-23 08:30")
        student(l.google)
        await l.start()
        var seen: [String] = []
        while let task = l.window.today.task, seen.count < 8 { seen.append(task.title); l.window.finishTask(task.id) }
        #expect(seen.prefix(6) == ["Problemas del tema 7", "Entrega 3: integrales", "Cuestionario de la mañana", "Ficha de derivadas", "Ejercicios atrasados", "Informe de laboratorio"])
    }

    @Test func laEntregaQueYaSeLlamaEntrega() async {
        let l = Life("2026-12-24 07:00")
        student(l.google)
        await l.start()
        l.window.finishTask("101/manana")
        #expect(l.window.today.waiting?.title == "Entrega 3: integrales")
    }

    @Test(arguments: [String(repeating: "Matemáticas aplicadas ", count: 10), "", " \n ", "\u{200B}", "🎉🎉🎉", "👩‍🔬 Laboratorio", "مراجعة الرياضيات", "期末考试复习", "¿Vienes?", "\u{202E}abc", "Cálculo\n\tdiferencial"])
    func titulosRaros(_ title: String) async throws {
        let l = Life("2026-12-23 08:30")
        l.google.events["yo@example.com"] = [G.event("a", title, at("2026-12-23 12:00"), at("2026-12-23 13:00")),
                                             G.event("b", "Otra", at("2026-12-23 12:30"), at("2026-12-23 13:00"), answer: "needsAction")]
        l.google.courses = [["id": "1", "name": title]]
        l.google.work = ["1": [G.work("w", title, due: at("2026-12-23 23:59"))]]
        l.google.threads = [G.thread("t", [G.message("m", from: "\"\(title.replacingOccurrences(of: "?", with: ""))\" <x@example.com>", subject: title, snippet: "¿Te viene bien hoy a las 12:00?", at: at("2026-12-23 08:00"))])]
        await l.start()
        l.window.setMinutes(60, task: "1/w")
        #expect(l.everything.filter(broken) == [])
        let fits = try #require(l.window.today.task?.lines.last)
        #expect(fits.hasPrefix("Cabe antes de ") && fits.count < 90)
        #expect(l.window.today.waiting?.detail.hasPrefix("Choca con ") == true)
        #expect(l.window.today.next?.title.isEmpty == false)
        // Diez minutos antes, el aviso.
        await l.go(to: "2026-12-23 11:51")
        #expect(l.shown.contains { $0.kind == .leaveSoon && $0.detail.hasSuffix("empieza a las 12:00.") })
        #expect(l.shown.flatMap { [$0.title, $0.detail] }.filter { broken($0) || $0.isEmpty } == [])
    }

    // MARK: El tiempo que pasa

    @Test func deUnDiaAOtroYDeUnAnoAOtro() async throws {
        let l = Life("2026-12-23 08:30")
        student(l.google)
        await l.start()
        var all: [String] = []
        func today() -> Int? { l.window.week.days.first { $0.isToday }?.number }
        for (time, number) in [("2026-12-23 23:58", 23), ("2026-12-24 00:00", 24), ("2026-12-24 01:29", 24), ("2026-12-27 23:59", 27), ("2026-12-28 00:00", 28),
                               ("2026-12-31 23:59", 31), ("2027-01-01 00:00", 1), ("2027-01-01 12:00", 1)] {
            await l.go(to: time)
            #expect(today() == number, "\(time)")
            #expect(l.window.week.days.count == 7 && l.pill.isEmpty)
            all += l.everything
        }
        #expect(all.filter(broken) == [])
        // La semana a caballo de los dos años.
        #expect(l.window.week.days.map(\.number) == [28, 29, 30, 31, 1, 2, 3])
        #expect(l.window.week.days[4].items.first?.title == "Año Nuevo")
        await l.go(to: "2026-12-31 13:00")
        l.google.work["101"]!.append(G.work("enero", "Trabajo de enero", due: at("2027-01-01 00:30")))
        await l.go(to: "2026-12-31 13:30")
        #expect(l.window.today.task?.title == "Trabajo de enero" && l.window.today.task?.lines.first == "Para mañana a las 0:30.")
    }

    @Test func volverTrasDosSemanas() async {
        let l = Life("2026-12-23 08:30")
        student(l.google)
        await l.start()
        l.google.on("googleapis.com", FakeGoogle.Reply(error: .notConnectedToInternet))
        l.now = at("2027-01-06 09:00")
        await l.app.cameBack(woke: true)
        await l.settle()
        #expect(l.pill == "Sin conexión: no he podido leer Calendar, Classroom ni Gmail. Lo último es del 23 dic a las 8:30.")
        #expect(l.window.today.waiting == nil, "los correos de hace dos semanas ya no esperan")
        l.google.on("googleapis.com", nil)
        await l.go(to: "2027-01-06 09:01")
        #expect(l.pill.isEmpty)
    }

    @Test(arguments: [("2027-03-27", "2027-03-28"), ("2027-10-30", "2027-10-31")])
    func cambioDeHora(_ eve: String, _ day: String) async throws {
        let l = Life("\(eve) 20:00")
        l.google.events["yo@example.com"] = [G.event("noche", "Guardia", at("\(day) 01:00"), at("\(day) 05:00")), G.event("dia", "Partido", at("\(day) 10:00"), at("\(day) 11:00"))]
        l.google.courses = [["id": "1", "name": "Mates"]]
        l.google.work = ["1": [G.work("w", "Informe", due: at("\(day) 23:59"))]]
        await l.start()
        for time in ["\(eve) 20:00", "\(day) 00:30", "\(day) 09:00"] {
            await l.go(to: time)
            let sunday = try #require(l.window.week.days.last)
            #expect(sunday.items.map(\.from) == [60, 600] && sunday.items.map(\.to) == [300, 660], "\(time)")
            #expect(sunday.dues.count == 1)
        }
        #expect(l.window.today.next?.lines == ["En 1 h"] && l.window.today.task?.lines.first == "Para hoy a las 23:59.")
    }

    /// Viajar sin red: las horas son las de allí, y Navidad sigue siendo el 25 y solo el 25.
    @Test func otraZonaHoraria() async throws {
        let l = Life("2026-12-23 08:30")
        student(l.google)
        await l.start()
        l.google.on("googleapis.com", FakeGoogle.Reply(error: .notConnectedToInternet))
        l.cal = calendar("America/Mexico_City")
        l.now = at("2026-12-23 08:31")
        await l.app.tick()
        await l.settle()
        func christmas() -> [Int] { l.window.week.days.filter { $0.items.contains { $0.title == "Navidad" } }.map(\.number) }
        #expect(christmas() == [25])
        // Aún es la 1:31 allí. Vuelve la red, y al ir más al oeste se lee sin esperar los 5 min.
        l.google.on("googleapis.com", nil)
        await l.go(to: "2026-12-23 02:00")
        let before = l.google.requests.count
        l.cal = calendar("America/Tijuana")
        l.now = l.now.addingTimeInterval(60)
        await l.app.tick()
        await l.settle()
        #expect(l.google.requests.count > before && christmas() == [25])
        #expect(l.window.week.days[2].items.first { $0.title == "Física" }?.from == 7 * 60)
    }

    // MARK: Lo guardado por la versión anterior

    /// Escrito como lo escribe la 0.1 de antes de la ventana: sin aspecto, sin ciudades y sin `replyTo` ni zona.
    @Test func seAbreLoDeLaVersionAnterior() async throws {
        let l = Life("2026-12-23 08:30")
        try FileManager.default.createDirectory(at: l.folder, withIntermediateDirectories: true)
        func write(_ name: String, _ text: String) throws { try Data(text.utf8).write(to: l.folder.appendingPathComponent(name)) }
        func t(_ s: String) -> Double { at(s).timeIntervalSinceReferenceDate }
        let id = "7B0C1F6E-3C1B-4B53-9B0F-2C7D7C1B2A11"
        try write("settings.json", #"{"userName":"Alex","agentName":"Nimbus","greetsOnReturn":false,"greetingHours":6,"notchNotices":true,"quietFrom":1380,"quietTo":420,"launchAtLogin":false,"courses":[{"id":"\#(id)","name":"Álgebra lineal","totalLessons":32,"doneLessons":14,"minutesPerLesson":35,"isPaused":false}]}"#)
        try write("snapshot.json", """
        {"generatedAt":\(t("2026-12-23 08:20")),"isSample":false,
         "events":[{"id":"a","source":"calendar","title":"Física","start":\(t("2026-12-23 15:30")),"end":\(t("2026-12-23 17:00")),"isAllDay":false,"isBusy":true,"response":"accepted","calendarID":"c","calendarName":"Yo"}],
         "assignments":[{"id":"w","courseID":"1","courseName":"Cálculo","title":"Tema 7","due":\(t("2026-12-23 23:59")),"state":"pending"}],
         "mails":[{"id":"m","threadID":"t","fromName":"García","fromAddress":"g@example.com","subject":"Tutoría","snippet":"algo","date":\(t("2026-12-23 08:00")),"isUnread":true,"isDirect":true,"isBulk":false,"isLastFromMe":false,"isImportant":false}],
         "statuses":["calendar",{"state":{"ok":{}},"lastSuccess":\(t("2026-12-23 08:20"))},"classroom",{"state":{"ok":{}},"lastSuccess":\(t("2026-12-23 08:20"))},"gmail",{"state":{"ok":{}},"lastSuccess":\(t("2026-12-23 08:20"))}]}
        """)
        try write("notices.json", #"["mail:m:1"]"#)
        try write("last-seen.json", "\(t("2026-12-22 22:00"))")
        try write("ai.json", #"{"config":{"provider":"minimax"},"spend":{"month":"2026-12","usd":0.4,"questions":3}}"#)
        // Sin red: lo que se ve es lo guardado.
        l.google.on("googleapis.com", FakeGoogle.Reply(error: .notConnectedToInternet))
        l.open()
        #expect(l.store.loadSnapshot() != nil)
        await l.start()
        #expect(l.app.settings.userName == "Alex" && l.app.settings.characterName == "Bob-0" && l.app.settings.greetingHours == 6 && !l.app.settings.greetsOnReturn)
        #expect(l.window.courses.map(\.name) == ["Álgebra lineal"] && l.window.courses.first?.done == 14)
        #expect(l.window.today.next?.title == "Física" && l.window.today.task?.title == "Tema 7" && l.window.today.waiting?.title == "Tutoría")
        #expect(l.store.loadLastSeen() == at("2026-12-22 22:00") && l.store.loadShownNotices().contains("mail:m:1"))
    }

    @Test func unArchivoEstropeadoNoImpideAbrir() async throws {
        for bad in ["", "{roto", "[]", "null", "{\"plan\":3}", "\u{0}\u{0}\u{0}"] {
            let l = Life("2026-12-23 08:30")
            try FileManager.default.createDirectory(at: l.folder, withIntermediateDirectories: true)
            for name in ["settings", "snapshot", "work", "notices", "last-seen", "widget", "weather", "location", "ai"] {
                try Data(bad.utf8).write(to: l.folder.appendingPathComponent("\(name).json"))
            }
            student(l.google)
            await l.start()
            #expect(l.window.screen == .today && l.window.today.task != nil && l.pill.isEmpty, "\(bad)")
            // Y se puede volver a guardar encima.
            l.window.setMinutes(60, task: "101/hoy")
            #expect(l.store.loadWork().minutes == ["101/hoy": 60])
        }
    }

    /// Un dato que no se entiende no se lleva los cursos ni los borradores.
    @Test func unDatoEstropeadoNoSeLlevaLosDemas() async throws {
        let l = Life("2026-12-23 08:30")
        try FileManager.default.createDirectory(at: l.folder, withIntermediateDirectories: true)
        try Data(#"{"userName":"Alex","greetingHours":"seis","mutedUntil":"nunca","courses":[{"id":3},{"id":"7B0C1F6E-3C1B-4B53-9B0F-2C7D7C1B2A11","name":"Álgebra","totalLessons":32,"doneLessons":14,"minutesPerLesson":35,"isPaused":false}]}"#.utf8)
            .write(to: l.folder.appendingPathComponent("settings.json"))
        try Data(#"{"drafts":{"m":"Hola","n":4},"minutes":"no","attempts":{"x":{"threadID":"t","at":5},"y":{}},"reserved":[{"id":"r"}],"session":7}"#.utf8)
            .write(to: l.folder.appendingPathComponent("work.json"))
        let settings = l.store.loadSettings(), work = l.store.loadWork()
        #expect(settings.userName == "Alex" && settings.greetingHours == 4 && settings.mutedUntil == nil && settings.courses.map(\.name) == ["Álgebra"])
        #expect(work.drafts == ["m": "Hola"] && work.attempts.keys.sorted() == ["x"] && work.minutes.isEmpty && work.reserved.isEmpty && work.session == nil)
    }

    // MARK: Rendimiento

    @Test func rehacerLosTablerosEsBarato() async {
        let l = Life("2026-12-23 08:30")
        student(l.google)
        await l.start()
        let clock = ContinuousClock()
        func average(_ times: Int, _ body: () -> Void) -> Double { clock.measure { for _ in 0..<times { body() } } / .milliseconds(times) }
        let rebuild = average(20) { l.window.setInSight(true); l.window.setInSight(false) }
        let screens = Screen.tabs.map { screen in average(20) { l.window.go(screen); _ = l.window.weatherBoard } }
        let ask = average(20) { l.window.ask(); _ = l.window.answer(.now); _ = l.window.answer(.plan); l.window.back() }
        print("RENDIMIENTO rehacer \(rebuild) ms, pantallas \(screens) ms, preguntar \(ask) ms")
        #expect(rebuild < 100)
    }

    /// Lo que tarda cada pantalla en estar dibujada, fuera de la pantalla. Con `BOB_CAPTURAS`, deja también las imágenes.
    @Test func abrirCadaPantallaConDatosDeVerdad() async throws {
        let l = Life("2026-12-23 08:30")
        student(l.google)
        // Lo peor que cabe: un título larguísimo, delante de todo.
        let long = String(repeating: "Matemáticas aplicadas ", count: 10)
        l.google.events["yo@example.com"]!.append(G.event("largo", long, at("2026-12-23 08:45"), at("2026-12-23 09:30"), answer: "needsAction"))
        l.google.work["101"]!.append(G.work("largo", "مراجعة الرياضيات", due: at("2026-12-23 12:00")))
        await l.start()
        await l.app.chooseCity(WeatherPlace(name: "Madrid", region: "Madrid", country: "España", latitude: 40.42, longitude: -3.7, timeZone: "Europe/Madrid"))
        await l.settle()
        #expect(l.app.eventWeather.values.compactMap(\.note).isEmpty == false, "llueve a la hora de Física")
        l.window.setMinutes(15, task: "101/largo")
        let folder = ProcessInfo.processInfo.environment["BOB_CAPTURAS"].map { URL(fileURLWithPath: $0) }
        let clock = ContinuousClock()
        var times: [String] = []
        for (name, width, height) in WindowRenderCases.sizes {
            for screen in Screen.tabs {
                l.window.go(screen)
                let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: width, height: height), styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                let time = clock.measure {
                    let host = NSHostingView(rootView: WindowRenderCases.stage(l.window, width: width, height: height, dark: true))
                    window.contentView = host
                    host.layoutSubtreeIfNeeded()
                    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                    host.cacheDisplay(in: host.bounds, to: rep)
                }
                times.append("\(name)-\(screen.rawValue) \(Int(time / .milliseconds(1)))")
                if let folder, let host = window.contentView {
                    for _ in 0..<4 { host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(60)) }
                    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("vida-\(name)-\(screen.rawValue).png"))
                }
                #expect(time < .seconds(3), "\(name) \(screen)")
                window.contentView = nil
            }
        }
        print("RENDIMIENTO abrir (ms):", times.joined(separator: ", "))
    }
}
