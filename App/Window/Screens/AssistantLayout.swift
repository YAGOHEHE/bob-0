import Foundation

// Las medidas del asistente, las de `asistente.css`. `cqw` y `cqh` son centésimas de la ventana.

struct AssistantLayout: Equatable {
    /// La escena cambia el tamaño de los ojos.
    enum Kind: Equatable { case plain, thinking, letter, ai, list, sleep, sending }

    var window: CGSize
    var size: StageSize
    var kind: Kind
    /// Margen a los lados.
    var pad: CGFloat
    var eyeSize: CGFloat
    var eyeTop: CGFloat
    /// Lo que queda libre bajo el texto.
    var bottom: CGFloat
    /// La frase, antes de multiplicar por lo larga que es.
    var phraseSize: CGFloat
    var textSize: CGFloat
    var textTop: CGFloat
    var buttonHeight: CGFloat
    var buttonFont: CGFloat
    var actionsTop: CGFloat
    var actionsGap: CGFloat
    var fieldFont: CGFloat
    var fieldLeading: CGFloat
    var pieFont: CGFloat
    /// La unidad de las piedras.
    var unit: CGFloat
    var isLow: Bool

    init(window: CGSize, gap: CGFloat, kind: Kind, hasPie: Bool) {
        let w = max(window.width, 1), h = max(window.height, 1)
        let cqw = w / 100, cqh = h / 100
        let size: StageSize = w < 680 ? .small : w < 1000 ? .medium : .large
        self.window = window
        self.size = size
        self.kind = kind
        let low = (size == .large && h <= 690) || (size == .medium && h <= 575)
        isLow = low

        var e: CGFloat, ey: CGFloat = 94
        switch size {
        case .medium:
            pad = gap + 28
            e = min(138, 23 * cqh)
            phraseSize = min(74, 9.75 * cqw, 13.5 * cqh)
            textSize = 20; textTop = 18; buttonHeight = 58; buttonFont = 19; actionsTop = 26; actionsGap = 10
            fieldFont = 18; fieldLeading = 26; pieFont = 15
            unit = min(17 * cqw, 21.5 * cqh)
            bottom = hasPie ? 52 : 40
            if low { bottom = hasPie ? 44 : 28 }
            switch kind {
            case .thinking: e = min(176, 29 * cqh)
            case .letter: e = min(106, 17.6 * cqh); ey = 86
            case .ai: e = min(118, 19.5 * cqh); ey = 88
            case .list: e = min(118, 19.5 * cqh); ey = 88; phraseSize = min(60, 7.9 * cqw, 11 * cqh)
            case .sleep: e = min(196, 33 * cqh); ey = 92; textSize = 26
            case .plain, .sending: break
            }
        case .large:
            pad = gap + 42
            e = min(178, 22.5 * cqh)
            phraseSize = min(9.9 * cqw, 16.2 * cqh)
            textSize = 26; textTop = 24; buttonHeight = 68; buttonFont = 23; actionsTop = 34; actionsGap = 14
            fieldFont = 21; fieldLeading = 32; pieFont = 17
            unit = min(17 * cqw, 23 * cqh)
            bottom = hasPie ? 70 : 56
            switch kind {
            case .thinking: e = min(250, 32 * cqh)
            case .letter: e = min(150, 19 * cqh); ey = 98
            case .ai: e = min(170, 21.5 * cqh); ey = 100
            case .list: e = min(170, 21.5 * cqh); ey = 100; phraseSize = min(8 * cqw, 13 * cqh)
            case .sleep: e = min(280, 36 * cqh); ey = 112; textSize = 36
            case .plain, .sending: break
            }
            if low {
                bottom = hasPie ? 54 : 40
                textSize = 21; textTop = 16; buttonHeight = 58; buttonFont = 19; actionsTop = 24
                fieldFont = 18; pieFont = 15
            }
        case .small:
            pad = 26
            e = min(106, 25.2 * cqw, 17.7 * cqh); ey = 88
            phraseSize = min(57, 13.6 * cqw, 9.7 * cqh)
            textSize = 17; textTop = 14; buttonHeight = 54; buttonFont = 18; actionsTop = 20; actionsGap = 10
            fieldFont = 18; fieldLeading = 26; pieFont = 15
            unit = min(105, 25 * cqw, 17.5 * cqh)
            bottom = hasPie ? 46 : 24
            switch kind {
            case .thinking: e = min(118, 28 * cqw, 20 * cqh)
            case .letter: e = min(88, 14.6 * cqh); ey = 86
            case .ai: e = min(88, 14.6 * cqh)
            case .list: e = min(88, 14.6 * cqh); phraseSize = min(50, 11.8 * cqw, 8.5 * cqh)
            case .sleep: e = min(130, 31 * cqw, 23 * cqh); ey = 104; textSize = 21
            case .plain, .sending: break
            }
        }
        eyeSize = e
        eyeTop = ey
    }

