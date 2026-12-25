import Foundation
import NimbusCore
import NimbusGoogle
import Testing

// Lo del iPad que no depende de UIKit: se enciende con los mismos interruptores que pone `AppEnvironment.live()`.

private let mail = MailItem(id: "m", threadID: "t", fromName: "García", fromAddress: "garcia@example.com", subject: "Jueves", snippet: "", date: Date(timeIntervalSince1970: 1_800_000_000))
private let now = Date(timeIntervalSince1970: 1_800_003_600)

private final class Auth: AuthControlling, @unchecked Sendable {
    var current: GoogleAuth.State = .notConnected
    var address: String? = "alex@example.com"
    var hasClientFile = true
    func importClientFile(_ url: URL) throws {}
    func state() async throws -> GoogleAuth.State { current }
    func connect() async throws -> Set<GoogleScope> { current = .connected; return Set(GoogleScope.allCases) }
    /// Nil: el llavero no deja borrar.
    var confirms: Bool? = true
    func disconnect() async throws -> Bool {
        guard let confirms else { throw KeychainError(status: -25308) }
        current = .notConnected
        return confirms
    }
    func retireForeignSession() async -> Bool { confirms == true }
    func accountAddress() async -> String? { current == .notConnected ? nil : address }
}

private final class Reader: GoogleReading, @unchecked Sendable {
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot {
        Snapshot(generatedAt: now, mails: [mail], statuses: [.gmail: .init(state: .ok)])
    }
}

private final class Sender: ReplySending, @unchecked Sendable {
    var error: MailSendError?
    var tried: [OutgoingReply] = []
    func send(_ reply: OutgoingReply) async throws {
        tried.append(reply)
        if let error { throw error }
    }
}

/// La app de un iPad con su disco. Cada `open()` es volver a abrirla.
@MainActor private final class Pad {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nimbus-pad-\(UUID().uuidString)")
    let auth = Auth()
    let sender = Sender()
    var isPad = true
    var isInBackground = false
    var shown: [Notice] = []
    /// Parado, la cuenta de 5 s no avanza: es como cerrar la app a mitad.
    var isCounting = false
    var time = 0.0
    var store: FileStore { FileStore(directory: folder) }
    /// El modelo de la app solo la tiene por referencia débil. Se sueltan al acabar cada prueba.
    var windows: [WindowModel] = []

    func open() async -> (AppModel, WindowModel) {
        var env = AppEnvironment(auth: auth, reader: Reader())
        env.store = store
        env.workStore = store
        env.now = { now }
        env.calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Madrid")!; return c }
        env.replySender = sender
        env.replyClock = ReplyClock(now: { [self] in time }, frame: { [self] in
            while !isCounting { try? await Task.sleep(for: .milliseconds(5)); if Task.isCancelled { return } }
            time += 0.5
            await Task.yield()
        })
        env.showNotice = { [self] notice, _ in shown.append(notice); return .expired }
        env.keepsWorkWithoutAccount = isPad
        env.mayRevoke = !isPad
        env.marksUnsentReplies = isPad
        env.turnsCourses = isPad
        env.isInBackground = { [self] in isInBackground }
        let app = AppModel(environment: env)
        let window = WindowModel(app: app)
        windows.append(window)
        await app.startAndWait()
        return (app, window)
    }

