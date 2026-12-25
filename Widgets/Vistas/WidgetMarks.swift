import CoreText
import NimbusCore
import SwiftUI

/// Los tres tamaños, con los puntos que miden en este Mac.
enum WidgetShape: Equatable {
    case small, medium, large
    var size: CGSize {
        switch self {
        case .small: CGSize(width: 164, height: 164)
        case .medium: CGSize(width: 344, height: 164)
        case .large: CGSize(width: 344, height: 344)
        }
    }
    /// Con lo que se hace el widget en un iPad de 11 pulgadas.
    var padSize: CGSize {
        switch self {
        case .small: CGSize(width: 155, height: 155)
        case .medium: CGSize(width: 342, height: 155)
        case .large: CGSize(width: 342, height: 342)
        }
    }
    static func of(_ kind: WidgetKind) -> WidgetShape {
        switch kind {
        case .next, .free, .due, .countdown, .face, .weather: .small
        case .day, .waiting, .ask, .course, .week: .medium
        case .today: .large
        }
    }
}

/// Un degradado con la inclinación en grados de CSS y, en Claro, el brillo de arriba.
struct WidgetFill: Equatable {
    var stops: [Gradient.Stop]
    var angle = 180.0
    var sheen: Color?
    /// Hasta dónde baja el brillo, en veces el alto.
    var sheenDepth = 0.52

    static func solid(_ color: Color) -> WidgetFill { WidgetFill(stops: [.init(color: color, location: 0), .init(color: color, location: 1)]) }
    var colors: [Color] { stops.map(\.color) }
}

/// Un texto ya partido y colocado, en puntos.
struct WidgetLabel: Equatable {
    var lines: [String]
    var size: CGFloat
    var weight: Double
    var tracking: CGFloat
    /// En veces el tamaño.
    var lineHeight: CGFloat
    var frame: CGRect = .zero
    var align: HorizontalAlignment = .leading
    var ink: Color
    /// Lo que tiene debajo, para medir el contraste.
    var under: [Color] = []
    var isCut = false
    /// El número principal, que el sistema puede teñir aparte.
    var isAccent = false

    var height: CGFloat { CGFloat(lines.count) * size * lineHeight }
    var width: CGFloat { lines.map { WidgetFit.width($0, size: size, weight: weight, tracking: tracking) }.max() ?? 0 }

    /// De arriba de la caja a la línea base, como la pone el navegador del catálogo.
    var baseline: CGFloat {
        let font = AppFont.ctFont(size, weight, contextual: tracking == 0)
        let ascent = CTFontGetAscent(font).rounded(), descent = CTFontGetDescent(font).rounded()
        return ((size * lineHeight - ascent - descent) / 2).rounded(.down) + ascent
    }
}

/// El personaje quieto: entero o solo los ojos. `box`: la cabeza, con su esquina de arriba a la izquierda y su ancho; sin
/// cuerpo, la caja de los dos ojos.
struct WidgetHead: Equatable {
    var box: CGRect
    var hasBody: Bool
    var face: WidgetFace = .open
    /// A dónde mira, de -1 a 1.
    var gaze = CGPoint.zero
    /// Donde no se dibuja: los bloques que la tapan cuando, apagados, se transparentarían.
    var holes: [CGRect] = []
    var holeRadius: CGFloat = 0
}

enum WidgetMark: Equatable {
    case box(CGRect, radius: CGFloat, fill: WidgetFill, shadow: Color?)
    case text(WidgetLabel)
    case head(WidgetHead)
}

/// Lo que se puede pulsar por separado del resto del widget.
struct WidgetTap: Equatable {
    enum Action: Equatable {
        case link(WidgetLink)
        case lesson(UUID, undo: Bool)
    }
    var frame: CGRect
    var action: Action
    var spoken: String
    var marks: [WidgetMark]
}

enum WidgetBackdrop: Equatable {
    case ground
    case fill(WidgetFill)
    case sky(SkyPiece)
}
