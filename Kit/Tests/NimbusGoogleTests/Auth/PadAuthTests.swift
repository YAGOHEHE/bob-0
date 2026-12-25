import Foundation
import Security
import Testing
@testable import NimbusGoogle

/// Se borra, pero no se deja leer.
private struct LockedKeychain: KeychainStoring {
    func read(_ account: String) throws -> Data? { throw KeychainError(status: errSecInteractionNotAllowed) }
    func write(_ data: Data, account: String) throws { throw KeychainError(status: errSecInteractionNotAllowed) }
    func delete(_ account: String) throws {}
}

/// El permiso del iPad, con un Google y una sesión web de mentira.
@Suite struct PadAuthTests {
    private static let iOSClient = ClientFile(clientID: "id-de-prueba.apps.googleusercontent.com", clientSecret: nil)
    private static let scheme = "com.googleusercontent.apps.id-de-prueba"

    private func google(account: String = "b@example.com", scopes: [GoogleScope] = GoogleScope.reading) -> FakeGoogle {
        FakeGoogle { request in
            if request.url!.path.hasSuffix("/profile") { return (200, "{\"emailAddress\":\"\(account)\"}", [:]) }
            return (200, tokenJSON(refresh: "refresh-1", scopes: scopes), [:])
        }
    }

    /// Sesión web que vuelve bien, con el `state` que le han pedido.
    private static let goodReturn: GoogleAuth.WebSession = { url, scheme in
        URL(string: "\(scheme):/oauth2redirect?state=\(AuthRequest(url).state)&code=4%2Fabc")!
    }

    private func keychain(account: String? = "a@example.com") throws -> MemoryKeychain {
        let keychain = MemoryKeychain(["client": try JSONEncoder().encode(Self.iOSClient)])
        let scopes = GoogleScope.reading.map { "\"\($0.rawValue)\"" }.joined(separator: ",")
        let owner = account.map { ",\"account\":\"\($0)\"" } ?? ""
        try keychain.write(Data("{\"clientID\":\"\(Self.iOSClient.clientID)\",\"refreshToken\":\"refresh-0\",\"scopes\":[\(scopes)]\(owner)}".utf8),
                           account: "session")
        return keychain
    }

    private func revocations(_ google: FakeGoogle) async -> Int {
        await google.requests.filter { $0.url?.path == "/revoke" }.count
    }

    // MARK: El iPad nunca retira nada en Google (retirarlo dejaría fuera al Mac)

    @Test func desconectarBorraLoSuyoYNoRetiraNada() async throws {
        let google = google(), keychain = try keychain()
        let auth = GoogleAuth.pad(keychain: keychain, transport: google.transport, webSession: Self.goodReturn)
        #expect(try await auth.disconnect())
        #expect(try keychain.read("session") == nil)
        #expect(try keychain.read("client") != nil)
        #expect(await revocations(google) == 0)
    }

    /// «He perdido el iPad» es del Mac: pedido aquí, ni sale nada ni se olvida el permiso.
    @Test func hePerdidoElIPadNoRetiraNadaDesdeElIPad() async throws {
        let google = google(), keychain = try keychain()
        let auth = GoogleAuth.pad(keychain: keychain, transport: google.transport, webSession: Self.goodReturn)
        #expect(try await !auth.revokeKeepingAccount())
        #expect(try await auth.state() == .connected)
        #expect(await google.requests.isEmpty)
    }

    @Test func cambiarDeIdentificadorNoRetiraNada() async throws {
        let google = google(), keychain = try keychain()
        let auth = GoogleAuth.pad(keychain: keychain, transport: google.transport, webSession: Self.goodReturn)
        try auth.importClientID("otro-cliente.apps.googleusercontent.com")
        #expect(await auth.retireForeignSession())
        #expect(try keychain.read("session") == nil)
        #expect(await revocations(google) == 0)
    }

    @Test func cambiarDeCuentaNoRetiraLaAnterior() async throws {
        let google = google(account: "b@example.com"), keychain = try keychain(account: "a@example.com")
        let auth = GoogleAuth.pad(keychain: keychain, transport: google.transport, webSession: Self.goodReturn)
        _ = try await auth.connect()
        #expect(await auth.accountAddress() == "b@example.com")
        #expect(await revocations(google) == 0)
    }

    @Test func unPermisoQueNoSeGuardaTampocoSeRetira() async throws {
        let google = google(scopes: []), keychain = MemoryKeychain(["client": try JSONEncoder().encode(Self.iOSClient)])
        let auth = GoogleAuth.pad(keychain: keychain, transport: google.transport, webSession: Self.goodReturn)
        await #expect(throws: GoogleAuth.ConnectError.noPermissions) { try await auth.connect() }
        #expect(try keychain.read("session") == nil)
        #expect(await revocations(google) == 0)
    }

    @Test func otraCuentaQueLaDelCuadernoNoEntra() async throws {
        let google = google(account: "b@example.com"), keychain = MemoryKeychain(["client": try JSONEncoder().encode(Self.iOSClient)])
        let auth = GoogleAuth.pad(keychain: keychain, transport: google.transport,
                                  expectedAccount: { "a@example.com" }, webSession: Self.goodReturn)
        await #expect(throws: GoogleAuth.ConnectError.notYourAccount) { try await auth.connect() }
        #expect(try keychain.read("session") == nil)
        #expect(await revocations(google) == 0)
    }

