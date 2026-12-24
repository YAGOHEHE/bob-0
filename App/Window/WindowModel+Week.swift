import Foundation
import NimbusCore

// La barra de abajo de Semana: qué dice, qué ofrece y qué hace cada botón.

/// Lo que se ha pulsado en la semana.
enum WeekPick: Equatable {
    case item(String)
    /// El pie de un día, por su índice.
    case due(Int)
    /// Lo que no tiene cápsula propia, por sus identificadores.
    case more([String])
    /// «¿Le propongo las 17:30?». `later`: se está mirando la otra salida.
    case asking(String, later: Bool)
}

/// Las dos horas entre las que se elige antes de abrir la respuesta.
struct WeekAsk: Equatable {
    var mailID: String
    var proposed: Date
    var accepted: Date
}

enum WeekAction: Hashable {
    case plan, discard, reserve, removeAll, remove(String), start(String), reply(String, Date?), undoSend, retrySend, givePermission
}

struct WeekButton: Equatable, Identifiable {
    var title: String
    var action: WeekAction
    var isPrimary = false
    /// Las cuentas de colores de «Planificar».
    var tones: [Tone] = []
    var id: String { title }
}

struct WeekBar: Equatable {
    /// Nil: «Pregúntame algo».
    var text: String?
    var buttons: [WeekButton] = []

    static func make(_ board: WeekBoard, pick: WeekPick?, sending: SendingState, secondsLeft: Int, ask: WeekAsk?, isSmall: Bool, time: (Date) -> String) -> WeekBar {
        var bar = WeekBar(text: board.line)
        let reserved = board.days.flatMap(\.items).filter { $0.kind == .reserved && !$0.isPast }
        if board.isProposing {
            bar.buttons = [WeekButton(title: "Quitar", action: .discard), WeekButton(title: "Reservar", action: .reserve, isPrimary: true)]
            // En Pequeña no se ven los otros días: se dicen.
            if isSmall, let line = board.line {
                let days = WeekLayout.proposedDays(board.days)
                if !days.isEmpty, line == "Cabe todo." { bar.text = "Cabe todo: \(days)." }
            }
        } else if board.canPlan {
            bar.buttons = [WeekButton(title: "Planificar", action: .plan, isPrimary: true, tones: board.planTones)]
        } else if board.hasReservations {
            bar.buttons = [WeekButton(title: "Quitar reservas", action: .removeAll)]
        }

        switch pick {
        case nil: break
        case .item(let id):
            guard let (day, item) = find(id, in: board) else { break }
            var phrase = item.phrase
            if item.clashes {
                let others = day.items.filter { $0.id != item.id && $0.clashes && WeekLayout.overlap($0, item) }.map {
                    $0.kind == .asked ? "lo de \($0.title.trimmingCharacters(in: CharacterSet(charactersIn: "¿?")))" : $0.title
                }
                if !others.isEmpty { phrase += " Se pisa con \(WeekLayout.list(others))." }
            }
            // «tema 7» no se parte entre dos renglones.
            bar.text = phrase.replacingOccurrences(of: "tema ", with: "tema\u{a0}")
            if item.kind == .reserved, !item.isPast, let reference = item.reference {
                bar.buttons = [WeekButton(title: reserved.count > 1 ? "Quitar esta" : "Quitar", action: .remove(reference), isPrimary: true)]
                if reserved.count > 1 { bar.buttons.insert(WeekButton(title: "Quitar todas", action: .removeAll), at: 0) }
            } else if item.kind == .asked, let reference = item.reference {
                bar.buttons = [WeekButton(title: "Responder", action: .reply(reference, nil), isPrimary: true)]
            }
        case .due(let index):
            guard board.days.indices.contains(index), let first = board.days[index].dues.first else { break }
            bar.text = board.days[index].dues.map(\.phrase).joined(separator: " ")
            bar.buttons = [WeekButton(title: "Empezar", action: .start(first.id), isPrimary: true)]
        case .more(let ids):
            let items = ids.compactMap { find($0, in: board)?.1 }
            guard !items.isEmpty else { break }
            var names = items.prefix(3).map { $0.isAllDay ? $0.title : "\($0.title) a \(WeekLayout.the(WeekLayout.clock($0.from)))" }
            if items.count > 3 { names.append("\(items.count - 3) más") }
            bar.text = (items.allSatisfy(\.isAllDay) ? "Todo el día: " : "Además: ") + WeekLayout.list(names) + "."
        case .asking:
            guard let ask else { break }
            bar.text = "¿Le propongo \(WeekLayout.the(time(ask.proposed)))?"
            bar.buttons = [WeekButton(title: "No, a \(WeekLayout.the(time(ask.accepted)))", action: .reply(ask.mailID, ask.accepted), isPrimary: false),
                           WeekButton(title: "Sí", action: .reply(ask.mailID, ask.proposed), isPrimary: true)]
        }

        // Un envío en marcha manda sobre todo; uno que no ha salido se ofrece mientras no se esté mirando otra cosa, sin quitar «Planificar».
        if board.isProposing && pick == nil {
            switch sending {
            // La frase del tablero habla entonces del envío.
            case .failed, .needsPermission, .unsure: bar.text = "¿Lo reservo?"
            default: break
            }
        }
        let isFree = pick == nil && !board.isProposing
        switch sending {
        case .holding:
            bar.text = secondsLeft > 0 ? "La respuesta sale en \(secondsLeft) s." : board.line
            bar.buttons = [WeekButton(title: "Deshacer", action: .undoSend, isPrimary: true)]
        case .sending:
            bar = WeekBar(text: board.line)
        case .failed where isFree:
            let retry = WeekButton(title: "Reintentar", action: .retrySend, isPrimary: !board.canPlan)
            bar = WeekBar(text: board.line, buttons: board.canPlan ? [retry] + bar.buttons : [retry])
        case .needsPermission where isFree:
            let permit = WeekButton(title: "Dar permiso", action: .givePermission, isPrimary: !board.canPlan)
            bar = WeekBar(text: board.line, buttons: board.canPlan ? [permit] + bar.buttons : [permit])
        default: break
        }
        return bar
    }

