import NimbusCore
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Responder: las salidas, el papel, la cuenta de 5 s y cómo ha acabado.
@MainActor enum ReplyScreen {
    static func scene(_ a: AssistantModel, mailID: String) -> AssistantScene {
        let model = a.window
        // Una hora propuesta deja de valer cuando pasa.
        _ = model.now
        let draft = model.draft(for: mailID)
        let to = draft?.to ?? "quien escribe"
        var mine = model.sending.mailID == mailID ? model.sending : .idle
        // Con otro envío en marcha la duda de este no está en `sending`, pero sigue sin resolverse.
        if mine == .idle && model.isDoubtful(mailID) { mine = .unsure(mailID: mailID) }
        // La dirección de verdad, si no es la de quien escribe.
        let detour = draft?.detour == nil ? nil : "Va a \(to)."

        switch mine {
        case .holding:
            var scene = countdown(to: to, isElsewhere: detour != nil)
            scene.phrase = "Se lo envío en \(max(a.previewSeconds ?? model.outbox.secondsLeft, 1))\u{a0}s."
            // En el iPad, salir de la app para la cuenta.
            scene.detail = [detour, model.app.environment.marksUnsentReplies ? "Si sales de la app, no saldrá." : "Aunque cierres la ventana, saldrá."].compactMap { $0 }.joined(separator: " ")
            scene.buttons = [.init(title: "Deshacer") { model.undoSend() }]
            return scene
        case .sending:
            var scene = countdown(to: to, isElsewhere: detour != nil)
            scene.phrase = "Enviando."
            scene.phraseScale = nil
            scene.detail = [detour, "Ya no se puede deshacer."].compactMap { $0 }.joined(separator: " ")
            return scene
        case .sent:
            return sent(a, to: to)
        case .unsure:
            var scene = AssistantScene(key: "unsure", kind: .ai, phrase: "No sé si ha salido.", detail: "Míralo en Gmail antes de repetir.")
            let url = model.app.snapshot?.mails.first { $0.id == mailID }?.url
            if let url { scene.buttons.append(.init(title: "Abrir en Gmail", isPrimary: true) { model.app.perform(.openURL(url)) }) }
            scene.buttons.append(.init(title: "Ha salido", isPrimary: url == nil) {
                model.confirmDelivered(mailID)
                model.go(.today)
            })
            // Vuelve al papel, con lo escrito.
            scene.buttons.append(.init(title: "No ha salido") { model.confirmNotDelivered(mailID) })
            scene.stones = [person(to, tone: .pink, isElsewhere: detour != nil)]
            scene.isWorried = true
            return scene
        case .needsPermission:
            return AssistantScene(key: "permission", kind: .ai, phrase: "Falta el permiso para enviar.",
                                  detail: "Google lo pide la primera vez. No ha salido nada.",
                                  buttons: [.init(title: "Dar permiso", isPrimary: true) { model.givePermission() },
                                            // La respuesta espera en Hoy: no se aplaza nada.
                                            .init(title: "Luego") { model.go(.today) }],
                                  stones: [person(to, tone: .pink, isElsewhere: detour != nil)])
        case .idle, .failed:
            break
        }

        guard let draft else {
            var scene = AssistantScene(key: "gone", phrase: "Ese correo ya no está.", buttons: [.init(title: "Volver", isPrimary: true) { model.back() }])
            if let written = a.orphan(mailID) {
                scene.detail = "Lo que has escrito no se ha enviado."
                scene.buttons.append(.init(title: "Copiar lo escrito") {
                    #if os(macOS)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(written, forType: .string)
                    #else
                    UIPasteboard.general.string = written
                    #endif
                    model.say("Copiado.")
                })
            }
            return scene
        }
        var failure: String?
        if case .failed(_, let reason) = mine { failure = reason }
        return paper(a, draft, failure: failure)
    }

    private static func countdown(to: String, isElsewhere: Bool) -> AssistantScene {
        var scene = AssistantScene(key: "sending", kind: .sending)
        scene.thread = 0
        // La cuenta va siempre al mismo tamaño, tenga las letras que tenga.
        scene.phraseScale = 1.14
        scene.stones = [person(to, tone: .pink, isElsewhere: isElsewhere)]
        return scene
    }

    /// Una dirección no cabe en una piedra y cortada engaña: se lee entera en el texto.
    private static func person(_ name: String, tone: Tone, isElsewhere: Bool) -> AssistantScene.Stone {
        AssistantScene.Stone(id: "to", bottom: isElsewhere ? "Otra\ndirección" : name, tone: tone,
                             place: .shoulder(angle: 35, scale: 0.84, low: false, inside: false), label: "Para \(name)",
                             textScale: isElsewhere ? 0.15 : nil)
    }

