import AppKit
import NimbusCore
import NimbusGoogle
import Testing

/// Un reloj que solo avanza cuando la prueba lo dice.
@MainActor private final class ManualClock {
    private var time = 0.0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    var clock: ReplyClock {
        ReplyClock(now: { self.time }, frame: { await withCheckedContinuation { self.waiting.append($0) } })
    }
    /// Avanza y deja que la cuenta procese el fotograma.
    func step(_ seconds: Double) async {
        await settle()
        time += seconds
        let due = waiting
        waiting = []
        due.forEach { $0.resume() }
        await settle()
    }
    func run(_ seconds: Double) async {
        for _ in 0..<Int((seconds / 0.5).rounded()) { await step(0.5) }
    }
    func settle() async { for _ in 0..<50 { await Task.yield() } }
}

private final class FakeSender: ReplySending, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [OutgoingReply] = []
    private var held: CheckedContinuation<Void, Never>?
    var error: (any Error)?
    var holds = false
    var sent: [OutgoingReply] { lock.withLock { log } }

    func send(_ reply: OutgoingReply) async throws {
        lock.withLock { log.append(reply) }
        if holds { await withCheckedContinuation { c in lock.withLock { held = c } } }
        if let error { throw error }
    }
    func release() { lock.withLock { held?.resume(); held = nil } }
}

private let reply = OutgoingReply(mailID: "m1", threadID: "t1", text: "Sí, me viene bien.")
private let other = OutgoingReply(mailID: "m2", threadID: "t2", text: "Vale.")

