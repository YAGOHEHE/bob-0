import NimbusCore
import SwiftUI

/// La ventana en muchos tamaños, para ver qué pasa entre los tres del prototipo: `medida-<ancho>x<alto>-<color|claro>-<estado>`.
@MainActor enum SizeRenderCases {
    /// El mínimo, uno cada 60 puntos de ancho, y los que tienen una regla propia.
    static let sizes: [(Int, Int)] = [(400, 520), (420, 600)] + stride(from: 460, through: 1300, by: 60).map { ($0, $0 < 1000 ? 600 : $0 < 1180 ? 700 : 780) }
        + [(900, 640), (1240, 780), (1600, 1000), (760, 520), (1240, 650), (420, 900), (900, 1000)]

    static func all() -> [(name: String, view: AnyView)] {
        typealias W = WindowRenderCases
        var running = W.normal
        running.task = W.running
        var longRunning = W.long
        longRunning.task?.isRunning = true
        longRunning.task?.endsAt = RenderFixtures.now.addingTimeInterval(45 * 60)
        longRunning.task?.startSeconds = 45 * 60
        var quiet = TodayBoard()
        quiet.empty = "No queda nada pendiente."
        let states: [(String, TodayBoard, StatusPill?)] = [
            ("hoy", W.normal, nil), ("empezar", running, nil), ("largos", W.long, nil), ("largos-empezar", longRunning, nil), ("nada", quiet, nil),
            ("ejemplo", W.normal, StatusPill(text: "Ejemplo", actionTitle: "Quitar", action: .leaveSample)),
        ]
        var cases: [(String, AnyView)] = []
        for (state, board, status) in states {
            for (width, height) in sizes {
                for dark in [true, false] {
                    let model = WindowModel(testing: RenderFixtures.model(), now: RenderFixtures.now, today: board, status: status)
                    if board.empty != nil { model.persona.fallAsleep(over: 0) }
                    cases.append(("medida-\(width)x\(height)-\(dark ? "color" : "claro")-\(state)",
                                  W.stage(model, width: CGFloat(width), height: CGFloat(height), dark: dark)))
                }
            }
        }
        // Con más cosas esperando y el puntero encima.
        var more = W.normal
        more.moreWaiting = 2
        for (width, height) in [(400, 520), (420, 600), (700, 600), (760, 600), (900, 640), (1240, 780)] {
            for dark in [true, false] {
                let model = WindowModel(testing: RenderFixtures.model(), now: RenderFixtures.now, today: more)
                cases.append(("medida-\(width)x\(height)-\(dark ? "color" : "claro")-senalado",
                              AnyView(W.stage(model, width: CGFloat(width), height: CGFloat(height), dark: dark).environment(\.showsHover, true))))
            }
        }
        return cases
    }
}
