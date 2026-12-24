import NimbusCore
import SwiftUI

/// Una escena del asistente: UNA frase, lo mínimo más y, en el hombro, piedras con lo que viene a cuento.
/// Cada pantalla (preguntar, responder, saludo) arma la suya y `AssistantView` la pinta.
struct AssistantScene {
    struct Button: Identifiable {
        var title: String
        /// Para VoiceOver, si el título no basta.
        var label: String?
        var isPrimary = false
        /// Sonríe un poco al señalarlo.
        var isHappy = false
        var isDisabled = false
        /// El atajo de la acción principal: Intro con Comando.
        var isDefault = false
        var action: @MainActor () -> Void
        /// Si el título cambia sin que cambie el botón, para que no pierda el foco.
        var key: String?
        var id: String { key ?? title }
    }
    struct Link: Identifiable {
        var title: String
        /// En pequeño, si no caben.
        var short: String?
        /// Con flecha: abierto o cerrado.
        var isExpanded: Bool?
        var action: @MainActor () -> Void
        var id: String { title }
    }
    struct Stone: Identifiable {
        var id: String
        var top: String?
        var bottom: String
        var tone: Tone
        var isLoose = false
        var place: AssistantLayout.Place
        var label: String?
        var isPressed: Bool?
        /// La letra, en veces el diámetro. Nil: la que toca.
        var textScale: CGFloat?
        /// Nil: solo informa.
        var action: (@MainActor () -> Void)?
    }
    enum Extra {
        case none
        case paper(ReplyDraft)
        case providers
        /// Las dos webs de MiniMax.
        case servers
        case key(String)
        case sent(SentData, raw: Bool)
        case proposals(AIReply)
        case reading(String)

        var isNone: Bool { if case .none = self { true } else { false } }
    }

    /// Cambia con cada momento: lo anterior baja y lo nuevo sube.
    var key: String
    var kind = AssistantLayout.Kind.plain
    var phrase = ""
    var phraseScale: CGFloat?
    var detail = ""
    var detailLines: Int?
    var extra = Extra.none
    var buttons: [Button] = []
    /// El texto del campo de preguntar. Nil: sin campo.
    var field: String?
    var links: [Link] = []
    /// Un dato junto a los enlaces del pie: el coste.
    var note: String?
    var shortNote: String?
    var stones: [Stone] = []
    /// Los ojos hacen de hilo, de 0 a 1.
    var thread: Double?
    var isThinking = false
    var isHappy = false
    var isWorried = false
    /// Intro, sin nada con el foco, hace lo que el botón principal. Nunca donde ese botón envía o borra.
    var takesReturn = false

    var isPaper: Bool { if case .paper = extra { true } else { false } }

    /// Lo que lee VoiceOver al llegar.
    var spoken: String {
        var parts = [phrase, detail]
        if case .reading(let text) = extra { parts.append(text) }
        if case .proposals(let reply) = extra { parts.append(reply.proposals.count == 1 ? "Hay una propuesta." : "Hay \(reply.proposals.count) propuestas.") }
        return parts.filter { !$0.isEmpty }.joined(separator: " ")
    }
}
