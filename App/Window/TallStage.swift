import Foundation
import Observation

// La colocación del iPad, sin vistas: la talla vertical, la barra de abajo y qué hace deslizar el dedo.
// Los números son los de `MEDIDAS.md`, sobre 834×1194. El Mac no usa nada de esto en la app.

/// La talla vertical. Las medidas del dibujo entran tal cual en sus funciones y salen en puntos de esta ventana.
struct TallStage: Equatable {
    static let design = CGSize(width: 834, height: 1194)
    static let margin: CGFloat = 20
    static let gap: CGFloat = 16
    /// Encima de la barra, en el dibujo.
    static let designFloor: CGFloat = 1084
    /// Lo que la cápsula de estado quita por arriba.
    static let statusRoom: CGFloat = 48
    static let smallestText: CGFloat = 17
    static let smallestTouch: CGFloat = 44

    /// Lo que queda libre: la ventana menos el teclado.
    var size: CGSize
    /// La ventana entera.
    var full: CGSize
    var hasStatus: Bool
    /// La escala de la ventana: la de la barra.
    var base: CGFloat
    /// La escala de lo que va encima de la barra: con la cápsula de estado, un poco menor.
    var k: CGFloat

    /// Ancho de 680 o más, más alto que ancho y 900 de alto o más. Lo decide la ventana entera: el teclado no cambia de talla.
    static func fits(_ full: CGSize) -> Bool { full.width >= 680 && full.height > full.width && full.height >= 900 }

    init?(full: CGSize, free: CGSize? = nil, hasStatus: Bool = false) {
        guard Self.fits(full) else { return nil }
        self.full = full
        size = free ?? full
        self.hasStatus = hasStatus
        base = min(full.width / Self.design.width, full.height / Self.design.height)
        let floor = full.height - (Self.design.height - Self.designFloor) * base
        k = hasStatus ? min(base, (floor - Self.statusRoom * base) / Self.designFloor) : base
    }

    var bar: BarLayout { BarLayout(window: size, tallScale: base) }
    /// Hasta dónde llega lo de encima de la barra (1084 en el dibujo).
    var floor: CGFloat { bar.y - 16 * base }
    var top: CGFloat { hasStatus ? Self.statusRoom * base : 0 }
    var isKeyboardUp: Bool { size.height < full.height - 100 }

    // MARK: Del dibujo a la ventana

    func pt(_ value: CGFloat) -> CGFloat { value * k }
    func font(_ value: CGFloat) -> CGFloat { max(Self.smallestText, value * k) }
    func touch(_ value: CGFloat) -> CGFloat { max(Self.smallestTouch, value * k) }

    /// Una altura contada desde arriba (la hora, los títulos).
    func y(_ design: CGFloat) -> CGFloat { top + design * k }
    /// Una altura contada desde la barra (los bloques, Bob-0): lo que sobra de alto queda entre lo de arriba y él.
    func up(_ design: CGFloat) -> CGFloat { floor - (Self.designFloor - design) * k }

    /// Pegado a la izquierda, al centro o a la derecha.
    func x(_ design: CGFloat) -> CGFloat { design * k }
    func mid(_ design: CGFloat) -> CGFloat { size.width / 2 + (design - Self.design.width / 2) * k }
    func right(_ design: CGFloat) -> CGFloat { size.width - (Self.design.width - design) * k }

    /// El ancho de los bloques: lo que sobra a lo ancho lo ganan ellos (794 en el dibujo).
    var blockWidth: CGFloat { size.width - 2 * Self.margin }
    /// Un bloque a todo el ancho, por su `y` y su alto del dibujo, colgado de la barra.
    func block(_ y: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: Self.margin, y: up(y), width: blockWidth, height: pt(height))
    }

    /// La cápsula de estado, arriba a la izquierda (44 de alto, hasta 794 de ancho).
    var statusRect: CGRect { CGRect(x: Self.margin, y: 30 * base, width: blockWidth, height: Self.smallestTouch) }
}

/// La barra de abajo del iPad: las cuatro palabras y «Pregúntame algo». La misma en todas las tallas.
struct BarLayout: Equatable {
    var nav: CGRect
    var ask: CGRect
    var fontSize: CGFloat
    var isSmall: Bool
    /// El botón de preguntar es solo el círculo.
    var isRoundAsk: Bool

    var y: CGFloat { nav.minY }
    /// La marca de la pantalla en la que se está (56 de 68).
    var markerHeight: CGFloat { nav.height - 2 * inset }
    /// Del borde de la barra a la marca.
    var inset: CGFloat { isSmall ? 5 : 6 }

