import CoreImage
import Foundation
import NimbusAI
import NimbusCore
import NimbusGoogle
import NimbusWeather
import SwiftUI
import Testing

// El traspaso entero sin AirDrop, sin llavero y sin red: lo que hace la ventana del Mac y lo que hace el iPad al recibir.

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private final class Auth: AuthControlling, @unchecked Sendable {
    var current: GoogleAuth.State = .connected
    var confirms = true
    var revoked = 0
    var hasClientFile = true
    func importClientFile(_ url: URL) throws {}
    func state() async throws -> GoogleAuth.State { current }
    func connect() async throws -> Set<GoogleScope> { current = .connected; return Set(GoogleScope.allCases) }
    func disconnect() async throws -> Bool { current = .notConnected; return true }
    func accountAddress() async -> String? { current == .notConnected ? nil : "alex@example.com" }
    func revokeKeepingAccount() async throws -> Bool {
        guard current == .connected else { throw GoogleError.needsReconnect }
        revoked += 1
        if confirms { current = .needsReconnect }
        return confirms
    }
}

private final class Reader: GoogleReading, @unchecked Sendable {
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot { Snapshot(generatedAt: now, statuses: [.gmail: .init(state: .ok)]) }
}

private func course(_ name: String, done: Int, id: UUID = UUID()) -> Course {
    var c = Course(id: id, name: name, totalLessons: 20)
    c.setDone(done, at: now.addingTimeInterval(-3600))
    return c
}

/// Un aparato con su disco.
@MainActor private final class Device {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bob-traspaso-\(UUID().uuidString)")
    let auth = Auth()
    let keys = MemoryAIKeys()
    let keychain = MemoryKeychain()
    let store: FileStore
    let model: AppModel
    let window: WindowModel

    init(account: Bool, courses: [Course] = [], done: [String] = []) async throws {
        store = FileStore(directory: folder)
        var settings = AppSettings()
        settings.courses = courses
        settings.userName = courses.isEmpty ? "" : "Alex"
        if !courses.isEmpty {
            try store.save(settings)
            var work = WorkBook()
            for id in done { work.done[id] = now.addingTimeInterval(-60) }
            try store.save(work)
        }
        var env = AppEnvironment.inert
        env.store = store
        env.workStore = store
        env.auth = auth
        env.reader = Reader()
        env.aiKeys = keys
        env.aiStore = AIStore(directory: folder)
        env.now = { now }
        if !account {
            auth.current = .notConnected
            env.keepsWorkWithoutAccount = true
        }
        model = AppModel(environment: env)
        await model.startAndWait()
        window = WindowModel(app: model)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    var receiver: TransferReceiver { TransferReceiver(model: model, window: window, keys: TransferKeys(keychain: keychain)) }

    /// «Llevar a mi iPad» con un AirDrop de mentira: devuelve lo que viaja y el código de la pantalla.
    func send(aiKey: Bool = false, arrives: String? = nil) -> (data: Data, code: String, transfer: MacTransfer)? {
        let transfer = MacTransfer(model: model)
        transfer.folder = folder.appendingPathComponent("salida")
        transfer.keys = TransferKeys(keychain: keychain)
        transfer.includesAIKey = aiKey
        var sent: Data?
        transfer.share = { url, done in
            sent = try? Data(contentsOf: url)
            done(arrives)
        }
        transfer.send()
        guard let sent, case .code(let code) = transfer.step else { return nil }
        return (sent, code, transfer)
    }
}

@MainActor @Suite struct TransferScreensTests {
    private let cid = "123-abc.apps.googleusercontent.com"

    @Test func elMacMandaYBorraElArchivo() async throws {
        let mac = try await Device(account: true, courses: [course("Curso A", done: 3)])
        mac.model.settings.pad.clientID = cid
        try mac.keys.save(APIKey("clave-inventada-1"), for: .claude)

        let first = try #require(mac.send())
        #expect(!FileManager.default.fileExists(atPath: first.transfer.file.path), "al llegar, el archivo se borra")
        let package = try BobFile.open(first.data, with: TransferKey(code: first.code))
        #expect(package.account == "alex@example.com")
        #expect(package.iosClientID == cid)
        #expect(package.aiKey == nil, "sin marcar la casilla, la clave no viaja")
        #expect(mac.model.settings.pad.sentAt == now)
        #expect(mac.model.settings.pad.sentKeys.isEmpty)

        let second = try #require(mac.send(aiKey: true))
        #expect(second.code != first.code, "cada traspaso, su clave")
        let again = try BobFile.open(second.data, with: TransferKey(code: second.code))
        #expect(again.aiKey == "clave-inventada-1")
        #expect(again.commonKey == package.commonKey)
        #expect(mac.model.settings.pad.sentKeys == ["claude"])
    }

