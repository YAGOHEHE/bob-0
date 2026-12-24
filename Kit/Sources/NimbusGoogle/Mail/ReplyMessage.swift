import Foundation

/// Las cabeceras del mensaje al que se responde, tal como llegan de Gmail.
struct OriginalHeaders: Sendable {
    var messageID = "", references = "", inReplyTo = "", replyTo = "", from = "", subject = ""
}

/// Monta la respuesta en formato RFC 5322. Lo que viene de fuera nunca llega crudo a una cabecera.
enum ReplyMessage {
    /// Nil si no hay a quién responder con una dirección que se pueda escribir sin riesgo.
    static func build(to original: OriginalHeaders, text: String) -> Data? {
        let recipients = recipients(original)
        guard !recipients.isEmpty else { return nil }
        var lines = ["To: " + recipients.joined(separator: ",\r\n "), "Subject: " + subject(original.subject)]
        let parent = messageIDs(original.messageID).last
        if let parent {
            var chain = messageIDs(original.references)
            // Sin References, la cadena sale del In-Reply-To del padre (RFC 5322, 3.6.4).
            if chain.isEmpty { chain = messageIDs(original.inReplyTo) }
            chain = chain.filter { $0 != parent }
            // La primera identifica el hilo; de las demás bastan las últimas.
            if chain.count > 20 { chain = [chain[0]] + chain.suffix(19) }
            lines.append("In-Reply-To: " + parent)
            lines.append("References: " + (chain + [parent]).joined(separator: "\r\n "))
        }
        lines += ["MIME-Version: 1.0", "Content-Type: text/plain; charset=UTF-8", "Content-Transfer-Encoding: base64"]
        let body = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
        let encoded = Data(body.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n" + encoded + "\r\n").utf8)
    }

    /// `Reply-To` si lo hay; si no, quien escribe. Nunca los de `To` ni `Cc`.
    static func recipients(_ original: OriginalHeaders) -> [String] {
        let replyTo = clean(original.replyTo)
        let list = replyTo.isEmpty ? Array(MailText.addresses(clean(original.from)).prefix(1)) : MailText.addresses(replyTo)
        var seen = Set<String>()
        return list.map(\.address).filter { isSafe($0) && seen.insert($0.lowercased()).inserted }
    }

    private static func isSafe(_ address: String) -> Bool {
        address.wholeMatch(of: #/[A-Za-z0-9!#$%&'*+\-\/=?^_`{|}~.]+@[A-Za-z0-9\-]+(\.[A-Za-z0-9\-]+)*/#) != nil && address.count <= 254
    }

    /// Sin saltos de línea ni otros caracteres de control: un salto seguido de texto sería otra cabecera.
    /// Lo invisible que une un emoji se queda: sin ello el asunto sería otro y Gmail sacaría la respuesta del hilo.
    static func clean(_ value: String) -> String {
        let scalars = value.unicodeScalars.split { $0.properties.generalCategory == .control || CharacterSet.newlines.contains($0) }
        return scalars.map { String(String.UnicodeScalarView($0)).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func messageIDs(_ value: String) -> [String] {
        var seen = Set<String>()
        return value.matches(of: #/<[!-;=?-~]+>/#).map { String($0.0) }.filter { $0.count <= 500 && seen.insert($0).inserted }
    }

    /// «Re:» una sola vez, y codificado según RFC 2047 si no es ASCII corto.
    static func subject(_ raw: String) -> String {
        var rest = clean(MailText.decodeHeader(clean(raw)))[...]
        while let match = rest.prefixMatch(of: #/(?i)re\s*(\[\d+\])?\s*:\s*/#) { rest = rest[match.range.upperBound...] }
        return encodeWord("Re: " + rest.trimmingCharacters(in: .whitespaces))
    }

    private static func encodeWord(_ text: String) -> String {
        if text.utf8.count <= 70, text.utf8.allSatisfy({ (0x20...0x7E).contains($0) }), !text.contains("=?") { return text }
        // 45 bytes por palabra la dejan por debajo de 75 caracteres, sin partir ninguna letra.
        var words: [String] = [], chunk = Data()
        for scalar in text.unicodeScalars {
            let bytes = Data(String(scalar).utf8)
            if chunk.count + bytes.count > 45 { words.append("=?UTF-8?B?\(chunk.base64EncodedString())?="); chunk = Data() }
            chunk += bytes
        }
        words.append("=?UTF-8?B?\(chunk.base64EncodedString())?=")
        return words.joined(separator: "\r\n ")
    }
}
