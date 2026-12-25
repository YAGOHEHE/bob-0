import NimbusCore
import SwiftUI
import UIKit

/// Lo del traspaso, encima de la app: lo que esté llegando. La primera vez (`TransferWelcome`) la pone `PadCover`, que sabe si falta Google.
struct TransferCover: ViewModifier {
    var model: AppModel
    var window: WindowModel
    @Bindable private var transfer = PadTransfer.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Hay algo de aquí por delante: lo de debajo ni se oye, ni se mueve, ni responde.
    private var isShowing: Bool { transfer.step != nil }

    func body(content: Content) -> some View {
        content
            .environment(\.isCovered, isShowing)
            .accessibilityHidden(isShowing)
            // Tampoco las teclas: Comando e Intro enviaría una respuesta que no se ve.
            .disabled(isShowing)
            .overlay {
                ZStack {
                    if let step = transfer.step { screen(step).transition(.opacity) }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: transfer.step)
            }
            .onAppear {
                transfer.receiver = TransferReceiver(model: model, window: window, importClientID: { try? model.importClientID($0) },
                                                     collectPresses: { PadWidgets.collect(into: model) })
                #if DEBUG
                useArguments()
                #endif
            }
            #if DEBUG
            .task(id: transfer.step) {
                // Sin cámara en el simulador, el código entra por aquí.
                guard transfer.step == .scanning, let code = Self.value("--transfer-code") else { return }
                try? await Task.sleep(for: .seconds(1))
                transfer.scanned(code)
            }
            #endif
    }

    @ViewBuilder private func screen(_ step: PadTransfer.Step) -> some View {
        switch step {
        // La misma vista para los dos: la cámara no se apaga al leer.
        case .scanning, .got: TransferCamera(transfer: transfer, got: step == .got)
        case .passcode:
            TransferNotice(title: "Tu iPad va\nsin código.", detail: "Sin él, la clave de la IA queda menos\nprotegida. ¿La guardo igual?",
                           primary: "Sin la clave", onPrimary: { transfer.apply(keepsAIKey: false) },
                           secondary: "Guardarla", onSecondary: { transfer.apply() })
        case .failed(let failure): failed(failure)
        }
    }

    @ViewBuilder private func failed(_ failure: PadTransfer.Failure) -> some View {
        switch failure {
        case .noCamera:
            TransferNotice(title: "No veo\nnada.", detail: "Necesito la cámara para leer el código\ndel Mac. Actívala en Ajustes.",
                           primary: "Abrir Ajustes", onPrimary: { UIApplication.shared.open(AppModel.locationSettingsURL); transfer.reset() },
                           secondary: "Ahora no", onSecondary: { transfer.reset() })
        case .notSaved:
            TransferNotice(title: "No puedo\nguardarlo.", detail: "Mira que quede sitio en el iPad y\nvuelve a mandarlo desde el Mac.",
                           primary: "Entendido", onPrimary: { transfer.reset() })
        case .file(.wrongKey):
            TransferNotice(title: "Ese código\nno es.", detail: "No abre este archivo. Usa el que sale\nahora en la pantalla del Mac.",
                           primary: "Probar otra vez", onPrimary: { transfer.scan() }, secondary: "Ahora no", onSecondary: { transfer.reset() })
        case .file(.alreadyReceived):
            TransferNotice(title: "Ya lo\ntenía.", detail: "Este archivo ya está abierto aquí.\nNo ha cambiado nada.", primary: "Vale", onPrimary: { transfer.reset() })
        case .file(.otherAccount):
            TransferNotice(title: "Es de otra\ncuenta.", detail: "Este archivo es de otra cuenta de\nGoogle. Aquí no lo abro.", primary: "Entendido",
                           onPrimary: { transfer.reset() })
        case .file(.truncated):
            TransferNotice(title: "Ha llegado\na medias.", detail: "Mándalo otra vez desde el Mac.", primary: "Entendido", onPrimary: { transfer.reset() })
        case .file(.futureVersion):
            TransferNotice(title: "Me toca\nrenovarme.", detail: "El archivo viene de un Bob-0 más nuevo.\nRenueva Bob-0 desde el Mac.", primary: "Entendido",
                           onPrimary: { transfer.reset() })
        case .file:
            TransferNotice(title: "No lo puedo\nabrir.", detail: "No es un archivo de Bob-0 que entienda.\nMándalo otra vez desde el Mac.", primary: "Entendido",
                           onPrimary: { transfer.reset() })
        }
    }

    #if DEBUG
    static func value(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let i = arguments.firstIndex(of: name), arguments.indices.contains(i + 1) else { return nil }
        return arguments[i + 1]
    }

    /// `--transfer-file <ruta>`, como si acabara de llegar.
    private func useArguments() {
        if let path = Self.value("--transfer-file") { _ = transfer.open(URL(fileURLWithPath: path)) }
    }
    #endif
}
