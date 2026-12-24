import Foundation
import NimbusCore

/// Lo que dice el pie de Ajustes sobre Atoll.
enum AtollStatus: Equatable {
    case ready, closed, blocked

    /// `trouble` es lo que pasó con el último aviso: que esté abierto no significa que deje.
    init(running: Bool, trouble: AtollError?) {
        // Si está abierto o no se mira en vivo; `trouble` puede ser de antes de abrirlo.
        if !running { self = .closed }
        else if trouble == .notAllowed || trouble == .disabled { self = .blocked }
        else { self = .ready }
    }
}

/// Por dónde sale cada aviso: por Atoll; si no puede, lo dice la mascota; y si tampoco o no se quiere Atoll, la ventana propia.
@MainActor final class NoticeRouter {
    var outlet = NoticeOutlet.atoll {
        // Sin Atoll no puede quedarse allí nada puesto, ni la cuenta atrás.
        didSet { if outlet == .own && oldValue != .own { dismissAtoll() } }
    }
    private let showAtoll: (Notice, @escaping (Notice.Action) -> Void) async -> NoticeOutcome?
    private let showOwn: (Notice, @escaping (Notice.Action) -> Void) async -> NoticeOutcome
    private let dismissAtoll: () -> Void
    private let dismissOwn: () -> Void
    /// Las pone quien crea la mascota. Nil: no está a la vista.
    var showMascot: (Notice, @escaping (Notice.Action) -> Void) async -> NoticeOutcome? = { _, _ in nil }
    var dismissMascot: () -> Void = {}
    private var dismissals = 0

    convenience init(atoll: AtollPresenter, own: NotchPresenter) {
        self.init(showAtoll: { await atoll.show($0, onAction: $1) }, showOwn: { await own.show($0, onAction: $1) },
                  dismissAtoll: { atoll.dismiss() }, dismissOwn: { own.dismiss() })
    }

    /// Para probarlo sin Atoll y sin ventanas.
    init(showAtoll: @escaping (Notice, @escaping (Notice.Action) -> Void) async -> NoticeOutcome?,
         showOwn: @escaping (Notice, @escaping (Notice.Action) -> Void) async -> NoticeOutcome,
         dismissAtoll: @escaping () -> Void, dismissOwn: @escaping () -> Void) {
        self.showAtoll = showAtoll; self.showOwn = showOwn; self.dismissAtoll = dismissAtoll; self.dismissOwn = dismissOwn
    }

    func show(_ n: Notice, onAction: @escaping (Notice.Action) -> Void) async -> NoticeOutcome {
        if outlet == .atoll {
            let before = dismissals
            for show in [showAtoll, showMascot] {
                if let outcome = await show(n, onAction) { return outcome }
                // Recogido mientras se intentaba: ya no sale en ninguna parte.
                if dismissals != before { return .dismissed }
            }
        }
        return await showOwn(n, onAction)
    }

    func dismiss() {
        dismissals += 1
        dismissAtoll()
        dismissMascot()
        dismissOwn()
    }
}
