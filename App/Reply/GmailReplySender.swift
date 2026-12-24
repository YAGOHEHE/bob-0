import NimbusCore
import NimbusGoogle

extension MailSender: ReplySending {
    func send(_ reply: OutgoingReply) async throws {
        do { try await send(threadID: reply.threadID, messageID: reply.mailID, text: reply.text, to: reply.recipients) }
        catch let failure as MailSendFailure {
            throw switch failure {
            case .needsPermission: MailSendError.needsPermission
            case .needsReconnect: MailSendError.needsReconnect
            case .offline: MailSendError.offline
            case .notSent(let reason): MailSendError.notSent(reason)
            case .unknown: MailSendError.unknown
            }
        }
    }
}

/// Con el ejemplo a la vista no sale nada, aunque haya una cuenta conectada.
struct SampleGuardedSender: ReplySending {
    /// Nil: no hay con qué enviar.
    let sender: (any ReplySending)?
    let isSample: @MainActor @Sendable () -> Bool

    func send(_ reply: OutgoingReply) async throws {
        // A un correo inventado se le contesta entero, para verlo, sin llamar a nadie.
        if reply.mailID.hasPrefix(SampleData.idPrefix) { return }
        if await isSample() { throw MailSendError.notSent("Es un ejemplo: no se envía nada.") }
        guard let sender else { throw MailSendError.notSent("No hay ninguna cuenta con la que enviar.") }
        try await sender.send(reply)
    }
}
