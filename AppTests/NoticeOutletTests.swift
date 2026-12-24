import Foundation
import NimbusCore
import NimbusGoogle
import Testing

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    return c
}()

private func at(_ h: Int, _ m: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2027, month: 1, day: 12, hour: h, minute: m))!
}

private final class Auth: AuthControlling, @unchecked Sendable {
    var hasClientFile = true
    func importClientFile(_ url: URL) throws {}
    func state() async throws -> GoogleAuth.State { .connected }
    func connect() async throws -> Set<GoogleScope> { Set(GoogleScope.allCases) }
    func disconnect() async throws -> Bool { true }
}

private final class Reader: GoogleReading, @unchecked Sendable {
    var events: [DayEvent] = []
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot {
        let ok = SourceStatus(state: .ok, lastSuccess: now)
        return Snapshot(generatedAt: now, events: events, statuses: [.calendar: ok, .classroom: ok, .gmail: ok])
    }
}

@MainActor private final class Harness {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nimbus-outlet-\(UUID().uuidString)")
    let reader = Reader()
    var now = at(13)
    var shown: [Notice] = []
    var outcome = NoticeOutcome.expired
    var dismissals = 0
    var outlets: [NoticeOutlet] = []
    var sweeps = 0
    var opened = 0
    /// Retiene el aviso en pantalla hasta que se suelte.
    var holds = false
    var pressed = false
    var store: FileStore { FileStore(directory: folder) }

    func model() -> AppModel {
        var env = AppEnvironment(auth: Auth(), reader: reader)
        env.store = store
        env.now = { [self] in now }
        env.calendar = { calendar }
        env.showNotice = { [self] notice, action in
            shown.append(notice)
            while holds { try? await Task.sleep(for: .milliseconds(5)) }
            if pressed, let a = notice.action { action(a) }
            return outcome
        }
        env.dismissNotice = { [self] in dismissals += 1 }
        env.setNoticeOutlet = { [self] in outlets.append($0) }
        env.sweepNotices = { [self] in sweeps += 1 }
        let model = AppModel(environment: env)
        model.onOpenWindow = { [self] in opened += 1 }
        return model
    }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

@MainActor private func settle(_ model: AppModel) async {
    // El envío avisa desde una tarea aparte.
    for _ in 0..<20 { await Task.yield() }
    await model.noticeTask?.value
}

/// Lo que pasa por el router, sin Atoll y sin ventanas.
@MainActor private final class Routes {
    var log: [String] = []
    var atoll: NoticeOutcome? = .expired
    var dismissesWhileConnecting = false
    var mascot: NoticeOutcome?
    var dismissesAtMascot = false
    private(set) var router: NoticeRouter!
    init() {
        router = NoticeRouter(showAtoll: { [unowned self] _, _ in
            log.append("atoll")
            if dismissesWhileConnecting { router.dismiss() }
            return atoll
        }, showOwn: { [unowned self] _, _ in log.append("own"); return .activated },
           dismissAtoll: { [unowned self] in log.append("fuera atoll") }, dismissOwn: { [unowned self] in log.append("fuera propia") })
        router.showMascot = { [unowned self] _, _ in
            log.append("mascota")
            if dismissesAtMascot { router.dismiss() }
            return mascot
        }
        router.dismissMascot = { [unowned self] in log.append("fuera mascota") }
    }
    func show() async -> NoticeOutcome {
        await router.show(Notice(id: "n", kind: .mail, face: .look, title: "García", detail: "", expires: at(14))) { _ in }
    }
}

private let physics = DayEvent(id: "f", title: "Física", start: at(13, 8), end: at(14))

@MainActor @Suite struct NoticeOutletTests {
    @Test func porAtollSiPuedeYSiNoPorLaVentanaPropia() async {
        let r = Routes()
        #expect(await r.show() == .expired && r.log == ["atoll"])
        r.atoll = nil
        r.mascot = .dismissed
        r.log = []
        #expect(await r.show() == .dismissed && r.log == ["atoll", "mascota"])
        r.mascot = nil
        r.log = []
        #expect(await r.show() == .activated && r.log == ["atoll", "mascota", "own"])
        r.router.outlet = .own
        r.log = []
        #expect(await r.show() == .activated && r.log == ["own"])
    }

