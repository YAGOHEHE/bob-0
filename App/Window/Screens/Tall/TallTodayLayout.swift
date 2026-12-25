import Foundation
import NimbusCore

// Qué va dónde en Hoy vertical (`MEDIDAS.md`, apartado 2), en las medidas del dibujo (834×1194) y sin vistas.
// Las alturas de la hora y los títulos se cuentan desde arriba; los bloques y Bob-0, desde la barra.

struct TallTodayLayout: Equatable {
    /// Media elipse (cuerpo entero) o cabeza redonda.
    enum Bob: Equatable {
        case body(top: CGFloat, cx: CGFloat, side: CGFloat, curve: CGFloat, eyes: CGPoint, eye: CGFloat, lid: Double)
        case head(CGRect)
    }
    struct Block: Equatable {
        var y: CGFloat
        var height: CGFloat
        var end: CGFloat { y + height }
    }
    /// Cómo se compone el bloque de la tarea y el de quien espera.
    enum TaskStyle: Equatable { case full, running, compact, mounted }
    enum WaitingStyle: Equatable { case row, big, compact, mounted }
    /// Dónde va el nombre de lo siguiente: junto a los ojos, bajo la hora, de noche, o en el dibujo de caducidad.
    enum NameStyle: Equatable { case beside, under, night, expiry, due }

    var bob: Bob
    var eyesTouch: CGRect
    /// A dónde mira, de -1 a 1 (`data-mira` en el dibujo).
    var gaze: CGVector
    /// Los bloques van encima del cuerpo, con la sombra negra; si no, con la de su color.
    var blocksOnBody = true
    var clock = CGPoint(x: 40, y: 15)
    var clockSize: CGFloat = 328
    var name = NameStyle.beside
    /// La cápsula de después: su `y` y hasta dónde llega por la derecha. Nil: no sale.
    var pillY: CGFloat?
    var pillEnd: CGFloat = 813.5
    var task: Block?
    var taskStyle = TaskStyle.full
    var waiting: Block?
    var waitingStyle = WaitingStyle.row
    /// El bloque amarillo de «te toca ya», del color de la clase.
    var amber: Block?
    var tomorrow: Block?
    var expiry: Block?
    /// «No queda nada pendiente.»
    var nothingY: CGFloat?
    /// En el sitio de la hora, «Nada más con hora.».
    var saysNoHour = false

    /// `later`: hay algo después de lo siguiente. `expiring`: la app caduca pronto y hay que decirlo.
    init(drawing: TodayDrawing, hasTask: Bool, hasWaiting: Bool, hasLater: Bool, hasTomorrow: Bool, expiring: Bool = false) {
        let running = drawing.isRunning && hasTask
        // El cuerpo de 01, que es también el de Preguntar.
        bob = .body(top: 361, cx: 392, side: 640, curve: 470, eyes: CGPoint(x: 462, y: 430), eye: 146, lid: -8)
        eyesTouch = CGRect(x: 452, y: 430, width: 326, height: 176)
        gaze = CGVector(dx: -0.5, dy: 0.8)

        func small(top: CGFloat, eyes: CGPoint, eye: CGFloat, touch: CGRect, side: CGFloat = 600, curve: CGFloat = 470) {
            bob = .body(top: top, cx: 417, side: side, curve: curve, eyes: eyes, eye: eye, lid: -8)
            eyesTouch = touch
        }

        if drawing.kind == .due {
            due(running: running, hasTask: hasTask, hasWaiting: hasWaiting, hasLater: hasLater)
            return
        }
        // Con la tarea en marcha no se habla de caducar: el aviso espera a que acabe.
        if expiring && !running {
            expiringDrawing(hasTask: hasTask, hasWaiting: hasWaiting)
            saysNoHour = !drawing.hasHour
            name = .expiry
            return
        }

        switch drawing.kind {
        case .due: break
        case .night, .nightFree:
            clock = CGPoint(x: 48, y: 15)
            name = .night
            if drawing.kind == .night {
                small(top: 918, eyes: CGPoint(x: 292, y: 942), eye: 112, touch: CGRect(x: 284, y: 930, width: 260, height: 136), side: 560, curve: 234)
                // Falta una: sube la otra.
                task = hasTask ? Block(y: 442, height: 286) : nil
                waiting = hasWaiting ? Block(y: hasTask ? 744 : 442, height: hasTask ? 146 : 286) : nil
                waitingStyle = hasTask ? .row : .big
                gaze = CGVector(dx: 0, dy: -0.8)
                blocksOnBody = false
            } else {
                small(top: 460, eyes: CGPoint(x: 147, y: 600), eye: 250, touch: CGRect(x: 147, y: 590, width: 540, height: 280))
                nothingY = 946
                gaze = CGVector(dx: -0.1, dy: -0.8)
            }
        case .normal, .full:
            name = .beside
            task = Block(y: 636, height: 286)
            waiting = Block(y: 938, height: 146)
            pillY = hasLater ? 314 : nil
        case .single:
            name = .under
            small(top: 477, eyes: CGPoint(x: 176, y: 550), eye: 206, touch: CGRect(x: 168, y: 540, width: 470, height: 236))
            if hasTask { task = Block(y: 798, height: 286) } else { waiting = Block(y: 798, height: 286); waitingStyle = .big }
            pillY = hasLater ? 426 : nil
            gaze = CGVector(dx: -0.1, dy: 0.6)
        case .free:
            name = .under
            if hasTomorrow {
                small(top: 477, eyes: CGPoint(x: 158, y: 560), eye: 222, touch: CGRect(x: 150, y: 540, width: 500, height: 250))
                nothingY = 816
                tomorrow = Block(y: 914, height: 170)
            } else {
                // Sin ningún bloque, las medidas de la noche sin nada: llenan el alto.
                small(top: 460, eyes: CGPoint(x: 147, y: 600), eye: 250, touch: CGRect(x: 147, y: 590, width: 540, height: 280))
                nothingY = 946
            }
            pillY = hasLater ? (hasTomorrow ? 426 : 409) : nil
            gaze = CGVector(dx: -0.1, dy: -0.8)
        }
        // Sin nada por delante: ni nombre ni cápsula, y con los bloques de 01 los ojos van al centro.
        if !drawing.hasHour {
            saysNoHour = true
            pillY = nil
            if drawing.kind == .normal || drawing.kind == .full {
                bob = .body(top: 361, cx: 392, side: 640, curve: 470, eyes: CGPoint(x: 259, y: 430), eye: 146, lid: -8)
                eyesTouch = CGRect(x: 249, y: 430, width: 326, height: 176)
                gaze = CGVector(dx: -0.1, dy: 0.8)
            }
        }
        if running {
            // El bloque de 06 en cualquiera de ellos: tapa a quien espera, que vuelve al dejarla.
            task = Block(y: 636, height: 448)
            taskStyle = .running
            waiting = nil
            tomorrow = nil
            nothingY = nil
            if case let .body(top, cx, side, curve, eyes, eye, _) = bob {
                if drawing.kind == .normal || drawing.kind == .full {
                    bob = .body(top: top, cx: cx, side: side, curve: curve, eyes: eyes, eye: eye, lid: 4)
                } else {
                    // De un dibujo con la cabeza baja se vuelve al de 01, que deja sitio al bloque.
                    bob = .body(top: 361, cx: 392, side: 640, curve: 470, eyes: CGPoint(x: 462, y: 430), eye: 146, lid: 4)
                    eyesTouch = CGRect(x: 452, y: 430, width: 326, height: 176)
                    name = drawing.kind == .night || drawing.kind == .nightFree ? .night : .beside
                    if drawing.kind == .night || drawing.kind == .nightFree {
                        bob = .body(top: 560, cx: 417, side: 600, curve: 500, eyes: CGPoint(x: 560, y: 570), eye: 100, lid: 4)
                        eyesTouch = CGRect(x: 550, y: 560, width: 240, height: 130)
                    }
                    if pillY != nil { pillY = 314 }
                }
            }
            gaze = CGVector(dx: -0.5, dy: 0.95)
            blocksOnBody = true
        }
    }

