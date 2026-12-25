#if os(macOS)
import AppKit
#else
import UIKit
#endif

#if os(macOS)
private typealias PlatformFont = NSFont
#else
private typealias PlatformFont = UIFont
#endif
import CoreText
import NimbusCore
import SwiftUI

/// Las dos apariencias: Color y Claro.
/// Los valores salen de `base.css` del prototipo.
struct Theme: Equatable {
    struct Paint: Equatable {
        /// Degradado del bloque: arriba, medio (58 %) y abajo.
        var top: Color, middle: Color, bottom: Color
        /// Texto y texto menor.
        var ink: Color, ink2: Color
        var shadow: Color
    }
    var isLight = false
    var ink = hex(0x1b1211), paper = hex(0xfff5e4)
    /// Texto menor sobre papel.
    var paper2 = hex(0x6d5c50)
    /// Encima del fondo de la ventana: texto y texto menor.
    var over = hex(0xfff5e4), over2 = hex(0xe8f5ea)
    /// Huecos, propuestas, lo apagado.
    var veil = hex(0x00342a, 0.42), veil2 = hex(0x00342a, 0.6)
    var accent = hex(0x00735d), accentInk = hex(0xfff5e4)
    var button = hex(0x1b1211), buttonInk = hex(0xfff5e4)
    var soft = hex(0xffffff, 0.74), softInk = hex(0x1b1211)
    var eye = hex(0xfff5e4), body = hex(0x1b1211)
    var radius: CGFloat = 30
    /// Margen de la ventana y junta entre bloques.
    var gap: CGFloat = 14
    var clockWeight = 650.0, titleWeight = 660.0

    // Fondo de la ventana (170 grados: arriba, medio, abajo) y la luz que respira.
    var ground = [hex(0x00775f), hex(0x006f59), hex(0x00604e)]
    /// La del prototipo. Donde hay letra pequeña no llega a 4,5:1 encima: de eso se ocupa `GlowPlace`.
    var glow = hex(0x1cac88, 0.36)
    /// En Semana hay letra pequeña por todo lo alto, y la luz se queda en la que la deja leer.
    var glowOnSmallText = 0.38
    /// Inclinación del degradado de los bloques, en grados de CSS.
    var tilt = 160.0
    /// Brillo blanco en lo alto de cada bloque. Solo en Claro.
    var sheen = Color.clear
    // La sombra de CSS: desplazamiento, difuminado y cuánto se encoge.
    var shadowY: CGFloat = 16, shadowBlur: CGFloat = 26, shadowInset: CGFloat = 14
    var shadowTone = hex(0x002e25, 0.75)
    /// Anillos del foco.
    var focus = hex(0xfff5e4), focus2 = hex(0x1b1211)

    func paint(_ tone: Tone) -> Paint {
        func p(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ t: UInt32, _ t2: UInt32, _ s: Color) -> Paint {
            Paint(top: Self.hex(a), middle: Self.hex(b), bottom: Self.hex(c), ink: Self.hex(t), ink2: Self.hex(t2), shadow: s)
        }
        switch tone {
        case .paper: return Paint(top: paper, middle: paper, bottom: paper, ink: ink, ink2: paper2, shadow: shadowTone)
        case .veil: return Paint(top: veil, middle: veil, bottom: veil, ink: over, ink2: over2, shadow: .clear)
        default: break
        }
        if !isLight {
            let s = shadowTone
            switch tone {
            case .orange: return p(0xffa368, 0xff8c4b, 0xfb7f3c, 0x1b1211, 0x1b1211, s)
            case .yellow: return p(0xffdc85, 0xffcb57, 0xf8ba3c, 0x1b1211, 0x1b1211, s)
            case .mint: return p(0xc6f2dc, 0xa3e4c6, 0x86d5b2, 0x1b1211, 0x1b1211, s)
            case .cream: return p(0xfff8ec, 0xfbecd3, 0xf3dfbf, 0x1b1211, 0x5b4b40, s)
            default: return p(0xfdd3dd, 0xf9bfce, 0xf4adc1, 0x1b1211, 0x1b1211, s)
            }
        }
        switch tone {
        case .orange: return p(0xffeedb, 0xffc49d, 0xff8b6a, 0x48150b, 0x5e2415, Self.hex(0xde5634, 0.62))
        case .yellow: return p(0xfff8e2, 0xfff0c6, 0xffe6a3, 0x4d3502, 0x5f450c, Self.hex(0xc4921c, 0.52))
        case .mint: return p(0xe9faf1, 0xcdf0de, 0xaee3c9, 0x0d3d2b, 0x1c4f3b, Self.hex(0x1e825a, 0.45))
        case .cream: return p(0xe8f2ff, 0xd8e8fe, 0xc4dcfd, 0x12375f, 0x2b4c74, Self.hex(0x3268b4, 0.55))
        default: return p(0xfff1f3, 0xffdae2, 0xffc3d1, 0x571531, 0x6d2743, Self.hex(0xce4870, 0.5))
        }
    }