    private static func paper(_ a: AssistantModel, _ draft: ReplyDraft, failure: String?) -> AssistantScene {
        let model = a.window, text = a.text(for: draft)
        let busy = switch model.sending { case .holding, .sending: true; default: false }
        let empty = AssistantText.untied(text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var scene = AssistantScene(key: failure == nil ? "paper" : "failed", kind: .letter, extra: .paper(draft))
        scene.phrase = failure != nil ? "No se ha enviado." : draft.options.isEmpty && a.author(of: draft) == nil ? "¿Qué le digo?" : "¿Le digo esto?"

        scene.isWorried = failure != nil
        let isArmed = model.isSendArmed(draft.mailID)
        // Lo que hay que saber antes de enviar: a dónde va de verdad y si ya se contestó.
        var notice = [draft.detour == nil ? nil : "Va a \(draft.to), no a la dirección desde la que te escribe.",
                      model.isAnswered(draft.mailID) ? "Ya has contestado a ese correo." : nil].compactMap { $0 }.joined(separator: " ")
        if isArmed { notice += " Si es lo que quieres, pulsa «Sí,\u{a0}enviar»." }
        if let failure, !failure.isEmpty {
            scene.detail = draft.detour == nil ? failure : "\(failure) Va a \(draft.to)."
        } else if busy {
            scene.detail = "Estoy enviando otra respuesta. Espera a que salga."
        } else if a.isDrafting {
            scene.detail = "Le he pasado a \(a.providerName) \(a.settings.config.allowed(for: a.provider).contains(.calendar) ? "este correo y tu calendario" : "este correo"). Está escribiendo."
            scene.isThinking = true
        } else if let problem = a.draftProblem {
            scene.detail = problem
        } else if !notice.isEmpty && !a.showsTheirMail {
            scene.detail = notice
        } else if draft.options.isEmpty || a.showsTheirMail {
            // Sin una salida clara hace falta ver de qué va: el asunto y lo que ha escrito.
            let who = draft.detour == nil ? "\(draft.to): " : ""
            scene.detail = draft.said.map { "\(who)«\($0)»" } ?? "\(who)\(draft.subject)"
            scene.detailLines = 3
        }

        scene.buttons = [.init(title: failure != nil ? "Reintentar" : isArmed ? "Sí, enviar" : "Enviar",
                               label: failure == nil ? "Enviar a \(draft.to)" : "Reintentar el envío a \(draft.to)",
                               isPrimary: true, isDisabled: empty || busy || a.isDrafting, isDefault: true, action: { send(a, draft) }, key: "send"),
                         .init(title: "Luego") { a.flush(); model.snooze(draft.mailID) }]
        if draft.said != nil, !draft.options.isEmpty || !notice.isEmpty {
            scene.links.append(.init(title: "Su correo", isExpanded: a.showsTheirMail) { a.showsTheirMail.toggle() })
        }
        if a.isDrafting {
            scene.links.append(.init(title: "Parar") { a.stopDrafting() })
        } else if a.canDraft(draft) {
            scene.links.append(.init(title: "Borrador con \(a.providerName)") { a.askForDraft(draft) })
        }
        if a.hasOwnText(draft) { scene.links.append(.init(title: "Lo que tenía escrito", short: "Lo mío") { a.restoreOwnText(draft) }) }

        let selected = a.selected(in: draft)
        scene.stones = draft.options.prefix(2).enumerated().map { i, option in
            let isOn = selected == option.id
            return AssistantScene.Stone(
                id: "o:" + option.id, top: option.stone.top, bottom: option.stone.bottom, tone: isOn ? .orange : .veil,
                place: .shoulder(angle: i == 0 ? 35.5 : 47.5, scale: isOn ? 1 : 0.8, low: i == 1, inside: false),
                label: option.stone.bottom == "aceptar" ? "Decirle que sí a las \(option.stone.top)" : "Proponerle las \(option.stone.top)",
                isPressed: isOn) { a.choose(option, in: draft) }
        }
        if draft.options.isEmpty {
            scene.stones = [person(draft.to, tone: .pink, isElsewhere: draft.detour != nil)]
        }
        return scene
    }

    private static func send(_ a: AssistantModel, _ draft: ReplyDraft) {
        #if !os(macOS)
        // Con una palabra a medias (chino, japonés, coreano) se confirma y no se envía: saldría sin ella.
        if InputMethod.isComposing { return InputMethod.confirm() }
        #endif
        a.send(draft)
    }

    private static func sent(_ a: AssistantModel, to: String) -> AssistantScene {
        let model = a.window
        var scene = AssistantScene(key: "sent", phrase: "Enviado", detail: a.sentDetail.isEmpty ? "A \(to)." : a.sentDetail)
        scene.takesReturn = true
        scene.isHappy = true
        scene.buttons = [.init(title: "Volver a Hoy", isPrimary: true) { model.go(.today) }]
        // La Semana se abre con el día de lo propuesto, si es uno de los que enseña.
        let at = a.sentAt.flatMap { at in model.week.days.contains { model.calendar.isDate($0.date, inSameDayAs: at) } ? at : nil }
        let title = a.sentAt.map { AssistantText.day($0, now: model.now, model.calendar) } ?? ""
        scene.buttons.append(.init(title: title.hasPrefix("el ") ? "Ver \(title)" : "Ver la semana") {
            if let at { model.weekDay = at }
            model.go(.week)
        })
        if let next = model.today.waiting, next.action != .undoSend, next.id.hasPrefix("send:") == false {
            var words = "Queda\nalgo más"
            if case .reply(let mail) = next.action, let name = model.draft(for: mail)?.to { words = "\(name)\nespera" }
            scene.stones = [.init(id: "next", bottom: words, tone: .pink, place: .shoulder(angle: 35, scale: 0.94, low: false, inside: false),
                                  label: next.title, textScale: 0.145) { model.go(.today) }]
        }
        return scene
    }
}
