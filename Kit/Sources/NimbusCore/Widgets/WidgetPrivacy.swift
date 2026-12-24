import Foundation

/// Lo que viene de fuera, antes de escribirlo donde lo leen los widgets: sin enlaces, direcciones ni caracteres que no se ven.
public enum WidgetPrivacy {
    private static let domain = #"(?:[\p{L}\p{N}-]+\.)+"#
    /// Cualquier cosa con esquema, con «www.», un dominio con ruta o uno de los finales de siempre.
    private static let link = #"(?i)\S*://\S*|\S*www\.\S*|\b"# + domain + #"\p{L}{2,}/\S*|\b"# + domain
        + #"(?:com|org|net|es|edu|us|io|me|app|dev|info)\b(?:[?#:]\S*)?"#
    private static let address = #"[\p{L}\p{N}._%+'-]*[@＠][\p{L}\p{N}._-]*"#

    static func carriesLink(_ s: String) -> Bool {
        s.contains("@") || s.contains("＠") || s.range(of: link, options: .regularExpression) != nil
    }

    /// Vacío si no queda nada que leer.
    public static func clean(_ s: String, limit: Int = 120) -> String {
        var text = BoardText.clean(String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.properties.generalCategory != .control || $0.properties.isWhitespace })), empty: "")
        if carriesLink(text) {
            text = text.replacingOccurrences(of: link, with: "", options: .regularExpression)
                .replacingOccurrences(of: address, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\(\s*\)|\[\s*\]|<\s*>"#, with: "", options: .regularExpression)
            text = BoardText.clean(text, empty: "").trimmingCharacters(in: CharacterSet(charactersIn: " .,;:|-–·()<>[]\""))
        }
        return BoardText.clipped(text, to: limit)
    }
}
