import NimbusCore
import SwiftUI

/// Las pantallas del traspaso para `--render`. Todo inventado.
enum TransferRenderCases {
    /// Con el largo de uno de verdad.
    static let code = "BOB0:EJEMPLO" + String(repeating: "2INVENTADO", count: 4) + "2BOB2"

    @MainActor static func all() -> [(name: String, view: AnyView)] {
        typealias F = RenderFixtures
        var cases: [(String, AnyView)] = []
        func add(_ name: String, _ view: some View, both: Bool = false) {
            let drawn = view.environment(\.isRendering, true)
            cases.append(("traspaso-\(name)", AnyView(drawn.renderAppearance(dark: true))))
            if both { cases.append(("traspaso-\(name)-claro", AnyView(drawn.renderAppearance(dark: false)))) }
        }
        var lostSettings = AppSettings()
        lostSettings.pad = PadLink(clientID: "1-abc.apps.googleusercontent.com", sentAt: F.now, sentKeys: ["claude"])
        let model = F.model(settings: lostSettings)
        func window(_ step: MacTransfer.Step) -> MacTransferView { MacTransferView(transfer: MacTransfer(model: model, step: step, hasAIKey: true)) }
        add("llevar", window(.intro), both: true)
        add("codigo", window(.code(code)), both: true)
        add("codigo-quitado", window(.removed))
        add("no-enviado", window(.failed("Has cancelado AirDrop.")))
        add("guia", window(.guide))
        add("he-perdido", window(.lost))
        add("he-perdido-hecho", window(.lostDone))
        add("he-perdido-fallo", window(.lostFailed("Google no ha confirmado la retirada. Prueba otra vez, o quítalo en myaccount.google.com/permissions.")))
        add("desconectar", DisconnectWarning(disconnect: {}, cancel: {}), both: true)

        // Los de Ajustes van con los demás Ajustes: claro y oscuro los pone el nombre.
        func settings(_ name: String, _ pad: PadLink) {
            var s = AppSettings()
            s.pad = pad
            let view = SettingsView(model: F.model(snapshot: F.snapshot(), settings: s, account: "alex@example.com"), tab: .accounts, calendar: F.calendar)
            cases.append(("ajustes-ipad-\(name)", AnyView(view.renderAppearance(dark: false))))
            cases.append(("ajustes-ipad-\(name)-oscuro", AnyView(view.renderAppearance(dark: true))))
        }
        settings("llevado", lostSettings.pad)
        settings("sin-identificador", PadLink())
        return cases
    }
}