@Suite(.timeLimit(.minutes(1))) @MainActor struct ReplyOutboxTests {
    private let time = ManualClock()
    private let sender = FakeSender()
    private let sleep = NotificationCenter()
    private let app = NotificationCenter()

    private func outbox(sending: (any ReplySending)? = nil) -> ReplyOutbox {
        ReplyOutbox(sender: sending ?? sender, clock: time.clock, sleepCenter: sleep, appCenter: app)
    }

    @Test func retieneCincoSegundosYEnviaUnaVez() async {
        let box = outbox()
        var states: [SendingState] = []
        box.onChange = { states.append($0) }
        box.send(reply)
        #expect(box.state == .holding(mailID: "m1") && box.progress == 0 && box.secondsLeft == 5)
        await time.step(0.5)
        #expect(abs(box.progress - 0.1) < 1e-9 && box.secondsLeft == 5)
        await time.run(2)
        #expect(abs(box.progress - 0.5) < 1e-9 && box.secondsLeft == 3)
        await time.run(2)
        #expect(box.secondsLeft == 1 && sender.sent.isEmpty)
        await time.step(0.5)
        #expect(box.state == .sent(mailID: "m1") && box.progress == 1 && box.secondsLeft == 0)
        #expect(sender.sent == [reply])
        #expect(states == [.holding(mailID: "m1"), .sending(mailID: "m1"), .sent(mailID: "m1")])
        await time.run(10)
        box.retry(); box.undo()
        #expect(sender.sent.count == 1 && box.state == .sent(mailID: "m1"))
        box.clear()
        #expect(box.state == .idle && box.reply == nil)
    }

    @Test func deshacerNoEnviaNada() async {
        let box = outbox()
        var atUndo: OutgoingReply?
        box.onChange = { if $0 == .idle { atUndo = box.reply } }
        box.send(reply)
        await time.run(4.5)
        box.undo()
        #expect(box.state == .idle && box.progress == 0 && box.reply == nil && atUndo == reply)
        await time.run(10)
        #expect(sender.sent.isEmpty)
    }

    @Test func deshacerYVolverAEnviarEmpiezaDeCero() async {
        let box = outbox()
        box.send(reply)
        await time.run(4)
        box.undo()
        box.send(other)
        await time.run(4.5)
        #expect(sender.sent.isEmpty)
        await time.run(0.5)
        #expect(sender.sent == [other])
    }

    @Test func unEnvioCadaVez() async {
        let box = outbox()
        sender.holds = true
        box.send(reply)
        box.send(reply)
        box.send(other)
        #expect(box.reply == reply)
        await time.run(5)
        #expect(box.state == .sending(mailID: "m1"))
        // Con Gmail ya en ello no se puede deshacer, ni limpiar, ni empezar otro.
        box.undo(); box.clear(); box.retry(); box.send(other)
        sleep.post(name: NSWorkspace.willSleepNotification, object: nil)
        #expect(box.state == .sending(mailID: "m1"))
        sender.release()
        await time.settle()
        #expect(box.state == .sent(mailID: "m1") && sender.sent == [reply])
    }

    private var stopped: SendingState { .failed(mailID: "m1", reason: "Se ha parado la cuenta atrás. No ha salido nada.") }

    /// Quien cerró la tapa creyendo que salía tiene que verlo al volver.
    @Test func alDormirQuedaDichoQueNoHaSalido() async {
        let box = outbox()
        box.send(reply)
        await time.run(2)
        sleep.post(name: NSWorkspace.willSleepNotification, object: nil)
        #expect(box.state == stopped)
        await time.run(10)
        #expect(sender.sent.isEmpty)
        // Se puede repetir, con otros 5 s.
        box.retry()
        await time.run(5.1)
        #expect(sender.sent == [reply])
    }

    /// Sin aviso de reposo: el salto del reloj basta.
    @Test func alDespertarNoSeEnviaDeGolpe() async {
        let box = outbox()
        box.send(reply)
        await time.run(1)
        await time.step(3600)
        #expect(box.state == stopped && sender.sent.isEmpty)
    }

    @Test func alSalirDeLaAppNoSeEnviaNada() async {
        let box = outbox()
        box.send(reply)
        await time.run(4.5)
        app.post(name: NSApplication.willTerminateNotification, object: nil)
        await time.run(2)
        #expect(box.state == .idle && sender.sent.isEmpty)
    }

    @Test func cadaFalloEnSuEstadoYNadaSeRepiteSolo() async {
        let cases: [(any Error, SendingState)] = [
            (MailSendError.needsPermission, .needsPermission(mailID: "m1")),
            (MailSendError.needsReconnect, .failed(mailID: "m1", reason: "Google pide volver a conectar. No ha salido nada.")),
            (MailSendError.offline, .failed(mailID: "m1", reason: "No hay conexión. No ha salido nada.")),
            (MailSendError.notSent("Motivo."), .failed(mailID: "m1", reason: "Motivo.")),
            (MailSendError.unknown, .unsure(mailID: "m1")),
            (CancellationError(), .unsure(mailID: "m1")),
        ]
        for (error, expected) in cases {
            let sender = FakeSender()
            sender.error = error
            let box = outbox(sending: sender)
            box.send(reply)
            await time.run(5)
            #expect(box.state == expected)
            await time.run(20)
            #expect(sender.sent.count == 1)
            // Reintentar solo vale si es seguro que no ha salido.
            box.retry()
            if case .unsure = expected { #expect(box.state == expected) } else { #expect(box.state == .holding(mailID: "m1")) }
            box.undo()
        }
    }

    @Test func reintentarVuelveARetener() async {
        let box = outbox()
        sender.error = MailSendError.offline
        box.send(reply)
        await time.run(5)
        sender.error = nil
        box.retry()
        #expect(box.state == .holding(mailID: "m1") && box.secondsLeft == 5 && sender.sent.count == 1)
        await time.run(5)
        #expect(box.state == .sent(mailID: "m1") && sender.sent.count == 2)
    }

    @Test func sinCuentaFalla() async {
        let box = ReplyOutbox(sender: nil, clock: time.clock, sleepCenter: sleep, appCenter: app)
        box.send(reply)
        await time.run(5)
        #expect(box.state == .failed(mailID: "m1", reason: "No hay ninguna cuenta con la que enviar."))
    }

    @Test func conElEjemploNoSale() async {
        let guarded = SampleGuardedSender(sender: sender, isSample: { true })
        await #expect(throws: MailSendError.notSent("Es un ejemplo: no se envía nada.")) { try await guarded.send(reply) }
        // A un correo inventado se le contesta sin llamar a nadie, haya cuenta o no.
        let invented = OutgoingReply(mailID: "sample-mail", threadID: "t", text: "x")
        try? await guarded.send(invented)
        #expect(sender.sent.isEmpty)
        try? await SampleGuardedSender(sender: sender, isSample: { false }).send(invented)
        #expect(sender.sent.isEmpty)
        let model = AppModel(environment: .inert)
        await #expect(throws: MailSendError.notSent("No hay ninguna cuenta con la que enviar.")) { try await model.replySender.send(reply) }
    }
}
