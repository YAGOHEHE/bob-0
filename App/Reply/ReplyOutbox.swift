import NimbusCore
import Observation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Lo que sale por Gmail. Solo texto, y solo como respuesta dentro de un hilo que ya existe.
struct OutgoingReply: Sendable, Equatable {
    var mailID: String
    var threadID: String
    var text: String
    /// La hora propuesta, para verla en Semana.
    var at: Date?
    /// A quién cree la persona que escribe. Si no fuera a ir ahí, no sale.
    var recipients: [String]?
}

enum MailSendError: Error, Equatable, Sendable {
    case needsPermission, needsReconnect, offline
    /// Seguro que no ha salido. El texto es para enseñar.
    case notSent(String)
    /// Se cortó después de entregarlo y no se sabe si salió.
    case unknown
}

protocol ReplySending: Sendable {
    func send(_ reply: OutgoingReply) async throws
}

/// El reloj de la cuenta, para poder probarla sin esperar.
struct ReplyClock {
    /// Segundos que solo avanzan, también con el Mac dormido.
    var now: @MainActor () -> TimeInterval
    /// Espera un fotograma.
    var frame: @MainActor () async -> Void

    static var live: ReplyClock {
        let origin = ContinuousClock.now
        return ReplyClock(now: { (ContinuousClock.now - origin) / .seconds(1) },
                          frame: { try? await Task.sleep(for: .milliseconds(16)) })
    }
}

/// Retiene 5 s cada respuesta y la envía una sola vez.
@MainActor @Observable final class ReplyOutbox {
    static let hold: Double = 5
    /// Un salto mayor entre dos fotogramas es que el Mac ha dormido o la app ha estado parada: no se envía.
    static let maxGap: Double = 2
    private(set) var state = SendingState.idle
    /// De 0 a 1 mientras se retiene; llena el hilo entre los ojos.
    private(set) var progress = 0.0
    private(set) var secondsLeft = 0
    /// Lo que se está enviando o se ha intentado. Al deshacer sigue puesto mientras se llama a `onChange`.
    private(set) var reply: OutgoingReply?
    @ObservationIgnored var onChange: (SendingState) -> Void = { _ in }
    @ObservationIgnored private let sender: (any ReplySending)?
    @ObservationIgnored private let clock: ReplyClock
    @ObservationIgnored private var countdown: Task<Void, Never>?
    /// Cambia con cada cuenta: la que se ha deshecho ya no puede enviar nada.
    @ObservationIgnored private var turn = 0
    #if os(macOS)
    /// Sin esto, App Nap frena la cuenta con la ventana tapada.
    @ObservationIgnored private var activity: (any NSObjectProtocol)?
    #else
    /// Sin esto, salir de la app a mitad de un envío lo dejaría en el aire.
    @ObservationIgnored private var background = UIBackgroundTaskIdentifier.invalid
    #endif

