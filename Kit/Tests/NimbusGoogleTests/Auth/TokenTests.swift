import Foundation
import Testing
@testable import NimbusGoogle

@Suite struct TokenTests {
    private func make(_ google: FakeGoogle, _ keychain: MemoryKeychain, clock: Clock = Clock()) -> GoogleAuth {
        GoogleAuth(keychain: keychain, transport: google.transport, now: { clock.now }) { _ in false }
    }

    @Test func renovacionUnicaConPeticionesSimultaneas() async throws {
        let google = FakeGoogle { _ in (200, tokenJSON(refresh: nil), [:]) }
        let auth = make(google, keychainConnected())
        await google.hold()
        let callers = (0..<25).map { _ in Task { try await auth.accessToken() } }
        try await google.waitForRequests(1)
        try await Task.sleep(for: .milliseconds(100))
        await google.release()
        for caller in callers { #expect(try await caller.value == "access-1") }
        let sent = await google.requests
        #expect(sent.count == 1)
        #expect(form(sent[0]) == ["grant_type": "refresh_token", "refresh_token": "refresh-0",
                                  "client_id": testClient.clientID, "client_secret": "secreto-de-prueba"])
    }

    @Test func caducidadEInvalidacion() async throws {
        let n = Box(0)
        let google = FakeGoogle { _ in n.value += 1; return (200, tokenJSON(access: "a\(n.value)", refresh: nil), [:]) }
        let clock = Clock()
        let auth = make(google, keychainConnected(), clock: clock)
        #expect(try await auth.accessToken() == "a1")
        #expect(try await auth.accessToken() == "a1")
        clock.advance(3600 - 30)
        #expect(try await auth.accessToken() == "a2")
        await auth.invalidate("a1")
        #expect(try await auth.accessToken() == "a2")
        await auth.invalidate("a2")
        #expect(try await auth.accessToken() == "a3")
    }

    @Test func invalidGrantPideReconectar() async throws {
        let google = FakeGoogle { _ in (400, "{\"error\":\"invalid_grant\"}", [:]) }
        let keychain = keychainConnected()
        let auth = make(google, keychain)
        await #expect(throws: GoogleError.needsReconnect) { try await auth.accessToken() }
        #expect(try await auth.state() == .needsReconnect)
        await #expect(throws: GoogleError.needsReconnect) { try await auth.accessToken() }
        #expect(await google.requests.count == 1)
        #expect(!String(decoding: try #require(try keychain.read("session")), as: UTF8.self).contains("refresh-0"))
        // También tras reiniciar la app.
        #expect(try await make(google, keychain).state() == .needsReconnect)
    }

    @Test func fallosPasajerosNoDesconectan() async throws {
        let google = FakeGoogle { _ in (503, "", [:]) }
        let auth = make(google, keychainConnected())
        await #expect(throws: GoogleError.server(status: 503)) { try await auth.accessToken() }
        await google.answer { _ in (429, "", ["Retry-After": "12"]) }
        await #expect(throws: GoogleError.rateLimited(retryAfter: 12)) { try await auth.accessToken() }
        await google.answer { _ in throw URLError(.timedOut) }
        await #expect(throws: GoogleError.offline) { try await auth.accessToken() }
        await google.answer { _ in (200, "basura", [:]) }
        await #expect(throws: GoogleError.badResponse) { try await auth.accessToken() }
        #expect(try await auth.state() == .connected)
        await google.answer { _ in (200, tokenJSON(refresh: nil), [:]) }
        #expect(try await auth.accessToken() == "access-1")
    }

    @Test func borradoSinRed() async throws {
        let google = FakeGoogle { _ in throw URLError(.notConnectedToInternet) }
        let keychain = keychainConnected()
        let auth = make(google, keychain)
        #expect(try await auth.disconnect() == false)
        #expect(try keychain.read("session") == nil)
        #expect(try keychain.read("client") != nil)
        #expect(try await auth.state() == .notConnected)
        await #expect(throws: GoogleError.notConnected) { try await auth.accessToken() }
        try auth.forgetClientFile()
        #expect(!auth.hasClientFile)
    }

    @Test func desconectarRetiraElPermiso() async throws {
        let google = FakeGoogle { _ in (200, "", [:]) }
        let auth = make(google, keychainConnected())
        #expect(try await auth.disconnect())
        let sent = await google.requests
        #expect(sent.map { $0.url?.absoluteString } == ["https://oauth2.googleapis.com/revoke"])
        #expect(form(sent[0]) == ["token": "refresh-0"])
        #expect(try await auth.disconnect())
        #expect(await google.requests.count == 1)
    }

    @Test func desconectarEnMitadDeUnaRenovacion() async throws {
        let google = FakeGoogle { _ in (200, tokenJSON(refresh: "nuevo"), [:]) }
        let keychain = keychainConnected()
        let auth = make(google, keychain)
        await google.hold()
        let caller = Task { try await auth.accessToken() }
        try await google.waitForRequests(1)
        let gone = Task { try await auth.disconnect() }
        try await google.waitForRequests(2)
        await google.release()
        await #expect(throws: GoogleError.notConnected) { try await caller.value }
        _ = try await gone.value
        #expect(try keychain.read("session") == nil)
    }

    @Test func otroArchivoDeClienteNoUsaLosTokensAnteriores() async throws {
        let keychain = keychainConnected()
        try keychain.write(JSONEncoder().encode(ClientFile(clientID: "otro", clientSecret: nil)), account: "client")
        let google = FakeGoogle()
        let auth = make(google, keychain)
        #expect(try await auth.state() == .notConnected)
        await #expect(throws: GoogleError.notConnected) { try await auth.accessToken() }
        #expect(await google.requests.isEmpty)
    }

    @Test func llaveroRotoNoEsSinConectar() async throws {
        struct Broken: KeychainStoring {
            func read(_ account: String) throws -> Data? { throw KeychainError(status: -25308) }
            func write(_ data: Data, account: String) throws {}
            func delete(_ account: String) throws {}
        }
        let auth = GoogleAuth(keychain: Broken(), transport: FakeGoogle().transport) { _ in false }
        await #expect(throws: KeychainError(status: -25308)) { try await auth.accessToken() }
        await #expect(throws: KeychainError(status: -25308)) { try await auth.state() }
    }
}

