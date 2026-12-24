import Foundation
import NimbusCore

/// Los hilos ya leídos, solo en memoria: si el `historyId` no cambia, no se vuelven a pedir.
final class MailCache: @unchecked Sendable {
    private let lock = NSLock()
    private var account = ""
    private var threads: [String: (history: String, item: MailItem?)] = [:]

    func use(account: String) {
        lock.withLock { if self.account != account { self.account = account; threads = [:] } }
    }
    func hit(_ id: String, history: String?) -> (history: String, item: MailItem?)? {
        lock.withLock { threads[id].flatMap { $0.history == history ? $0 : nil } }
    }
    func keep(_ id: String, history: String?, item: MailItem?) {
        guard let history else { return }
        lock.withLock { threads[id] = (history, item) }
    }
    /// Lo que ya no está en la bandeja no se conserva.
    func prune(to ids: [String]) {
        let wanted = Set(ids)
        lock.withLock { threads = threads.filter { wanted.contains($0.key) } }
    }
    func clear() { lock.withLock { account = ""; threads = [:] } }
}

/// Solo cabeceras y extracto: `format=metadata` no trae el cuerpo. El extracto vive en memoria; `FileStore` lo quita al guardar.
struct GmailReader: Sendable {
    let http: GoogleHTTP
    let cache: MailCache
    private static let host = "gmail.googleapis.com"
    static let maxThreads = 40
    /// Sin boletines, redes ni avisos de Classroom, que nunca te necesitan: si no, llenan los 40 y un correo de hace unos días no se llega a mirar.
    static let search = "newer_than:14d -category:promotions -category:social -category:forums -from:classroom.google.com"
    static let headers = ["From", "Reply-To", "To", "Cc", "Subject", "List-Id", "List-Unsubscribe", "Precedence", "Auto-Submitted"]

    func read() async throws -> [MailItem] {
        let base = ["gmail", "v1", "users", "me"]
        // La dirección propia hace falta para saber si un correo va para ti.
        let me = try await http.get(Profile.self, host: Self.host, path: base + ["profile"], source: .gmail).emailAddress

        cache.use(account: me)

        var refs: [ThreadList.Ref] = []
        var pageToken: String?
        for _ in 0..<Self.maxThreads {
            var query = [("labelIds", "INBOX"), ("q", Self.search), ("maxResults", String(Self.maxThreads - refs.count))]
            if let pageToken { query.append(("pageToken", pageToken)) }
            let page = try await http.get(ThreadList.self, host: Self.host, path: base + ["threads"], query: query, source: .gmail)
            refs += page.threads ?? []
            pageToken = page.nextPageToken
            if refs.count >= Self.maxThreads || pageToken?.isEmpty != false { break }
        }

        let query = [("format", "metadata")] + Self.headers.map { ("metadataHeaders", $0) }
        let wanted = Array(refs.prefix(Self.maxThreads))
        cache.prune(to: wanted.map(\.id))
        let items: [MailItem?] = try await concurrentMap(wanted) { ref in
            if let known = cache.hit(ref.id, history: ref.historyId) { return known.item }
            do {
                let thread = try await http.get(RawThread.self, host: Self.host, path: base + ["threads", ref.id], query: query, source: .gmail)
                let item = Self.item(thread, me: me)
                cache.keep(ref.id, history: ref.historyId, item: item)
                return item
            } catch GoogleError.server(status: 404) {
                return nil   // Borrado entre la lista y la lectura.
            }
        }
        return items.compactMap { $0 }.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    }

    static func item(_ thread: RawThread, me: String) -> MailItem? {
        // Un borrador tuyo no es una respuesta enviada.
        let messages = (thread.messages ?? []).filter { Set($0.labelIds ?? []).isDisjoint(with: ["DRAFT", "TRASH", "SPAM"]) }
        guard let last = messages.max(by: { $0.date < $1.date }) else { return nil }
        let labels = Set(last.labelIds ?? [])
        let all = Set(messages.flatMap { $0.labelIds ?? [] })
        let from = MailText.addresses(last.header("From")).first ?? (name: "", address: "")
        let mine = MailText.normalized(me)
        let recipients = MailText.addresses(last.header("To")) + MailText.addresses(last.header("Cc"))
        let precedence = last.header("Precedence").lowercased()
        let auto = last.header("Auto-Submitted").lowercased()
        let isBulk = !last.header("List-Id").isEmpty || !last.header("List-Unsubscribe").isEmpty
            || ["bulk", "list", "junk"].contains(precedence) || (!auto.isEmpty && auto != "no")
            || !labels.isDisjoint(with: ["CATEGORY_PROMOTIONS", "CATEGORY_SOCIAL", "CATEGORY_FORUMS"])
            // Las «novedades» automáticas (recibos, avisos) solo cuentan si Gmail las marca como importantes.
            || (labels.contains("CATEGORY_UPDATES") && !all.contains("IMPORTANT"))
        let subject = MailText.decodeHeader(last.header("Subject")).trimmingCharacters(in: .whitespacesAndNewlines)

        // Las mismas cuentas que hará `MailSender`: así se avisa antes de escribir, no después.
        let answers = ReplyMessage.recipients(OriginalHeaders(replyTo: last.header("Reply-To"), from: last.header("From")))
        let isDetour = !answers.isEmpty && answers.map { $0.lowercased() } != [from.address.lowercased()]

        var url = URLComponents(string: "https://mail.google.com/mail/")!
        url.queryItems = [URLQueryItem(name: "authuser", value: me)]
        url.fragment = "inbox/\(thread.id)"

        // Quien se pone de nombre una dirección («garcia@uni.example» <otra@malo.example>) sale con la suya: es a la que se contesta.
        let hidesAddress = from.name.isEmpty || from.name.contains { "@＠﹫".contains($0) }
        return MailItem(id: last.id, threadID: thread.id,
                        fromName: hidesAddress ? from.address : from.name, fromAddress: from.address,
                        subject: subject.isEmpty ? "Sin asunto" : subject,
                        snippet: HTMLEntities.decode(last.snippet ?? "").trimmingCharacters(in: .whitespacesAndNewlines), date: last.date,
                        isUnread: all.contains("UNREAD"),
                        isDirect: recipients.contains { MailText.normalized($0.address) == mine },
                        isBulk: isBulk,
                        isLastFromMe: labels.contains("SENT") || MailText.normalized(from.address) == mine,
                        isImportant: all.contains("IMPORTANT"), url: url.url, replyTo: isDetour ? answers : nil)
    }
}

private struct Profile: Decodable { var emailAddress: String }

private struct ThreadList: Decodable {
    struct Ref: Decodable, Sendable { var id: String; var historyId: String? }
    var threads: [Ref]?
    var nextPageToken: String?
}

struct RawThread: Decodable, Sendable {
    struct Header: Decodable, Sendable { var name: String; var value: String }
    struct Payload: Decodable, Sendable { var headers: [Header]? }
    struct Message: Decodable, Sendable {
        var id: String
        var labelIds: [String]?
        /// Milisegundos desde 1970, como texto.
        var internalDate: String?
        var payload: Payload?
        var snippet: String?

        var date: Date { Date(timeIntervalSince1970: (internalDate.flatMap(Double.init) ?? 0) / 1000) }
        func header(_ name: String) -> String {
            payload?.headers?.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value ?? ""
        }
    }
    var id: String
    var messages: [Message]?
}
