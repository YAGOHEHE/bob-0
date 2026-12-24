import NimbusCore
import SwiftUI

/// Cómo enseña macOS el widget: con color, o sin él porque hay otra app delante (`vibrant`) o el sistema lo tiñe (`accented`).
enum WidgetMode: Equatable { case full, vibrant, accented }

/// Los colores de cada pieza en un aspecto y un modo. Salen de `Theme`; aquí solo lo que el catálogo tiene de más.
struct WidgetStyle {
    var theme: Theme
    var mode: WidgetMode

    init(look: AppSettings.Look, scheme: ColorScheme, mode: WidgetMode) {
        theme = switch look {
        case .color: .color
        case .light: .light
        case .automatic: scheme == .dark ? .color : .light
        }
        self.mode = mode
    }

    var muted: Bool { mode != .full }

    static func rgb(_ value: UInt32, _ alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double(value >> 16 & 0xff) / 255, green: Double(value >> 8 & 0xff) / 255, blue: Double(value & 0xff) / 255, opacity: alpha)
    }

    /// Los pesos del catálogo para la hora y los títulos.
    var numberWeight: Double { theme.isLight ? 590 : 650 }
    var titleWeight: Double { theme.isLight ? 620 : 660 }

    var cueHex: UInt32 { theme.isLight ? 0x1d2140 : 0x1b1211 }
    var cueLightHex: UInt32 { theme.isLight ? 0x46507f : 0x4a3830 }

    /// Texto encima del fondo general.
    var over: Color { muted ? .white : theme.over }
    /// En Color, una pizca más claro que el de la ventana: sobre el verde de arriba del widget no llegaba a 4,5:1.
    var over2: Color { muted ? .white.opacity(0.85) : theme.isLight ? theme.over2 : Self.rgb(0xf2faf3) }
    func ink(_ tone: Tone) -> Color { muted ? .white : theme.paint(tone).ink }
    var paperInk: Color { muted ? .white : theme.ink }
    var paperInk2: Color { muted ? .white.opacity(0.85) : theme.paper2 }
    var cueInk: Color { muted ? .white : theme.eye }
    var veil: Color { muted ? .white.opacity(0.12) : theme.isLight ? Self.rgb(0x2f56a0, 0.13) : theme.veil }
    /// El fondo y su luz: los del catálogo, algo más vivos que los de la ventana en Color.
    var ground: [Color] { theme.isLight ? theme.ground : [Self.rgb(0x02806a), Self.rgb(0x00735d), Self.rgb(0x00604e)] }
    var glow: Color { theme.isLight ? theme.glow : Self.rgb(0x2cba96, 0.5) }
    /// Una sola sombra para todo lo que flota, sin teñirla de cada color.
    var shadow: Color? { muted ? nil : theme.isLight ? Self.rgb(0x2c4888, 0.34) : Self.rgb(0x002e25, 0.6) }
    var block: Color { .white.opacity(0.2) }
    var button: Color { muted ? .white.opacity(0.9) : theme.button }
    var buttonInk: Color { muted ? Self.rgb(0x2b3440) : theme.buttonInk }
    /// El hilo del curso.
    var thread: Color { muted ? .white : theme.isLight ? theme.focus : theme.accent }
}