    #if os(macOS)
    init(sender: (any ReplySending)?, clock: ReplyClock = .live,
         sleepCenter: NotificationCenter = NSWorkspace.shared.notificationCenter, appCenter: NotificationCenter = .default) {
        self.sender = sender
        self.clock = clock
        _ = sleepCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.interrupt() } }
        _ = appCenter.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.undo() } }
    }
    #else
    init(sender: (any ReplySending)?, clock: ReplyClock = .live, sleepCenter: NotificationCenter = .default, appCenter: NotificationCenter = .default) {
        self.sender = sender
        self.clock = clock
        // En segundo plano iPadOS para la app: la cuenta se corta y queda dicho que no ha salido.
        _ = sleepCenter.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.interrupt() } }
        _ = appCenter.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.interrupt() } }
    }
    #endif

    private var isBusy: Bool {
        switch state {
        case .holding, .sending: true
        default: false
        }
    }

    /// Empieza la cuenta. Con otro envío en marcha no hace nada.
    func send(_ reply: OutgoingReply) {
        guard !isBusy else { return }
        turn += 1
        let turn = turn, start = clock.now()
        self.reply = reply
        progress = 0
        secondsLeft = Int(Self.hold)
        beginActivity()
        countdown = Task { [weak self] in
            var last = start
            while let clock = self?.clock {
                await clock.frame()
                guard let self, self.turn == turn else { return }
                let now = clock.now()
                // Al despertar no se envía de golpe: queda dicho que no ha salido.
                if now - last > Self.maxGap { return self.interrupt() }
                last = now
                let left = Self.hold - (now - start)
                if left <= 0 { return self.dispatch(reply) }
                self.progress = 1 - left / Self.hold
                let seconds = Int(left.rounded(.up))
                if self.secondsLeft != seconds { self.secondsLeft = seconds }
            }
        }
        set(.holding(mailID: reply.mailID))
    }

    /// Solo mientras se retiene: después ya está en manos de Gmail.
    func undo() {
        guard case .holding = state else { return }
        stopCountdown()
        endActivity()
        progress = 0
        secondsLeft = 0
        set(.idle)
        // `onChange` ha podido empezar otro envío.
        if state == .idle { reply = nil }
    }

    /// La cuenta se ha parado sola. Quien pulsó «Enviar» puede creer que ha salido: queda como fallo, con el texto para repetir.
    private func interrupt() {
        guard case .holding(let mailID) = state else { return }
        stopCountdown()
        endActivity()
        progress = 0
        secondsLeft = 0
        set(.failed(mailID: mailID, reason: "Se ha parado la cuenta atrás. No ha salido nada."))
    }

    /// Vuelve a poner a la vista una respuesta de antes que no se sabe si salió.
    func recallDoubt(_ reply: OutgoingReply) {
        guard !isBusy else { return }
        self.reply = reply
        progress = 0
        set(.unsure(mailID: reply.mailID))
    }

    /// El iPad: una respuesta que se quedó sin salir al cerrarse la app.
    func recallUnsent(_ reply: OutgoingReply) {
        guard !isBusy else { return }
        self.reply = reply
        progress = 0
        set(.failed(mailID: reply.mailID, reason: "Se cerró antes de enviarla. No ha salido nada."))
    }

    /// Solo si es seguro que no ha salido, y con sus 5 s para deshacer.
    func retry() {
        switch state {
        case .failed, .needsPermission: if let reply { send(reply) }
        default: break
        }
    }

    /// Se ha visto el resultado: vuelve a `idle`.
    func clear() {
        guard !isBusy, state != .idle else { return }
        reply = nil
        progress = 0
        set(.idle)
    }

    private func stopCountdown() {
        turn += 1
        countdown?.cancel()
        countdown = nil
    }

    #if os(macOS)
    private func beginActivity() {
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Envío pendiente")
    }

    private func endActivity() {
        activity.map(ProcessInfo.processInfo.endActivity)
        activity = nil
    }
    #else
    private func beginActivity() {
        background = UIApplication.shared.beginBackgroundTask(withName: "Envío pendiente") { [weak self] in MainActor.assumeIsolated { self?.endActivity() } }
    }

    private func endActivity() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }
    #endif

    private func dispatch(_ reply: OutgoingReply) {
        countdown = nil
        progress = 1
        secondsLeft = 0
        set(.sending(mailID: reply.mailID))
        let sender = sender
        // Sin guardar la tarea: una vez entregado, nada la cancela.
        Task {
            let result: SendingState
            do {
                guard let sender else { throw MailSendError.notSent("No hay ninguna cuenta con la que enviar.") }
                try await sender.send(reply)
                result = .sent(mailID: reply.mailID)
            } catch {
                result = Self.state(for: error, mailID: reply.mailID)
            }
            endActivity()
            set(result)
        }
    }

    private static func state(for error: any Error, mailID: String) -> SendingState {
        switch error as? MailSendError {
        case .needsPermission: .needsPermission(mailID: mailID)
        case .needsReconnect: .failed(mailID: mailID, reason: "Google pide volver a conectar. No ha salido nada.")
        case .offline: .failed(mailID: mailID, reason: "No hay conexión. No ha salido nada.")
        case .notSent(let reason): .failed(mailID: mailID, reason: reason)
        // Un error que no se conoce no asegura nada.
        case .unknown, nil: .unsure(mailID: mailID)
        }
    }

    private func set(_ new: SendingState) {
        state = new
        onChange(new)
    }
}
