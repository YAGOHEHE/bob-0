import CryptoKit
import Foundation
import Testing
@testable import NimbusGoogle

/// Todas hablan de verdad con el servidor local por 127.0.0.1; Google es de mentira.
@Suite struct ConnectTests {
    /// Monta un GoogleAuth cuyo «navegador» es la función que se le pasa.
    private func make(_ google: FakeGoogle, keychain: MemoryKeychain = keychainWithClient(), timeout: Duration = .seconds(20),
                      browser: @escaping @Sendable (AuthRequest) async -> Void) -> (GoogleAuth, Box<AuthRequest?>) {
        let seen = Box<AuthRequest?>(nil)
        let auth = GoogleAuth(keychain: keychain, transport: google.transport, timeout: timeout) { url in
            let request = AuthRequest(url)
            seen.value = request
            Task { await browser(request) }
            return true
        }
        return (auth, seen)
    }

    @Test func caminoBueno() async throws {
        let google = FakeGoogle(), keychain = keychainWithClient()
        let page = Box("")
        let (auth, seen) = make(google, keychain: keychain) { r in
            page.value = await get(r.port, "/?state=\(r.state)&code=4%2Fabc&scope=x") ?? ""
        }
        let scopes = try await auth.connect()
        #expect(scopes == Set(GoogleScope.reading))

        let request = try #require(seen.value)
        #expect(request.url.absoluteString.hasPrefix("https://accounts.google.com/o/oauth2/v2/auth?"))
        #expect(request.query["client_id"] == testClient.clientID)
        #expect(request.query["response_type"] == "code")
        #expect(request.query["code_challenge_method"] == "S256")
        #expect(request.query["redirect_uri"] == "http://127.0.0.1:\(request.port)")
        #expect(request.query["scope"] == GoogleScope.reading.map(\.rawValue).joined(separator: " "))

        // Aparte del canje solo se pregunta de quién es la cuenta.
        let sent = await google.requests.filter { $0.url?.path == "/token" }
        #expect(sent.count == 1)
        #expect(sent[0].url?.absoluteString == "https://oauth2.googleapis.com/token")
        let body = form(sent[0])
        #expect(body["grant_type"] == "authorization_code")
        #expect(body["code"] == "4/abc")
        #expect(body["client_secret"] == testClient.clientSecret)
        #expect(body["redirect_uri"] == request.query["redirect_uri"])
        let verifier = try #require(body["code_verifier"])
        #expect((43...128).contains(verifier.count))
        #expect(GoogleAuth.challenge(for: verifier) == request.query["code_challenge"])

        #expect(try await auth.accessToken() == "access-1")
        #expect(await google.requests.filter { $0.url?.path == "/token" }.count == 1)
        #expect(try await auth.state() == .connected)
        let stored = String(decoding: try #require(try keychain.read("session")), as: UTF8.self)
        #expect(stored.contains("refresh-1") && !stored.contains("access-1"))

        try await Task.sleep(for: .milliseconds(300))
        #expect(page.value.hasPrefix("HTTP/1.1 200"))
        #expect(page.value.contains("Permiso recibido"))
        // Terminado el permiso, ya no escucha nadie.
        #expect(await get(request.port, "/") == nil)
    }

    @Test func rutaDesconocidaStateMaloYPeticionATrozos() async throws {
        let google = FakeGoogle()
        let replies = Box<[String]>([])
        let (auth, _) = make(google) { r in
            var out: [String] = []
            out.append(await get(r.port, "/favicon.ico") ?? "")
            out.append(await get(r.port, "/favicon.ico?state=\(r.state)&code=no") ?? "")
            out.append(await get(r.port, "/?state=otro&code=malo") ?? "")
            out.append(await get(r.port, "/?code=sin-state") ?? "")
            out.append(await get(r.port, "/?state=otro&error=access_denied") ?? "")
            out.append(await get(r.port, "/?state=\(r.state)") ?? "")
            out.append(await rawHTTP(port: r.port, chunks: ["POST /?state=\(r.state)&code=no HTTP/1.1\r\n\r\n"]) ?? "")
            replies.value = out
            _ = await rawHTTP(port: r.port, chunks: ["GE", "T /?state=\(r.state)", "&code=bueno HTTP/1.1\r\nHost: 127", ".0.0.1\r\n", "\r\n"])
        }
        try await auth.connect()
        #expect(replies.value.map { String($0.prefix(12)) } == ["HTTP/1.1 404", "HTTP/1.1 404", "HTTP/1.1 400", "HTTP/1.1 400", "HTTP/1.1 400", "HTTP/1.1 400", "HTTP/1.1 404"])
        // Aparte del canje solo se pregunta de quién es la cuenta.
        let sent = await google.requests.filter { $0.url?.path == "/token" }
        #expect(sent.count == 1)
        #expect(form(sent[0])["code"] == "bueno")
    }

    @Test func conexionCalladaNoEstorba() async throws {
        let google = FakeGoogle()
        let (auth, _) = make(google) { r in
            // Como la preconexión de un navegador: abre y no dice nada.
            async let silent = rawHTTP(port: r.port, chunks: [])
            try? await Task.sleep(for: .milliseconds(100))
            _ = await get(r.port, "/?state=\(r.state)&code=c")
            _ = await silent
        }
        try await auth.connect()
    }

    @Test func accesoDenegado() async throws {
        let google = FakeGoogle(), keychain = keychainWithClient()
        let page = Box("")
        let (auth, seen) = make(google, keychain: keychain) { r in
            page.value = await get(r.port, "/?error=access_denied&state=\(r.state)") ?? ""
        }
        await #expect(throws: GoogleAuth.ConnectError.denied) { try await auth.connect() }
        #expect(await google.requests.isEmpty)
        #expect(try keychain.read("session") == nil)
        try await Task.sleep(for: .milliseconds(300))
        #expect(page.value.contains("No se ha dado el permiso"))
        #expect(await get(try #require(seen.value).port, "/") == nil)
    }

    @Test func cancelar() async throws {
        let google = FakeGoogle()
        let (auth, seen) = make(google) { _ in }
        let attempt = Task { try await auth.connect() }
        for _ in 0..<300 where seen.value == nil { try await Task.sleep(for: .milliseconds(10)) }
        let port = try #require(seen.value).port
        await auth.cancelConnect()
        await #expect(throws: GoogleError.cancelled) { try await attempt.value }
        try await Task.sleep(for: .milliseconds(100))
        #expect(await get(port, "/") == nil)
    }

    @Test func cancelarLaTarea() async throws {
        let (auth, seen) = make(FakeGoogle()) { _ in }
        let attempt = Task { try await auth.connect() }
        for _ in 0..<300 where seen.value == nil { try await Task.sleep(for: .milliseconds(10)) }
        attempt.cancel()
        await #expect(throws: GoogleError.cancelled) { try await attempt.value }
    }

    @Test func cancelarAntesDeEmpezarYSegundoIntento() async throws {
        let ports = Box<[UInt16]>([])
        let auth = GoogleAuth(keychain: keychainWithClient(), transport: FakeGoogle().transport) { url in
            let r = AuthRequest(url)
            ports.value = ports.value + [r.port]
            if ports.value.count == 2 { Task { _ = await get(r.port, "/?state=\(r.state)&code=c") } }
            return true
        }
        let early = Task { try await auth.connect() }
        early.cancel()
        await #expect(throws: GoogleError.cancelled) { try await early.value }
        ports.value = []

        let first = Task { try await auth.connect() }
        for _ in 0..<300 where ports.value.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        try await auth.connect()
        await #expect(throws: GoogleError.cancelled) { try await first.value }
    }

    @Test(.timeLimit(.minutes(1))) func topeDeTiempo() async throws {
        let (auth, seen) = make(FakeGoogle(), timeout: .milliseconds(300)) { _ in }
        await #expect(throws: GoogleAuth.ConnectError.timedOut) { try await auth.connect() }
        // Deja de escuchar. El sistema cierra el puerto un instante después: se espera, sin contar cuánto.
        let port = try #require(seen.value).port
        while await get(port, "/") != nil { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func sinPermisosMarcados() async throws {
        let google = FakeGoogle { _ in (200, tokenJSON(scopes: []), [:]) }
        let keychain = keychainWithClient()
        let (auth, _) = make(google, keychain: keychain) { r in _ = await get(r.port, "/?state=\(r.state)&code=c") }
        await #expect(throws: GoogleAuth.ConnectError.noPermissions) { try await auth.connect() }
        #expect(try keychain.read("session") == nil)
    }

    /// Se pide «coursework.me» y Google puede devolver «student-submissions.me»: es el mismo permiso.
    @Test func elPermisoDeTareasConSuOtroNombre() async throws {
        let json = tokenJSON().replacingOccurrences(of: "classroom.coursework.me.readonly", with: "classroom.student-submissions.me.readonly")
        #expect(json.contains("student-submissions"))
        let google = FakeGoogle { _ in (200, json, [:]) }
        let (auth, _) = make(google) { r in _ = await get(r.port, "/?state=\(r.state)&code=c") }
        #expect(try await auth.connect() == Set(GoogleScope.reading))
        #expect(await auth.grantedScopes() == Set(GoogleScope.reading))
    }

    @Test func soloAlgunosPermisos() async throws {
        let google = FakeGoogle { _ in (200, tokenJSON(scopes: [.calendarEvents, .calendarList]), [:]) }
        let (auth, _) = make(google) { r in _ = await get(r.port, "/?state=\(r.state)&code=c") }
        try await auth.connect()
        #expect(await auth.grantedScopes() == [.calendarEvents, .calendarList])
    }

    @Test func fallosAlCanjear() async throws {
        let google = FakeGoogle { _ in (401, "{\"error\":\"invalid_client\"}", [:]) }
        let (auth, _) = make(google) { r in _ = await get(r.port, "/?state=\(r.state)&code=c") }
        await #expect(throws: GoogleAuth.ConnectError.rejected("invalid_client")) { try await auth.connect() }
        await google.answer { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: GoogleError.offline) { try await auth.connect() }
    }

    @Test func sinArchivoOSinNavegador() async throws {
        let none = GoogleAuth(keychain: MemoryKeychain(), transport: FakeGoogle().transport) { _ in true }
        await #expect(throws: GoogleAuth.ConnectError.noClientFile) { try await none.connect() }
        let broken = GoogleAuth(keychain: keychainWithClient(), transport: FakeGoogle().transport) { _ in false }
        await #expect(throws: GoogleAuth.ConnectError.cannotOpenBrowser) { try await broken.connect() }
    }
}