    @Test func siAirDropFallaNoCuentaComoLlevado() async throws {
        let mac = try await Device(account: true, courses: [course("Curso A", done: 3)])
        let transfer = MacTransfer(model: mac.model)
        transfer.folder = mac.folder.appendingPathComponent("salida")
        transfer.keys = TransferKeys(keychain: mac.keychain)
        transfer.share = { _, done in done("Has cancelado AirDrop.") }
        transfer.send()
        #expect(transfer.step == .failed("Has cancelado AirDrop."))
        #expect(!FileManager.default.fileExists(atPath: transfer.file.path))
        #expect(mac.model.settings.pad.sentAt == nil)
    }

    @Test func elCodigoSeQuitaSoloYElArchivoConEl() async throws {
        let mac = try await Device(account: true, courses: [course("Curso A", done: 3)])
        let transfer = MacTransfer(model: mac.model)
        transfer.folder = mac.folder.appendingPathComponent("salida")
        transfer.keys = TransferKeys(keychain: mac.keychain)
        transfer.share = { _, _ in }
        transfer.codeLifetime = .milliseconds(20)
        transfer.send()
        #expect(FileManager.default.fileExists(atPath: transfer.file.path))
        for _ in 0..<200 where transfer.step != .removed { try await Task.sleep(for: .milliseconds(10)) }
        #expect(transfer.step == .removed)
        #expect(!FileManager.default.fileExists(atPath: transfer.file.path))
    }

