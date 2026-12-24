import CoreGraphics
import Foundation

/// Una pantalla en coordenadas de AppKit. `area`: lo que dejan libre la barra de menús y el Dock.
struct MascotScreen: Equatable {
    var id: String
    var frame: CGRect
    var area: CGRect
}

/// Lo que se recuerda de dónde se dejó.
struct MascotMemory: Codable, Equatable {
    /// En tanto por uno del área visible: el borde izquierdo y el de abajo de la cabeza.
    struct Spot: Codable, Equatable {
        var x: Double
        var y: Double
        /// Hundida en el borde de abajo.
        var sunk: Bool
    }
    /// La pantalla en la que se dejó la última vez y un sitio por pantalla.
    var screen: String?
    var spots: [String: Spot] = [:]
    /// Por dónde se asoma, a lo ancho de la ventana de delante.
    var ratio = 0.75
}

/// Dónde va, si está tapada y por dónde se asoma. Todo en coordenadas de AppKit (origen abajo a la izquierda) y sin tocar nada.
enum MascotSpot {
    static let width: CGFloat = 118
    static let size = CGSize(width: width, height: width * 0.94)
    static let factoryInset: CGFloat = 28
    /// Lo que queda bajo el borde cuando está hundida.
    static let sunk = size.height * 0.12
    static let snap: CGFloat = 40
    /// Lo que se ve al asomarse.
    static let peeking = width * 0.6
    /// De la cabeza asomada a cada esquina de la ventana, como poco.
    static let corner: CGFloat = 40
    /// Sitio para la sombra (entera: cortada se ve una raya sobre un fondo claro), el giro y la respiración.
    static let margin = (side: CGFloat(44), top: CGFloat(30), bottom: CGFloat(58))
    static let bubbleGap: CGFloat = 8, bubbleInset: CGFloat = 8, bubbleShadow: CGFloat = 18

    /// CGWindowList cuenta desde arriba a la izquierda de la pantalla principal; AppKit, desde abajo.
    static func appKit(_ r: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    private static func clamp(_ v: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { min(max(v, low), max(low, high)) }

    // MARK: El escritorio

    static func factory(_ area: CGRect) -> CGRect {
        fit(CGPoint(x: area.maxX - factoryInset - width, y: area.minY - sunk), in: area)
    }

    /// La cabeza con esa esquina, sin salirse: por abajo puede hundirse.
    static func fit(_ origin: CGPoint, in area: CGRect) -> CGRect {
        CGRect(origin: CGPoint(x: clamp(origin.x, area.minX, area.maxX - width),
                               y: clamp(origin.y, area.minY - sunk, area.maxY - size.height)), size: size)
    }

    static func head(_ spot: MascotMemory.Spot, in area: CGRect) -> CGRect {
        let y = spot.sunk ? area.minY - sunk : area.minY + max(0, spot.y * area.height)
        return fit(CGPoint(x: area.minX + spot.x * area.width, y: y), in: area)
    }

    static func spot(_ head: CGRect, in area: CGRect) -> MascotMemory.Spot {
        let sunk = head.minY - area.minY < snap
        return .init(x: (head.minX - area.minX) / max(1, area.width), y: sunk ? 0 : (head.minY - area.minY) / max(1, area.height), sunk: sunk)
    }

    /// Donde se dejó; si esa pantalla no está, el sitio de fábrica en la principal (la primera).
    static func place(_ memory: MascotMemory, screens: [MascotScreen]) -> (screen: MascotScreen, head: CGRect)? {
        if let id = memory.screen, let screen = screens.first(where: { $0.id == id }), let spot = memory.spots[id] {
            return (screen, head(spot, in: screen.area))
        }
        return screens.first.map { ($0, factory($0.area)) }
    }

    /// La pantalla de un punto; entre dos o fuera de todas, la más cercana.
    static func screen(at p: CGPoint, in screens: [MascotScreen]) -> MascotScreen? {
        func distance(_ r: CGRect) -> CGFloat { hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY)) }
        return screens.min { distance($0.frame) < distance($1.frame) }
    }

    /// Lo que se ve de la cabeza en el escritorio.
    static func visible(_ head: CGRect, in area: CGRect) -> CGRect { head.intersection(area) }