    /// Aunque el llavero no se deje leer: aquí no hay nada que confirmar ni que mandar a quitar en la web de Google.
    @Test func desconectarSinPoderLeerElLlaveroNoPideRetirarNada() async throws {
        let google = google(), locked = LockedKeychain()
        #expect(try await GoogleAuth.pad(keychain: locked, transport: google.transport, webSession: Self.goodReturn).disconnect())
        #expect(try await !GoogleAuth(keychain: locked, transport: google.transport, openBrowser: { _ in false }).disconnect())
        #expect(await google.requests.isEmpty)
    }

    /// Para que las de arriba no pasen en falso: el mismo recorrido, con permiso para retirar, sí retira.
    @Test func elMacSigueRetirando() async throws {
        let google = google(), keychain = try keychain()
        let auth = GoogleAuth(keychain: keychain, transport: google.transport, openBrowser: { _ in false })
        _ = try await auth.disconnect()
        #expect(await revocations(google) == 1)
    }

    // MARK: La vuelta por la sesión web

    @Test func entraSinClaveSecretaYPorSuEsquema() async throws {
        let google = google(), keychain = MemoryKeychain(), seen = Box<(URL, String)?>(nil)
        let auth = GoogleAuth.pad(keychain: keychain, transport: google.transport) { url, scheme in
            seen.value = (url, scheme)
            return try await Self.goodReturn(url, scheme)
        }
        await #expect(throws: GoogleAuth.ConnectError.noClientFile) { try await auth.connect() }
        try auth.importClientID("  \"id-de-prueba.apps.googleusercontent.com\"\n")
        #expect(try await auth.connect() == Set(GoogleScope.reading))
        #expect(try await auth.state() == .connected)

        let (url, scheme) = try #require(seen.value)
        let request = AuthRequest(url)
        #expect(scheme == Self.scheme)
        #expect(request.query["redirect_uri"] == "\(Self.scheme):/oauth2redirect")
        #expect(request.query["code_challenge_method"] == "S256")
        let body = form(try #require(await google.requests.first { $0.url?.path == "/token" }))
        #expect(body["client_secret"] == nil)
        #expect(body["code"] == "4/abc")
        #expect(body["redirect_uri"] == request.query["redirect_uri"])
        #expect(GoogleAuth.challenge(for: try #require(body["code_verifier"])) == request.query["code_challenge"])
    }

    @Test(arguments: [
        ("com.googleusercontent.apps.id-de-prueba:/oauth2redirect?state=S&error=access_denied", GoogleAuth.ConnectError.denied),
        ("com.googleusercontent.apps.id-de-prueba:/oauth2redirect?state=otro&code=x", .badReturn),
        ("com.googleusercontent.apps.id-de-prueba:/oauth2redirect?state=S", .badReturn),
        ("com.googleusercontent.apps.id-de-prueba:/otra?state=S&code=x", .badReturn),
        ("https://example.com/oauth2redirect?state=S&code=x", .badReturn),
    ])
    func unaVueltaMalaNoCanjeaNada(back: String, error: GoogleAuth.ConnectError) async throws {
        let google = google(), keychain = MemoryKeychain(["client": try JSONEncoder().encode(Self.iOSClient)])
        let auth = GoogleAuth.pad(keychain: keychain, transport: google.transport) { url, _ in
            URL(string: back.replacingOccurrences(of: "state=S", with: "state=\(AuthRequest(url).state)"))!
        }
        await #expect(throws: error) { try await auth.connect() }
        #expect(await google.requests.isEmpty)
    }

    @Test func cerrarLaSesionWebEsCancelar() async throws {
        let auth = GoogleAuth.pad(keychain: MemoryKeychain(["client": try JSONEncoder().encode(Self.iOSClient)]),
                                  transport: google().transport) { _, _ in throw GoogleError.cancelled }
        await #expect(throws: GoogleError.cancelled) { try await auth.connect() }
    }

    // MARK: El identificador pegado

    @Test func identificadorPegado() throws {
        let id = "123-abc-d.apps.googleusercontent.com"
        #expect(try ClientFile.iOS(pasted: " «\(id)» ") == ClientFile(clientID: id, clientSecret: nil))
        // La forma del revés, que Google llama «iOS URL scheme».
        #expect(try ClientFile.iOS(pasted: "com.googleusercontent.apps.123-abc-d").clientID == id)
        #expect(try ClientFile.iOS(pasted: id).callbackScheme == "com.googleusercontent.apps.123-abc-d")
    }

    @Test(arguments: [
        ("  \n", ClientFile.Failure.emptyID),
        ("GOCSPX-inventado", .secretPasted),
        ("hola", .notClientID),
        (".apps.googleusercontent.com", .notClientID),
        ("con espacio.apps.googleusercontent.com", .notClientID),
        ("a/b.apps.googleusercontent.com", .notClientID),
        // Un guion bajo no vale en un esquema de dirección.
        ("a_b.apps.googleusercontent.com", .notClientID),
        ("123.apps.googleusercontent.com.example.com", .notClientID),
    ])
    func identificadorMalPegado(text: String, failure: ClientFile.Failure) {
        #expect(throws: failure) { try ClientFile.iOS(pasted: text) }
        #expect(failure.errorDescription?.isEmpty == false)
    }

    // MARK: Llavero (solo lo que se le pediría; no se toca ninguno)

    @Test func elLlaveroDiceElGrupoYQueNoSalgaDelAparato() {
        let pad = SystemKeychain(service: "prueba", group: "equipo.inventado.app",
                                 accessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        #expect(pad.query("session")[kSecAttrAccessGroup as String] as? String == "equipo.inventado.app")
        #expect(pad.values(Data())[kSecAttrAccessible as String] as? String == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        let mac = SystemKeychain(service: "prueba")
        #expect(mac.query("session")[kSecAttrAccessGroup as String] == nil)
        #expect(mac.values(Data())[kSecAttrAccessible as String] == nil)
    }
}
