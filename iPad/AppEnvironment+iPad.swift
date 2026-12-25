import NimbusCore
import NimbusGoogle
import UIKit

extension AppEnvironment {
    /// El iPad. Sin muesca, mascota, Atoll, arranque con la sesión ni inactividad: lo que no se pone aquí no hace nada.
    static func live() -> AppEnvironment {
        #if DEBUG
        if let fake = PadFakes.environment() { return fake }
        #endif
        // El permiso del iPad no retira nunca nada en Google. Sin identificador pegado, dice que no está conectado.
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Nimbus", isDirectory: true)
        let book = folder.map { FileStore(directory: $0) }
        let auth = GoogleAuth.pad(expectedAccount: { book?.loadWork().owner }, webSession: WebSessionReturn.open)
        var env = persistent(auth: auth, reader: GoogleReader(tokens: auth))
        env.replySender = MailSender(tokens: auth)
        PadWidgets.attach(&env)
        env.openURL = { UIApplication.shared.open($0) }
        env.keepsWorkWithoutAccount = true
        env.mayRevoke = false
        env.marksUnsentReplies = true
        env.isInBackground = { UIApplication.shared.applicationState == .background }
        return env
    }
}