    @Test func recogidoMientrasConectaNoSaleEnNingunaParte() async {
        let r = Routes()
        r.atoll = nil
        r.dismissesWhileConnecting = true
        #expect(await r.show() == .dismissed)
        #expect(!r.log.contains("mascota") && !r.log.contains("own"))
        r.dismissesWhileConnecting = false
        r.dismissesAtMascot = true
        r.log = []
        #expect(await r.show() == .dismissed)
        #expect(r.log.contains("mascota") && !r.log.contains("own"))
    }

    @Test func pasarASinAtollRecogeLoQueHubieraAlli() {
        let r = Routes()
        r.router.outlet = .atoll
        #expect(r.log.isEmpty)
        r.router.outlet = .own
        r.router.outlet = .own
        #expect(r.log == ["fuera atoll"])
        r.log = []
        r.router.dismiss()
        #expect(r.log == ["fuera atoll", "fuera mascota", "fuera propia"])
    }

    @Test func elEstadoDeAtoll() {
        #expect(AtollStatus(running: false, trouble: .notAllowed) == .closed)
        #expect(AtollStatus(running: true, trouble: nil) == .ready)
        #expect(AtollStatus(running: true, trouble: .notAllowed) == .blocked)
        #expect(AtollStatus(running: true, trouble: .disabled) == .blocked)
        // Abierto ahora: el fallo del último aviso era de antes.
        #expect(AtollStatus(running: true, trouble: .notRunning) == .ready)
        #expect(AtollStatus(running: true, trouble: .lost) == .ready)
    }

    @Test func laSalidaElegidaLlegaAlCargarYAlCambiarYAlArrancarSeLimpia() async throws {
        let h = Harness()
        var saved = AppSettings()
        saved.noticeOutlet = .own
        try h.store.save(saved)
        let model = h.model()
        await model.startAndWait()
        #expect(h.outlets.last == .own && h.sweeps == 1)
        model.settings.noticeOutlet = .atoll
        #expect(h.outlets.last == .atoll)
    }

    @Test func laCuentaAtrasSeQuedaMientrasElEventoNoCambie() async {
        let h = Harness()
        h.reader.events = [physics]
        let model = h.model()
        await model.startAndWait()
        await model.tick()
        await settle(model)
        #expect(h.shown.map(\.kind) == [.leaveSoon])
        h.now = at(13, 6)
        await model.refresh()
        #expect(h.dismissals == 0)
        h.reader.events = [DayEvent(id: "f", title: "Física", start: at(16), end: at(17))]
        h.now = at(13, 7)
        await model.refresh()
        #expect(h.dismissals == 1)
        await model.refresh()
        #expect(h.dismissals == 1)
    }

    @Test func unEventoQuitadoQuitaSuCuentaAtrasYUnAvisoPulsadoNoDejaNinguna() async {
        for (outcome, expected) in [(NoticeOutcome.expired, 1), (.activated, 0)] {
            let h = Harness()
            h.outcome = outcome
            h.reader.events = [physics]
            let model = h.model()
            await model.startAndWait()
            await model.tick()
            await settle(model)
            h.reader.events = []
            h.now = at(13, 6)
            await model.tick()
            #expect(h.dismissals == expected)
        }
    }

    @Test func unEnvioQueSaleBienTambienAvisa() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        model.noticeSending(.sent(mailID: "m"))
        await settle(model)
        let notice = h.shown.last
        #expect(notice?.title == "Respuesta enviada" && notice?.detail == "Ya está en Enviados.")
        #expect(notice?.face == .happy && notice?.side == "Correo" && notice?.action == .openWindow)
    }

