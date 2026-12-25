import Foundation

/// Bob-0 de cuerpo entero, en puntos de la ventana. La cima es la que dice algo.
struct TallPose: Equatable {
    var cx: Double
    var top: Double
    /// Semiejes izquierdo y derecho, y el alto de la curva.
    var left: Double, right: Double, curve: Double
    /// La esquina de arriba a la izquierda del primer ojo y su diámetro.
    var eyes: CGPoint
    var eye: Double
    /// Cuánto baja el párpado.
    var lid = -8.0
    /// Lo que tarda el muelle en llegar.
    var seconds = 0.44

    /// Lo que ocupa la pareja de ojos.
    var eyesBox: CGRect { CGRect(x: eyes.x, y: eyes.y, width: eye * 2.16, height: eye) }
}

/// Todo lo que define una postura, en puntos de la ventana. Los nombres son los de `personaje.js` para poder cotejarlos.
struct PersonaGeometry: Equatable {
    /// El cuerpo: centro, borde de arriba, cuánto llega a cada lado, arriba y abajo.
    var cx = 0.0, top = 0.0, al = 0.0, ar = 0.0, rt = 0.0, rb = 0.0
    /// Radios de las esquinas: horizontales izquierda y derecha, verticales arriba y abajo.
    var xl = 0.0, xr = 0.0, yt = 0.0, yb = 0.0
    /// Giro del cuerpo en grados, lo ovalado de los ojos y cuánto se deja caer al dormirse.
    var giroC = 0.0, ov = 1.0, cede = 1.0
    /// Los ojos: centro entre los dos, diámetro, junta y giro.
    var px = 0.0, py = 0.0, e = 0.0, sep = 0.0, giro = 0.0
    /// Cuánto se mueven al mirar y cuánto se estrecha el de ese lado.
    var jx = 0.0, jy = 0.0, estrecha = 0.0
    /// El párpado y cuánto baja al mirar abajo.
    var lid = 0.0, lidY = 0.0
    /// Mirando hacia abajo, cuánto acompaña el párpado aunque no falle nada. Solo de cuerpo entero.
    var follow = 0.0
    /// El hilo: centro de cada ojo separado, altura y diámetro.
    var hx1 = 0.0, hx2 = 0.0, hy = 0.0, he = 0.0

    private static let fields: [WritableKeyPath<PersonaGeometry, Double>] = [
        \.cx, \.top, \.al, \.ar, \.rt, \.rb, \.xl, \.xr, \.yt, \.yb, \.giroC, \.ov, \.cede, \.px, \.py, \.e, \.sep, \.giro,
        \.jx, \.jy, \.estrecha, \.lid, \.lidY, \.follow, \.hx1, \.hx2, \.hy, \.he,
    ]

    /// Cada medida, por separado: así se pasa de una postura a otra creciendo.
    func mixed(with other: PersonaGeometry, _ k: Double) -> PersonaGeometry {
        var result = self
        for field in Self.fields { result[keyPath: field] += (other[keyPath: field] - self[keyPath: field]) * k }
        return result
    }
}

extension PersonaGeometry {
    /// Una cabeza redonda de ancho `w` con la esquina de arriba a la izquierda en (x, y). La lámina 1.
    static func head(x: Double, y: Double, width: Double) -> PersonaGeometry {
        let w = width == 0 ? 1 : width, e = 0.231 * w, cx = x + w / 2
        return PersonaGeometry(cx: cx, top: y, al: w / 2, ar: w / 2, rt: 0.498 * w, rb: 0.442 * w, xl: w / 2, xr: w / 2, yt: 0.498 * w, yb: 0.442 * w,
                               giroC: -6, ov: 1, cede: 1, px: cx, py: y + 0.463 * w, e: e, sep: e * 0.44, giro: -6, jx: 0.36, jy: 0.28, estrecha: 0.09,
                               lid: -9, lidY: 15, hx1: cx - 0.27 * w, hx2: cx + 0.27 * w, hy: y + 0.463 * w, he: e * 0.72)
    }

    static func peek(_ box: CGRect) -> PersonaGeometry { head(x: box.minX, y: box.minY, width: box.width) }

    #if os(macOS)
    static let under = 0.0
    #else
    /// Lo que el cuerpo sigue por debajo del borde: respirar lo sube 4.
    static let under = 8.0
    #endif

