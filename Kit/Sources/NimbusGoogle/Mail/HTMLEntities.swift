import Foundation

/// El extracto de Gmail llega con entidades HTML.
enum HTMLEntities {
    private static let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "zwnj": "", "zwj": ""]

    /// Una sola pasada: `&amp;lt;` es el texto «&lt;», no «<».
    static func decode(_ text: String) -> String {
        text.replacing(#/&(#[xX][0-9a-fA-F]{1,6}|#[0-9]{1,7}|[a-zA-Z]{2,8});/#) { match -> String in
            let name = match.1
            if name.hasPrefix("#") {
                let hex = name.dropFirst().first == "x" || name.dropFirst().first == "X"
                let value = UInt32(name.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10)
                return value.flatMap(Unicode.Scalar.init).map { String($0) } ?? String(match.0)
            }
            return named[String(name)] ?? String(match.0)
        }
    }
}
