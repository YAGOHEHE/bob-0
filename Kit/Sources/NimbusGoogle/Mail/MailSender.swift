import Foundation
import NimbusCore

/// Por qué no se ha enviado, o que no se sabe. Ningún texto lleva direcciones, asuntos ni tokens.
public enum MailSendFailure: Error, Equatable, Sendable {
    case needsPermission, needsReconnect, offline
    /// Seguro que no ha salido. El texto es para enseñar.
    case notSent(String)
    /// Se cortó después de entregarlo y no se sabe si salió.
    case unknown
}

/// Lo único de la app que escribe en Google: responder dentro de un hilo de Gmail.
/// Crea un borrador y lo envía con `drafts.send`, que se llama como mucho una vez por envío y nunca se repite.
public struct MailSender: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    private let tokens: any TokenProviding
    private let transport: Transport

    public init(tokens: any TokenProviding, transport: @escaping Transport = MailSender.urlSessionTransport) {
        self.tokens = tokens
        self.transport = transport
    }

    /// No sigue redirecciones: repetirían el envío en otra dirección.
    private static let session = GoogleReader.privateSession()

    public static let urlSessionTransport: Transport = { request in
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GoogleError.badResponse }
        return (data, http)
    }

    private static let base = ["gmail", "v1", "users", "me"]
    private static let failed = "No se ha podido enviar. No ha salido nada."

    /// - Parameters:
    ///   - messageID: el id de Gmail del mensaje al que se responde.
    ///   - expected: a quién cree la persona que escribe. Si la respuesta fuera a otra dirección, no sale.
    public func send(threadID: String, messageID: String, text: String, to expected: [String]? = nil) async throws {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw MailSendFailure.notSent("No hay nada escrito.") }
        var draftID: String?
        do {
            _ = try await token()
            guard await tokens.grantedScopes().contains(.gmailCompose) else { throw MailSendFailure.needsPermission }
            let original = try await original(messageID: messageID, threadID: threadID)
            if let expected, Set(ReplyMessage.recipients(original).map { $0.lowercased() }) != Set(expected.map { $0.lowercased() }) {
                throw MailSendFailure.notSent("Ese correo pide la respuesta en otra dirección. Contesta desde Gmail.")
            }
            guard let message = ReplyMessage.build(to: original, text: text) else {
                throw MailSendFailure.notSent("No encuentro una dirección a la que responder. Contesta desde Gmail.")
            }
            let draft = try await createDraft(message, threadID: threadID)
            draftID = draft
            try Task.checkCancellation()
            // Tarea aparte: cancelar a quien llama no puede cortar el envío a medias.
            try await Task { try await self.sendDraft(draft) }.value
        } catch let failure as MailSendFailure {
            // Si no se sabe si salió, el borrador no se toca.
            if failure != .unknown, let draftID { await delete(draftID) }
            throw failure
        } catch {
            if let draftID { await delete(draftID) }
            throw MailSendFailure.notSent(Self.failed)
        }
    }

    private func original(messageID: String, threadID: String) async throws -> OriginalHeaders {
        struct Answer: Decodable { var threadId: String; var payload: RawThread.Payload? }
        let names = ["Message-ID", "References", "In-Reply-To", "Reply-To", "From", "Subject"]
        let url = try GoogleHTTP.url(host: "gmail.googleapis.com", path: Self.base + ["messages", messageID],
                                     query: [("format", "metadata")] + names.map { ("metadataHeaders", $0) })
        let data = try await prepare(URLRequest(url: url))
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data), answer.threadId == threadID else {
            throw MailSendFailure.notSent(Self.failed)
        }
        func header(_ name: String) -> String { answer.payload?.headers?.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value ?? "" }
        return OriginalHeaders(messageID: header("Message-ID"), references: header("References"), inReplyTo: header("In-Reply-To"),
                               replyTo: header("Reply-To"), from: header("From"), subject: header("Subject"))
    }

    private func createDraft(_ message: Data, threadID: String) async throws -> String {
        struct Answer: Decodable { var id: String }
        struct Body: Encodable { struct Message: Encodable { var raw: String; var threadId: String }; var message: Message }
        let raw = message.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        let data = try await prepare(try post(["drafts"], Body(message: .init(raw: raw, threadId: threadID))))
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw MailSendFailure.notSent(Self.failed) }
        return answer.id
    }

    /// Todo lo anterior a `drafts.send`: nada puede haber salido, y un 401 se renueva y se repite una vez.
    private func prepare(_ request: URLRequest) async throws -> Data {
        var renewed = false
        while true {
            try Task.checkCancellation()
            let token = try await token()
            let answer: (Data, HTTPURLResponse)
            do { answer = try await transport(authorized(request, token)) }
            catch let error as URLError where error.code != .cancelled { throw MailSendFailure.offline }
            let (data, response) = answer
            if (200..<300).contains(response.statusCode) { return data }
            if response.statusCode == 401 {
                await tokens.invalidate(token)
                guard !renewed else { throw MailSendFailure.needsReconnect }
                renewed = true
                continue
            }
            throw Self.refusal(response.statusCode, data)
        }
    }

    /// Una sola llamada, pase lo que pase. Ante la duda, `unknown`.
    private func sendDraft(_ id: String) async throws {
        struct Body: Encodable { var id: String }
        let request = try post(["drafts", "send"], Body(id: id))
        let token = try await token()
        let data: Data, response: HTTPURLResponse
        do { (data, response) = try await transport(authorized(request, token)) }
        catch { throw MailSendFailure.unknown }
        switch response.statusCode {
        case 200..<300: return
        case 401:
            // No ha salido. No se repite aquí: se descarta el token y decide la persona.
            await tokens.invalidate(token)
            throw MailSendFailure.notSent("Google ha pedido renovar la sesión. No ha salido nada: prueba otra vez.")
        // 404: el borrador ya no está, quizá porque se ha enviado. 408: Google no llegó a contestar.
        case 404, 408, 409: throw MailSendFailure.unknown
        case 400..<500: throw Self.refusal(response.statusCode, data)
        default: throw MailSendFailure.unknown
        }
    }

    private static func refusal(_ status: Int, _ data: Data) -> MailSendFailure {
        let body = String(decoding: data, as: UTF8.self)
        if status == 403, ["ACCESS_TOKEN_SCOPE_INSUFFICIENT", "insufficientPermissions", "insufficient authentication scopes"].contains(where: body.contains) {
            return .needsPermission
        }
        if status == 429 || body.contains("ateLimitExceeded") { return .notSent("Google pide esperar un poco. No ha salido nada.") }
        return .notSent(Self.failed)
    }

    /// Borrar el borrador que no se ha enviado. Si no se puede, se queda en Gmail: no se ha enviado nada.
    private func delete(_ id: String) async {
        await Task {
            guard let url = try? GoogleHTTP.url(host: "gmail.googleapis.com", path: Self.base + ["drafts", id], query: []),
                  let token = try? await tokens.accessToken() else { return }
            var request = URLRequest(url: url)
            request.httpMethod = "DELETE"
            _ = try? await transport(authorized(request, token))
        }.value
    }

    private func token() async throws -> String {
        do { return try await tokens.accessToken() }
        catch GoogleError.needsReconnect, GoogleError.notConnected { throw MailSendFailure.needsReconnect }
        catch GoogleError.offline { throw MailSendFailure.offline }
        catch { throw MailSendFailure.notSent(Self.failed) }
    }

    private func post(_ path: [String], _ body: some Encodable) throws -> URLRequest {
        var request = URLRequest(url: try GoogleHTTP.url(host: "gmail.googleapis.com", path: Self.base + path, query: []))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    private func authorized(_ request: URLRequest, _ token: String) -> URLRequest {
        var request = request
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(ClientIdentity.userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }
}
