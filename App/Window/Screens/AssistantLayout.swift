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
    /// Preguntar en el iPad apaisado con el teclado fuera: el dibujo 26, sobre 1194×406.
    var isPadKeyboard = false
    /// Las demás escenas en ese hueco: ojos pequeños arriba y, en la carta, la frase a su lado.
    var isTight = false
    /// La carta a ventana entera: el dibujo 24, también sobre 1194×406.
    var isPadLetter = false

    /// Preguntar en vertical con el teclado fuera: el dibujo 06, sobre 834×858. `shift` es lo que la pantalla ya baja.
    var isPadTall = false
    /// Lo demás de la conversación en vertical: el dibujo 25.
    var isTallTalk = false
    var shift: CGFloat = 0
    /// Lo que se multiplica el dibujo del iPad que toque: 06, 24, 25 o 26.
    var padScale: CGFloat = 1

    /// Con las medidas de un dibujo del iPad: 06 o 26.
    var isPadAsk: Bool { isPadKeyboard || isPadTall }

    /// Un sitio del dibujo, contado desde el borde derecho: ahí van las piedras y los botones.
    func padRect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        let k = padScale
        return CGRect(x: window.width - ((isPadTall ? 834 : 1194) - x) * k, y: y * k - shift, width: width * k, height: height * k)
    }

    init(window: CGSize, gap: CGFloat, kind: Kind, hasPie: Bool, isPad: Bool = false, isAsk: Bool = false,
         tallShift: CGFloat? = nil, tallScale: CGFloat? = nil) {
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
        let isKeyboard = isPad && h <= 460
        isPadKeyboard = isKeyboard && isAsk && w >= 1000
        isTight = isKeyboard && !isAsk && kind != .sleep && kind != .sending
        if isPadKeyboard {
            let k = min(w / 1194, h / 406)
            padScale = k
            pad = 44 * k; e = 125 * k; ey = 47 * k; phraseSize = 77 * k; bottom = 20 * k
            buttonHeight = 78 * k; actionsTop = 26 * k; fieldFont = 29 * k; fieldLeading = 36 * k
        }
        if isTight {
            e = min(e, (kind == .letter ? 0.16 : 0.2) * h); ey = 44
            bottom = hasPie ? 44 : 20
        }
        isPadLetter = isTight && kind == .letter && w >= 1000
        if isPadLetter {
            let k = min(w / 1194, h / 406)
            padScale = k
            pad = 44 * k; e = 94 * k; ey = 50 * k; buttonHeight = 76 * k; bottom = 28 * k
        }
        if kind == .sleep, let tallScale {
            // El saludo, con la letra de la 25 y su sitio de siempre.
            let k = tallScale
            pad = 44 * k; e = 214 * k; ey = 112 * k; phraseSize = 100 * k; textSize = 30 * k; textTop = 26 * k; unit = 160 * k; bottom = 72 * k
        }
        if !isKeyboard, let tallShift, let tallScale, !isAsk, kind != .sleep {
            isTallTalk = true
            shift = tallShift
            let k = tallScale, isShort = h + tallShift < 1000 * k, isLetter = kind == .letter
            padScale = k
            pad = 44 * k; e = (isShort ? (isLetter ? 100 : 120) : isLetter ? 150 : 184) * k; ey = 112 * k - tallShift
            phraseSize = (isShort ? 78 : 100) * k; textSize = 28 * k; textTop = 26 * k; pieFont = (isLetter ? 19 : 22) * k
            buttonHeight = 80 * k; buttonFont = 28 * k; actionsTop = 30 * k; actionsGap = 12 * k; fieldFont = 27 * k; fieldLeading = 32 * k
            unit = 172 * k; bottom = (hasPie ? (isShort ? 92 : 124) : isShort ? 34 : 56) * k
        }
        if isAsk, !isKeyboard, let tallShift, let tallScale {
            isPadTall = true
            shift = tallShift
            let k = min(tallScale, (h + tallShift) / 858)
            padScale = k
            pad = 44 * k; e = 176 * k; ey = 116 * k - tallShift; phraseSize = 91 * k; bottom = 40 * k
            buttonHeight = 80 * k; actionsTop = 43 * k; fieldFont = 27 * k; fieldLeading = 32 * k
        }
        eyeSize = e
        eyeTop = ey
    }

    /// Con aire: las letras y los botones grandes de cada pieza.
    var isRoomy: Bool { size == .large && !isLow || isTallTalk }

    /// Con la carta o con propuestas, y el teclado, no hay sitio bajo los ojos.
    var phraseIsBeside: Bool { isTight && (kind == .letter || kind == .list) }

    /// El hueco a la derecha de los ojos, hasta la primera piedra que lo pise.
    func beside(_ stones: [CGRect]) -> CGRect {
        if isPadLetter {
            let x = 274 * padScale
            return CGRect(x: x, y: 44 * padScale, width: padRect(806, 0, 0, 0).minX - x, height: 128 * padScale)
        }
        let row = CGRect(x: pad + eyeSize * 2.16 + 20, y: eyeTop, width: window.width, height: eyeSize)
        let end = stones.filter { $0.minY < row.maxY && $0.maxY > row.minY }.map(\.minX).min() ?? window.width - pad
        return CGRect(x: row.minX, y: row.minY, width: max(end - 18 - row.minX, 0), height: row.height)
    }

    var width: CGFloat { window.width - 2 * pad }

    var eyes: CGRect { CGRect(x: isPadTall || isTallTalk ? pad + 8 * padScale : isPadKeyboard ? pad + eyeSize * 0.056 : isPadLetter ? pad + 4 * padScale : pad, y: eyeTop, width: eyeSize, height: eyeSize) }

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
        // En el dibujo 26 la frase llega hasta los ojos.
        if isPadAsk || isTight { return eyes.maxY + 8 }
        if isTallTalk, !withThread { return eyes.maxY + 24 * padScale }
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
        return CGPoint(x: window.width * (small640 ? 0.31 : 0.3), y: (small640 ? 50 : 48) + stoneHeight * 0.85)
    }

    /// En vertical el hombro es el de la ventana entera: con el teclado las piedras se montaban.
    private var stoneHeight: CGFloat { isTallTalk ? max(window.height, 1194 * padScale - shift) : window.height }

    func stone(_ place: Place) -> CGRect {
        let w = window.width, h = stoneHeight
        switch place {
        case let .shoulder(angle, scale, low, inside):
            // La carta estrecha con el teclado: en el renglón de los ojos, que por el hombro las taparía el papel.
            if isPadLetter {
                // La elegida, de 166; la otra, de 140.
                let d = 166 * padScale * (scale < 1 ? 0.843 : 1), center = low ? padRect(1076, 204, 0, 0) : padRect(905, 205, 0, 0)
                return CGRect(x: center.minX - d / 2, y: center.minY - d / 2, width: d, height: d)
            }
            if phraseIsBeside {
                let d = 64 * min(scale + 0.06, 1), side: CGFloat = 74
                return CGRect(x: w - pad - (low ? 0.5 : 1.5) * side - d / 2 + 5, y: eyes.midY - d / 2, width: d, height: d)
            }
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
            if isPadTall {
                return switch slot {
                case 1: padRect(464, 148, 204, 204)
                case 2: padRect(634, 302, 180, 180)
                case 3: padRect(454, 360, 172, 172)
                default: padRect(264, 346, 180, 180)
                }
            }
            if isPadKeyboard {
                // Tres piedras arriba a la derecha; la del plan no cabe y no se pone.
                return switch slot {
                case 1: padRect(690, 36, 172, 172)
                case 2: padRect(1000, 118, 166, 166)
                default: padRect(844, 142, 148, 148)
                }
            }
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
