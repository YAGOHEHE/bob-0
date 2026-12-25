#if DEBUG
import Foundation

/// `--clock <estado>`: pinta un estado del modo reloj con datos inventados, para las capturas.
/// Estados: reloj, noche, cara, bloques, cero-cara, cero-bloques, largo-cara, aviso-cara, aviso-bloques, bandeja, bandeja-cara,
/// bandeja-bloques, paso-cara-50 y paso-bloques-50 (el número es el tanto por ciento del paso).
struct ClockDemo {
    var content: ClockContent
    var tray: Bool?
    var t: Double?
    var isNight: Bool { content.isNight }

    static var requested: ClockDemo? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let i = arguments.firstIndex(of: "--clock"), arguments.indices.contains(i + 1) else { return nil }
        return ClockDemo(arguments[i + 1])
    }

    init?(_ name: String) {
        var content = ClockContent()
        content.time = "13:05"
        content.line = "Física a las 15:30 en el aula 12"
        let parts = name.split(separator: "-").map(String.init)
        let face: FocusFace = parts.contains("bloques") ? .blocks : .face
        func focus(_ minutes: Int, of total: Int) -> ClockFocus {
            ClockFocus(face: face, title: "Problemas del tema 7", minutes: minutes, fractionLeft: Double(minutes) / Double(total))
        }
        switch parts.first {
        case "reloj": break
        case "noche": content.isNight = true; content.time = "23:40"
        case "cara", "bloques": content.focus = focus(18, of: 30)
        case "cero": content.focus = focus(0, of: 45)
        case "largo": content.focus = focus(120, of: 150)
        case "aviso":
            if parts.contains("bloques") { content.focus = focus(18, of: 30) }
            content.alert = ClockAlertText(headline: "Sal en 10 minutos", detail: "Física a las 15:30")
        case "bandeja":
            tray = true
            if parts.count > 1 { content.focus = focus(18, of: 30) }
        case "paso":
            content.focus = focus(30, of: 30)
            t = (Double(parts.last ?? "") ?? 50) / 100
        default: return nil
        }
        content.lastFocus = content.focus
        self.content = content
    }
}
#endif
