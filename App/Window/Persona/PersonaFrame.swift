import Foundation

/// Lo que hay que dibujar en un instante. Las cuentas de `pinta()` del prototipo.
struct PersonaFrame: Equatable {
    struct Body: Equatable {
        /// La caja sin girar; el giro es alrededor de su centro, en grados.
        var rect: CGRect
        var rotation: Double
        /// Radios horizontales de izquierda y derecha, verticales de arriba y abajo.
        var xl, xr, yt, yb: Double
        /// Cuánta luz lleva: 1, y 0,22 en la pastilla.
        var light: Double
    }
    struct Eye: Equatable {
        var center: CGPoint
        var size: Double
        /// Radianes.
        var angle: Double
        var scaleX: Double
        /// Centro de la elipse del párpado y de la de la sonrisa, en tantos del diámetro.
        var lid, smile: Double
        /// Centro del brillo del ojo, en tantos del diámetro.
        var glint: CGPoint
        /// Cuánto lo ha cerrado el sueño: dormido o despertando, no al parpadear.
        var shut: Double
        /// Con la tarea en marcha el párpado se queda a la vista, y va más oscuro que al parpadear: de 0 a 1.
        var calm = 0.0
    }
    struct Line: Equatable {
        var rect: CGRect
        var progress, opacity: Double
    }
    var body: Body?
    var eyes: [Eye] = []
    var line: Line?
    var opacity = 1.0

    init() {}

    init(_ motion: PersonaMotion) {
        guard let p = motion.geometry else { return }
        func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
        let k = motion.value(.thread), b = motion.value(.yield) * p.cede, g = motion.gaze
        let e = mix(p.e, p.he, k), D = mix(p.e + p.sep, p.hx2 - p.hx1, k)
        let cx = mix(p.px, (p.hx1 + p.hx2) / 2, k), cy = mix(p.py, p.hy, k) + b * p.e * 0.16
        let an = mix(p.giro, 0, k) * .pi / 180, jx = p.jx * p.e * (1 - k), jy = p.jy * p.e * (1 - k)

        let width = p.al + p.ar, height = p.rt + p.rb
        // Como en CSS: si dos radios no caben en un lado, se encogen todos.
        let shrink = min(1, width / max(0.001, p.xl + p.xr), height / max(0.001, p.yt + p.yb))
        body = Body(rect: CGRect(x: p.cx - p.al, y: p.top + b * p.e * 0.12, width: width, height: height), rotation: p.giroC + b * -3,
                    xl: p.xl * shrink, xr: p.xr * shrink, yt: p.yt * shrink, yb: p.yb * shrink, light: motion.value(.light))

        let close = max(motion.value(.close), motion.blinkClose)
        // Al mirar hacia abajo el párpado acompaña a los ojos, pero solo si algo falla: en reposo asomaría por arriba y parecería cansancio.
        let worry = motion.value(.worry), follow = g.y * p.lidY * (g.y > 0 ? max(worry, p.follow) : 1)
        let lid = mix(mix(p.lid + worry * 23 + follow, 0, k), 92, close), smile = motion.value(.smile) * (1 - close)
        let lidCenter: Double = (lid - 60 - smile * 14) / 100, smileCenter: Double = (162 - smile * 68) / 100
        let glint = CGPoint(x: 0.5 + g.x * 0.16, y: 0.5 + g.y * 0.16)
        for side in [-1.0, 1.0] {
            let x: Double = cx + side * D / 2 * cos(an) + g.x * jx
            let y: Double = cy + side * D / 2 * sin(an) + g.y * jy
            let narrow: Double = 1 - max(0, side * g.x) * p.estrecha * (1 - k)
            eyes.append(Eye(center: CGPoint(x: x, y: y), size: e, angle: an, scaleX: mix(p.ov, 1, k) * narrow, lid: lidCenter, smile: smileCenter, glint: glint,
                            shut: motion.isShutBySleep ? motion.value(.close) : 0, calm: p.follow * min(1, max(0, p.lid / 4)) * (1 - close)))
        }
        let opacity = min(1, max(0, k * 1.6 - 0.5))
        if opacity > 0 {
            line = Line(rect: CGRect(x: cx - D / 2, y: cy - e * 0.1, width: max(0, D), height: e * 0.2), progress: motion.progress, opacity: opacity)
        }
        self.opacity = motion.fade
    }
}
