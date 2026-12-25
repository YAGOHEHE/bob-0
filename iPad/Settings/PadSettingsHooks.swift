import NimbusCore
import SwiftUI

/// Lo que los Ajustes del iPad piden a otras partes.
@MainActor enum PadSettingsHooks {
    /// El interruptor de los avisos. Falso: el iPad los tiene negados y se quedan apagados.
    static func setNotices(_ on: Bool) async -> Bool { await PadNotices.shared.setEnabled(on) }

    /// Lo pone quien recibe el archivo del Mac.
    static var cameFromMac: Bool {
        get { UserDefaults.standard.bool(forKey: "padCameFromMac") }
        set { UserDefaults.standard.set(newValue, forKey: "padCameFromMac") }
    }

    /// Hasta cuándo vale la app. De aquí la toman Hoy, Ajustes y los avisos. Nil en el simulador, menos si se finge.
    static let expiry: Expiry? = {
        #if DEBUG
        if let expiry = PadRehearsal.expiry { return expiry }
        if let days = PadFakes.value("--expires").flatMap(Double.init) { return Expiry(Date().addingTimeInterval(days * 86400)) }
        #endif
        return Expiry.current
    }()
}
