import CryptoKit
import Foundation
import NimbusCore

/// El permiso de Google: conectar, renovar y desconectar. El token de renovación solo vive en el llavero;
/// el de acceso, solo en memoria.
public actor GoogleAuth: TokenProviding {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    /// Devuelve falso si no se ha podido abrir.
    public typealias BrowserOpener = @Sendable (URL) async -> Bool
    /// El navegador del iPad: abre la dirección y devuelve a la que Google vuelve, con el esquema que se le dice.
    /// Si la persona lo cierra, lanza `GoogleError.cancelled`.
    public typealias WebSession = @Sendable (_ url: URL, _ scheme: String) async throws -> URL

    public enum State: Sendable, Equatable { case notConnected, connected, needsReconnect }

    /// Fallos al conectar. Cancelar lanza `GoogleError.cancelled`; sin red, `GoogleError.offline`.
    public enum ConnectError: Error, Equatable, LocalizedError {
        case noClientFile, cannotListen, cannotOpenBrowser, timedOut, denied, noPermissions
        /// Al pedir el permiso de enviar: falta alguna casilla, o ha vuelto otra cuenta. No cambia nada.
        case sendNotGranted, otherAccount
        /// Google llegó a dar un permiso que no se guarda y no ha confirmado su retirada.
        case notRevoked
        /// En el iPad: la vuelta no es la de este intento, o la cuenta no es la de lo que ya hay guardado.
        case badReturn, notYourAccount
        case refused(String), rejected(String)

        private static var isPad: Bool {
            #if os(iOS)
            true
            #else
            false
            #endif
        }

        public var errorDescription: String? {
            switch self {
            case .noClientFile: Self.isPad ? "Primero pega tu identificador de Google." : "Primero elige el archivo de credenciales de tu proyecto de Google."
            case .cannotListen: "No he podido preparar la vuelta desde el navegador."
            case .cannotOpenBrowser: "No he podido abrir el navegador."
            case .timedOut: "Han pasado 5 minutos sin respuesta. Prueba otra vez."
            case .denied: "No has dado el permiso."
            case .notRevoked: "No se ha conectado, pero Google no ha confirmado la retirada del permiso. Quítalo en myaccount.google.com/permissions."
            case .noPermissions: "No has marcado ningún permiso. Prueba otra vez y marca las casillas."
            case .sendNotGranted: "No se ha añadido el permiso de enviar. Prueba otra vez y deja marcadas todas las casillas."
            case .otherAccount: "Has elegido otra cuenta o no he podido comprobarla. Elige la que tienes conectada."
            case .refused("admin_policy_enforced"): "La administración de tu cuenta no permite este acceso."
            case .refused(let code): "Google no ha dado el permiso (\(code))."
            case .badReturn: "La vuelta de Google no vale. Prueba otra vez."
            case .notYourAccount: "Esa es otra cuenta. Elige la de siempre, o desconecta este iPad antes de cambiar."
            case .rejected("invalid_client"): Self.isPad ? "Google no reconoce el identificador. Cópialo otra vez y pégalo."
                : "Google no reconoce las credenciales. Descarga de nuevo el archivo y elígelo."
            case .rejected: "Google no ha aceptado la conexión. Prueba otra vez."
            }
        }
    }

    private struct Session: Codable {
        var clientID: String
        /// Nil: el permiso caducó o se retiró y hay que volver a conectar.
        var refreshToken: String?
        var scopes: Set<GoogleScope>
        /// La dirección de la cuenta, para enseñarla y para no retirar el permiso equivocado. Nil si no se pudo saber.
        var account: String?
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Double?
        let refresh_token: String?
        let scope: String?
    }

    private static let clientAccount = "client", sessionAccount = "session"
    private static let authorizationEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"
    private static let tokenEndpoint = URL(string: "https://oauth2.googleapis.com/token")!
    private static let revokeEndpoint = URL(string: "https://oauth2.googleapis.com/revoke")!

    private let keychain: any KeychainStoring
    private let transport: Transport
    private let openBrowser: BrowserOpener
    /// Con ella no se escucha en 127.0.0.1: la vuelta llega por el esquema propio.
    private let webSession: WebSession?
    /// Falso en el iPad: Google retira el permiso a todo el proyecto, y el Mac se quedaría fuera.
    private let mayRevoke: Bool
    /// De quién es lo guardado en este aparato. Al conectar, otra cuenta no vale.
    private let expectedAccount: @Sendable () -> String?
    private let now: @Sendable () -> Date
    private let timeout: Duration

    private var access: (token: String, expires: Date, clientID: String)?
    private var renewal: (id: Int, task: Task<String, Error>)?
    private var pending: (id: Int, task: Task<Set<GoogleScope>, Error>)?
    /// Cambia al conectar o desconectar: lo que estuviera en marcha ya no puede guardar nada.
    private var epoch = 0
    private var serial = 0
    /// El Mac, con las cosas ya llevadas a un iPad: retirar en Google vale para los dos, así que lo que se descarta se deja estar.
    public nonisolated let spared = SparedGrant()

    public init(keychain: any KeychainStoring = SystemKeychain(),
                transport: @escaping Transport = GoogleAuth.urlSessionTransport,
                timeout: Duration = .seconds(300),
                now: @escaping @Sendable () -> Date = { Date() },
                mayRevoke: Bool = true,
                webSession: WebSession? = nil,
                expectedAccount: @escaping @Sendable () -> String? = { nil },
                openBrowser: @escaping BrowserOpener) {
        self.keychain = keychain
        self.transport = transport
        self.timeout = timeout
        self.now = now
        self.openBrowser = openBrowser
        self.mayRevoke = mayRevoke
        self.webSession = webSession
        self.expectedAccount = expectedAccount
    }

    /// El permiso del iPad: vuelve por `ASWebAuthenticationSession` y nunca retira nada en Google.
    public static func pad(keychain: any KeychainStoring = SystemKeychain(),
                           transport: @escaping Transport = GoogleAuth.urlSessionTransport,
                           now: @escaping @Sendable () -> Date = { Date() },
                           expectedAccount: @escaping @Sendable () -> String? = { nil },
                           webSession: @escaping WebSession) -> GoogleAuth {
        GoogleAuth(keychain: keychain, transport: transport, now: now, mayRevoke: false, webSession: webSession,
                   expectedAccount: expectedAccount, openBrowser: { _ in false })
    }

    private static let urlSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.urlCache = nil
        config.httpCookieStorage = nil
        return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }()

    public static let urlSessionTransport: Transport = { request in
        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GoogleError.badResponse }
        return (data, http)
    }

    // MARK: Credenciales

    /// No pasa por el actor para que la interfaz pueda llamarlo sin esperar.
    public nonisolated func importClientFile(_ url: URL) throws {
        let client = try ClientFile(contentsOf: url)
        try keychain.write(JSONEncoder().encode(client), account: Self.clientAccount)
    }

    /// El iPad: se pega el identificador del cliente de tipo iOS.
    public nonisolated func importClientID(_ text: String) throws {
        try keychain.write(JSONEncoder().encode(ClientFile.iOS(pasted: text)), account: Self.clientAccount)
    }

    public nonisolated var hasClientFile: Bool { (try? client()) != nil }

    private nonisolated func client() throws -> ClientFile? {
        try keychain.read(Self.clientAccount).flatMap { try? JSONDecoder().decode(ClientFile.self, from: $0) }
    }

    /// Los tokens de otro cliente no sirven: cambiar de archivo equivale a no estar conectado.
    private func session() throws -> (ClientFile, Session)? {
        guard let client = try client(),
              let data = try keychain.read(Self.sessionAccount),
              let session = try? JSONDecoder().decode(Session.self, from: data),
              session.clientID == client.clientID else { return nil }
        return (client, session)
    }

    private func store(_ session: Session) throws {
        try keychain.write(JSONEncoder().encode(session), account: Self.sessionAccount)
    }

    /// Lanza si el llavero falla, para no confundirlo con «sin conectar».
    public func state() throws -> State {
        guard let (_, session) = try session() else { return .notConnected }
        return session.refreshToken == nil ? .needsReconnect : .connected
    }

    public func grantedScopes() -> Set<GoogleScope> {
        (try? session())?.1.scopes ?? []
    }

    public func accountAddress() -> String? {
        (try? session())?.1.account
    }

    private func storedSession() -> Session? {
        (try? keychain.read(Self.sessionAccount)).flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
    }

    /// Los tokens de un cliente que ya no es el elegido no sirven: se borran y se retira su permiso.
    /// Devuelve falso si había algo que retirar y Google no lo ha confirmado.
    @discardableResult
    public func retireForeignSession() async -> Bool {
        guard let client = try? client(), let old = storedSession(), old.clientID != client.clientID else { return true }
        do { try keychain.delete(Self.sessionAccount) } catch { return false }
        guard let token = old.refreshToken, !spared.applies else { return true }
        return await revoke(token)
    }

    // MARK: Conectar

    /// Abre el navegador, espera la vuelta y guarda el permiso. Devuelve lo que la persona ha concedido.
    /// Un segundo intento cancela el anterior.
    @discardableResult
    public func connect() async throws -> Set<GoogleScope> {
        try await run { try await self.authorize(upgrading: false) }
    }

    /// Pide además el permiso de enviar. Google no admite ampliar permisos en apps instaladas, así que se piden todos juntos.
    /// Solo se guarda si es la misma cuenta y no falta ninguno de los de antes; si no, todo sigue como estaba.
    public func authorizeSending() async throws {
        guard let (_, current) = try session() else { throw GoogleError.notConnected }
        guard current.refreshToken != nil else { throw GoogleError.needsReconnect }
        guard !current.scopes.contains(.gmailCompose) else { return }
        _ = try await run { try await self.authorize(upgrading: true) }
    }

    private func run(_ work: @escaping @Sendable () async throws -> Set<GoogleScope>) async throws -> Set<GoogleScope> {
        pending?.task.cancel()
        serial += 1
        let id = serial
        let task = Task { try await work() }
        pending = (id, task)
        defer { if pending?.id == id { pending = nil } }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    public func cancelConnect() {
        pending?.task.cancel()
    }

    private func authorize(upgrading: Bool) async throws -> Set<GoogleScope> {
        guard let client = try client() else { throw ConnectError.noClientFile }
        let base = upgrading ? try session()?.1 : nil
        if upgrading, base?.refreshToken == nil { throw GoogleError.notConnected }
        // Sin saber de quién es la cuenta de ahora no se podría comprobar que vuelve la misma.
        var owner = base?.account
        if upgrading, owner == nil { owner = await address(of: try await accessToken()) }
        if upgrading, owner == nil { throw ConnectError.otherAccount }
        let wanted = upgrading ? GoogleScope.allCases : GoogleScope.reading
        let state = Self.randomString(), verifier = Self.randomString()
        var query = [
            URLQueryItem(name: "client_id", value: client.clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: wanted.map(\.rawValue).joined(separator: " ")),
            URLQueryItem(name: "code_challenge", value: Self.challenge(for: verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
        ]
        if let owner { query.append(URLQueryItem(name: "login_hint", value: owner)) }
        let (code, redirect) = if let webSession {
            try await webReturn(webSession, client: client, state: state, query: query)
        } else {
            try await loopbackReturn(upgrading: upgrading, state: state, query: query)
        }

        try Self.checkCancelled()
        var form = ["grant_type": "authorization_code", "code": code, "code_verifier": verifier,
                    "redirect_uri": redirect, "client_id": client.clientID]
        form["client_secret"] = client.clientSecret
        // Tarea aparte, que no se cancela: si Google da los tokens y nadie los recoge, el permiso queda vivo y no se puede retirar.
        let body = form
        let (data, response) = try await Task { try await self.send(Self.tokenEndpoint, form: body) }.value
        guard response.statusCode == 200 else {
            try Self.checkCancelled()
            if let error = Self.oauthError(data), response.statusCode < 500 { throw ConnectError.rejected(error) }
            throw Self.httpError(response)
        }
        guard let tokens = try? JSONDecoder().decode(TokenResponse.self, from: data),
              let refresh = tokens.refresh_token else { throw GoogleError.badResponse }
        // Se miran los concedidos: Google deja desmarcar uno a uno.
        let scopes = Self.scopes(tokens.scope)
        let account = scopes.isEmpty ? nil : await Task { await self.address(of: tokens.access_token) }.value

        let previous = storedSession()
        do {
            try Self.checkCancelled()
            guard !scopes.isEmpty else { throw ConnectError.noPermissions }
            if upgrading {
                // Si mientras tanto se ha desconectado o cambiado de cuenta, esto ya no es una ampliación.
                guard previous?.refreshToken != nil, previous?.clientID == client.clientID else { throw GoogleError.notConnected }
                guard let account, let owner, account.lowercased() == owner.lowercased() else { throw ConnectError.otherAccount }
                guard scopes.isSuperset(of: (previous?.scopes ?? []).union([.gmailCompose])) else { throw ConnectError.sendNotGranted }
                // Las lecturas en marcha siguen valiendo: es la misma cuenta.
                renewal = nil
            } else {
                if let expected = expectedAccount(), let account, account.lowercased() != expected.lowercased() {
                    throw ConnectError.notYourAccount
                }
                epoch += 1
                renewal?.task.cancel(); renewal = nil
            }
            try store(Session(clientID: client.clientID, refreshToken: refresh, scopes: scopes, account: account))
            access = (tokens.access_token, expiry(tokens), client.clientID)
        } catch {
            guard await discard(refresh, account: account) else { throw ConnectError.notRevoked }
            throw error
        }
        // El permiso anterior solo se retira si es de otra cuenta: retirar uno de la misma anularía también el nuevo.
        // Con un iPad tampoco: allí sigue la cuenta de antes, y nadie ha dicho que se desconecte.
        if let old = previous?.refreshToken, old != refresh, let before = previous?.account, let account, before != account, !spared.applies {
            _ = await revoke(old)
        }
        return scopes
    }

    private static func authorizationURL(_ query: [URLQueryItem], redirect: String) -> URL {
        var url = URLComponents(string: authorizationEndpoint)!
        var query = query
        query.insert(URLQueryItem(name: "redirect_uri", value: redirect), at: 1)
        url.queryItems = query
        return url.url!
    }

    /// El Mac: el navegador de la persona y un servidor que solo escucha en este equipo.
    private func loopbackReturn(upgrading: Bool, state: String, query: [URLQueryItem]) async throws -> (code: String, redirect: String) {
        let server = upgrading
            ? LoopbackServer(state: state, refusedText: "No se envía nada y todo sigue como estaba. Puedes cerrar esta pestaña y volver a la app.")
            : LoopbackServer(state: state)
        defer { server.cancel() }

        return try await withTaskCancellationHandler {
            let port: UInt16
            do { port = try await server.start(timeout: timeout) }
            catch {
                if Task.isCancelled { throw GoogleError.cancelled }
                throw ConnectError.cannotListen
            }
            try Self.checkCancelled()
            let redirect = "http://127.0.0.1:\(port)"
            guard await openBrowser(Self.authorizationURL(query, redirect: redirect)) else { throw ConnectError.cannotOpenBrowser }
            switch await server.wait() {
            case .code(let code): return (code, redirect)
            case .refused("access_denied"): throw ConnectError.denied
            case .refused(let error): throw ConnectError.refused(error)
            case .timedOut: throw ConnectError.timedOut
            case .cancelled: throw GoogleError.cancelled
            case .failed: throw ConnectError.cannotListen
            }
        } onCancel: { server.cancel() }
    }

    /// El iPad: la sesión web del sistema, que entrega la vuelta solo a la app que la pidió.
    private func webReturn(_ session: WebSession, client: ClientFile, state: String,
                           query: [URLQueryItem]) async throws -> (code: String, redirect: String) {
        guard let scheme = client.callbackScheme else { throw ConnectError.rejected("invalid_client") }
        let redirect = "\(scheme):/oauth2redirect"
        let back: URL
        do { back = try await session(Self.authorizationURL(query, redirect: redirect), scheme) }
        catch {
            if Task.isCancelled || error is CancellationError || error as? GoogleError == .cancelled { throw GoogleError.cancelled }
            throw ConnectError.cannotOpenBrowser
        }
        try Self.checkCancelled()
        guard let parts = URLComponents(url: back, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == scheme.lowercased(), parts.path == "/oauth2redirect" else { throw ConnectError.badReturn }
        switch OAuthReturn.read(parts.queryItems ?? [], state: state) {
        case .code(let code): return (code, redirect)
        case .refused("access_denied"): throw ConnectError.denied
        case .refused(let error): throw ConnectError.refused(error)
        case .invalid: throw ConnectError.badReturn
        }
    }

    /// Retira un permiso recién dado que no se va a guardar. Si hay otro vivo que puede ser de la misma cuenta, no se toca:
    /// Google retira el permiso entero, no un token suelto.
    private func discard(_ token: String, account: String?) async -> Bool {
        if let current = storedSession(), current.refreshToken != nil {
            guard let a = current.account, let account, a != account else { return true }
        }
        if spared.applies { return true }
        return await revoke(token)
    }

    private func revoke(_ token: String) async -> Bool {
        // Si ya no valía, no queda nada que retirar.
        await revocation(of: token) != .unconfirmed
    }

    private enum Revocation { case done, alreadyInvalid, unconfirmed }

    /// Tarea aparte: que se cancele quien llama no debe dejar el permiso vivo.
    /// Con `mayRevoke` falso no sale nada hacia Google, lo pida quien lo pida.
    private func revocation(of token: String) async -> Revocation {
        guard mayRevoke else { return .done }
        return await Task {
            guard let (body, response) = try? await self.send(Self.revokeEndpoint, form: ["token": token]) else { return .unconfirmed }
            if response.statusCode == 200 { return .done }
            return Self.oauthError(body) == "invalid_token" ? .alreadyInvalid : .unconfirmed
        }.value
    }

    /// La dirección de la cuenta, con los permisos ya pedidos: la del perfil de Gmail o la del calendario principal.
    private func address(of accessToken: String) async -> String? {
        struct Answer: Decodable { let emailAddress: String?; let id: String? }
        for url in ["https://gmail.googleapis.com/gmail/v1/users/me/profile",
                    "https://www.googleapis.com/calendar/v3/users/me/calendarList/primary"] {
            var request = URLRequest(url: URL(string: url)!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue(ClientIdentity.userAgent, forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await transport(request), response.statusCode == 200,
                  let answer = try? JSONDecoder().decode(Answer.self, from: data),
                  let address = answer.emailAddress ?? answer.id, address.contains("@") else { continue }
            return address
        }
        return nil
    }

    // MARK: Tokens

    public func accessToken() async throws -> String {
        guard let (client, session) = try session() else { throw GoogleError.notConnected }
        guard let refresh = session.refreshToken else { throw GoogleError.needsReconnect }
        // Un minuto de margen para que no caduque por el camino.
        if let access, access.clientID == client.clientID, access.expires > now().addingTimeInterval(60) { return access.token }
        if let renewal { return try await renewal.task.value }
        serial += 1
        let id = serial, started = epoch
        let task = Task { try await self.renew(client: client, session: session, refresh: refresh, id: id, started: started) }
        renewal = (id, task)
        return try await task.value
    }

    public func invalidate(_ token: String) {
        // Si ya hay uno nuevo, el 401 era del viejo y no se toca.
        if access?.token == token { access = nil }
    }

    private func renew(client: ClientFile, session: Session, refresh: String, id: Int, started: Int) async throws -> String {
        defer { if renewal?.id == id { renewal = nil } }
        var form = ["grant_type": "refresh_token", "refresh_token": refresh, "client_id": client.clientID]
        form["client_secret"] = client.clientSecret
        let (data, response) = try await send(Self.tokenEndpoint, form: form)
        // Si mientras tanto se ha desconectado, no se guarda ni se entrega nada.
        guard epoch == started else { throw GoogleError.notConnected }
        // Se ha ampliado el permiso entretanto: la respuesta del token viejo no puede pisar el nuevo.
        if let stored = storedSession(), stored.refreshToken != refresh, let access { return access.token }

        var session = session
        guard response.statusCode == 200 else {
            if let error = Self.oauthError(data), ["invalid_grant", "invalid_client", "unauthorized_client"].contains(error) {
                session.refreshToken = nil
                access = nil
                try store(session)
                throw GoogleError.needsReconnect
            }
            throw Self.httpError(response)
        }
        guard let tokens = try? JSONDecoder().decode(TokenResponse.self, from: data) else { throw GoogleError.badResponse }
        let scopes = tokens.scope.map(Self.scopes) ?? session.scopes
        let newRefresh = tokens.refresh_token ?? refresh
        if scopes != session.scopes || newRefresh != refresh {
            session.scopes = scopes
            session.refreshToken = newRefresh
            try store(session)
        }
        access = (tokens.access_token, expiry(tokens), client.clientID)
        return tokens.access_token
    }

    // MARK: Desconectar

    /// Borra los tokens del llavero y retira el permiso en Google. El borrado no depende de la red.
    /// Devuelve falso si Google no ha confirmado la retirada: hay que decirlo y mandar a myaccount.google.com/permissions.
    @discardableResult
    public func disconnect() async throws -> Bool {
        let connecting = pending?.task
        connecting?.cancel()
        epoch += 1
        renewal?.task.cancel(); renewal = nil
        access = nil
        var token: String?, unreadable = false
        do { token = try keychain.read(Self.sessionAccount).flatMap { try? JSONDecoder().decode(Session.self, from: $0) }?.refreshToken }
        catch { unreadable = true }
        // Primero se borra: aunque se cierre la app a mitad, aquí no queda nada.
        try keychain.delete(Self.sessionAccount)
        // Sin poder leerlo no se sabe qué había, así que no se da por retirado. Quien no retira nada no tiene nada que confirmar.
        var confirmed = !unreadable || !mayRevoke
        if let token { confirmed = await revoke(token) }
        // Un canje en marcha retira lo que reciba: se espera para saber si lo ha conseguido.
        if case .failure(let error) = await connecting?.result, error as? ConnectError == .notRevoked { confirmed = false }
        return confirmed
    }

    /// «He perdido el iPad»: retira el permiso en Google, que es el de los dos, sin olvidar la cuenta: aquí queda pidiendo
    /// volver a conectar. Si Google no lo confirma no se toca nada, para poder repetirlo. Sin un permiso que valga aquí
    /// no se puede dejar fuera al iPad, que tiene el suyo: lanza `needsReconnect` en vez de darlo por hecho.
    public func revokeKeepingAccount() async throws -> Bool {
        // El iPad no puede dejar fuera al otro: ni sale nada hacia Google ni se olvida su permiso.
        guard mayRevoke else { return false }
        guard var session = try keychain.read(Self.sessionAccount).flatMap({ try? JSONDecoder().decode(Session.self, from: $0) }),
              let token = session.refreshToken else { throw GoogleError.needsReconnect }
        let answer = await revocation(of: token)
        guard answer != .unconfirmed else { return false }
        pending?.task.cancel()
        epoch += 1
        renewal?.task.cancel(); renewal = nil
        access = nil
        session.refreshToken = nil
        try store(session)
        if answer == .alreadyInvalid { throw GoogleError.needsReconnect }
        return true
    }

    /// Para «borrar datos»: olvida también el archivo de credenciales. Llama antes a `disconnect()`.
    public nonisolated func forgetClientFile() throws {
        try keychain.delete(Self.clientAccount)
    }

    // MARK: Utilidades

    private func send(_ url: URL, form: [String: String]) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(ClientIdentity.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = Data(form.map { "\(Self.formEncode($0.key))=\(Self.formEncode($0.value))" }.sorted().joined(separator: "&").utf8)
        do { return try await transport(request) }
        catch let error as GoogleError { throw error }
        catch is CancellationError { throw GoogleError.cancelled }
        catch let error as URLError { throw error.code == .cancelled ? GoogleError.cancelled : GoogleError.offline }
        catch { throw GoogleError.offline }
    }

    private func expiry(_ tokens: TokenResponse) -> Date {
        now().addingTimeInterval(tokens.expires_in ?? 3600)
    }

    private static func formEncode(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"))!
    }

    private static func checkCancelled() throws {
        if Task.isCancelled { throw GoogleError.cancelled }
    }

    private static func scopes(_ list: String?) -> Set<GoogleScope> {
        Set((list ?? "").split(separator: " ").compactMap { GoogleScope(granted: String($0)) })
    }

    private static func oauthError(_ data: Data) -> String? {
        struct Body: Decodable { let error: String }
        return (try? JSONDecoder().decode(Body.self, from: data))?.error
    }

    private static func httpError(_ response: HTTPURLResponse) -> GoogleError {
        response.statusCode == 429
            ? .rateLimited(retryAfter: response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init))
            : .server(status: response.statusCode)
    }

    /// 32 bytes al azar en base64url: 43 caracteres, el mínimo que admite PKCE.
    static func randomString() -> String {
        var generator = SystemRandomNumberGenerator()
        return base64URL(Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }

    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// Cuándo un permiso que sobra se deja sin retirar. Lo pone quien monta la app.
public final class SparedGrant: @unchecked Sendable {
    private let lock = NSLock()
    private var check: @Sendable () -> Bool = { false }
    public var applies: Bool { lock.withLock { check }() }
    public func when(_ check: @escaping @Sendable () -> Bool) { lock.withLock { self.check = check } }
}
