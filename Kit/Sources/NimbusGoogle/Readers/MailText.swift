import Foundation

/// Texto de las cabeceras de un correo.
enum MailText {
    /// Palabras codificadas de RFC 2047: `=?UTF-8?B?...?=`. Lo que no se entienda queda como está.
    static func decodeHeader(_ raw: String) -> String {
        let pattern = #/=\?([^?\s]+)\?([bBqQ])\?([^?]*)\?=/#
        var output = ""
        var rest = raw[...]
        // Una letra con tilde puede venir partida entre dos palabras: se juntan los bytes antes de descifrar.
        var pending: (charset: String, bytes: Data, original: String)?
        func flush() {
            guard let p = pending else { return }
            output += string(p.bytes, charset: p.charset) ?? p.original
            pending = nil
        }
        while let match = rest.firstMatch(of: pattern) {
            let before = rest[rest.startIndex..<match.range.lowerBound]
            // El espacio entre dos palabras codificadas no forma parte del texto.
            if pending == nil || !before.allSatisfy(\.isWhitespace) { flush(); output += before }
            let charset = String(match.1.prefix { $0 != "*" }).lowercased()
            if let bytes = match.2.lowercased() == "b" ? base64(String(match.3)) : quoted(match.3) {
                if pending?.charset != charset { flush() }
                pending = (charset, (pending?.bytes ?? Data()) + bytes, (pending?.original ?? "") + String(match.0))
            } else {
                flush()
                output += match.0
            }
            rest = rest[match.range.upperBound...]
        }
        flush()
        return output + rest
    }

    private static func base64(_ text: String) -> Data? {
        let padding = String(repeating: "=", count: (4 - text.count % 4) % 4)
        return Data(base64Encoded: text + padding)
    }

    private static func quoted(_ text: Substring) -> Data? {
        var bytes = Data()
        var rest = Array(text.utf8)[...]
        while let c = rest.popFirst() {
            if c == UInt8(ascii: "_") {
                bytes.append(0x20)
            } else if c == UInt8(ascii: "=") {
                guard rest.count >= 2, let value = UInt8(String(decoding: rest.prefix(2), as: UTF8.self), radix: 16) else { return nil }
                bytes.append(value)
                rest = rest.dropFirst(2)
            } else {
                bytes.append(c)
            }
        }
        return bytes
    }

    private static func string(_ data: Data, charset: String) -> String? {
        let cf = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
        guard cf != kCFStringEncodingInvalidId else { return nil }
        return String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf)))
    }

    /// `"Apellido, Nombre" <a@b>`, `Nombre <a@b>`, `a@b (Nombre)` o `a@b`, separadas por comas.
    static func addresses(_ header: String) -> [(name: String, address: String)] {
        var parts: [String] = [""]
        var inQuotes = false, escaped = false, depth = 0
        for c in header {
            if escaped { escaped = false }
            else if c == "\\" { escaped = true }
            else if c == "\"" { inQuotes.toggle() }
            else if !inQuotes, c == "<" || c == "(" { depth += 1 }
            else if !inQuotes, c == ">" || c == ")" { depth -= 1 }
            else if !inQuotes, depth <= 0, c == "," || c == ";" { parts.append(""); continue }
            parts[parts.count - 1].append(c)
        }
        return parts.compactMap { part in
            var name = "", address = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if let open = address.lastIndex(of: "<"), let close = address.lastIndex(of: ">"), open < close {
                name = String(address[..<open])
                address = String(address[address.index(after: open)..<close])
            } else if let open = address.firstIndex(of: "("), let close = address.lastIndex(of: ")"), open < close {
                name = String(address[address.index(after: open)..<close])
                address = String(address[..<open])
            }
            address = address.trimmingCharacters(in: .whitespacesAndNewlines)
            guard address.contains("@") else { return nil }
            name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.count > 1, name.hasPrefix("\""), name.hasSuffix("\"") {
                name = String(name.dropFirst().dropLast()).replacing(#/\\(.)/#) { String($0.1) }
            }
            // Se descifra después de separar: un nombre descifrado puede llevar comas.
            return (decodeHeader(name), address)
        }
    }

    /// Para comparar: sin mayúsculas y sin la etiqueta `+algo`.
    static func normalized(_ address: String) -> String {
        address.lowercased().replacing(#/\+[^@]*@/#, with: "@")
    }
}