    @Test func unEnvioNoAvisaConLaVentanaALaVistaNiConElEjemplo() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        model.isWindowInSight = true
        model.noticeSending(.sent(mailID: "m"))
        await settle(model)
        model.isWindowInSight = false
        model.showSample()
        model.noticeSending(.sent(mailID: "m"))
        await settle(model)
        #expect(h.shown.isEmpty)
    }

    @Test func unEnvioNoCortaElAvisoDeSalir() async {
        for state in [SendingState.sent(mailID: "m"), .failed(mailID: "m", reason: "x")] {
            let h = Harness()
            h.reader.events = [physics]
            h.holds = true
            let model = h.model()
            await model.startAndWait()
            await model.tick()
            for _ in 0..<20 { await Task.yield() }
            model.noticeSending(state)
            for _ in 0..<20 { await Task.yield() }
            #expect(h.dismissals == 0)
            h.holds = false
            await settle(model)
            // El de después sale desde otra tarea, cuando acaba este.
            try? await Task.sleep(for: .milliseconds(100))
            await settle(model)
            // El enviado se calla; el fallo sale después.
            if case .sent = state { #expect(h.shown.map(\.kind) == [.leaveSoon]) }
            else { #expect(h.shown.map(\.kind) == [.leaveSoon, .problem]) }
        }
    }

    @Test func elSaludoNoCortaElAvisoDeSalirNiSuCuentaAtras() async {
        let h = Harness()
        h.reader.events = [physics]
        h.holds = true
        let model = h.model()
        await model.startAndWait()
        await model.tick()
        for _ in 0..<20 { await Task.yield() }
        await model.greet(.sameDay)
        #expect(h.dismissals == 0 && h.shown.map(\.kind) == [.leaveSoon])
        // La frase ya se ha ido y queda la cuenta atrás.
        h.holds = false
        await settle(model)
        await model.greet(.sameDay)
        await settle(model)
        #expect(h.dismissals == 0 && h.shown.map(\.kind) == [.leaveSoon])
        // Con la clase empezada ya se puede saludar.
        h.now = physics.start.addingTimeInterval(60)
        await model.greet(.sameDay)
        await settle(model)
        #expect(h.shown.last?.kind == .greeting)
    }

    @Test func unEnviadoEsperaAQueAcabeElQueHaya() async {
        let h = Harness()
        h.holds = true
        let model = h.model()
        await model.startAndWait()
        model.tryNotice()
        for _ in 0..<20 { await Task.yield() }
        model.noticeSending(.sent(mailID: "m"))
        for _ in 0..<20 { await Task.yield() }
        #expect(h.dismissals == 0 && h.shown.count == 1)
        h.holds = false
        await settle(model)
        try? await Task.sleep(for: .milliseconds(100))
        await settle(model)
        #expect(h.shown.last?.title == "Respuesta enviada")
    }

    @Test func cadaMinutoSeReintentaLimpiar() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        await model.tick()
        #expect(h.sweeps == 2)
    }

    @Test func conSoloElSaludoTambienSeEligePorDondeSale() {
        var s = AppSettings()
        s.notchNotices = false
        #expect(s.picksOutlet)
        s.greetsOnReturn = false
        #expect(!s.picksOutlet)
    }

    @Test func elDePruebaSaleEnSilencioUnaSolaVezYNoCuenta() async {
        let h = Harness()
        h.now = at(23)
        h.holds = true
        h.pressed = true
        let model = h.model()
        await model.startAndWait()
        model.tryNotice()
        model.tryNotice()
        #expect(model.isTryingNotice)
        for _ in 0..<20 { await Task.yield() }
        h.holds = false
        await settle(model)
        #expect(h.shown.count == 1 && !model.isTryingNotice)
        let notice = h.shown[0]
        #expect(notice.title == "Así te avisaré" && notice.detail == "Pulsa aquí y se abre \(AppName.text).")
        #expect(notice.side == "Prueba" && notice.kind == .greeting && notice.expires == at(23, 1))
        #expect(h.opened == 1)
        #expect(h.store.loadShownNotices().isEmpty)
    }
}
