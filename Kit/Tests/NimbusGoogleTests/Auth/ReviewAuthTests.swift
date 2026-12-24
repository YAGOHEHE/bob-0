import Foundation
import NimbusCore
import Testing
@testable import NimbusGoogle

/// Fallos que encontró la revisión, en el permiso.
@Suite struct ReviewAuthTests {
    private let other = ClientFile(clientID: "otro-cliente", clientSecret: nil)

    private func revoked(_ google: FakeGoogle) async -> [String] {
        await google.requests.filter { $0.url?.path == "/revoke" }.compactMap { form($0)["token"] }
    }

    /// Google de mentira que canjea, dice de quién es la cuenta y admite retiradas.
    private func google(refresh: String = "refresh-1", address: String = "yo@example.com", revoke: Int = 200) -> FakeGoogle {
        FakeGoogle { request in
            if request.url!.path == "/revoke" { return (revoke, "", [:]) }
            if request.url!.path.hasSuffix("/profile") { return (200, "{\"emailAddress\":\"\(address)\"}", [:]) }
            return (200, tokenJSON(refresh: refresh), [:])
        }
    }

    private func make(_ google: FakeGoogle, _ keychain: MemoryKeychain) -> GoogleAuth {
        GoogleAuth(keychain: keychain, transport: google.transport) { url in
            let r = AuthRequest(url)
            Task { _ = await get(r.port, "/?state=\(r.state)&code=c") }
            return true
        }
    }

    @Test func otroArchivoRetiraElPermisoAnterior() async throws {
        let keychain = keychainConnected(), google = google()
        let auth = make(google, keychain)
        #expect(await auth.retireForeignSession(), "con el mismo cliente no se toca nada")
        #expect(try keychain.read("session") != nil)
        try keychain.write(JSONEncoder().encode(other), account: "client")
        #expect(await auth.retireForeignSession())
        #expect(try keychain.read("session") == nil)
        #expect(await revoked(google) == ["refresh-0"])
    }

    @Test func otroArchivoSinRedSeBorraYSeDice() async throws {
        let keychain = keychainConnected()
        try keychain.write(JSONEncoder().encode(other), account: "client")
        let auth = make(FakeGoogle { _ in throw URLError(.notConnectedToInternet) }, keychain)
        #expect(await auth.retireForeignSession() == false)
        #expect(try keychain.read("session") == nil)
    }

    @Test(arguments: [true, false])
    func desconectarDuranteElCanje(confirmsRevocation: Bool) async throws {
        let google = google(revoke: confirmsRevocation ? 200 : 500), keychain = keychainWithClient()
        let auth = make(google, keychain)
        await google.hold()
        let connecting = Task { try await auth.connect() }
        try await google.waitForRequests(1)
        let gone = Task { try await auth.disconnect() }
        try await Task.sleep(for: .milliseconds(100))
        await google.release()
        #expect(try await gone.value == confirmsRevocation)
        await #expect(throws: (any Error).self) { try await connecting.value }
        #expect(await revoked(google) == ["refresh-1"])
        #expect(try keychain.read("session") == nil)
    }

    @Test func sinCasillasMarcadasSeRetira() async throws {
        let google = FakeGoogle { r in r.url!.path == "/revoke" ? (200, "", [:]) : (200, tokenJSON(scopes: []), [:]) }
        let auth = make(google, keychainWithClient())
        await #expect(throws: GoogleAuth.ConnectError.noPermissions) { try await auth.connect() }
        #expect(await revoked(google) == ["refresh-1"])
    }

    /// Retirar un permiso de la misma cuenta anularía también el nuevo.
    @Test func reconectarSoloRetiraElDeOtraCuenta() async throws {
        let google = google(refresh: "a", address: "uno@example.com"), keychain = keychainWithClient()
        let auth = make(google, keychain)
        try await auth.connect()
        #expect(await auth.accountAddress() == "uno@example.com")

        await google.answer { r in
            r.url!.path.hasSuffix("/profile") ? (200, "{\"emailAddress\":\"uno@example.com\"}", [:]) : (200, tokenJSON(refresh: "b"), [:])
        }
        try await auth.connect()
        #expect(await revoked(google).isEmpty)

        await google.answer { r in
            r.url!.path.hasSuffix("/profile") ? (200, "{\"emailAddress\":\"dos@example.com\"}", [:]) : (200, tokenJSON(refresh: "c"), [:])
        }
        try await auth.connect()
        #expect(await revoked(google) == ["b"])
    }

    @Test func desconectarSinPoderLeerElLlaveroNoSeDaPorHecho() async throws {
        struct Unreadable: KeychainStoring {
            func read(_ account: String) throws -> Data? { throw KeychainError(status: -25308) }
            func write(_ data: Data, account: String) throws {}
            func delete(_ account: String) throws {}
        }
        let auth = GoogleAuth(keychain: Unreadable(), transport: FakeGoogle().transport) { _ in false }
        #expect(try await auth.disconnect() == false)
    }

    @Test func conexionesCalladasNoDejanFueraLaVuelta() async throws {
        let auth = GoogleAuth(keychain: keychainWithClient(), transport: google().transport, timeout: .seconds(8)) { url in
            let r = AuthRequest(url)
            Task {
                await withTaskGroup(of: Void.self) { group in
                    for _ in 0..<32 { group.addTask { _ = await rawHTTP(port: r.port, chunks: []) } }
                    try? await Task.sleep(for: .milliseconds(300))
                    _ = await get(r.port, "/?state=\(r.state)&code=c")
                }
            }
            return true
        }
        try await auth.connect()
    }
}