    /// Lo pulsado, mientras siga existiendo: si no, Esc se gastaría en cerrar algo que ya no se ve.
    static func valid(_ pick: WeekPick?, in board: WeekBoard) -> WeekPick? {
        switch pick {
        case nil: nil
        case .item(let id), .asking(let id, _): find(id, in: board) == nil ? nil : pick
        case .due(let index): board.days.indices.contains(index) && !board.days[index].dues.isEmpty ? pick : nil
        case .more(let ids): ids.contains { find($0, in: board) != nil } ? pick : nil
        }
    }

    static func find(_ id: String, in board: WeekBoard) -> (WeekDay, WeekItem)? {
        for day in board.days {
            if let item = day.items.first(where: { $0.id == id }) { return (day, item) }
        }
        return nil
    }
}

extension WindowModel {
    func perform(_ action: WeekAction) {
        switch action {
        case .plan: planWeek()
        case .discard: discardPlan()
        case .reserve: reservePlan()
        case .removeAll: removeReservation()
        case .remove(let id): removeReservation(id)
        case .start(let id):
            startTask(id)
            go(.today)
        case .reply(let mailID, let at): reply(to: mailID, at: at)
        case .undoSend: undoSend()
        case .retrySend: retrySend()
        case .givePermission: givePermission()
        }
    }

    /// Solo hay que preguntar la hora si lo que propone choca y hay otra libre.
    func weekAsk(for item: WeekItem) -> WeekAsk? {
        guard item.kind == .asked, let mailID = item.reference, let options = draft(for: mailID)?.options, options.count >= 2,
              let proposed = options[0].at, let accepted = options[1].at else { return nil }
        return WeekAsk(mailID: mailID, proposed: proposed, accepted: accepted)
    }
}
