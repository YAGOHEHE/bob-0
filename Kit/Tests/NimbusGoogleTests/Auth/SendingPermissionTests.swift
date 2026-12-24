import Foundation
import Testing
@testable import NimbusGoogle

@Suite(.timeLimit(.minutes(1))) struct SendingPermissionTests {
    /// El navegador de mentira: vuelve con un código, o con el error que se le diga.
    private func make(_ google: FakeGoogle, _ keychain: MemoryKeychain, error: String? = nil) -> (GoogleAuth, Box<AuthRequest?>, Box<String>) {
        let seen = Box<AuthRequest?>(nil), page = Box("")
        let auth = GoogleAuth(keychain: keychain, transport: google.transport) { url in
            let r = AuthRequest(url)
            seen.value = r
            Task { page.value = await get(r.port, "/?state=\(r.state)&" + (error.map { "error=\($0)" } ?? "code=c")) ?? "" }
            return true
        }
        return (auth, seen, page)
    }

    private func google(account: String = "yo@example.com", scopes: [GoogleScope] = GoogleScope.allCases) -> FakeGoogle {
        FakeGoogle { request in
            if request.url!.path.hasSuffix("/profile") { return (200, "{\"emailAddress\":\"\(account)\"}", [:]) }
            if request.url!.path == "/revoke" { return (200, "{}", [:]) }
            return (200, tokenJSON(access: "access-new", refresh: "refresh-new", scopes: scopes), [:])
        }
    }

    private func connected(account: String = "yo@example.com") throws -> MemoryKeychain {
        let keychain = keychainWithClient()
        let scopes = GoogleScope.reading.map { "\"\($0.rawValue)\"" }.joined(separator: ",")
        try keychain.write(Data("{\"clientID\":\"\(testClient.clientID)\",\"refreshToken\":\"refresh-0\",\"account\":\"\(account)\",\"scopes\":[\(scopes)]}".utf8), account: "session")
        return keychain
    }

    @Test func sePidenTodosJuntosYSeGuarda() async throws {
        let keychain = try connected(), server = google()
        let (auth, seen, _) = make(server, keychain)
        try await auth.authorizeSending()
        let query = try #require(seen.value).query
        #expect(query["scope"] == GoogleScope.allCases.map(\.rawValue).joined(separator: " "))
        #expect(query["login_hint"] == "yo@example.com")
        #expect(query["include_granted_scopes"] == nil, "Google no lo admite en apps instaladas")
        #expect(await auth.grantedScopes() == Set(GoogleScope.allCases))
        #expect(try await auth.accessToken() == "access-new")
        #expect(await server.requests.allSatisfy { $0.url?.path != "/revoke" })

        // Ya concedido: no se abre el navegador otra vez.
        seen.value = nil
        try await auth.authorizeSending()
        #expect(seen.value == nil)
    }

    /// Rechazar, desmarcar la casilla de enviar o una de leer, o volver con otra cuenta: todo sigue como estaba.
    @Test(arguments: ["rechazo", "sin-enviar", "sin-leer", "otra-cuenta"])
    func siNoSaleBienNoCambiaNada(_ caso: String) async throws {
        let keychain = try connected()
        let before = try keychain.read("session")
        let server = switch caso {
        case "sin-enviar": google(scopes: GoogleScope.reading)
        case "sin-leer": google(scopes: [.gmailCompose, .gmail])
        case "otra-cuenta": google(account: "otra@example.com")
        default: google()
        }
        let (auth, _, page) = make(server, keychain, error: caso == "rechazo" ? "access_denied" : nil)
        let expected: GoogleAuth.ConnectError = caso == "rechazo" ? .denied : caso == "otra-cuenta" ? .otherAccount : .sendNotGranted
        await #expect(throws: expected) { try await auth.authorizeSending() }
        #expect(try keychain.read("session") == before)
        #expect(try await auth.state() == .connected)
        #expect(await auth.grantedScopes() == Set(GoogleScope.reading))
        #expect(await auth.accountAddress() == "yo@example.com")
        // Solo se retira lo de la cuenta ajena: retirar lo de la propia quitaría también el permiso de leer.
        let revoked = await server.requests.filter { $0.url?.path == "/revoke" }.map { form($0)["token"] }
        #expect(revoked == (caso == "otra-cuenta" ? ["refresh-new"] : []))
        if caso == "rechazo" {
            try await Task.sleep(for: .milliseconds(200))
            #expect(page.value.contains("todo sigue como estaba"))
        }
    }

    @Test func sinConexionPreviaNoSePide() async throws {
        let (auth, seen, _) = make(google(), keychainWithClient())
        await #expect(throws: GoogleError.notConnected) { try await auth.authorizeSending() }
        #expect(seen.value == nil)
    }
}
