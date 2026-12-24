import NimbusCore
import SwiftUI

/// El arranque para `--render`. Nombres: `arranque-<tamaño>-<color|claro>-<estado>`.
enum StartRenderCases {
    typealias F = RenderFixtures

    @MainActor static func all() -> [(name: String, view: AnyView)] {
        var cases: [(String, AnyView)] = []
        let sizes = CoursesRenderCases.sizes + CoursesRenderCases.low
        func add(_ state: String, fileError: String? = nil, _ make: () -> AppModel) {
            for (size, width, height) in sizes {
                for dark in [true, false] {
                    let model = WindowModel(testing: make(), now: F.now, screen: .start)
                    let view = StageView(model: model)
                        .frame(width: width, height: height)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .environment(\.isRendering, true)
                        .environment(\.startFileError, fileError)
                        .renderAppearance(dark: dark)
                    cases.append(("arranque-\(size)-\(dark ? "color" : "claro")-\(state)", AnyView(view)))
                }
            }
        }
        add("sin-archivo") { F.model(connection: .notConnected, hasClientFile: false) }
        add("con-archivo") { F.model(connection: .notConnected) }
        add("conectando") { F.model(connection: .connecting) }
        add("leyendo") { F.model(refreshing: true) }
        add("comprobando") { F.model(connection: .notConnected, unknown: true) }
        add("llavero") { F.model(connection: .notConnected, error: AppModel.keychainProblem, unknown: true) }
        add("error") { F.model(connection: .notConnected, error: "Han pasado 5 minutos sin respuesta. Prueba otra vez.") }
        add("retirada") { F.model(connection: .notConnected, error: "Google no ha confirmado la retirada. Quita el permiso en myaccount.google.com/permissions.") }
        add("archivo-malo", fileError: "Este archivo es de un cliente de tipo «Web application». Crea uno de tipo «Desktop app» y descarga su JSON.") {
            F.model(connection: .notConnected, hasClientFile: false)
        }
        add("nombre-largo") {
            var settings = AppSettings()
            settings.agentName = "Maximiliano de la Santísima Trinidad"
            return F.model(connection: .notConnected, settings: settings)
        }
        return cases
    }
}
