import Foundation
import NimbusGoogle

/// Cómo dice el iPad que algo ha fallado al entrar en Google: una frase grande, un detalle y un botón.
struct GoogleProblem: Equatable {
    /// Amarillo: depende de ti. Papel: ha fallado algo.
    var isYours: Bool
    var title: String
    var detail: String
    var button: String
    /// El botón lleva a pegar otro identificador en vez de reintentar.
    var asksForID = false
    /// Se sale desconectando este iPad.
    var leadsToThisPad = false

    static let expired = GoogleProblem(isYours: false, title: "Me falta\nGoogle.",
                                       detail: "El permiso ha caducado. Lo que ya tengo se queda como está.", button: "Conectar Google")

    /// `message`: lo que deja `AppModel.connectionError`.
    @MainActor static func make(_ message: String) -> GoogleProblem {
        func said(_ error: GoogleAuth.ConnectError) -> Bool { message == error.errorDescription }
        if said(.denied) {
            return GoogleProblem(isYours: true, title: "No me has\ndado permiso.", detail: "Sin él no puedo leer tu día.", button: "Probar otra vez")
        }
        if said(.noPermissions) {
            return GoogleProblem(isYours: true, title: "No has marcado\nninguna casilla.", detail: "Google deja quitarlas una a una. Déjalas todas marcadas.",
                                 button: "Probar otra vez")
        }
        if said(.notYourAccount) {
            return GoogleProblem(isYours: true, title: "Esa es\notra cuenta.",
                                 detail: "Elige la de siempre. Para cambiar, desconecta antes este iPad.", button: "Elegir otra vez", leadsToThisPad: true)
        }
        if message == AppModel.message(for: GoogleError.offline) {
            return GoogleProblem(isYours: false, title: "No tengo\ninternet.", detail: "Lo necesito para entrar en Google. Mira la conexión del iPad.",
                                 button: "Reintentar")
        }
        if said(.rejected("invalid_client")) {
            return GoogleProblem(isYours: false, title: "Ese no es.", detail: "Google no reconoce el identificador. Cópialo otra vez entero.",
                                 button: "Pegar otro", asksForID: true)
        }
        return GoogleProblem(isYours: false, title: "No me he\npodido conectar.", detail: message, button: "Probar otra vez")
    }
}
