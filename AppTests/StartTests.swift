import AppKit
import NimbusCore
import NimbusGoogle
import Testing

private final class Auth: AuthControlling, @unchecked Sendable {
    var current: GoogleAuth.State = .notConnected
    var hasClientFile = true
    var badFile = false
    var connects = 0
    func importClientFile(_ url: URL) throws {
        if badFile { throw ClientFile.Failure.webClient }
        hasClientFile = true
    }
    func state() async throws -> GoogleAuth.State { current }
    func connect() async throws -> Set<GoogleScope> {
        connects += 1
        current = .connected
        return Set(GoogleScope.allCases)
    }
    func disconnect() async throws -> Bool { true }
}

/// Una lectura que no termina hasta que se le dice.
private final class SlowReader: GoogleReading, @unchecked Sendable {
    var isOpen = false
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot {
        for _ in 0..<1000 where !isOpen { try? await Task.sleep(for: .milliseconds(5)) }
        return Snapshot(generatedAt: now, statuses: [.calendar: .init(state: .ok), .classroom: .init(state: .ok), .gmail: .init(state: .ok)])
    }
}

@MainActor private func wait(_ condition: () -> Bool) async {
    for _ in 0..<400 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
    #expect(condition())
}

@MainActor @Suite struct StartTests {
    private func state(_ connection: AppModel.Connection = .notConnected, unknown: Bool = false, error: String? = nil, file: Bool = true, name: String = "Bob-0",
                       fileError: String? = nil) -> StartState {
        StartState.make(connection: connection, isUnknown: unknown, error: error, hasClientFile: file, agentName: name, fileError: fileError)
    }

    @Test func pideUnaSolaCosaCadaVez() {
        #expect(state(unknown: true).kind == .checking)
        #expect(state(unknown: true).primary == nil)
        #expect(state(unknown: true, error: AppModel.keychainProblem).primary == .retry)
        #expect(state(file: false).primary == .openGuide)
        #expect(state(file: false).secondary == .chooseFile)
        #expect(state().primary == .connect && state().secondary == nil)
        #expect(state(.connecting).primary == .cancel)
        #expect(state(.connected).kind == .reading && state(.connected).primary == nil)
        #expect(state(error: "No has dado el permiso.").detail == "No has dado el permiso.")
        #expect(state(error: "No has dado el permiso.").primary == .connect)
        let revoke = state(error: "Quítalo en myaccount.google.com/permissions.")
        #expect(revoke.kind == .revoke && revoke.primary == .openPermissions && revoke.secondary == .connect)
        #expect(state(file: false, fileError: "No he podido leer el archivo.").primary == .chooseFile)
    }

    @Test func sePresentaConElNombreElegido() {
        #expect(state().title == "Hola, soy Bob-0.")
        #expect(state(name: "  ").title == "Hola, soy Bob-0.")
        #expect(state(file: false, name: "Luz").title == "Hola, soy Luz.")
    }

    @Test func nuncaPrometeNoEnviar() {
        #expect(!state().detail.contains("no envío"))
    }

    @Test func losOjosNuncaPisanElTexto() {
        for (w, h) in [(400.0, 520.0), (420, 600), (760, 520), (760, 600), (1240, 780)] {
            let layout = StartLayout(width: w, height: h, gap: 14)
            for textTop in stride(from: 240.0, through: h, by: 20) {
                let eyes = layout.eyes(textTop: textTop)
                #expect(eyes.top + eyes.size < textTop, "\(w)x\(h), \(textTop)")
                #expect(eyes.top >= layout.highest && eyes.top <= layout.eyesTop && eyes.size <= layout.eyes)
            }
            // Con sitio de sobra, donde tocan y enteros.
            #expect(layout.eyes(textTop: h).top == layout.eyesTop && layout.eyes(textTop: h).size == layout.eyes)
        }
    }

    @Test func losBotonesVanEnUnaFilaSiCabenApretandoUnPoco() {
        #expect(StartLayout.buttonPadding(texts: [500], normal: 22, width: 300) == 22)
        #expect(StartLayout.buttonPadding(texts: [100, 100], normal: 22, width: 400) == 22)
        #expect(StartLayout.buttonPadding(texts: [140, 120], normal: 22, width: 348) == 19)
        #expect(StartLayout.buttonPadding(texts: [180, 120], normal: 22, width: 348) == nil)
    }

    /// Elegir otro archivo en Ajustes a mitad de la primera lectura la deja a medias.
    @Test func unaPrimeraLecturaQueSeQuedaAMediasSeVuelveAPedir() async {
        let auth = Auth(), reader = SlowReader()
        var env = AppEnvironment(auth: auth, reader: reader)
        env.now = { Date(timeIntervalSince1970: 1_800_000_000) }
        let app = AppModel(environment: env)
        let model = WindowModel(app: app)
        await app.startAndWait()
        await wait { model.screen == .start }
        model.perform(.connect)
        await wait { app.isRefreshing }
        #expect(!model.isReadingStalled)
        #expect(model.importClientFile(URL(fileURLWithPath: "/dev/null")) == nil)
        await wait { model.isReadingStalled }
        #expect(model.screen == .start)
        reader.isOpen = true
        await model.resumeReading()
        #expect(!model.isReadingStalled)
        await wait { model.screen == .today }
    }

    @Test func conectarLeeEnElArranqueYEntraSolaEnHoy() async {
        let auth = Auth(), reader = SlowReader()
        var env = AppEnvironment(auth: auth, reader: reader)
        env.now = { Date(timeIntervalSince1970: 1_800_000_000) }
        let app = AppModel(environment: env)
        let model = WindowModel(app: app)
        await app.startAndWait()
        await wait { model.screen == .start && model.startState.kind == .ready }
        model.perform(.connect)
        await wait { model.startState.kind == .reading && app.isRefreshing }
        #expect(auth.connects == 1)
        #expect(model.screen == .start)
        reader.isOpen = true
        await wait { model.screen == .today }
    }

    @Test func losBotonesHacenLoQueDicen() async {
        let auth = Auth()
        auth.hasClientFile = false
        var env = AppEnvironment(auth: auth, reader: SlowReader())
        var opened: [URL] = []
        env.openURL = { opened.append($0) }
        let app = AppModel(environment: env)
        var guides = 0, tabs: [SettingsTab?] = []
        app.onOpenGuide = { _ in guides += 1 }
        app.onOpenSettings = { tabs.append($0) }
        let model = WindowModel(app: app)
        await app.startAndWait()

        model.perform(.openGuide)
        model.openAccountSettings()
        model.perform(.openPermissions)
        #expect(guides == 1 && tabs == [.accounts] && opened == [AppModel.permissionsURL])

        auth.badFile = true
        #expect(model.importClientFile(URL(fileURLWithPath: "/dev/null"))?.contains("Web application") == true)
        auth.badFile = false
        #expect(model.importClientFile(URL(fileURLWithPath: "/dev/null")) == nil)
        await wait { model.startState.primary == .connect }

        model.showSample()
        await wait { model.screen == .today }
    }
}