    /// `tallScale`: la escala de la talla vertical. Nil: apaisada, partida o ventana baja.
    init(window: CGSize, tallScale: CGFloat? = nil) {
        let w = window.width, h = window.height
        if let k = tallScale {
            let height = max(44, 68 * k), y = h - 26 * k - height, m = TallStage.margin
            nav = CGRect(x: m, y: y, width: 436 * k, height: height)
            ask = CGRect(x: nav.maxX + 16, y: y, width: w - m - nav.maxX - 16, height: height)
            fontSize = max(17, 21 * k)
            isSmall = false
            isRoundAsk = false
        } else if w < 680 {
            // Con 320 no caben las cuatro palabras a 17.
            let narrow = w < 350, m: CGFloat = narrow ? 8 : 12, y = h - 26 - 60, round: CGFloat = narrow ? 60 : 66
            nav = CGRect(x: m, y: y, width: w - 3 * m - round, height: 60)
            ask = CGRect(x: w - m - round, y: y, width: round, height: 60)
            fontSize = narrow ? 16 : 17
            isSmall = true
            isRoundAsk = true
        } else {
            let m: CGFloat = 20, height: CGFloat = 68, y = h - (h > w ? 26 : 24) - height
            // Apaisada: entre las dos queda hueco para la acción de la pantalla («Planificar»).
            let askX: CGFloat = w >= 1000 ? 700 : 472
            let isRound = w - m - askX < 220
            nav = CGRect(x: m, y: y, width: isRound ? min(436, w - 2 * m - 16 - height) : 436, height: height)
            ask = isRound ? CGRect(x: w - m - height, y: y, width: height, height: height) : CGRect(x: askX, y: y, width: w - m - askX, height: height)
            fontSize = 21
            isSmall = false
            isRoundAsk = isRound
        }
    }

    /// Desde el final de las palabras hasta el margen: donde Semana pone su barra en apaisado.
    var rest: CGRect { CGRect(x: nav.maxX + 16, y: y, width: max(0, ask.maxX - nav.maxX - 16), height: nav.height) }
}

/// Por dónde va el dedo que se desliza a los lados: la marca de la barra lo sigue. Aparte del escenario para no redibujarlo entero.
@MainActor @Observable final class PadSwipeTrack {
    /// De -1 (la pantalla de la izquierda) a 1 (la de la derecha).
    private(set) var progress: CGFloat = 0
    /// Hay un dedo deslizándose: la marca va con él, sin animación.
    private(set) var isSwiping = false

    /// A medio camino es cuando, al soltar, cambia (`PadSwipe.action`). Donde no hay a dónde ir, cede un poco y ya.
    static func progress(_ translation: CGSize, on screen: Screen) -> CGFloat {
        let dx = translation.width
        guard screen != .weather, let i = Screen.tabs.firstIndex(of: screen), abs(dx) > 1.8 * abs(translation.height) else { return 0 }
        let side = dx < 0 ? 1 : -1, k = min(1, max(0, (abs(dx) - 30) / 80))
        return CGFloat(side) * (Screen.tabs.indices.contains(i + side) ? k : k * 0.08)
    }

    func move(_ translation: CGSize, on screen: Screen) {
        if !isSwiping { isSwiping = true }
        let next = Self.progress(translation, on: screen)
        if progress != next { progress = next }
    }

    func end() {
        if isSwiping { isSwiping = false }
        if progress != 0 { progress = 0 }
    }
}

/// Qué pide un dedo que se desliza.
enum PadSwipe: Equatable {
    case screen(Screen)
    /// Tirar de los ojos hacia arriba.
    case ask
    /// Bajar en Preguntar.
    case close
    /// Bajar en Hoy.
    case refresh

    /// Si el dedo, por hacia dónde arranca, va a pedir algo de esto.
    static func begins(on screen: Screen, translation t: CGSize, onEyes: Bool, isAsking: Bool) -> Bool {
        if abs(t.width) > abs(t.height) { return screen != .weather && Screen.tabs.contains(screen) }
        // Con lo que hace falta para que valga, qué pediría.
        return action(on: screen, translation: CGSize(width: 0, height: t.height < 0 ? -90 : 90), onEyes: onEyes, isAsking: isAsking) != nil
    }

    /// `onEyes`: se ha empezado encima de los ojos. `isAsking`: en Preguntar sin conversación a medias.
    static func action(on screen: Screen, translation: CGSize, onEyes: Bool, isAsking: Bool) -> PadSwipe? {
        let dx = translation.width, dy = translation.height
        if abs(dx) >= 70, abs(dx) > 1.8 * abs(dy) {
            // En Tiempo el dedo arrastra el sol.
            guard screen != .weather, let i = Screen.tabs.firstIndex(of: screen) else { return nil }
            let next = i + (dx < 0 ? 1 : -1)
            return Screen.tabs.indices.contains(next) ? .screen(Screen.tabs[next]) : nil
        }
        guard abs(dy) >= 90, abs(dy) > 1.8 * abs(dx) else { return nil }
        if dy < 0 { return onEyes && screen != .week && screen != .weather && screen != .assistant ? .ask : nil }
        if screen == .assistant { return isAsking ? .close : nil }
        return screen == .today ? .refresh : nil
    }
}
