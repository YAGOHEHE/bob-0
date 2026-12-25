import Foundation
import Testing
@testable import NimbusGoogle

/// Con las cosas ya llevadas a un iPad: lo que se retira en Google vale para los dos.
@Suite struct OtherDeviceTests {
    private func google(revoke: Int = 200) -> FakeGoogle {
        FakeGoogle { r in r.url!.path == "/revoke" ? (revoke, "", [:]) : (200, tokenJSON(scopes: []), [:]) }
    }
    private func make(_ google: FakeGoogle, _ keychain: MemoryKeychain, open: @escaping GoogleAuth.BrowserOpener = { _ in false }) -> GoogleAuth {
        GoogleAuth(keychain: keychain, transport: google.transport, openBrowser: open)
    }
    private func revocations(_ google: FakeGoogle) async -> Int { await google.requests.filter { $0.url?.path == "/revoke" }.count }

    /// El cliente cambia: el permiso viejo se borra de aquí y, con un iPad, no se retira.
    @Test(arguments: [false, true]) func clienteCambiado(hasPad: Bool) async throws {
        let server = google(), keychain = keychainConnected()
        try keychain.write(JSONEncoder().encode(ClientFile(clientID: "otro.apps.googleusercontent.com", clientSecret: nil)), account: "client")
        let auth = make(server, keychain)
        auth.spared.when { hasPad }
        #expect(await auth.retireForeignSession())
        #expect(try keychain.read("session") == nil)
        #expect(await revocations(server) == (hasPad ? 0 : 1))
    }

    /// Un permiso que llega y no se guarda, por venir sin casillas marcadas.
    @Test(arguments: [false, true]) func permisoDescartado(hasPad: Bool) async throws {
        let server = google()
        let auth = make(server, keychainWithClient()) { url in
            let request = AuthRequest(url)
            Task { _ = await get(request.port, "/?code=c&state=\(request.state)") }
            return true
        }
        auth.spared.when { hasPad }
        await #expect(throws: (any Error).self) { try await auth.connect() }
        #expect(await revocations(server) == (hasPad ? 0 : 1))
    }

    /// «He perdido el iPad»: se retira aunque haya iPad, y aquí queda pidiendo volver a conectar.
    @Test func ipadPerdido() async throws {
        let server = google(), keychain = keychainConnected()
        let auth = make(server, keychain)
        auth.spared.when { true }
        #expect(try await auth.revokeKeepingAccount())
        #expect(await revocations(server) == 1)
        #expect(try await auth.state() == .needsReconnect)
        #expect(!String(decoding: try #require(try keychain.read("session")), as: UTF8.self).contains("refresh-0"))
    }

    /// Otra cuenta en el Mac: la de antes sigue en el iPad y nadie ha dicho que se desconecte.
    @Test(arguments: [false, true]) func otraCuenta(hasPad: Bool) async throws {
        let server = FakeGoogle { r in
            r.url!.path.hasSuffix("/profile") ? (200, "{\"emailAddress\":\"dos@example.com\"}", [:]) : (200, tokenJSON(refresh: "nuevo"), [:])
        }
        let keychain = keychainWithClient()
        let scopes = GoogleScope.reading.map { "\"\($0.rawValue)\"" }.joined(separator: ",")
        try keychain.write(Data("{\"clientID\":\"\(testClient.clientID)\",\"refreshToken\":\"viejo\",\"scopes\":[\(scopes)],\"account\":\"uno@example.com\"}".utf8), account: "session")
        let auth = make(server, keychain) { url in
            let request = AuthRequest(url)
            Task { _ = await get(request.port, "/?code=c&state=\(request.state)") }
            return true
        }
        auth.spared.when { hasPad }
        try await auth.connect()
        #expect(await auth.accountAddress() == "dos@example.com")
        #expect(await revocations(server) == (hasPad ? 0 : 1))
    }

    /// Desconectar sí retira, también con un iPad: la app avisa antes de que son los dos.
    @Test func desconectarRetiraLosDos() async throws {
        let server = google()
        let auth = make(server, keychainConnected())
        auth.spared.when { true }
        #expect(try await auth.disconnect())
        #expect(await revocations(server) == 1)
    }

    /// Sin un permiso que valga en el Mac, el del iPad sigue vivo: no se da por retirado.
    @Test func ipadPerdidoSinPermisoAqui() async throws {
        let none = make(google(), keychainWithClient())
        await #expect(throws: GoogleError.needsReconnect) { try await none.revokeKeepingAccount() }

        let server = FakeGoogle { _ in (400, "{\"error\":\"invalid_token\"}", [:]) }
        let expired = make(server, keychainConnected())
        await #expect(throws: GoogleError.needsReconnect) { try await expired.revokeKeepingAccount() }
        #expect(try await expired.state() == .needsReconnect)
    }

    @Test func ipadPerdidoSinConfirmacion() async throws {
        let server = google(revoke: 500), keychain = keychainConnected()
        let auth = make(server, keychain)
        #expect(try await auth.revokeKeepingAccount() == false)
        #expect(try await auth.state() == .connected, "se puede repetir")
    }
}