    var width: CGFloat { window.width - 2 * pad }

    var eyes: CGRect { CGRect(x: pad, y: eyeTop, width: eyeSize, height: eyeSize) }

    /// Los dos ojos separados, con la línea entre ellos.
    var thread: CGRect {
        let w = window.width, e = eyeSize
        if kind == .sending {
            return CGRect(x: pad, y: window.height * 0.44 - e * 0.42, width: w - 2 * pad, height: e * 0.84)
        }
        let right = pad + w * (size == .small ? 0.13 : 0.22)
        return CGRect(x: pad, y: eyeTop + e * (size == .small ? 0.6 : 0.16), width: w - pad - right, height: e * 0.74)
    }

    /// Hasta dónde puede subir el texto sin pisar los ojos.
    func ceiling(withThread: Bool) -> CGFloat {
        let box = withThread ? thread : eyes
        return box.minY + box.height * 1.06 + max(14, window.width * 0.022)
    }

    /// El punto al que miran sin ratón: abajo y un poco a la derecha, como `descansa([.12, .75])`.
    var restPoint: CGPoint {
        let e = eyeSize, sep = e * 0.16, r = max(e * 2.2, 130)
        let px = pad + e + sep / 2, py = eyeTop + e * 0.545
        return CGPoint(x: px + 0.12 * r, y: py + 0.75 * r * 0.8)
    }

    // MARK: Piedras

    /// Sitio de una piedra: sobre la curva del hombro, o en el montón de las cuatro preguntas.
    enum Place: Equatable {
        /// Ángulo en grados, tamaño, `low`: baja un poco en pequeño; `inside`: se mete hacia dentro.
        case shoulder(angle: Double, scale: CGFloat, low: Bool, inside: Bool)
        case pile(slot: Int, scale: CGFloat)
    }

    /// El eje sobre el que ruedan las piedras al entrar.
    var shoulderCenter: CGPoint {
        let small640 = window.width <= 640
        return CGPoint(x: window.width * (small640 ? 0.31 : 0.3), y: (small640 ? 50 : 48) + window.height * 0.85)
    }

    func stone(_ place: Place) -> CGRect {
        let w = window.width, h = window.height
        switch place {
        case let .shoulder(angle, scale, low, inside):
            let d = unit * scale
            // En el saludo pequeño los ojos ocupan el hombro: las novedades van en fila, debajo.
            if kind == .sleep && size == .small {
                let i: CGFloat = inside ? 2 : low ? 1 : 0, side = unit * 0.82
                return CGRect(x: pad + i * (side + 12), y: eyes.maxY + eyes.height * 0.14, width: side, height: side)
            }
            if inside && size == .small {
                let top = 56 + unit * (h >= 720 ? 2.7 : 1.66) - d / 2
                return CGRect(x: w - unit * 1.43 - d / 2, y: top, width: d, height: d)
            }
            let sale: CGFloat = inside ? -0.9 : 0.24
            let small640 = w <= 640
            let cx = w * (small640 ? 0.31 : 0.3), ar = w * (small640 ? 0.86 : 0.82), cima: CGFloat = small640 ? 50 : 48, rt = h * 0.85
            let g = (angle + (low && size == .small ? 3.5 : 0)) * .pi / 180
            let x = min(cx + (ar + d * sale) * CGFloat(sin(g)) - d / 2, w - d - 12)
            let y = cima + rt - (rt + d * sale) * CGFloat(cos(g)) - d / 2
            return CGRect(x: x, y: y, width: d, height: d)
        case let .pile(slot, scale):
            let small = size == .small
            let table: [(CGFloat, CGFloat)] = small ? [(0.86, 0.58), (0.62, 1.705), (1.647, 2.005), (2.69, 2.125)]
                                                    : [(1.34, 0.6), (0.6265, 1.502), (1.682, 1.677), (2.42, 0.93)]
            let (mx, my) = table[min(max(slot - 1, 0), 3)]
            let d = unit * scale
            return CGRect(x: w - unit * mx - d / 2, y: 56 + unit * my - d / 2, width: d, height: d)
        }
    }

    /// Las tres primeras piedras de una respuesta.
    static let shoulderSlots: [(angle: Double, scale: CGFloat)] = [(35.5, 1), (47.5, 0.82), (41.5, 0.84)]
}
