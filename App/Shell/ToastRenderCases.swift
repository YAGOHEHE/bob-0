import NimbusCore
import SwiftUI

/// El aviso de Pequeña en cada pantalla, que no tape ningún botón: `aviso-<ancho>x<alto>-<color|claro>-<pantalla>`.
@MainActor enum ToastRenderCases {
    static func all() -> [(name: String, view: AnyView)] {
        var cases: [(String, AnyView)] = []
        let states: [(String, (WindowModel) -> Void)] = [
            ("hoy", { $0.say("Quitado de aquí.") {} }),
            ("marcha", { $0.startTask(); $0.say("Enviado.") }),
            ("semana", { $0.go(.week); $0.planWeek(); $0.say("Reservado solo aquí, no en Google.") {} }),
            ("cursos", { model in model.go(.courses); model.say("Lección 15 hecha.") {} }),
            ("pregunta", { $0.ask(); $0.say("Hay otra respuesta saliendo. Esta está guardada.") }),
        ]
        for (width, height) in [(400, 520), (420, 600)] {
            for dark in [true, false] {
                for (state, act) in states {
                    let model = WindowRenderCases.realModel()
                    act(model)
                    cases.append(("aviso-\(width)x\(height)-\(dark ? "color" : "claro")-\(state)",
                                  WindowRenderCases.stage(model, width: CGFloat(width), height: CGFloat(height), dark: dark)))
                }
            }
        }
        return cases
    }
}
