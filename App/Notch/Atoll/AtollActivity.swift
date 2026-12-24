import AppKit
import NimbusCore

/// Lo que se le manda a Atoll de un aviso. Atoll lo guarda sin cifrar: de un correo, solo quién escribe.
struct AtollActivity: Equatable, Sendable {
    enum Side: Equatable, Sendable { case text(String), countdown(Date) }
    /// Siempre el mismo: solo hay un aviso puesto, y así se puede quitar el que dejara una vez anterior.
    static let noticeID = "local.nimbus.aviso"

    var id: String, title: String, detail: String?, icon: Data, side: Side
    /// Segundos de la frase; nil: no sale.
    var phrase: Double?

    func descriptor(bundleID: String) -> [String: Any] {
        let white: [String: Any] = ["red": 1, "green": 1, "blue": 1, "alpha": 1]
        let font: [String: Any] = ["size": 13, "weight": "semibold", "design": "rounded", "isMonospacedDigit": true]
        let trailing: [String: Any] = switch side {
        case .text(let text): ["type": "text", "text": text, "font": font, "color": white]
        case .countdown(let date): ["type": "countdownText", "targetDate": date.timeIntervalSinceReferenceDate, "font": font, "color": white]
        }
        var peek: [String: Any] = ["enabled": phrase != nil, "style": "standard", "showOnUpdate": phrase != nil]
        if let phrase { peek["duration"] = phrase }
        var out: [String: Any] = [
            "id": id, "bundleIdentifier": bundleID, "priority": "high", "title": title,
            "leadingIcon": ["type": "image", "data": icon.base64EncodedString(), "size": [26, 20], "cornerRadius": 0] as [String: Any],
            "trailingContent": trailing, "progress": 0, "accentColor": white, "allowsMusicCoexistence": true,
            "metadata": [String: String](), "centerTextStyle": "inheritUser", "sneakPeekConfig": peek,
        ]
        if let detail { out["subtitle"] = detail }
        return out
    }
}

/// Qué se dice de cada aviso.
enum AtollText {
    static func activity(_ n: Notice, icon: Data, notch: CGFloat) -> AtollActivity {
        var title = n.title
        var detail: String? = n.detail
        let side: AtollActivity.Side
        switch n.kind {
        case .leaveSoon: side = .countdown(n.expires)
        case .mail:
            // El detalle es el asunto: no se toca.
            title = "\(BoardText.named(n.title, to: 40)) te ha escrito"
            detail = nil
            side = .text("Correo")
        // Sin «Hola» a los dos lados.
        case .greeting: side = .text(!n.side.isEmpty ? n.side : n.title.hasPrefix("Hola") ? "Hoy" : "Hola")
        case .dueSoon, .course, .problem: side = .text(n.side)
        }
        if var d = detail {
            if d.hasSuffix("."), !d.hasSuffix("..") { d.removeLast() }
            detail = d.isEmpty ? nil : d
        }
        let width = AtollLayout.width(notch: notch, side: side, now: n.expires)
        detail = detail.map { fitted($0, after: title, width: width) }
        return AtollActivity(id: AtollActivity.noticeID, title: title, detail: detail, icon: icon, side: side,
                             phrase: seconds(title, detail, width: width))
    }

    /// Lo que la frase se sale de su hueco.
    static func overflow(_ title: String, _ detail: String?, width: CGFloat) -> CGFloat {
        let line = [title, detail].compactMap { $0 }.joined(separator: " • ")
        return (line as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width - (width - 30)
    }

    /// Si ni en 9 s se ve el final, se acortan los nombres y se conserva lo que se dice de ellos.
    private static func fitted(_ detail: String, after title: String, width: CGFloat) -> String {
        // 9 s menos la pausa de Atoll y 1 s para leer el final, a 30 pt/s.
        func fits(_ d: String) -> Bool { overflow(title, d, width: width) <= (9 - 1.1 - 1) * 30 }
        guard !fits(detail) else { return detail }
        var name = detail, tail = ""
        for mark in [": no he podido", " empieza a ", ", unos ", ", a las ", ", a la ", ", de "] {
            guard let r = detail.range(of: mark, options: .backwards) else { continue }
            name = String(detail[..<r.lowerBound])
            tail = String(detail[r.lowerBound...])
            break
        }
        var head = name, limit = name.count
        while limit > 20, !fits(head + tail) {
            limit -= 1
            head = BoardText.named(name, to: limit)
        }
        // «, de <asignatura>» también es un nombre.
        if tail.hasPrefix(", de ") {
            let course = String(tail.dropFirst(5))
            var limit = course.count
            while limit > 12, !fits(head + tail) {
                limit -= 1
                tail = ", de " + BoardText.named(course, to: limit)
            }
        }
        return head + tail
    }

    /// 5 s; si no cabe, lo que tarde Atoll en deslizarla, hasta 9.
    static func seconds(_ title: String, _ detail: String?, width: CGFloat) -> Double {
        let over = overflow(title, detail, width: width)
        return over > 0 ? min(9, max(5, 1.1 + Double(over) / 30 + 2)) : 5
    }
}

/// Las medidas de Atoll con un aviso puesto, en coordenadas de pantalla de AppKit.
struct AtollLayout: Equatable {
    static let height: CGFloat = 64

    /// El ancho del aviso con música, que es el que tapa la portada.
    var width: CGFloat
    var ear: CGRect
    /// Todo el aviso; sin música es más ancho.
    var hitArea: CGRect

    init(geometry: NotchGeometry, side: AtollActivity.Side, now: Date) {
        let notch = geometry.notch, top = geometry.screenFrame.maxY, mid = geometry.midX
        let center = notch.width + 4, right = Self.trailing(notch: notch.width, side: side, now: now)
        width = Self.width(notch: notch.width, side: side, now: now)
        ear = CGRect(x: mid - width / 2, y: top - notch.height, width: (width - notch.width) / 2, height: notch.height)
        let alone = 8 + 44 + center + max(44, right) + 8
        hitArea = CGRect(x: mid - alone / 2, y: top - Self.height, width: alone, height: Self.height)
    }

    static func width(notch: CGFloat, side: AtollActivity.Side, now: Date) -> CGFloat {
        8 + 20 + (notch + 4) + trailing(notch: notch, side: side, now: now) + 8
    }

    static func trailing(notch: CGFloat, side: AtollActivity.Side, now: Date) -> CGFloat {
        let base = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 13) } ?? base
        func measure(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
        let content = switch side {
        case .text(let text): measure(text) + 32
        case .countdown(let date): measure(date.timeIntervalSince(now) >= 3600 ? "00:00:00" : "00:00") + 24
        }
        return min(max(20, content), 20 + (notch + 4) * 0.6)
    }
}
