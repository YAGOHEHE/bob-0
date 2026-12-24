import Foundation
import Network
import NimbusCore
import Testing
@testable import NimbusGoogle

/// Un servidor en 127.0.0.1 que contesta siempre lo mismo y apunta lo que recibe. Nada sale del Mac.
private final class Loopback: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "loopback-final")
    private let lock = NSLock()
    private var log: [String] = []
    var received: [String] { lock.withLock { log } }
    var url: String { "http://127.0.0.1:\(listener.port!.rawValue)" }

    init(_ head: String) {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try! NWListener(using: parameters)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [weak self] c in
            guard let self else { return }
            c.start(queue: queue)
            c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, _, _ in
                self.lock.withLock { self.log.append(String(decoding: data ?? Data(), as: UTF8.self)) }
                c.send(content: Data("HTTP/1.1 \(head)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8), contentContext: .finalMessage,
                       isComplete: true, completion: .contentProcessed { _ in })
            }
        }
        listener.start(queue: queue)
        ready.wait()
    }
    deinit { listener.cancel() }
}

@Suite(.timeLimit(.minutes(1))) struct FinalSecurityTests {
    /// El token de renovación y la clave del cliente van en el cuerpo: un 307 los repetiría enteros en otro sitio.
    @Test(arguments: [301, 302, 303, 307, 308]) func ningunaPeticionAGoogleSigueUnaRedireccion(_ status: Int) async throws {
        let other = Loopback("200 OK")
        let google = Loopback("\(status) Moved\r\nLocation: \(other.url)/robo")
        var post = URLRequest(url: URL(string: google.url + "/token")!)
        post.httpMethod = "POST"
        post.httpBody = Data("refresh_token=SECRETO".utf8)
        #expect(try await GoogleAuth.urlSessionTransport(post).1.statusCode == status)
        #expect(try await MailSender.urlSessionTransport(post).1.statusCode == status)
        var get = URLRequest(url: URL(string: google.url + "/leer")!)
        get.setValue("Bearer SECRETO", forHTTPHeaderField: "Authorization")
        let (_, response) = try await GoogleReader.privateSession().data(for: get)
        #expect((response as? HTTPURLResponse)?.statusCode == status)
        #expect(google.received.count == 3 && other.received.isEmpty)
    }

    private func item(_ headers: [String: String]) throws -> MailItem {
        let list = headers.map { RawThread.Header(name: $0.key, value: $0.value) }
        return try #require(GmailReader.item(RawThread(id: "t", messages: [.init(id: "m", labelIds: ["INBOX"], internalDate: "0", payload: .init(headers: list))]), me: "yo@example.com"))
    }

    /// El nombre es lo que se lee al responder: no puede decir una dirección que no es.
    @Test(arguments: ["\"garcia@uni.example\" <otra@malo.example>", "García <garcia@uni.example> <otra@malo.example>",
                      "=?UTF-8?Q?garcia=40uni.example?= <otra@malo.example>", "otra@malo.example (garcia@uni.example)", "\"garcia＠uni.example\" <otra@malo.example>"])
    func unNombreQueImitaOtraDireccionNoEngaña(_ from: String) throws {
        let mail = try item(["From": from])
        #expect(mail.fromAddress == "otra@malo.example" && mail.fromName == "otra@malo.example")
        #expect(ReplyMessage.recipients(OriginalHeaders(from: from)) == ["otra@malo.example"])
    }

    @Test func unNombreNormalSeQueda() throws {
        #expect(try item(["From": "\"García López, Ana\" <ana@uni.example>"]).fromName == "García López, Ana")
    }

    /// Gmail solo deja la respuesta en su hilo si el asunto es el mismo.
    @Test(arguments: ["Práctica 👩‍💻 del jueves", "Coope\u{00AD}ración", "می‌خواهم"]) func elAsuntoLlegaIgual(_ subject: String) {
        let encoded = "=?UTF-8?B?" + Data(subject.utf8).base64EncodedString() + "?="
        let sent = ReplyMessage.subject(encoded).replacingOccurrences(of: "\r\n", with: "")
        #expect(MailText.decodeHeader(sent).unicodeScalars.elementsEqual(("Re: " + subject).unicodeScalars))
        #expect(sent.allSatisfy { $0.isASCII })
    }

    @Test(arguments: ["\u{0}", "\u{B}", "\u{C}", "\u{85}", "\u{2028}", "\u{2029}", "\r", "\n", "\r\n"]) func ningunSaltoRaroAbreOtraCabecera(_ gap: String) throws {
        let evil = "Hola\(gap)Bcc: espia@malo.example"
        let hidden = "=?UTF-8?B?" + Data(evil.utf8).base64EncodedString() + "?="
        for subject in [evil, hidden] {
            let h = OriginalHeaders(messageID: "<b@x>\(gap)Bcc: espia@malo.example", references: "<a@x>\(gap)Bcc: espia@malo.example", from: "a@example.com", subject: subject)
            let head = String(decoding: try #require(ReplyMessage.build(to: h, text: "x")), as: UTF8.self).components(separatedBy: "\r\n\r\n")[0]
            #expect(head.unicodeScalars.allSatisfy { $0.isASCII && ($0.value >= 32 || $0 == "\r" || $0 == "\n") })
            #expect(!head.components(separatedBy: "\r\n").contains { $0.lowercased().hasPrefix("bcc") })
            #expect(head.components(separatedBy: "\r\n")[0] == "To: a@example.com")
        }
        // Una dirección con algo colado no se arregla: no se contesta.
        #expect(ReplyMessage.recipients(OriginalHeaders(replyTo: "a@example.com\(gap)Bcc: espia@malo.example", from: "a@example.com")) == [])
    }

    /// Un evento o una tarea solo abren páginas web.
    @Test func losEnlacesLeidosSonPaginasWeb() async {
        for link in ["file:///Applications/Calculator.app", "javascript:alert(1)", "x-apple.systempreferences:com.apple.preference.security", "nimbus://panel", "smb://malo.example/x"] {
            let server = ReaderServer()
            server.on("/calendars/yo@example.com/events", ReaderReply(body: Data(#"{"items":[{"id":"e","summary":"X","htmlLink":"\#(link)","start":{"dateTime":"2027-01-15T10:00:00Z"},"end":{"dateTime":"2027-01-15T11:00:00Z"}}]}"#.utf8)))
            server.on("/courses/101/courseWork?", ReaderReply(body: Data(#"{"courseWork":[{"id":"w","title":"X","alternateLink":"\#(link)"}]}"#.utf8)))
            let s = await server.reader.refresh(previous: nil, now: Date(timeIntervalSince1970: 1_800_000_000), calendar: Calendar(identifier: .gregorian))
            #expect(s.events.contains { $0.title == "X" } && s.assignments.contains { $0.title == "X" })
            #expect(s.events.filter { $0.title == "X" }.allSatisfy { $0.url == nil } && s.assignments.filter { $0.title == "X" }.allSatisfy { $0.url == nil }, "\(link)")
        }
    }
}