@Suite struct ClientFileTests {
    private func parse(_ json: String) throws -> ClientFile { try ClientFile(data: Data(json.utf8)) }

    @Test func escritorio() throws {
        let file = try parse(#"{"installed":{"client_id":"abc","project_id":"p","token_uri":"https://malo.example","client_secret":"s","redirect_uris":["http://localhost"]}}"#)
        #expect(file == ClientFile(clientID: "abc", clientSecret: "s"))
        #expect(try parse(#"{"installed":{"client_id":"abc"}}"#).clientSecret == nil)
    }

    @Test func archivosEquivocados() {
        #expect(throws: ClientFile.Failure.webClient) { try parse(#"{"web":{"client_id":"abc","client_secret":"s"}}"#) }
        #expect(throws: ClientFile.Failure.serviceAccount) { try parse(#"{"type":"service_account","client_id":"1"}"#) }
        #expect(throws: ClientFile.Failure.notClientFile) { try parse("{}") }
        #expect(throws: ClientFile.Failure.notClientFile) { try parse("hola") }
        #expect(throws: ClientFile.Failure.unreadable) { try ClientFile(contentsOf: URL(fileURLWithPath: "/tmp/no-existe.json")) }
        #expect(ClientFile.Failure.webClient.localizedDescription.contains("Desktop app"))
    }

    @Test func importar() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        try Data(#"{"installed":{"client_id":"abc","client_secret":"s"}}"#.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let keychain = MemoryKeychain()
        let auth = GoogleAuth(keychain: keychain, transport: FakeGoogle().transport) { _ in false }
        #expect(!auth.hasClientFile)
        try auth.importClientFile(url)
        #expect(auth.hasClientFile)
    }
}
