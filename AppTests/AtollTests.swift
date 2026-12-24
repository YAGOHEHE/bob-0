import AppKit
import Network
import NimbusCore
import Testing

private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
private let geometry = NotchGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), topInset: 32, leftArea: 663.5, rightArea: 663.5)

private func notice(_ kind: Notice.Kind = .dueSoon, title: String = "Entrega a las 23:59", detail: String = "Problemas, de Cálculo.", side: String = "Hoy",
                    action: Notice.Action? = .openWindow, lasts: Double = 3600) -> Notice {
    Notice(id: "n:\(kind.rawValue)", kind: kind, face: kind == .leaveSoon ? .hurry : .look, title: title, detail: detail, side: side, action: action,
           expires: start.addingTimeInterval(lasts))
}

private func leave(_ lasts: Double = 480, action: Notice.Action? = nil) -> Notice {
    notice(.leaveSoon, title: "Sal en 8 minutos", detail: "Cálculo empieza a las 9:00.", action: action, lasts: lasts)
}

private func json(_ object: [String: Any]) -> String {
    String(decoding: (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data(), as: UTF8.self)
}

/// El reloj y lo que va pasando, en orden. Se usa también desde fuera del hilo principal.
private final class Log: @unchecked Sendable {
    private let lock = NSLock()
    private var time = start
    private var all: [(at: Double, what: String)] = []

    var now: Date {
        get { lock.withLock { time } }
        set { lock.withLock { time = newValue } }
    }
    func add(_ what: String) { lock.withLock { all.append((time.timeIntervalSince(start), what)) } }
    var events: [String] { lock.withLock { all.map(\.what) } }
    func time(of what: String) -> Double? { lock.withLock { all.first { $0.what == what }?.at } }
    func lastTime(of what: String) -> Double? { lock.withLock { all.last { $0.what == what }?.at } }
}

private final class FakeAtoll: AtollLinking, @unchecked Sendable {
    let log: Log
    private let lock = NSLock()
    var openError: AtollError?
    var presentError: AtollError?
    /// Mientras sea cierto, la llamada no vuelve.
    var holdsOpen = false
    var holdsPresent = false
    var holdsRemove = false
    var removeFails = false
    /// Permiso retirado allí: rechaza hasta que se vuelva a pedir.
    var revoked = false
    private var sent: [AtollActivity] = []
    var presented: [AtollActivity] { lock.withLock { sent } }

    init(log: Log) { self.log = log }

    private func hold(_ held: () -> Bool) async {
        while held() { try? await Task.sleep(nanoseconds: 1_000_000) }
    }

    func open(asking: Bool) async throws {
        log.add("open(\(asking))")
        await hold { holdsOpen }
        if let openError { throw openError }
        // Como Atoll: pedir permiso lo concede sin preguntar.
        if asking { revoked = false }
    }

    func present(_ a: AtollActivity) async throws {
        lock.withLock { sent.append(a) }
        log.add("present \(a.phrase ?? 0)")
        await hold { holdsPresent }
        if let presentError { throw presentError }
        if revoked { throw AtollError.notAllowed }
    }

    func update(_ a: AtollActivity) async throws { log.add("update") }

    @discardableResult func remove(_ id: String) async -> Bool {
        await hold { holdsRemove }
        log.add("remove \(id)")
        return !removeFails
    }

    func close() { log.add("close") }
}

@MainActor private final class Rig {
    let log = Log()
    let atoll: FakeAtoll
    var running = true
    var onNotch = true
    var fullScreen = false
    var locked = false
    var pointer = CGPoint.zero
    var asked = false
    /// Para las esperas largas, que son las de la cuenta atrás.
    var frozen = false
    var actions: [Notice.Action] = []
    var spoken: [String] = []
    private var cues: [(at: Double, run: () -> Void)] = []
    private(set) var presenter: AtollPresenter!

    init() {
        atoll = FakeAtoll(log: log)
        var env = NotchEnvironment()
        env.geometry = { geometry }
        env.isScreenLocked = { [unowned self] in locked }
        env.now = { [log] in log.now }
        env.reduceMotion = { false }
        env.pointer = { [unowned self] in pointer }
        env.sleep = { [weak self, log] seconds in
            // La cuenta atrás puede sobrevivir a la prueba.
            while seconds >= 1, self?.frozen == true, !Task.isCancelled { try? await Task.sleep(nanoseconds: 1_000_000) }
            if Task.isCancelled { return }
            log.now = log.now.addingTimeInterval(seconds)
            guard let self else { return await Task.yield() }
            let due = cues.filter { log.now.timeIntervalSince(start) >= $0.at - 0.001 }
            cues.removeAll { log.now.timeIntervalSince(start) >= $0.at - 0.001 }
            due.forEach { $0.run() }
            await Task.yield()
        }
        env.orderFront = { [log] _ in log.add("ear+") }
        env.orderOut = { [log] _ in log.add("ear-") }
        env.announce = { [unowned self] in spoken.append($0) }
        presenter = AtollPresenter(environment: env, atoll: AtollEnvironment(
            isRunning: { [unowned self] in running }, makeLink: { [atoll] in atoll },
            isOnNotch: { [unowned self] _ in onNotch }, isFullScreen: { [unowned self] _ in fullScreen },
            hasAsked: { [unowned self] in asked }, markAsked: { [unowned self] in asked = true }))
    }

    /// Cuando el reloj pase de `seconds`.
    func at(_ seconds: Double, _ run: @escaping () -> Void) { cues.append((seconds, run)) }

    func show(_ n: Notice) async -> NoticeOutcome? {
        await presenter.show(n) { [unowned self] in actions.append($0) }
    }

    /// Las llamadas, sin las aperturas ni los cierres.
    var story: [String] { log.events.filter { !$0.hasPrefix("open") && $0 != "close" } }
}

private func settle(_ done: () -> Bool) async {
    for _ in 0..<2000 where !done() { try? await Task.sleep(nanoseconds: 1_000_000) }
}

private let removed = "remove \(AtollActivity.noticeID)"

@MainActor struct AtollMeasureTests {
    @Test func losAnchosSonLosDeLasFotos() {
        func width(_ side: AtollActivity.Side) -> CGFloat { AtollLayout(geometry: geometry, side: side, now: start).width }
        #expect(geometry.notch.width == 185)
        #expect(abs(width(.countdown(start.addingTimeInterval(480))) - 288.2) < 0.5)
        #expect(abs(width(.text("Hoy")) - 281.7) < 0.5)
        #expect(abs(width(.text("23:59")) - 294.8) < 0.5)
        #expect(width(.countdown(start.addingTimeInterval(3600))) > width(.countdown(start.addingTimeInterval(3599))) + 10)
        // Lo mínimo es 20 más el relleno; lo máximo, el tope de Atoll.
        let narrowest: CGFloat = 257
        #expect(width(.text("")) == narrowest)
        let widest: CGFloat = 358.4
        #expect(abs(width(.text(String(repeating: "W", count: 40))) - widest) < 0.01)
    }

    @Test func laOrejaLlegaALaMuescaYLaZonaEsTodoElAviso() {
        for side in [AtollActivity.Side.text("Hoy"), .countdown(start.addingTimeInterval(480)), .text(String(repeating: "W", count: 40))] {
            let l = AtollLayout(geometry: geometry, side: side, now: start)
            #expect(abs(l.ear.minX - (geometry.midX - l.width / 2)) < 0.01)
            #expect(abs(l.ear.maxX - (geometry.midX - geometry.notch.width / 2)) < 0.01)
            #expect(l.ear.maxY == 982 && l.ear.height == 32)
            // La portada (20 pt a 8 del borde) queda debajo entera.
            #expect(l.ear.width >= 28)
            let right = AtollLayout.trailing(notch: 185, side: side, now: start)
            let alone: CGFloat = 249 + max(44, right)
            #expect(abs(l.hitArea.width - alone) < 0.01)
            #expect(abs(l.hitArea.midX - geometry.midX) < 0.01 && l.hitArea.maxY == 982 && l.hitArea.height == 64)
            #expect(l.hitArea.minX <= l.ear.minX - 6, "cabe la curvita")
        }
    }

    @Test func elDescriptorTieneEsaForma() {
        let icon = Data([1, 2, 3])
        var a = AtollActivity(id: "x", title: "T", detail: "D", icon: icon, side: .text("Hoy"), phrase: 5)
        let font = #""font":{"design":"rounded","isMonospacedDigit":true,"size":13,"weight":"semibold"}"#
        let white = #"{"alpha":1,"blue":1,"green":1,"red":1}"#
        let head = #"{"accentColor":\#(white),"allowsMusicCoexistence":true,"bundleIdentifier":"b","centerTextStyle":"inheritUser","id":"x","#
            + #""leadingIcon":{"cornerRadius":0,"data":"AQID","size":[26,20],"type":"image"},"metadata":{},"priority":"high","progress":0,"#
        let peek = #""sneakPeekConfig":{"duration":5,"enabled":true,"showOnUpdate":true,"style":"standard"},"subtitle":"D","title":"T","#
        let trailing = #""trailingContent":{"color":\#(white),\#(font),"text":"Hoy","type":"text"}}"#
        let written: String = head + peek + trailing
        #expect(json(a.descriptor(bundleID: "b")) == written)
        a.side = .countdown(Date(timeIntervalSinceReferenceDate: 1000))
        a.detail = nil
        a.phrase = nil
        let quiet = #""sneakPeekConfig":{"enabled":false,"showOnUpdate":false,"style":"standard"},"title":"T","#
        let counting = #""trailingContent":{"color":\#(white),\#(font),"targetDate":1000,"type":"countdownText"}}"#
        let second: String = head + quiet + counting
        #expect(json(a.descriptor(bundleID: "b")) == second)
    }

    @Test func cadaTipoDiceLoSuyo() {
        func text(_ n: Notice) -> AtollActivity { AtollText.activity(n, icon: Data(), notch: 185) }
        let soon = text(leave())
        #expect(soon.title == "Sal en 8 minutos" && soon.detail == "Cálculo empieza a las 9:00" && soon.side == .countdown(start.addingTimeInterval(480)))
        #expect(soon.id == AtollActivity.noticeID)
        for kind in [Notice.Kind.dueSoon, .course, .problem] {
            let a = text(notice(kind))
            #expect(a.title == "Entrega a las 23:59" && a.detail == "Problemas, de Cálculo" && a.side == .text("Hoy"))
        }
        #expect(text(notice(.greeting, side: "")).side == .text("Hola"))
        #expect(text(notice(.greeting, title: "Hola de nuevo, Alex", side: "")).side == .text("Hoy"))
        #expect(text(notice(.greeting, side: "Prueba")).side == .text("Prueba"))
        #expect(text(notice(detail: "")).detail == nil)
        #expect(text(notice(detail: "Ya veremos...")).detail == "Ya veremos...")
    }

    @Test func deUnCorreoNuncaSeMandaElAsunto() {
        let secret = "Resultado de tu analítica"
        for sender in ["García", String(repeating: "a", count: 90)] {
            var n = notice(.mail, title: sender, detail: secret, side: "Correo")
            n.id = "mail:123:456"
            let a = AtollText.activity(n, icon: Data(), notch: 185)
            let short = sender.count > 40 ? "\(sender.prefix(39))…" : sender
            #expect(a.title == "\(short) te ha escrito" && a.detail == nil && a.side == .text("Correo"))
            let wire = json(a.descriptor(bundleID: "b"))
            #expect(!wire.contains("analítica") && !wire.contains("subtitle") && !wire.contains("123"))
        }
    }

    @Test func laFraseDuraLoQueTardeEnLeerse() {
        #expect(AtollText.seconds("Corta", nil, width: 288) == 5)
        let some = AtollText.seconds("Entrega a las 23:59", "Ejercicios de límites, de Matemáticas", width: 288)
        #expect(some > 5 && some < 9)
        #expect(AtollText.seconds(String(repeating: "larga ", count: 40), nil, width: 288) == 9)
    }

    @Test func elRemitenteLargoSeCortaPorPalabraYConPuntos() {
        let n = notice(.mail, title: "Secretaría de la Facultad de Ciencias Económicas", side: "Correo")
        #expect(AtollText.activity(n, icon: Data(), notch: 185).title == "Secretaría de la Facultad de Ciencias… te ha escrito")
    }

    @Test(arguments: [
        ("Entrega a las 23:59", "Práctica 3: circuitos RLC en régimen permanente, de Fundamentos de Electrotecnia.", "Práctica 3", ", de Fundamentos"),
        ("Entrega a las 23:59", "Práctica 3: circuitos RLC en régimen permanente: no he podido comprobar si ya está.", "Práctica 3", ": no he podido comprobar si ya está"),
        ("Te cabe la lección 4", "Illustrated Field Botany: Leaves, Stems and Root Systems, unos 20 min.", "Illustrated", ", unos 20 min"),
        ("Sal en 8 minutos", "Seminario de Cerámica Tradicional y Restauración de Piezas empieza a las 15:00.", "Seminario", " empieza a las 15:00"),
    ])
    func siNoCabeEnNueveSegundosSeAcortaElNombreYSeVeElFinal(_ title: String, _ detail: String, _ head: String, _ tail: String) throws {
        let n = notice(title: title, detail: detail)
        let a = AtollText.activity(n, icon: Data(), notch: 185)
        let short = try #require(a.detail)
        #expect(short.hasPrefix(head) && short.contains("…") && short.contains(tail), "\(short)")
        // 0,1 + 1 s de pausa y 30 pt/s: el final se ve antes de que se quite.
        let width = AtollLayout(geometry: geometry, side: a.side, now: n.expires).width
        let line = ("\(a.title) • \(short)" as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width
        #expect(1.1 + (line - (width - 30)) / 30 <= a.phrase!)
    }

    @Test func laOrejaTieneRedondaLaEsquinaDeAbajo() {
        let path = AtollEarShape(width: 40).path(in: CGRect(x: 0, y: 0, width: 40, height: 32))
        #expect(!path.contains(CGPoint(x: 0.5, y: 31.5)))
        #expect(path.contains(CGPoint(x: 8, y: 31.5)) && path.contains(CGPoint(x: 0.5, y: 20)))
    }

    @Test func elIconoEsDe26Por20YCabeEnElCentro() throws {
        for face in [Notice.Face.look, .happy, .hurry, .down] {
            let image = try #require(NSBitmapImageRep(data: AtollEar.icon(face)))
            #expect(image.pixelsWide == 78 && image.pixelsHigh == 60)
            var painted: [Int] = []
            for x in 0..<78 { for y in 0..<60 where (image.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 { painted.append(x) } }
            #expect((painted.min() ?? 0) >= 9 && (painted.max() ?? 99) <= 68, "\(face): \(painted.min() ?? -1)–\(painted.max() ?? -1)")
        }
    }

    @Test func dondeEstaAtollYCuandoHayPantallaCompleta() {
        func window(_ pid: Int, layer: Int, _ r: CGRect) -> [String: Any] {
            [kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer, kCGWindowBounds as String: r.dictionaryRepresentation]
        }
        func on(_ w: [String: Any], _ g: NotchGeometry = geometry) -> Bool { AtollEnvironment.isOnNotch([w], pid: 7, geometry: g, primaryHeight: 982) }
        let notchWindow = window(7, layer: 27, CGRect(x: 436, y: 0, width: 640, height: 200))
        #expect(on(notchWindow))
        #expect(on(window(7, layer: 27, CGRect(x: 436, y: -4, width: 640, height: 222))), "medida el 23-12-2026")
        #expect(!on(window(8, layer: 27, CGRect(x: 436, y: 0, width: 640, height: 200))), "de otra app")
        #expect(!on(window(7, layer: 27, CGRect(x: 626, y: 0, width: 260, height: 40))), "estrecha")
        #expect(!on(window(7, layer: 27, CGRect(x: 100, y: 0, width: 640, height: 200))), "descentrada")
        #expect(!on(window(7, layer: 27, CGRect(x: 436, y: 300, width: 640, height: 200))), "abajo")

        let bar = window(1, layer: 24, CGRect(x: 0, y: 0, width: 1512, height: 32))
        func full(_ w: [[String: Any]], _ g: NotchGeometry = geometry) -> Bool { AtollEnvironment.isFullScreen(w, geometry: g, primaryHeight: 982) }
        #expect(!full([notchWindow, bar]))
        #expect(full([notchWindow]))
        #expect(full([window(1, layer: 24, CGRect(x: 1512, y: 0, width: 2560, height: 24))]), "la barra de otra pantalla")
        // Medido con una app a pantalla completa en un Mac con muesca: la tira negra cuenta como barra, sin iconos encima.
        let strip = window(1, layer: 24, CGRect(x: 0, y: 0, width: 1512, height: 37)), icon = window(9, layer: 25, CGRect(x: 1200, y: 0, width: 38, height: 37))
        let filled = window(5, layer: 0, CGRect(x: 0, y: 37, width: 1512, height: 945))
        #expect(full([notchWindow, strip, filled]))
        #expect(!full([notchWindow, strip, filled, icon]), "maximizada, con el Dock escondido")
        #expect(full([strip, filled, window(9, layer: 25, CGRect(x: -700, y: -400, width: 38, height: 24))]), "los iconos de otra pantalla")
        #expect(!full([notchWindow, strip, window(5, layer: 0, CGRect(x: 0, y: 37, width: 1512, height: 870))]), "sin llegar abajo")
        #expect(!full([strip, window(5, layer: 0, CGRect(x: 0, y: 37, width: 756, height: 945))]), "media pantalla")
        // Una pantalla a la derecha de la principal y más baja: el origen de CG es el de la principal.
        let second = NotchGeometry(screenFrame: CGRect(x: 1512, y: -200, width: 1512, height: 982), topInset: 32, leftArea: 663.5, rightArea: 663.5)
        #expect(!full([window(1, layer: 24, CGRect(x: 1512, y: 200, width: 1512, height: 32))], second))
        #expect(on(window(7, layer: 27, CGRect(x: 1948, y: 200, width: 640, height: 200)), second))
    }
}

@MainActor struct AtollPresenterTests {
    @Test func unAvisoSaleYSeRetiraEntero() async {
        let rig = Rig()
        #expect(await rig.show(notice()) == .expired)
        let phrase = rig.atoll.presented[0].phrase!
        #expect(rig.log.events == ["open(false)", "present \(phrase)", "ear+", "ear-", removed, "close"])
        #expect(rig.log.time(of: "ear-")! <= phrase - 0.35 + 0.001, "la oreja fuera antes que la frase")
        #expect(rig.log.time(of: "ear-")! > phrase - 0.5)
        #expect(rig.log.time(of: removed)! >= phrase - 0.001)
        #expect(rig.presenter.trouble == nil && rig.presenter.window == nil && rig.presenter.state == nil)
        #expect(rig.spoken == ["Entrega a las 23:59. Problemas, de Cálculo."])
    }

    @Test func sinMuescaSaleSinOreja() async {
        let rig = Rig()
        rig.onNotch = false
        #expect(await rig.show(notice()) == .expired)
        #expect(rig.story == ["present \(rig.atoll.presented[0].phrase!)", removed])
    }

    @Test func conUnRelojQuietoTambienAcaba() async {
        var env = NotchEnvironment()
        env.geometry = { geometry }
        env.isScreenLocked = { false }
        env.now = { start }
        env.sleep = { _ in await Task.yield() }
        env.pointer = { .zero }
        env.orderFront = { _ in }
        env.orderOut = { _ in }
        env.announce = { _ in }
        let atoll = FakeAtoll(log: Log())
        let presenter = AtollPresenter(environment: env, atoll: AtollEnvironment(isRunning: { true }, makeLink: { atoll }, isOnNotch: { _ in true }, isFullScreen: { _ in false }))
        #expect(await presenter.show(notice()) { _ in } == .expired)
        #expect(atoll.presented.count == 1)
    }

    @Test func pulsarHaceLoDelAvisoYCortaLaFraseDespuesDeLaOreja() async {
        let rig = Rig()
        let url = URL(string: "https://example.com")!
        rig.at(1) { rig.presenter.state?.onActivate(); rig.presenter.state?.onActivate() }
        #expect(await rig.show(notice(action: .openURL(url))) == .activated)
        #expect(rig.actions == [.openURL(url)])
        #expect(rig.story == ["present \(rig.atoll.presented[0].phrase!)", "ear+", "ear-", "present 0.05", removed])
        #expect(rig.log.time(of: "present 0.05")! < 2)
    }

    @Test func sinAccionAbreLaVentana() async {
        let rig = Rig()
        rig.at(1) { rig.presenter.state?.onActivate() }
        #expect(await rig.show(leave()) == .activated)
        #expect(rig.actions == [.openWindow])
        #expect(rig.story.last == removed, "con la ventana abierta no queda la cuenta atrás")
    }

    @Test func descartarRecogeLaOrejaCortaLaFraseYQuita() async {
        let rig = Rig()
        rig.at(1) { rig.presenter.dismiss() }
        #expect(await rig.show(leave()) == .dismissed)
        #expect(rig.story == ["present 5.0", "ear+", "ear-", "present 0.05", removed])
    }

    @Test func abrirLaVentanaTrasPulsarTampocoDejaLaCuentaAtras() async {
        let rig = Rig()
        rig.at(1) { rig.presenter.state?.onActivate() }
        let outcome = await rig.presenter.show(leave(action: .openURL(URL(string: "https://example.com")!))) { _ in rig.presenter.dismiss() }
        #expect(outcome == .activated && rig.story.last == removed)
    }

    @Test func descartarMientrasConectaNoSacaNada() async {
        let rig = Rig()
        rig.atoll.holdsOpen = true
        async let outcome = rig.show(notice())
        await settle { rig.log.events.contains("open(false)") }
        rig.presenter.dismiss()
        rig.atoll.holdsOpen = false
        #expect(await outcome == .dismissed)
        #expect(rig.log.events == ["open(false)", "close"])
    }

    @Test func descartarMientrasConectaYFallaTampocoSacaLaVentanaPropia() async {
        let rig = Rig()
        rig.atoll.holdsOpen = true
        rig.atoll.openError = .notRunning
        async let outcome = rig.show(notice())
        await settle { rig.log.events.contains("open(false)") }
        rig.presenter.dismiss()
        rig.atoll.holdsOpen = false
        #expect(await outcome == .dismissed)
    }

    @Test func descartarMientrasSePoneLoQuita() async {
        let rig = Rig()
        rig.atoll.holdsPresent = true
        async let outcome = rig.show(leave())
        await settle { !rig.atoll.presented.isEmpty }
        rig.presenter.dismiss()
        rig.atoll.holdsPresent = false
        #expect(await outcome == .dismissed)
        #expect(rig.story == ["present 5.0", "present 0.05", removed])
    }

    @Test func laCuentaAtrasSeQuedaYSeQuitaASuHoraAunqueElMacDuerma() async {
        let rig = Rig()
        rig.frozen = true
        #expect(await rig.show(leave()) == .expired)
        #expect(rig.story == ["present 5.0", "ear+", "ear-"])
        #expect(rig.log.events.last == "close", "sin conexión abierta mientras tanto")
        // El Mac duerme y despierta pasada la hora.
        rig.log.now = start.addingTimeInterval(4000)
        rig.frozen = false
        await settle { rig.story.last == removed }
        #expect(rig.story.filter { $0 == removed }.count == 1)
    }

    @Test func laCuentaAtrasSeQuitaAlAbrirLaVentana() async {
        let rig = Rig()
        rig.frozen = true
        _ = await rig.show(leave())
        rig.presenter.dismiss()
        await settle { rig.story.last == removed }
        #expect(rig.story.last == removed)
        let count = rig.log.events.count
        rig.presenter.dismiss()
        rig.presenter.leave()
        #expect(rig.log.events.count == count, "ya no queda nada")
    }

    @Test func otroAvisoSeLlevaLaCuentaAtrasYSuHoraYaNoBorraElNuevo() async {
        let rig = Rig()
        rig.frozen = true
        _ = await rig.show(leave())
        _ = await rig.show(leave(900))
        #expect(rig.story == ["present 5.0", "ear+", "ear-", removed, "present 5.0", "ear+", "ear-"])
        rig.log.now = start.addingTimeInterval(500)
        rig.frozen = false
        await settle { rig.story.filter { $0 == removed }.count == 2 }
        // Solo la retirada del segundo, a su hora.
        #expect(rig.story.filter { $0 == removed }.count == 2 && rig.log.now.timeIntervalSince(start) >= 900)
    }

    @Test func siLaHoraLlegaConLaFrasePuestaSeQuitaTodo() async {
        let rig = Rig()
        #expect(await rig.show(leave(2)) == .expired)
        #expect(rig.story == ["present 5.0", "ear+", "ear-", "present 0.05", removed])
    }

    @Test func bloquearLaPantallaLoRecoge() async {
        let rig = Rig()
        rig.at(1) { rig.locked = true }
        #expect(await rig.show(leave()) == .notShown)
        #expect(rig.story == ["present 5.0", "ear+", "ear-", "present 0.05", removed])
    }

    @Test func bloqueadaCaducadoOConOtroNoSeIntenta() async {
        let rig = Rig()
        rig.locked = true
        #expect(await rig.show(notice()) == .notShown)
        rig.locked = false
        #expect(await rig.show(notice(lasts: 0)) == .notShown)
        #expect(rig.log.events.isEmpty)
        rig.atoll.holdsOpen = true
        async let first = rig.show(notice())
        await settle { !rig.log.events.isEmpty }
        #expect(await rig.show(notice()) == .notShown)
        rig.atoll.holdsOpen = false
        #expect(await first == .expired)
    }

    @Test(arguments: [AtollError.notRunning, .notAllowed, .disabled, .refused(-32003), .lost])
    func siAtollNoPuedeSaleEnLaVentanaPropia(_ error: AtollError) async {
        for atOpen in [true, false] {
            let rig = Rig()
            if atOpen { rig.atoll.openError = error } else { rig.atoll.presentError = error }
            #expect(await rig.show(leave()) == nil)
            #expect(rig.presenter.trouble == error)
            #expect(!rig.log.events.contains("ear+"))
            if !atOpen {
                // Por si llegó a ponerse aunque contestara mal.
                await settle { rig.story.last == removed }
                #expect(rig.story.last == removed)
            }
            rig.atoll.openError = nil
            rig.atoll.presentError = nil
            #expect(await rig.show(notice()) == .expired && rig.presenter.trouble == nil)
        }
    }

    /// La mascota mira hacia la muesca solo si allí se está viendo algo.
    @Test func avisaDeQueSeEstaViendoSoloSiHaLlegadoAPonerse() async {
        let rig = Rig()
        var presented = 0
        rig.presenter.onPresented = { presented += 1 }
        _ = await rig.show(notice())
        #expect(presented == 1)
        rig.running = false
        _ = await rig.show(notice())
        #expect(presented == 1)
    }

    @Test func cerradoOAPantallaCompletaNiSeConecta() async {
        let rig = Rig()
        rig.running = false
        #expect(await rig.show(notice()) == nil && rig.presenter.trouble == .notRunning)
        rig.running = true
        rig.fullScreen = true
        #expect(await rig.show(notice()) == nil && rig.presenter.trouble == nil)
        #expect(rig.log.events.isEmpty)
    }

    @Test func alArrancarBarreYSiNoEstaNoHaceNada() async {
        let rig = Rig()
        await rig.presenter.sweep()
        #expect(rig.log.events == ["open(false)", removed, "close"])
        rig.running = false
        await rig.presenter.sweep()
        #expect(rig.log.events.count == 3)
    }

    @Test func unaRetiradaQueNoLlegaSeReintenta() async {
        for closed in [true, false] {
            let rig = Rig()
            rig.frozen = true
            _ = await rig.show(leave())
            // Cerrado, o abierto sin contestar.
            if closed { rig.running = false } else { rig.atoll.removeFails = true }
            rig.presenter.dismiss()
            await settle { closed || rig.story.last == removed }
            await rig.presenter.sweep()
            rig.running = true
            rig.atoll.removeFails = false
            let before = rig.story.filter { $0 == removed }.count
            await rig.presenter.sweep()
            #expect(rig.story.filter { $0 == removed }.count == before + 1)
            // Confirmada, ya no se insiste.
            await rig.presenter.sweep()
            #expect(rig.story.filter { $0 == removed }.count == before + 1)
        }
    }

    @Test func siElBarridoDelArranqueNoLlegaElSiguienteSi() async {
        let rig = Rig()
        rig.atoll.openError = .notRunning
        await rig.presenter.sweep()
        rig.atoll.openError = nil
        await rig.presenter.sweep()
        #expect(rig.story == [removed])
    }

    @Test func barrerNoSeLlevaUnaCuentaAtrasQueAunVale() async {
        let rig = Rig()
        rig.frozen = true
        _ = await rig.show(leave())
        await rig.presenter.sweep()
        #expect(!rig.story.contains(removed))
    }

    @Test func alAbrirseAtollSeLimpiaAunqueTardeEnEscucharYSeOlvidaElFallo() async {
        let rig = Rig()
        rig.running = false
        #expect(await rig.show(notice()) == nil)
        rig.running = true
        rig.atoll.openError = .notRunning
        rig.at(3) { rig.atoll.openError = nil }
        await rig.presenter.launched()
        #expect(rig.story == [removed] && rig.presenter.trouble == nil)
    }

    @Test func dosAvisosSeguidosDejanUnRespiroTrasElCorte() async {
        let rig = Rig()
        rig.at(1) { rig.presenter.dismiss() }
        _ = await rig.show(notice())
        let cut = rig.log.time(of: "present 0.05")!
        _ = await rig.show(leave())
        #expect(rig.log.lastTime(of: "present 5.0")! - cut >= 0.2 - 0.001)
    }

    @Test func siAtollSeCierraNadaMasSalirVaALaVentanaPropia() async {
        let rig = Rig()
        rig.at(0.5) { rig.running = false }
        #expect(await rig.show(leave()) == nil)
        #expect(rig.presenter.trouble == .notRunning && rig.presenter.window == nil)
        #expect(rig.log.time(of: "ear-")! < 1)
        #expect(!rig.story.contains("present 0.05"))
    }

    @Test func siAtollSeCierraAMediasLaOrejaSeVaAlMomento() async {
        let rig = Rig()
        rig.at(3) { rig.running = false }
        #expect(await rig.show(notice()) == .expired)
        #expect(rig.log.time(of: "ear-")! < 3.5)
    }

    @Test func elPermisoSePideUnaVezYRetiradoNoSeVuelveAPedir() async {
        let rig = Rig()
        rig.atoll.revoked = true
        // La primera vez sí.
        #expect(await rig.show(notice()) == .expired && rig.asked)
        #expect(rig.log.events.filter { $0 == "open(true)" }.count == 1)
        rig.atoll.revoked = true
        #expect(await rig.show(notice()) == nil && rig.presenter.trouble == .notAllowed)
        #expect(rig.atoll.revoked && rig.log.events.filter { $0 == "open(true)" }.count == 1)
        // El de prueba lo pide la persona.
        var test = notice(.greeting)
        test.id = AppModel.tryNoticeID
        #expect(await rig.show(test) == .expired && !rig.atoll.revoked)
    }

    @Test func conPermisoDeAntesTampocoSeRecuperaSolo() async {
        let rig = Rig()
        _ = await rig.show(notice())
        rig.atoll.revoked = true
        #expect(await rig.show(notice()) == nil && rig.atoll.revoked)
    }

    @Test func conAtollDesplegadoNiOrejaNiZona() async {
        let rig = Rig()
        rig.pointer = CGPoint(x: geometry.midX + 200, y: 982 - 100)
        #expect(await rig.show(notice()) == .expired)
        #expect(!rig.log.events.contains("ear+") && rig.atoll.presented.count == 1)
    }

    @Test func alSalirQuitaLaCuentaAtrasSinDejarElHiloPrincipal() async {
        let rig = Rig()
        rig.presenter.leave()
        #expect(rig.log.events.isEmpty)
        rig.frozen = true
        _ = await rig.show(leave())
        rig.presenter.leave()
        // Ya está hecho al volver: no ha habido ningún `await`.
        #expect(rig.story.last == removed)
    }

    @Test func alSalirConLaFrasePuestaLaCorta() async {
        let rig = Rig()
        var atReturn: [String] = []
        rig.at(1) { rig.presenter.leave(); atReturn = rig.story }
        #expect(await rig.show(leave()) == .dismissed)
        #expect(atReturn == ["present 5.0", "ear+", "ear-", "present 0.05", removed])
        #expect(rig.story == atReturn, "sin repetir nada después")
    }

    @Test func alSalirNoEsperaMasDeMedioSegundo() async {
        let rig = Rig()
        rig.frozen = true
        _ = await rig.show(leave())
        rig.atoll.holdsRemove = true
        let before = Date()
        rig.presenter.leave()
        let waited = Date().timeIntervalSince(before)
        #expect(waited >= 0.45 && waited < 1.5)
        rig.atoll.holdsRemove = false
    }
}

/// Un Atoll de mentira en 127.0.0.1, en un puerto libre.
private final class Server: @unchecked Sendable {
    typealias Reply = @Sendable (_ request: [String: Any], _ server: Server, _ connection: NWConnection) -> Void
    private let queue = DispatchQueue(label: "atoll.pruebas")
    private let listener: NWListener
    private let lock = NSLock()
    private var seen: [[String: Any]] = []
    private var connections: [NWConnection] = []
    var requests: [[String: Any]] { lock.withLock { seen } }
    var port: UInt16 { listener.port!.rawValue }

    init(webSocket: Bool = true, reply: @escaping Reply) async throws {
        let parameters = NWParameters.tcp
        if webSocket { parameters.defaultProtocolStack.applicationProtocols.insert(NWProtocolWebSocket.Options(), at: 0) }
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] c in
            guard let self else { return }
            lock.withLock { self.connections.append(c) }
            c.start(queue: queue)
            if webSocket { receive(c, reply) }
        }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready: listener.stateUpdateHandler = nil; done.resume()
                case .failed(let error): listener.stateUpdateHandler = nil; done.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    deinit { stop() }

    func stop() {
        listener.cancel()
        lock.withLock { self.connections }.forEach { $0.cancel() }
    }

    private func receive(_ c: NWConnection, _ reply: @escaping Reply) {
        c.receiveMessage { [weak self] data, _, _, error in
            guard let self, error == nil, let data, let request = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
            lock.withLock { self.seen.append(request) }
            reply(request, self, c)
            receive(c, reply)
        }
    }

    func send(_ text: String, on c: NWConnection) {
        let context = NWConnection.ContentContext(identifier: "t", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        c.send(content: Data(text.utf8), contentContext: context, isComplete: true, completion: .idempotent)
    }

    func ok(_ request: [String: Any], on c: NWConnection) {
        send(#"{"jsonrpc":"2.0","id":"\#(request["id"] as? String ?? "")","result":{"authorized":true,"success":true}}"#, on: c)
    }

    func refuse(_ request: [String: Any], _ code: Int, on c: NWConnection) {
        send(#"{"jsonrpc":"2.0","id":"\#(request["id"] as? String ?? "")","error":{"code":\#(code),"message":"no"}}"#, on: c)
    }
}

private func failure(_ work: () async throws -> Void) async -> AtollError? {
    do { try await work() } catch { return error as? AtollError }
    return nil
}

private let activity = AtollActivity(id: "x", title: "T", detail: nil, icon: Data([1]), side: .text("Hoy"), phrase: 5)

private func isAuthorization(_ r: [String: Any]) -> Bool { r["method"] as? String == "atoll.requestAuthorization" }

struct AtollLinkTests {
    private func link(_ server: Server, timeout: Double = 2) -> AtollLink { AtollLink(port: server.port, bundleID: "b", timeout: timeout) }

    @Test func pidePermisoYManda() async throws {
        let server = try await Server { r, s, c in s.ok(r, on: c) }
        let atoll = link(server)
        try await atoll.open(asking: true)
        try await atoll.present(activity)
        try await atoll.update(activity)
        await atoll.remove("x")
        atoll.close()
        #expect(await atoll.remove("x") == false, "cerrado, no hay confirmación")
        #expect(server.requests.map { $0["method"] as? String } == ["atoll.requestAuthorization", "atoll.presentLiveActivity", "atoll.updateLiveActivity", "atoll.dismissLiveActivity"])
        #expect(server.requests.allSatisfy { $0["jsonrpc"] as? String == "2.0" && $0["id"] is String && ($0["params"] as? [String: Any])?["bundleIdentifier"] as? String == "b" })
        #expect(Set(server.requests.compactMap { $0["id"] as? String }).count == 4)
        let params = server.requests[1]["params"] as? [String: Any]
        #expect(json(params?["descriptor"] as? [String: Any] ?? [:]) == json(activity.descriptor(bundleID: "b")))
        #expect((server.requests[3]["params"] as? [String: Any])?["activityID"] as? String == "x")
    }

    @Test func sinPreguntarNoPidePermiso() async throws {
        let server = try await Server { r, s, c in s.ok(r, on: c) }
        let atoll = link(server)
        try await atoll.open(asking: false)
        await atoll.remove("x")
        #expect(server.requests.count == 1)
        atoll.close()
    }

    @Test(arguments: [(-32001, AtollError.notAllowed), (-32002, .disabled), (-32003, .refused(-32003)), (-32004, .refused(-32004))])
    func cadaErrorEsElSuyo(_ code: Int, _ expected: AtollError) async throws {
        let server = try await Server { r, s, c in isAuthorization(r) ? s.ok(r, on: c) : s.refuse(r, code, on: c) }
        let atoll = link(server)
        try await atoll.open(asking: true)
        #expect(await failure { try await atoll.present(activity) } == expected)
        atoll.close()
    }

    @Test func sinPermisoConcedido() async throws {
        let server = try await Server { r, s, c in s.send(#"{"jsonrpc":"2.0","id":"\#(r["id"] as! String)","result":{"authorized":false}}"#, on: c) }
        let atoll = link(server)
        #expect(await failure { try await atoll.open(asking: true) } == .notAllowed)
        atoll.close()
    }

    @Test func lasNotificacionesSeIgnoran() async throws {
        let server = try await Server { r, s, c in
            s.send(#"{"jsonrpc":"2.0","method":"atoll.activityDidDismiss","params":{}}"#, on: c)
            s.send(#"{"jsonrpc":"2.0","id":"999","result":{}}"#, on: c)
            s.ok(r, on: c)
        }
        let atoll = link(server)
        try await atoll.open(asking: true)
        try await atoll.present(activity)
        atoll.close()
    }

    @Test func lasRespuestasPuedenLlegarDesordenadas() async throws {
        let first = Box()
        let server = try await Server { r, s, c in
            guard let held = first.value else { first.value = r; return }
            s.refuse(r, -32003, on: c)
            s.ok(held, on: c)
        }
        let atoll = link(server)
        try await atoll.open(asking: false)
        async let a = failure { try await atoll.present(activity) }
        await settle { first.value != nil }
        let b = await failure { try await atoll.update(activity) }
        #expect(await a == nil && b == .refused(-32003))
        atoll.close()
    }

    @Test func elSilencioSeCortaYLoQueLlegaTardeNoEstorba() async throws {
        let late = Box()
        let server = try await Server { r, s, c in
            guard let old = late.value else { late.value = r; return }
            s.ok(old, on: c)
            s.ok(r, on: c)
        }
        let atoll = link(server, timeout: 0.3)
        try await atoll.open(asking: false)
        let before = Date()
        #expect(await failure { try await atoll.present(activity) } == .lost)
        #expect(Date().timeIntervalSince(before) < 1.5)
        try await atoll.present(activity)
        atoll.close()
    }

    @Test(arguments: ["esto no es json", "[1,2]", #"{"id":"1","result":{"x":""# + String(repeating: "a", count: 1_100_000) + #""}}"#])
    func laBasuraYLoEnormeCierran(_ answer: String) async throws {
        let server = try await Server { _, s, c in s.send(answer, on: c) }
        let atoll = link(server)
        try await atoll.open(asking: false)
        let before = Date()
        #expect(await failure { try await atoll.present(activity) } == .lost)
        #expect(Date().timeIntervalSince(before) < 1.5, "sin esperar al tope")
        #expect(await failure { try await atoll.present(activity) } == .lost)
        #expect(await failure { try await atoll.open(asking: false) } == .lost)
    }

    @Test func siSeCortaNoEsperaAlTope() async throws {
        let server = try await Server { _, _, c in c.cancel() }
        let atoll = link(server, timeout: 30)
        try await atoll.open(asking: false)
        #expect(await failure { try await atoll.present(activity) } == .lost)
    }

    @Test func cerrarReanudaLoPendiente() async throws {
        let server = try await Server { _, _, _ in }
        let atoll = link(server, timeout: 30)
        try await atoll.open(asking: false)
        async let a = failure { try await atoll.present(activity) }
        await settle { server.requests.count == 1 }
        atoll.close()
        atoll.close()
        #expect(await a == .lost)
        await atoll.remove("x")
    }

    @Test func sinNadieEscuchandoNoEstaAbierto() async throws {
        let server = try await Server { _, _, _ in }
        let port = server.port
        server.stop()
        try await Task.sleep(nanoseconds: 100_000_000)
        let atoll = AtollLink(port: port, bundleID: "b")
        let before = Date()
        #expect(await failure { try await atoll.open(asking: true) } == .notRunning)
        #expect(Date().timeIntervalSince(before) < 1.5)
    }

    @Test func conectarTieneTope() async throws {
        // Acepta la conexión y no contesta al saludo de WebSocket.
        let server = try await Server(webSocket: false) { _, _, _ in }
        let atoll = link(server)
        let before = Date()
        #expect(await failure { try await atoll.open(asking: false) } == .notRunning)
        let waited = Date().timeIntervalSince(before)
        #expect(waited > 0.9 && waited < 1.8)
    }
}

private final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var held: [String: Any]?
    var value: [String: Any]? {
        get { lock.withLock { held } }
        set { lock.withLock { held = newValue } }
    }
}
