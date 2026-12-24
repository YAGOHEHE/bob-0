import Foundation
import NimbusCore

// Lo que pasa al pulsar un widget. Un enlace lo puede abrir cualquiera: solo lleva a un sitio, sin enviar, apuntar,
// borrar, preguntar a la IA ni perder nada a medias.

extension WindowModel {
    /// Sigue el enlace; si la app aún está arrancando, al acabar.
    func open(_ link: WidgetLink) {
        guard app.isStarted else {
            app.onStarted = { [weak self] in self?.follow(link) }
            return
        }
        follow(link)
    }

    private func follow(_ link: WidgetLink) {
        rebuild()
        // Sin cuenta solo se abre la ventana. El ejemplo se ve como una.
        guard app.connection == .connected || app.connection == .needsReconnect || app.snapshot?.isSample == true else { return }
        if screen == .assistant, case .ask = assistant, let memo = assistantMemo, memo.isConnecting {
            // Salir ahora dejaría sin guardar la clave que se está pegando.
            if !memo.settings.draft.isEmpty { return }
            if link != .window { memo.abandonKeyFlow() }
        }
        switch link {
        case .window: break
        case .today: go(.today)
        case .week: go(.week)
        case .weather: go(.weather)
        case .courses:
            go(.courses)
            courseInFront = nil
        case .course(let id):
            go(.courses)
            courseInFront = nil
            // El plan de otro curso lo taparía.
            if plan?.courseID != id { closePlan() }
            if app.settings.courses.contains(where: { $0.id == id }) { showCourse(id) }
        case .ask: ask()
        case .question(let key):
            ask()
            guard screen == .assistant else { return }
            // Entrar antes que la vista: si no, ella volvería a las sugerencias.
            assistantModel.enter(assistant)
            // El día del choque o el curso los pone la regla. Si ya no toca, quedan las sugerencias.
            if let kind = suggestions.map(\.kind).first(where: { Self.key($0) == key }) { assistantModel.show(kind) }
        case .reply(let key):
            if let mail = app.snapshot?.mails.first(where: { WidgetLink.key(for: $0.id) == key }) { reply(to: mail.id) } else { go(.today) }
        }
    }

    private static func key(_ kind: Suggestion.Kind) -> QuestionPiece.Key {
        switch kind {
        case .now: .now
        case .clash: .clash
        case .plan: .plan
        case .course: .course
        case .study: .study
        }
    }
}
