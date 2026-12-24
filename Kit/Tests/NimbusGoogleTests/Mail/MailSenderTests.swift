import Foundation
import NimbusCore
import Testing
@testable import NimbusGoogle

/// Gmail de mentira. Apunta cada petición y contesta por tipo; las respuestas en cola se gastan en orden.
private actor FakeGmail: TokenProviding {
    enum Kind: Hashable, CaseIterable { case original, create, send, delete }
    enum Reply: Sendable { case http(Int, String), cut(URLError.Code) }

    private(set) var log: [(kind: Kind, request: URLRequest)] = []
    private var queued: [Kind: [Reply]] = [:]
    var scopes = Set(GoogleScope.allCases)
    var tokenErrors: [GoogleError?] = []
    private(set) var invalidated = 0

    func on(_ kind: Kind, _ replies: Reply...) { queued[kind] = replies }
    func grant(_ scopes: Set<GoogleScope>) { self.scopes = scopes }
    func failToken(_ errors: GoogleError?...) { tokenErrors = errors }

    func accessToken() async throws -> String {
        if !tokenErrors.isEmpty, let error = tokenErrors.removeFirst() { throw error }
        return "token-\(invalidated)"
    }
    func grantedScopes() async -> Set<GoogleScope> { scopes }
    func invalidate(_ token: String) async { invalidated += 1 }

    func count(_ kind: Kind) -> Int { log.filter { $0.kind == kind }.count }
    func request(_ kind: Kind) -> URLRequest? { log.first { $0.kind == kind }?.request }

    private func handle(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        let path = request.url!.path
        let kind: Kind = request.httpMethod == "DELETE" ? .delete : path.hasSuffix("/drafts/send") ? .send : path.hasSuffix("/drafts") ? .create : .original
        log.append((kind, request))
        let fallback: Reply = switch kind {
        case .original: .http(200, original())
        case .create: .http(200, #"{"id":"d-1","message":{"id":"m-2","threadId":"t-1"}}"#)
        case .send: .http(200, #"{"id":"m-2","threadId":"t-1"}"#)
        case .delete: .http(204, "")
        }
        var reply = fallback
        if var list = queued[kind], !list.isEmpty { reply = list.removeFirst(); queued[kind] = list }
        switch reply {
        case .cut(let code): throw URLError(code)
        case .http(let status, let body):
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    nonisolated var sender: MailSender { MailSender(tokens: self) { try await self.handle($0) } }
}

private func original(thread: String = "t-1", _ headers: [String: String] = [
    "Message-ID": "<b@mail.example>", "References": "<a@mail.example>", "From": "García <garcia@example.com>", "Subject": "Tutoría"]) -> String {
    let list = headers.map { ["name": $0.key, "value": $0.value] }
    return String(decoding: try! JSONSerialization.data(withJSONObject: ["threadId": thread, "payload": ["headers": list]]), as: UTF8.self)
}

private func send(_ gmail: FakeGmail, _ text: String = "Hola, García: me viene bien.") async -> MailSendFailure? {
    do { try await gmail.sender.send(threadID: "t-1", messageID: "m-1", text: text); return nil }
    catch { return (error as! MailSendFailure) }
}

/// El mensaje que va dentro del borrador, ya descodificado.
private func draftMessage(_ request: URLRequest) throws -> (head: String, body: String, thread: String) {
    let json = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: [String: String]]
    let raw = json["message"]!["raw"]!.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    let text = String(decoding: Data(base64Encoded: raw)!, as: UTF8.self)
    let parts = text.components(separatedBy: "\r\n\r\n")
    let body = String(decoding: Data(base64Encoded: parts[1], options: .ignoreUnknownCharacters)!, as: UTF8.self)
    return (parts[0], body, json["message"]!["threadId"]!)
}

@Suite(.timeLimit(.minutes(1))) struct MailSenderTests {
    @Test func caminoBueno() async throws {
        let gmail = FakeGmail()
        #expect(await send(gmail, "Hola:\nsí, mañana.") == nil)
        #expect(await gmail.log.map(\.kind) == [.original, .create, .send])
        // Ninguna dice el nombre de la app.
        #expect(await gmail.log.allSatisfy { $0.request.value(forHTTPHeaderField: "User-Agent") == "assistant-client/1.0" })

        let get = try #require(await gmail.request(.original)).url!.absoluteString
        #expect(get.contains("/users/me/messages/m-1?format=metadata") && get.contains("metadataHeaders=Reply-To") && !get.contains("format=full"))

        let draft = try draftMessage(try #require(await gmail.request(.create)))
        #expect(draft.thread == "t-1")
        #expect(draft.body == "Hola:\r\nsí, mañana.")
        #expect(draft.head.contains("To: garcia@example.com\r\n"))
        #expect(draft.head.contains("In-Reply-To: <b@mail.example>\r\n"))
        #expect(draft.head.contains("References: <a@mail.example>\r\n <b@mail.example>\r\n"))
        #expect(draft.head.contains("Content-Type: text/plain; charset=UTF-8"))
        #expect(!draft.head.lowercased().contains("cc:"))

        let sent = try #require(await gmail.request(.send))
        #expect(sent.httpMethod == "POST" && sent.url?.absoluteString == "https://gmail.googleapis.com/gmail/v1/users/me/drafts/send")
        #expect(String(decoding: sent.httpBody!, as: UTF8.self) == #"{"id":"d-1"}"#)
    }

    @Test func sinPermisoNoSeTocaNada() async {
        let gmail = FakeGmail()
        await gmail.grant(Set(GoogleScope.reading))
        #expect(await send(gmail) == .needsPermission)
        #expect(await gmail.log.isEmpty)
    }

    @Test func textoVacio() async {
        let gmail = FakeGmail()
        #expect(await send(gmail, " \n ") == .notSent("No hay nada escrito."))
        #expect(await gmail.log.isEmpty)
    }

    @Test(arguments: [(GoogleError.needsReconnect, MailSendFailure.needsReconnect), (.notConnected, .needsReconnect), (.offline, .offline)])
    func fallosDelToken(error: GoogleError, expected: MailSendFailure) async {
        let gmail = FakeGmail()
        await gmail.failToken(error)
        #expect(await send(gmail) == expected)
        #expect(await gmail.log.isEmpty)
    }

    @Test func fallosAlLeerElOriginal() async {
        let cases: [(FakeGmail.Reply, MailSendFailure)] = [
            (.cut(.notConnectedToInternet), .offline), (.cut(.timedOut), .offline),
            (.http(404, ""), .notSent("No se ha podido enviar. No ha salido nada.")),
            (.http(500, ""), .notSent("No se ha podido enviar. No ha salido nada.")),
            (.http(200, "{roto"), .notSent("No se ha podido enviar. No ha salido nada.")),
            (.http(200, original(thread: "otro")), .notSent("No se ha podido enviar. No ha salido nada.")),
            (.http(403, #"{"error":{"errors":[{"reason":"insufficientPermissions"}]}}"#), .needsPermission),
            (.http(429, ""), .notSent("Google pide esperar un poco. No ha salido nada.")),
            (.http(200, original(["Subject": "x"])), .notSent("No encuentro una dirección a la que responder. Contesta desde Gmail.")),
        ]
        for (reply, expected) in cases {
            let gmail = FakeGmail()
            await gmail.on(.original, reply)
            #expect(await send(gmail) == expected)
            #expect(await gmail.log.map(\.kind) == [.original])
        }
    }

    @Test func fallosAlCrearElBorrador() async {
        for reply: FakeGmail.Reply in [.cut(.networkConnectionLost), .http(400, ""), .http(500, ""), .http(200, "{}")] {
            let gmail = FakeGmail()
            await gmail.on(.create, reply)
            let failure = await send(gmail)
            #expect(failure != nil && failure != .unknown)
            #expect(await gmail.count(.send) == 0)
            #expect(await gmail.count(.create) == 1)
        }
    }

    @Test func un401AntesDeEnviarSeRenuevaUnaVez() async {
        let gmail = FakeGmail()
        await gmail.on(.original, .http(401, ""))
        await gmail.on(.create, .http(401, ""))
        #expect(await send(gmail) == nil)
        #expect(await gmail.count(.original) == 2)
        #expect(await gmail.count(.create) == 2)
        #expect(await gmail.count(.send) == 1)

        let twice = FakeGmail()
        await twice.on(.original, .http(401, ""), .http(401, ""))
        #expect(await send(twice) == .needsReconnect)
        #expect(await twice.count(.create) == 0)
    }

    @Test(arguments: [URLError.Code.networkConnectionLost, .timedOut, .cancelled, .notConnectedToInternet, .badServerResponse])
    func cortadoAlEnviarNoSeSabeYNoSeRepite(code: URLError.Code) async {
        let gmail = FakeGmail()
        await gmail.on(.send, .cut(code))
        #expect(await send(gmail) == .unknown)
        #expect(await gmail.count(.send) == 1)
        // El borrador puede ser lo único que quede: no se borra.
        #expect(await gmail.count(.delete) == 0)
    }

    @Test(arguments: [301, 307, 404, 408, 409, 500, 502, 503, 504])
    func respuestasDudosasAlEnviar(status: Int) async {
        let gmail = FakeGmail()
        await gmail.on(.send, .http(status, ""))
        #expect(await send(gmail) == .unknown)
        #expect(await gmail.count(.send) == 1)
        #expect(await gmail.count(.delete) == 0)
    }

    @Test(arguments: [400, 401, 403, 429])
    func rechazadoAlEnviarSeBorraElBorrador(status: Int) async throws {
        let gmail = FakeGmail()
        await gmail.on(.send, .http(status, ""))
        let failure = await send(gmail)
        guard case .notSent = failure else { Issue.record("\(String(describing: failure))"); return }
        #expect(await gmail.count(.send) == 1)
        #expect(await gmail.count(.delete) == 1)
        #expect(try #require(await gmail.request(.delete)).url?.path == "/gmail/v1/users/me/drafts/d-1")
        #expect(await gmail.invalidated == (status == 401 ? 1 : 0))
    }

    /// Ningún camino llama dos veces a `drafts.send`: todas las respuestas posibles de cada paso, combinadas, y con más fallos detrás.
    @Test func nuncaDosVecesDraftsSend() async {
        var replies: [FakeGmail.Reply] = [.cut(.timedOut), .cut(.networkConnectionLost), .cut(.cancelled)]
        replies += [200, 204, 301, 400, 401, 403, 404, 408, 409, 429, 500, 503].map { .http($0, "") }
        for kind in FakeGmail.Kind.allCases {
            for first in replies {
                for second in replies {
                    let gmail = FakeGmail()
                    await gmail.on(kind, first, second)
                    if kind != .send { await gmail.on(.send, second) }
                    _ = await send(gmail)
                    #expect(await gmail.count(.send) <= 1)
                }
            }
        }
    }

    @Test func seRespondeAReplyToYSiNoAQuienEscribe() {
        var h = OriginalHeaders(from: "García <garcia@example.com>")
        #expect(ReplyMessage.recipients(h) == ["garcia@example.com"])
        h.replyTo = "\"Secretaría, centro\" <sec@example.com>"
        #expect(ReplyMessage.recipients(h) == ["sec@example.com"])
        h = OriginalHeaders(from: "\"mal@otro.example\" <bien@example.com>, segundo@example.com")
        #expect(ReplyMessage.recipients(h) == ["bien@example.com"])
    }

    @Test func ningunaCabeceraSeInyecta() throws {
        let h = OriginalHeaders(messageID: "<b@x>\r\nBcc: espia@evil.example", references: "<a@x>\nBcc: espia@evil.example", replyTo: "a@example.com\r\nBcc: espia@evil.example",
                                from: "a@example.com", subject: "Hola\r\nBcc: espia@evil.example")
        let text = String(decoding: ReplyMessage.build(to: h, text: "x\r\nBcc: cuerpo@example.com") ?? Data(), as: UTF8.self)
        let head = text.components(separatedBy: "\r\n\r\n")[0]
        #expect(!head.components(separatedBy: "\r\n").contains { $0.lowercased().hasPrefix("bcc") })
        // Un asunto codificado que esconde un salto de línea.
        let hidden = "=?UTF-8?B?" + Data("Hola\r\nBcc: espia@evil.example".utf8).base64EncodedString() + "?="
        #expect(ReplyMessage.subject(hidden) == "Re: Hola Bcc: espia@evil.example")
        #expect(ReplyMessage.recipients(OriginalHeaders(from: "<a@x.com>\u{2028}<b b@x.com>")).allSatisfy { !$0.contains(" ") })
        #expect(ReplyMessage.build(to: OriginalHeaders(from: "no es una dirección"), text: "x") == nil)
    }

    @Test func reUnaSolaVez() {
        for raw in ["Tutoría", "Re: Tutoría", "RE: re: Re[2]: Tutoría", "=?UTF-8?Q?Re:_Tutor=C3=ADa?="] {
            #expect(MailText.decodeHeader(ReplyMessage.subject(raw)) == "Re: Tutoría", "\(raw)")
        }
        #expect(ReplyMessage.subject("Reunion") == "Re: Reunion")
    }

    @Test func asuntoLargoEnUTF8() {
        let long = String(repeating: "Tutoría de álgebra 😀 ", count: 12).trimmingCharacters(in: .whitespaces)
        let encoded = ReplyMessage.subject(long)
        #expect(encoded.components(separatedBy: "\r\n ").allSatisfy { $0.count <= 75 && $0.allSatisfy(\.isASCII) })
        #expect(MailText.decodeHeader(encoded.replacingOccurrences(of: "\r\n", with: "")) == "Re: " + long)
    }

    @Test func cadenaDeReferencias() throws {
        func head(_ h: OriginalHeaders) -> String { String(decoding: ReplyMessage.build(to: h, text: "x")!, as: UTF8.self) }
        var h = OriginalHeaders(messageID: "<c@x>", inReplyTo: "<b@x>", from: "a@example.com")
        #expect(head(h).contains("References: <b@x>\r\n <c@x>\r\n"))
        h.messageID = ""
        #expect(!head(h).contains("References") && !head(h).contains("In-Reply-To"))
        h.messageID = "<z@x>"
        h.references = (0..<40).map { "<\($0)@x>" }.joined(separator: " ")
        let chain = ReplyMessage.messageIDs(head(h).components(separatedBy: "References: ")[1].components(separatedBy: "\r\nMIME")[0])
        #expect(chain.count == 21 && chain.first == "<0@x>" && chain.last == "<z@x>")
    }

    @Test func entidadesDelExtracto() {
        #expect(HTMLEntities.decode("&#39;a&#x27; &amp;lt; &lt;b&gt; &quot; &nada; &#1114112; 1 & 2") == "'a' &lt; <b> \" &nada; &#1114112; 1 & 2")
    }
}

/// Un correo puede pedir que la respuesta vaya a otra dirección: la persona tiene que saberlo antes de enviar.
@Suite(.timeLimit(.minutes(1))) struct ReplyToTests {
    private static let detour = ["Message-ID": "<b@mail.example>", "From": "García <garcia@example.com>", "Reply-To": "otra@evil.example", "Subject": "Tutoría"]

    private func send(_ gmail: FakeGmail, to expected: [String]?) async -> MailSendFailure? {
        do { try await gmail.sender.send(threadID: "t-1", messageID: "m-1", text: "Vale.", to: expected); return nil }
        catch { return (error as! MailSendFailure) }
    }

    @Test func noSaleHaciaUnaDireccionQueNoSeHaVisto() async {
        let gmail = FakeGmail()
        await gmail.on(.original, .http(200, original(Self.detour)))
        guard case .notSent(let why) = await send(gmail, to: ["garcia@example.com"]) else { Issue.record("ha salido"); return }
        #expect(!why.contains("@"), "un motivo no lleva direcciones")
        #expect(await gmail.log.map(\.kind) == [.original], "ni borrador")
    }

    @Test func conLaDireccionVistaSale() async {
        for (headers, expected) in [(Self.detour, ["Otra@evil.example"]), (["From": "García <garcia@example.com>"], ["garcia@EXAMPLE.com"])] {
            let gmail = FakeGmail()
            await gmail.on(.original, .http(200, original(headers)))
            #expect(await send(gmail, to: expected) == nil)
            #expect(await gmail.count(.send) == 1)
        }
    }

    @Test func alLeerSeSabeADondeIria() {
        func item(_ headers: [String: String]) -> MailItem? {
            let list = headers.map { RawThread.Header(name: $0.key, value: $0.value) }
            return GmailReader.item(RawThread(id: "t", messages: [.init(id: "m", labelIds: ["INBOX"], internalDate: "0", payload: .init(headers: list))]), me: "yo@example.com")
        }
        #expect(GmailReader.headers.contains("Reply-To"))
        #expect(item(Self.detour)?.replyTo == ["otra@evil.example"])
        #expect(item(["From": "García <garcia@example.com>"])?.replyTo == nil)
        #expect(item(["From": "García <garcia@example.com>", "Reply-To": "Garcia <GARCIA@example.com>"])?.replyTo == nil, "es la misma")
        #expect(item(["From": "García <garcia@example.com>", "Reply-To": "garcia@example.com, grupo@example.com"])?.replyTo == ["garcia@example.com", "grupo@example.com"])
    }
}