    /// El cuerpo entero llega hasta el borde de abajo de la ventana.
    static func tall(_ p: TallPose, stage: CGSize) -> PersonaGeometry {
        let e = p.eye, sep = e * 0.16, height = max(1, Double(stage.height) + under - p.top), curve = min(p.curve, height)
        let px = Double(p.eyes.x) + e + sep / 2, py = Double(p.eyes.y) + e / 2 + e * 0.045
        return PersonaGeometry(cx: p.cx, top: p.top, al: p.left, ar: p.right, rt: curve, rb: height - curve, xl: p.left, xr: p.right, yt: curve, yb: 0,
                               giroC: 0, ov: 1, cede: 1, px: px, py: py, e: e, sep: sep, giro: -4.3, jx: 0.1, jy: 0.08, estrecha: 0.09,
                               lid: p.lid, lidY: 8, follow: 1, hx1: px - 0.27 * e * 3, hx2: px + 0.27 * e * 3, hy: py, he: e * 0.56)
    }

    /// El canto rodado de la lámina 2. `eyes` y `thread` mandan sobre las medidas propias.
    static func fill(eyes: CGRect?, thread: CGRect?, stage: CGSize) -> PersonaGeometry {
        let W = Double(stage.width), H = Double(stage.height), small = W <= 640, large = W >= 1000
        let pad: Double = small ? 24 : large ? 64 : 44
        var e: Double = small ? min(106, W * 0.272) : large ? min(180, H * 0.235) : 138
        var x = pad, y: Double = small ? 92 : 94
        e *= min(1, H / 588)
        if let eyes, eyes.height > 0 { x = eyes.minX; y = eyes.minY; e = eyes.height }
        let sep = e * 0.16, cx = small ? W * 0.31 : W * 0.3, top: Double = small ? 50 : 48
        let al = small ? W * 0.82 : W * 0.66, ar = small ? W * 0.86 : W * 0.82, r = 0.85 * H
        // Con el teclado del iPad apaisado (el Mac no baja de 500) sigue por debajo: mientras sube, asomaría el fondo.
        let below = H <= 460 ? 2 * r : r
        var g = PersonaGeometry(cx: cx, top: top, al: al, ar: ar, rt: r, rb: below, xl: al, xr: ar, yt: r, yb: below, giroC: 0, ov: 1, cede: 1,
                                px: x + e + sep / 2, py: y + e / 2 + e * 0.045, e: e, sep: sep, giro: -4.3, jx: 0.07, jy: 0.055, estrecha: 0.07, lid: -9, lidY: 8)
        let he: Double = if let thread, thread.height > 0 { min(thread.height, e) } else { e * 0.56 }
        if let thread, thread.width > 0 {
            g.hx1 = thread.minX + he / 2; g.hx2 = thread.minX + thread.width - he / 2; g.hy = thread.minY + thread.height / 2
        } else {
            g.hx1 = pad + he / 2; g.hx2 = min(W - pad, g.rightEdge(at: g.py - he * 0.7) - he * 0.35) - he / 2; g.hy = g.py
        }
        g.he = he
        return g
    }

    /// Hasta dónde llega el cuerpo por la derecha a la altura `y`.
    func rightEdge(at y: Double) -> Double {
        let t = 1 - min(1, max(0, (y - top) / rt))
        return cx + ar * max(0, 1 - t * t).squareRoot()
    }

    /// La cápsula oscura de Semana. `box` es la cápsula entera.
    static func pill(_ box: CGRect) -> PersonaGeometry {
        let w = box.width == 0 ? 1 : Double(box.width), h = box.height == 0 ? 1 : Double(box.height)
        let r = h / 2, e = h * 0.6, ov = 0.8, x = Double(box.minX) + h * 0.4, D = e * ov + h * 0.17, cy = Double(box.minY) + r
        return PersonaGeometry(cx: box.minX + w / 2, top: box.minY, al: w / 2, ar: w / 2, rt: r, rb: r, xl: r, xr: r, yt: r, yb: r, giroC: 0, ov: ov, cede: 0,
                               px: x + (e * ov + D) / 2, py: cy, e: e, sep: D - e, giro: -3, jx: 0.16, jy: 0.1, estrecha: 0.06, lid: -11, lidY: 12,
                               hx1: x + h * 0.19, hx2: x + h * 1.51, hy: cy, he: h * 0.38)
    }

    /// Escondido bajo el borde, cerca de donde estaba.
    static func away(stage: CGSize, near previous: Double?) -> PersonaGeometry {
        let W = Double(stage.width), H = Double(stage.height), w = min(260, W * 0.4)
        let center = min(W - w / 2, max(w / 2, previous ?? W * 0.7))
        return head(x: center - w / 2, y: H + 40, width: w)
    }
}
