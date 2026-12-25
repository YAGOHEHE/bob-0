import NimbusCore
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Los colores de los ajustes y la guía, en claro y oscuro. Los de la ventana están en `Theme`.
enum Palette {
    static let surface = dynamic(0xFFFFFF, 0x1E2023)
    static let text = dynamic(0x191B1E, 0xF1F2F4)
    static let secondary = dynamic(0x5F646B, 0xA3A9B1)
    static let link = dynamic(0x1C5FD6, 0x8BB4FF)
    static let warning = dynamic(0xB4450F, 0xFF9A66)

    private static func dynamic(_ light: Int, _ dark: Int) -> Color {
        #if os(macOS)
        return Color(nsColor: NSColor(name: nil) { a in
            let v = a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        })
        #else
        return Color(uiColor: UIColor { traits in
            let v = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        })
        #endif
    }
}

/// Horas y fechas en español de España, con el calendario que se le pasa.
struct TimeText {
    let calendar: Calendar

    private func string(_ date: Date, _ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES"); f.calendar = calendar; f.timeZone = calendar.timeZone; f.dateFormat = pattern
        return f.string(from: date)
    }
    func time(_ d: Date) -> String { string(d, "H:mm") }
    func day(_ d: Date) -> String { string(d, "d MMM") }
    /// «a la 1:00», «a las 13:00».
    func at(_ d: Date) -> String { (calendar.component(.hour, from: d) == 1 ? "a la " : "a las ") + time(d) }
    /// Para «hasta…»: «las 18:00», «la 1:00», «el 13 ene a las 8:00».
    func until(_ d: Date, now: Date) -> String {
        calendar.isDate(d, inSameDayAs: now) ? String(at(d).dropFirst(2)) : "el \(day(d)) \(at(d))"
    }
    /// «a las 9:10», «ayer a las 21:00», «el 3 ene a las 9:00».
    func moment(_ d: Date, now: Date) -> String {
        if calendar.isDate(d, inSameDayAs: now) { return at(d) }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(d, inSameDayAs: y) { return "ayer " + at(d) }
        return "el \(day(d)) \(at(d))"
    }
    /// Para «es de…»: «las 9:10», «ayer a las 21:00», «el 3 ene a las 9:00».
    func of(_ d: Date, now: Date) -> String { calendar.isDate(d, inSameDayAs: now) ? String(at(d).dropFirst(2)) : moment(d, now: now) }
}

extension Source {
    var displayName: String {
        switch self {
        case .calendar: return "Calendar"
        case .classroom: return "Classroom"
        case .gmail: return "Gmail"
        case .coursera: return "Coursera"
        }
    }
}

struct SampleBadge: View {
    var body: some View {
        Text("Ejemplo")
            .font(.system(.subheadline, design: .rounded).weight(.bold))
            .padding(.horizontal, 8).padding(.vertical, 2)
            .foregroundStyle(Palette.surface)
            .background(Palette.text, in: Capsule())
            .fixedSize()
            .accessibilityLabel("Datos de ejemplo")
    }
}