    /// Alguna ventana, ella sola, le tapa más de la mitad.
    static func isCovered(_ rect: CGRect, by windows: [FrontWindow]) -> Bool {
        let whole = rect.width * rect.height
        return windows.contains { w in
            let both = w.frame.intersection(rect)
            return !both.isNull && both.width * both.height > whole / 2
        }
    }

    /// Una ventana que ocupa la pantalla entera: ahí no se pinta nada.
    static func isFullScreen(_ windows: [FrontWindow], on screen: MascotScreen) -> Bool {
        let first = windows.first { screen.frame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
        return first.map { $0.frame.width >= screen.frame.width && $0.frame.minY <= screen.frame.minY && $0.frame.maxY >= screen.area.maxY } ?? false
    }

    // MARK: Asomarse

    /// La cabeza asomada por el borde de arriba de esa ventana. Nil: no hay sitio encima o no cabe entre las esquinas.
    static func peek(_ window: CGRect, ratio: Double, area: CGRect) -> CGRect? {
        let edge = window.maxY
        guard edge >= area.minY, area.maxY - edge >= peeking else { return nil }
        let low = max(window.minX + corner, area.minX), high = min(window.maxX - corner, area.maxX) - width
        guard high >= low else { return nil }
        let x = clamp(window.minX + ratio * window.width - width / 2, low, high)
        return CGRect(x: x, y: edge + peeking - size.height, width: width, height: size.height)
    }

    static func ratio(centerX: CGFloat, in window: CGRect) -> Double { min(1, max(0, (centerX - window.minX) / max(1, window.width))) }

    /// La ventana de delante de esa pantalla, si se puede asomar a ella. Las propias (Ajustes, la guía) no valen, pero tapan.
    static func peekTarget(_ windows: [FrontWindow], on screen: MascotScreen, ownPID: pid_t, ratio: Double) -> FrontWindow? {
        guard let index = windows.firstIndex(where: { $0.pid != ownPID && screen.frame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }),
              let head = peek(windows[index].frame, ratio: ratio, area: screen.area) else { return nil }
        let seen = CGRect(x: head.minX, y: windows[index].frame.maxY, width: head.width, height: peeking)
        return windows[..<index].contains { $0.frame.intersects(seen) } ? nil : windows[index]
    }

    // MARK: La ventana propia

    struct Layout: Equatable {
        /// En la pantalla.
        var panel: CGRect
        /// Dentro del panel, desde arriba a la izquierda, como lo quiere el personaje.
        var head: CGRect
        /// Dentro del panel, desde abajo a la izquierda. Nil: sin globo.
        var bubble: CGRect?
    }

    /// El panel mide lo justo y no se sale de `clip`: el área visible, o lo que queda por encima del borde de la ventana.
    /// Nil: el globo no cabe.
    static func layout(head: CGRect, clip: CGRect, bubble: CGSize? = nil) -> Layout? {
        var box = CGRect(x: head.minX - margin.side, y: head.minY - margin.bottom,
                         width: head.width + 2 * margin.side, height: head.height + margin.bottom + margin.top)
        var balloon: CGRect?
        if let bubble {
            let x = clamp(head.midX - bubble.width / 2, clip.minX + bubbleInset, clip.maxX - bubbleInset - bubble.width)
            var y = head.maxY + bubbleGap
            if y + bubble.height > clip.maxY {
                // Arriba del todo no cabe encima: va debajo.
                y = head.minY - bubbleGap - bubble.height
                guard y >= clip.minY else { return nil }
            }
            balloon = CGRect(origin: CGPoint(x: x, y: y), size: bubble)
            box = box.union(balloon!.insetBy(dx: -bubbleShadow, dy: -bubbleShadow))
        }
        let panel = box.intersection(clip).integral.intersection(clip)
        guard !panel.isNull else { return nil }
        return Layout(panel: panel,
                      head: CGRect(x: head.minX - panel.minX, y: panel.maxY - head.maxY, width: head.width, height: head.height),
                      bubble: balloon.map { $0.offsetBy(dx: -panel.minX, dy: -panel.minY) })
    }

    /// Los clics solo cuentan sobre la cabeza.
    static func isOnHead(_ p: CGPoint, _ head: CGRect) -> Bool {
        let x = (p.x - head.midX) / (head.width / 2), y = (p.y - head.midY) / (head.height / 2)
        return x * x + y * y <= 1
    }
}