    /// 02: el color de la clase sube por detrás de Bob-0 y los bloques se montan uno sobre otro.
    private mutating func due(running: Bool, hasTask: Bool, hasWaiting: Bool, hasLater: Bool) {
        name = .due
        clock = CGPoint(x: 42, y: 21)
        clockSize = 324
        pillY = hasLater ? 314 : nil
        pillEnd = 796
        gaze = CGVector(dx: -0.5, dy: -0.6)
        blocksOnBody = false
        var side: CGFloat = 372
        if running {
            task = Block(y: 632, height: 452)
            taskStyle = .running
        } else if hasTask && hasWaiting {
            task = Block(y: 632, height: 290)
            taskStyle = .mounted
            waiting = Block(y: 922, height: 162)
            waitingStyle = .mounted
        } else {
            // Uno solo, donde en 04b: no se mueve al llegar la hora.
            task = hasTask ? Block(y: 798, height: 286) : nil
            taskStyle = .mounted
            waiting = hasWaiting ? Block(y: 798, height: 286) : nil
            waitingStyle = .big
        }
        // El amarillo baja hasta el bloque que quede.
        amber = Block(y: 36, height: (task?.y ?? waiting?.y ?? 1084) - 36)
        var top: CGFloat = 402
        if task == nil && waiting == nil {
            // Sin bloques, crece y baja a la esquina: no pisa el nombre. La cápsula baja con él.
            side = 520
            top = 1066 - 0.94 * side
            if pillY != nil { pillY = top - 70 }
        } else if let one = task ?? waiting, one.y > 632 {
            // Con uno solo, algo más grande y apoyado en él.
            side = 440
            top = one.y - 0.618 * side
            if pillY != nil { pillY = top - 80 }
        }
        let head = CGRect(x: pillEnd - side, y: top, width: side, height: 0.94 * side)
        bob = .head(head)
        eyesTouch = CGRect(x: head.minX + 46 * side / 372, y: top + 138 * side / 372, width: 260 * side / 372, height: 92 * side / 372)
    }

    /// El dibujo 08: un bloque grande para renovar, y la tarea y quien espera más compactos.
    private mutating func expiringDrawing(hasTask: Bool, hasWaiting: Bool) {
        clock = CGPoint(x: 42, y: 24)
        clockSize = 246
        let head = CGRect(x: 520, y: 222, width: 288, height: 0.94 * 288)
        bob = .head(head)
        eyesTouch = CGRect(x: 560, y: 320, width: 220, height: 90)
        gaze = CGVector(dx: -0.5, dy: 0.7)
        blocksOnBody = false
        expiry = Block(y: 424, height: 352)
        task = hasTask ? Block(y: 792, height: 148) : nil
        taskStyle = .compact
        waiting = hasWaiting ? Block(y: hasTask ? 956 : 792, height: 128) : nil
        waitingStyle = .compact
    }
}