    static let color = Theme()
    static let light = Theme(
        isLight: true, ink: hex(0x1d2140), paper: hex(0xffffff), paper2: hex(0x5c6585), over: hex(0x1d2140), over2: hex(0x535c7d),
        veil: hex(0x2f56a0, 0.1), veil2: hex(0x2f56a0, 0.17), accent: hex(0xdfecff), accentInk: hex(0x12375f),
        button: hex(0x1d2140), buttonInk: hex(0xffffff), soft: hex(0xffffff, 0.86), softInk: hex(0x1d2140), eye: hex(0xffffff), body: hex(0x1d2140),
        radius: 44, gap: 20, clockWeight: 570, titleWeight: 610,
        ground: [hex(0xe6f0fe), hex(0xf7faff), hex(0xeff5fe)], glow: hex(0xffffff, 0.9), glowOnSmallText: 1, tilt: 176, sheen: hex(0xffffff, 0.72),
        shadowY: 26, shadowBlur: 40, shadowInset: 24, shadowTone: hex(0x2c4888, 0.42), focus: hex(0x2f6fe8), focus2: hex(0xffffff))

    private static func hex(_ rgb: UInt32, _ alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double(rgb >> 16 & 0xff) / 255, green: Double(rgb >> 8 & 0xff) / 255, blue: Double(rgb & 0xff) / 255, opacity: alpha)
    }
}

extension EnvironmentValues {
    @Entry var theme = Theme.color
    /// Con esto las vistas se dibujan en su estado final: sin animaciones, relojes ni Metal en vivo. Para `--render`.
    @Entry var isRendering = false
}

/// Pequeña, Mediana o Grande, según el ancho de la ventana (680 y 1000), como en el prototipo.
enum StageSize: Equatable {
    case small, medium, large
    init(_ width: CGFloat) { self = width < 680 ? .small : width < 1000 ? .medium : .large }
}

extension Font {
    /// La letra de la app: Google Sans Flex redondeada, incluida en la app. Peso de 400 a 800; ancho de 85 a 100.
    static func app(_ size: CGFloat, _ weight: Double = 520, width: Double = 100, contextual: Bool = true) -> Font {
        Font(AppFont.ctFont(size, weight, width: width, contextual: contextual))
    }
}

/// La misma letra en CoreText, para medir lo que se va a escribir.
enum AppFont {
    private final class Token {}
    private struct Key: Hashable { var size: CGFloat, weight: Double, width: Double, contextual: Bool }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [Key: CTFont] = [:]

    /// Se lee del archivo, sin registrarlo en el sistema: vale igual en la app, en `--render` y en las pruebas.
    private static let base: CTFontDescriptor? = {
        guard let url = Bundle(for: Token.self).url(forResource: "GoogleSansFlex-Rounded", withExtension: "ttf"),
              let all = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] else { return nil }
        return all.first
    }()

    static var isBundled: Bool { base != nil }

    /// `contextual`: las alternativas contextuales, como los dos puntos subidos entre cifras. El navegador del catálogo
    /// las quita en los textos con espaciado.
    static func ctFont(_ size: CGFloat, _ weight: Double = 520, width: Double = 100, contextual: Bool = true) -> CTFont {
        let key = Key(size: size, weight: min(max(weight, 400), 800), width: min(max(width, 85), 100), contextual: contextual)
        lock.lock()
        defer { lock.unlock() }
        if let font = cache[key] { return font }
        let font = make(key)
        // Al cambiar el tamaño de la ventana salen muchos tamaños distintos.
        if cache.count > 600 { cache.removeAll() }
        cache[key] = font
        return font
    }

    /// Lo que hay que mover un renglón centrado en su caja para que la línea base caiga donde en el prototipo: el navegador
    /// redondea el alto de la letra y también, hacia abajo, el medio interlineado. `lineHeight`: en veces el tamaño.
    static func baselineShift(_ size: CGFloat, _ weight: Double = 520, width: Double = 100, lineHeight: CGFloat = 1.3) -> CGFloat {
        let font = ctFont(size, weight, width: width)
        let half = (size * lineHeight - CTFontGetAscent(font).rounded() - CTFontGetDescent(font).rounded()) / 2
        return half.rounded(.down) - half
    }

    private static func make(_ key: Key) -> CTFont {
        guard let base else { return fallback(key) }
        // Los ejes «wght» y «wdth».
        let axes: [NSNumber: NSNumber] = [0x7767_6874: NSNumber(value: key.weight), 0x7764_7468: NSNumber(value: key.width)]
        var attributes: [CFString: Any] = [kCTFontVariationAttribute: axes]
        if !key.contextual { attributes[kCTFontFeatureSettingsAttribute] = [[kCTFontOpenTypeFeatureTag: "calt" as CFString, kCTFontOpenTypeFeatureValue: 0]] }
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(base, attributes as CFDictionary)
        return CTFontCreateWithFontDescriptor(descriptor, key.size, nil)
    }

    /// Sin el archivo, la redondeada del sistema.
    private static func fallback(_ key: Key) -> CTFont {
        let weight: PlatformFont.Weight = key.weight < 450 ? .regular : key.weight < 550 ? .medium : key.weight < 650 ? .semibold : key.weight < 750 ? .bold : .heavy
        let system = PlatformFont.systemFont(ofSize: key.size, weight: weight)
        let rounded = system.fontDescriptor.withDesign(.rounded).flatMap { PlatformFont(descriptor: $0, size: key.size) }
        return (rounded ?? system) as CTFont
    }
}