    /// Al cerrar la ventana, al volver a enviar, y al salir de la app: nunca queda un archivo.
    @Test func cancelarOCerrarTambienBorraElArchivo() async throws {
        let mac = try await Device(account: true, courses: [course("Curso A", done: 3)])
        let transfer = MacTransfer(model: mac.model)
        #expect(transfer.folder == MacTransfer.temporary, "lo que barre la app al salir es donde se escribe")
        transfer.folder = mac.folder.appendingPathComponent("salida")
        transfer.keys = TransferKeys(keychain: mac.keychain)
        var answers: [@MainActor (String?) -> Void] = []
        transfer.share = { answers.append($1) }
        func files() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: transfer.folder.path)) ?? [] }
        transfer.send()
        #expect(files() == ["Bob-0.bob0"])
        #expect(try FileManager.default.attributesOfItem(atPath: transfer.file.path)[.posixPermissions] as? Int == 0o600)
        guard case .code(let code) = transfer.step else { Issue.record("sin código"); return }
        #expect(try !String(decoding: Data(contentsOf: transfer.file), as: UTF8.self).contains(code.dropFirst(5)))
        transfer.finish()
        #expect(files().isEmpty)
        // Lo que conteste AirDrop tarde, de un envío ya cerrado, no cuenta.
        answers[0](nil)
        #expect(mac.model.settings.pad.sentAt == nil)
        transfer.send()
        MacTransfer.sweep(transfer.folder)
        #expect(!FileManager.default.fileExists(atPath: transfer.folder.path))
    }

    /// «Ya está» sin que AirDrop haya contestado: consta que la clave viajó, también en un segundo traspaso.
    @Test func yaEstaApuntaLaClaveQueViajo() async throws {
        let mac = try await Device(account: true, courses: [course("Curso A", done: 3)])
        try mac.keys.save(APIKey("clave-inventada-1"), for: .claude)
        #expect(mac.send() != nil && mac.model.settings.pad.sentKeys.isEmpty)
        let transfer = MacTransfer(model: mac.model)
        transfer.folder = mac.folder.appendingPathComponent("salida")
        transfer.keys = TransferKeys(keychain: mac.keychain)
        transfer.includesAIKey = true
        transfer.share = { _, _ in }
        transfer.send()
        transfer.done()
        #expect(mac.model.settings.pad.sentKeys == ["claude"])
        #expect(!FileManager.default.fileExists(atPath: transfer.file.path))
        // Con otra IA elegida después, se lleva a anular la que viajó.
        mac.model.aiSettings.config.provider = .minimax
        var opened: [URL] = []
        let lost = MacTransfer(model: mac.model, step: .lost)
        lost.keys = transfer.keys
        lost.openURL = { opened.append($0) }
        await lost.loseIPad()
        #expect(lost.step == .lostDone)
        #expect(opened == [AIConfig().spec(for: .claude).keyPage])
    }

    /// Una lección apuntada aquí ya no se puede restar encima de lo que ha llegado.
    @Test func deshacerNoRestaDeLoQueHaLlegado() async throws {
        let id = UUID()
        let mac = try await Device(account: true, courses: [course("Curso A", done: 4, id: id)])
        let pad = try await Device(account: false)
        let first = try #require(mac.send())
        try await pad.receiver.apply(BobFile.open(first.data, with: TransferKey(code: first.code)))
        #expect(pad.model.markLessonDone(id))
        mac.model.settings.courses[0].setDone(9, at: now.addingTimeInterval(60))
        let second = try #require(mac.send())
        try await pad.receiver.apply(BobFile.open(second.data, with: TransferKey(code: second.code)))
        #expect(pad.model.settings.courses[0].doneLessons == 9)
        #expect(!pad.model.undoLesson(id) && pad.model.undoableCourses.isEmpty)
        #expect(pad.model.settings.courses[0].doneLessons == 9)
    }

    @Test func elIPadVacioTraeTodo() async throws {
        let id = UUID()
        let mac = try await Device(account: true, courses: [course("Curso A", done: 7, id: id)], done: ["tarea-1"])
        mac.model.settings.pad.clientID = cid
        try mac.keys.save(APIKey("clave-inventada-1"), for: .claude)
        let sent = try #require(mac.send(aiKey: true))

        let pad = try await Device(account: false)
        // Con el ejemplo puesto, como quien lo ha mirado antes de traer lo suyo.
        pad.model.showSample()
        var receiver = pad.receiver
        var clientID: String?
        receiver.importClientID = { clientID = $0 }
        let package = try BobFile.open(sent.data, with: TransferKey(code: sent.code))
        try await receiver.apply(package)

        #expect(pad.model.settings.courses.map(\.name) == ["Curso A"])
        #expect(pad.model.settings.courses.first?.doneLessons == 7)
        #expect(pad.model.settings.userName == "Alex")
        #expect(pad.model.snapshot?.isSample != true)
        #expect(pad.store.loadSettings().courses.first?.doneLessons == 7)
        #expect(pad.store.loadWork().done["tarea-1"] != nil)
        #expect(pad.window.environmentBook.done["tarea-1"] != nil, "la ventana lo ha vuelto a leer")
        #expect(pad.store.loadWork().owner == "alex@example.com")
        #expect(clientID == cid)
        #expect(try pad.keys.key(for: .claude)?.secret == "clave-inventada-1")
        #expect(try TransferKeys(keychain: pad.keychain).common() == package.commonKey)
        await #expect(throws: TransferError.alreadyReceived) { try await receiver.apply(package) }
    }

    @Test func unSegundoTraspasoJuntaYNoPisa() async throws {
        let shared = UUID()
        let mac = try await Device(account: true, courses: [course("Curso A", done: 4, id: shared)])
        let pad = try await Device(account: false)
        func take(_ sent: (data: Data, code: String, transfer: MacTransfer)) async throws {
            try await pad.receiver.apply(BobFile.open(sent.data, with: TransferKey(code: sent.code)))
        }
        try await take(try #require(mac.send()))
        // En el iPad se avanza y se apunta algo que el Mac no tiene.
        var mine = pad.model.settings.courses[0]
        mine.setDone(9, at: now)
        pad.model.settings.courses = [mine, course("Solo en el iPad", done: 1)]
        try await take(try #require(mac.send()))
        #expect(pad.model.settings.courses.map(\.name) == ["Curso A", "Solo en el iPad"])
        #expect(pad.model.settings.courses.first?.doneLessons == 9, "el número viejo no gana")
    }

    /// La misma lección, hecha en el Mac y pulsada en un widget del iPad con la app cerrada, cuenta una vez.
    @Test func loPulsadoEnLosWidgetsSeApuntaAntesDeJuntar() async throws {
        let id = UUID()
        let mac = try await Device(account: true, courses: [course("Curso A", done: 7, id: id)])
        let pad = try await Device(account: false)
        let first = try #require(mac.send())
        try await pad.receiver.apply(BobFile.open(first.data, with: TransferKey(code: first.code)))
        mac.model.settings.courses[0].setDone(8, at: now.addingTimeInterval(60))
        let second = try #require(mac.send())
        var receiver = pad.receiver, collected = 0
        receiver.collectPresses = {
            collected += 1
            pad.model.settings.courses[0].setDone(pad.model.settings.courses[0].doneLessons + 1, at: now.addingTimeInterval(30))
        }
        try await receiver.apply(BobFile.open(second.data, with: TransferKey(code: second.code)))
        #expect(collected == 1 && pad.model.settings.courses[0].doneLessons == 8)
    }

    @Test func otraCuentaConectadaNoEntra() async throws {
        let mac = try await Device(account: true, courses: [course("Curso A", done: 4)])
        let sent = try #require(mac.send())
        var package = try BobFile.open(sent.data, with: TransferKey(code: sent.code))
        package.account = "otra@example.com"
        let pad = try await Device(account: true)
        await #expect(throws: TransferError.otherAccount) { try await pad.receiver.apply(package) }
        #expect(pad.model.settings.courses.isEmpty)
    }

    /// Uno repetido o de otra cuenta no toca nada, tampoco el ejemplo que se esté mirando.
    @Test func loQueNoEntraNoQuitaElEjemplo() async throws {
        let mac = try await Device(account: true, courses: [course("Curso A", done: 4)])
        let sent = try #require(mac.send())
        let package = try BobFile.open(sent.data, with: TransferKey(code: sent.code))
        let pad = try await Device(account: false)
        try await pad.receiver.apply(package)
        var foreign = package
        foreign.id = UUID()
        foreign.account = "otra@example.com"
        pad.model.showSample()
        let sample = pad.model.settings.courses.map(\.name), stored = pad.store.loadSettings(), work = pad.store.loadWork()
        for (file, error) in [(package, TransferError.alreadyReceived), (foreign, .otherAccount)] {
            await #expect(throws: error) { try await pad.receiver.apply(file) }
            #expect(pad.model.snapshot?.isSample == true && pad.model.settings.courses.map(\.name) == sample)
            #expect(pad.store.loadSettings() == stored && pad.store.loadWork() == work)
        }
    }

    @Test func ipadPerdidoNoBorraNadaDelMac() async throws {
        let mac = try await Device(account: true, courses: [course("Curso A", done: 4)], done: ["tarea-1"])
        let sent = try #require(mac.send())
        let before = try BobFile.open(sent.data, with: TransferKey(code: sent.code)).commonKey
        let transfer = MacTransfer(model: mac.model, step: .lost)
        transfer.keys = TransferKeys(keychain: mac.keychain)

        mac.auth.confirms = false
        await transfer.loseIPad()
        guard case .lostFailed = transfer.step else { Issue.record("sin confirmación no se da por hecho"); return }
        #expect(mac.model.settings.pad.sentAt != nil)
        #expect(try TransferKeys(keychain: mac.keychain).common() == before)

        mac.auth.confirms = true
        await transfer.loseIPad()
        #expect(transfer.step == .lostDone)
        #expect(mac.model.connection == .needsReconnect)
        #expect(mac.model.settings.pad.sentAt == nil)
        #expect(mac.store.loadWork().done["tarea-1"] != nil)
        #expect(mac.model.snapshot != nil)
        #expect(mac.model.settings.courses.first?.doneLessons == 4)
        #expect(try TransferKeys(keychain: mac.keychain).common() != before)
    }

    /// Sin Google en el Mac no se puede dejar fuera al iPad: se dice, y no se da por hecho.
    @Test func ipadPerdidoSinGoogleAqui() async throws {
        let mac = try await Device(account: true, courses: [course("Curso A", done: 4)], done: ["tarea-1"])
        #expect(mac.send() != nil)
        mac.auth.current = .needsReconnect
        let transfer = MacTransfer(model: mac.model, step: .lost)
        transfer.keys = TransferKeys(keychain: mac.keychain)
        await transfer.loseIPad()
        guard case .lostFailed(let why) = transfer.step else { Issue.record("se ha dado por hecho"); return }
        #expect(why.contains("no está conectado") && why.contains("myaccount.google.com/permissions"))
        #expect(mac.model.settings.pad.sentAt != nil && mac.store.loadWork().done["tarea-1"] != nil)
    }

    @Test func identificadorPegado() {
        #expect(PadLink.clientID(pasted: "  123-abc.apps.googleusercontent.com\n") == cid)
        for bad in ["", "123-abc", ".apps.googleusercontent.com", "a b.apps.googleusercontent.com", "https://x.apps.googleusercontent.com"] {
            #expect(PadLink.clientID(pasted: bad) == nil)
        }
    }

    /// El código dibujado, con su hueco y sus ojos redondeados, se sigue leyendo.
    @Test(arguments: [Theme.color, Theme.light]) func elCodigoDibujadoSeLee(theme: Theme) throws {
        let text = TransferKey().code
        let renderer = ImageRenderer(content: QRCard(text: text, side: 556).environment(\.theme, theme))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let detector = try #require(CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let found = detector.features(in: CIImage(cgImage: image)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        #expect(found == [text])
    }

    /// No es una prueba: deja en una carpeta un `.bob0` con datos inventados y su código, para abrirlo en el simulador.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BOB_TRANSFER_OUT"] != nil)) func muestraParaElSimulador() async throws {
        let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["BOB_TRANSFER_OUT"]!, isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let mac = try await Device(account: true, courses: [course("Historia del arte", done: 7), course("Estadística aplicada", done: 12),
                                                           course("Japonés inicial", done: 2)], done: ["tarea-inventada"])
        mac.model.settings.pad.clientID = cid
        let sent = try #require(mac.send())
        try sent.data.write(to: out.appendingPathComponent("Bob-0.bob0"))
        try Data(sent.code.utf8).write(to: out.appendingPathComponent("codigo.txt"))
    }
}