    /// Como lo que deja un traspaso.
    @discardableResult func bring(owner: String?) throws -> WorkBook {
        var book = WorkBook()
        book.owner = owner
        book.drafts["m"] = "Sí, me viene bien."
        book.done["tarea"] = now
        book.answered["otro"] = now
        try store.save(book)
        return book
    }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

@MainActor private func wait(_ condition: () -> Bool) async {
    for _ in 0..<400 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
    #expect(condition())
}

private func kept(_ book: WorkBook) -> Bool { book.drafts["m"] != nil && book.done["tarea"] != nil && book.answered["otro"] != nil }

@MainActor @Suite(.timeLimit(.minutes(1))) struct PadWorkTests {
    @Test func abrirSinCuentaNoBorraYLaMismaCuentaSeLoQueda() async throws {
        let pad = Pad()
        defer { pad.windows = [] }
        try pad.bring(owner: "alex@example.com")
        _ = await pad.open()
        #expect(kept(pad.store.loadWork()))
        let (app, _) = await pad.open()
        await app.connect()
        #expect(app.connection == .connected)
        #expect(kept(pad.store.loadWork()))
        // Se pierde el permiso con la app abierta, y se abre otra vez.
        pad.auth.current = .notConnected
        await app.refresh()
        #expect(app.connection == .notConnected && app.snapshot == nil)
        #expect(kept(pad.store.loadWork()))
        _ = await pad.open()
        #expect(kept(pad.store.loadWork()))
    }

    /// Quitarlo en la web de Google dejaría fuera al Mac: el iPad no lo pide ni cuando falla el llavero.
    @Test(arguments: [false, nil] as [Bool?]) func elIPadNuncaMandaAQuitarElPermiso(confirms: Bool?) async throws {
        for isPad in [true, false] {
            let pad = Pad()
            defer { pad.windows = [] }
            pad.isPad = isPad
            pad.auth.current = .connected
            pad.auth.confirms = confirms
            let (app, window) = await pad.open()
            await app.disconnect()
            #expect(app.connectionError?.contains("myaccount") != isPad)
            #expect((window.status?.action == .openPermissions) != isPad)
            if confirms == nil { #expect(app.connectionError != nil) }
        }
    }

    @Test(arguments: [true, false]) func cadaEntradaEnCursosPasaDeCaraUnaVezComoMucho(isPad: Bool) async throws {
        let pad = Pad()
        defer { pad.windows = [] }
        pad.isPad = isPad
        pad.auth.current = .connected
        let course = Course(name: "Álgebra lineal", totalLessons: 32, doneLessons: 14)
        var settings = AppSettings()
        settings.courses = [course, Course(name: "Cálculo", totalLessons: 24)]
        try pad.store.save(settings)
        let (_, window) = await pad.open()
        window.go(.courses)
        #expect(window.screen == .courses && window.coursesFace == .bob)
        window.lessonDone(course.id)
        window.lessonDone(course.id)
        // Con la pantalla delante, ni pulsar «Cursos» otra vez ni un enlace a un curso cuentan como entrar.
        window.go(.courses)
        window.open(.course(course.id))
        #expect(window.coursesFace == .bob)
        window.go(.today)
        window.go(.courses)
        #expect(window.coursesFace == (isPad ? .pile : .bob))
        // Sin haber marcado nada, la misma. Al volver de Preguntar también se entra.
        window.ask()
        window.back()
        #expect(window.screen == .courses && window.coursesFace == (isPad ? .pile : .bob))
        window.lessonDone(course.id)
        window.ask()
        window.back()
        #expect(window.coursesFace == (isPad ? .path : .bob))
        // El turno aguanta cerrar la app; el Mac no lo guarda.
        #expect(pad.store.loadWork().coursesTurn?.face == (isPad ? .path : nil))
        let (_, again) = await pad.open()
        again.go(.courses)
        #expect(again.coursesFace == (isPad ? .path : .bob))
    }

    @Test func sinDueñoLoAdoptaLaPrimeraCuenta() async throws {
        let pad = Pad()
        defer { pad.windows = [] }
        try pad.bring(owner: nil)
        let (app, _) = await pad.open()
        await app.connect()
        #expect(kept(pad.store.loadWork()) && pad.store.loadWork().owner == "alex@example.com")
    }

    @Test func otraCuentaNoHeredaNada() async throws {
        let pad = Pad()
        defer { pad.windows = [] }
        try pad.bring(owner: "alex@example.com")
        pad.auth.address = "otra@example.com"
        let (app, _) = await pad.open()
        await app.connect()
        var empty = WorkBook()
        empty.owner = "otra@example.com"
        #expect(pad.store.loadWork() == empty)
    }

    @Test func desconectarSiBorra() async throws {
        let pad = Pad()
        defer { pad.windows = [] }
        try pad.bring(owner: nil)
        let (app, _) = await pad.open()
        await app.connect()
        await app.disconnect()
        #expect(pad.store.loadWork() == WorkBook())
    }

    @Test func enElMacAbrirSinCuentaSigueBorrando() async throws {
        let pad = Pad()
        defer { pad.windows = [] }
        pad.isPad = false
        try pad.bring(owner: nil)
        _ = await pad.open()
        #expect(pad.store.loadWork() == WorkBook())
    }

    @Test func loQueNoSalioAlCerrarSeVeAlVolver() async {
        let pad = Pad()
        defer { pad.windows = [] }
        pad.auth.current = .connected
        let (_, first) = await pad.open()
        await wait { first.screen == .today }
        first.send("Voy el jueves.", to: "m", at: nil)
        #expect(pad.store.loadWork().unsent?["m"]?.threadID == "t")

        let (app, second) = await pad.open()
        #expect(second.sending == .failed(mailID: "m", reason: "Se cerró antes de enviarla. No ha salido nada."))
        #expect(second.outbox.reply?.text == "Voy el jueves." && second.outbox.reply?.recipients == ["garcia@example.com"])
        #expect(pad.sender.tried.isEmpty)
        // Repetir y deshacer: la persona ya lo sabe.
        await wait { second.screen == .today }
        second.retrySend()
        #expect(second.sending == .holding(mailID: "m"))
        second.undoSend()
        #expect(pad.store.loadWork().unsent == nil && app.connection == .connected)
        let (_, third) = await pad.open()
        #expect(third.sending == .idle)
    }

    /// Salir de la app para la cuenta en el iPad, y en el Mac cerrar la ventana no.
    @Test(arguments: [true, false]) func laCuentaDiceQuePasaAlSalir(isPad: Bool) async {
        let pad = Pad()
        defer { pad.windows = [] }
        pad.isPad = isPad
        pad.auth.current = .connected
        let (_, window) = await pad.open()
        await wait { window.screen == .today }
        window.send("Voy el jueves.", to: "m", at: nil)
        #expect(ReplyScreen.scene(window.assistantModel, mailID: "m").detail == (isPad ? "Si sales de la app, no saldrá." : "Aunque cierres la ventana, saldrá."))
        window.undoSend()
    }

    @Test func alEntregarloLaMarcaSeQuitaYElFalloEnSegundoPlanoAvisa() async {
        let pad = Pad()
        defer { pad.windows = [] }
        pad.auth.current = .connected
        let (app, window) = await pad.open()
        await wait { window.screen == .today }
        app.isWindowInSight = true
        pad.isInBackground = true
        pad.sender.error = .offline
        pad.isCounting = true
        window.send("Voy el jueves.", to: "m", at: nil)
        await wait { pad.shown.contains { $0.title == "No se ha enviado tu respuesta" } }
        // El fallo aún no se ha visto: sigue apuntado, y sin duda de si salió.
        #expect(pad.store.loadWork().unsent?["m"] != nil && pad.store.loadWork().attempts.isEmpty)
        pad.sender.error = nil
        window.retrySend()
        await wait { pad.store.loadWork().answered["m"] != nil }
        #expect(pad.store.loadWork().unsent == nil && pad.sender.tried.count == 2)
    }

    @Test func enElMacNoSeApuntaNada() async throws {
        let pad = Pad()
        defer { pad.windows = [] }
        pad.isPad = false
        pad.auth.current = .connected
        let (_, window) = await pad.open()
        await wait { window.screen == .today }
        window.send("Voy el jueves.", to: "m", at: nil)
        #expect(window.sending == .holding(mailID: "m") && pad.store.loadWork().unsent == nil)
        let data = try JSONEncoder().encode(pad.store.loadWork())
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("unsent") && !text.contains("owner"))
        window.undoSend()
    }
}
