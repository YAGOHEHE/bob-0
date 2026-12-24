import AppKit
import NimbusCore
import NimbusGoogle
import SwiftUI
import Testing

// La mascota sin ventanas en la pantalla: pantallas, ventanas ajenas, ratón y reloj son inventados, y las posiciones, muy lejos.

private let main = MascotScreen(id: "principal", frame: CGRect(x: -30000, y: -30000, width: 1512, height: 982),
                                area: CGRect(x: -30000, y: -29930, width: 1512, height: 874))
/// A la izquierda y más alta.
private let left = MascotScreen(id: "izquierda", frame: CGRect(x: -31920, y: -30098, width: 1920, height: 1080),
                                area: CGRect(x: -31920, y: -30098, width: 1920, height: 1055))
private let area = main.area

private func window(_ number: Int, _ frame: CGRect, pid: pid_t = 900) -> FrontWindow { FrontWindow(number: number, pid: pid, frame: frame) }
/// Tapa el sitio de fábrica; su borde de arriba deja hueco.
private let covering = window(1, CGRect(x: area.maxX - 800, y: area.minY, width: 800, height: 500))

private func notice(_ id: String = "a", action: Notice.Action? = .openWindow, expires: Date = .distantFuture) -> Notice {
    Notice(id: id, kind: .leaveSoon, face: .look, title: "Sal en 8 minutos", detail: "Física, aula 12", action: action, expires: expires)
}

/// Todo lo de fuera, a mano.
@MainActor final class World {
    var screens = [main, left]
    var windows: [FrontWindow] = []
    var pointer = CGPoint.zero
    var memory = MascotMemory()
    var saved: [MascotMemory] = []
    var date = Date(timeIntervalSinceReferenceDate: 1000)
    var isLocked = false, reducesMotion = false, isAppActive = false
    var notch: CGPoint?
    var shown: [NSWindow] = []
    var isOrdered = false
    var announced: [String] = []
    var asked = 0
    private var next = 0
    private(set) var timers: [Int: (at: Date, work: @MainActor () -> Void)] = [:]
    private(set) var mouse: [Int: (NSEvent.EventTypeMask, @MainActor (NSEvent.EventType) -> Void)] = [:]
    private(set) var observers: [Int: @MainActor (MascotSignal) -> Void] = [:]

    var environment: MascotEnvironment {
        var e = MascotEnvironment()
        e.screens = { self.screens }
        e.windows = { self.asked += 1; return self.windows }
        e.window = { n in self.windows.first { $0.number == n } }
        e.ownPID = 1
        e.pointer = { self.pointer }
        e.isAppActive = { self.isAppActive }
        e.notch = { self.notch }
        e.load = { self.memory }
        e.save = { self.memory = $0; self.saved.append($0) }
        e.now = { self.date }
        e.after = { seconds, work in
            self.next += 1
            let id = self.next
            self.timers[id] = (self.date.addingTimeInterval(seconds), work)
            return { self.timers[id] = nil }
        }
        e.isScreenLocked = { self.isLocked }
        e.reduceMotion = { self.reducesMotion }
        e.watchMouse = { mask, handler in
            self.next += 1
            let id = self.next
            self.mouse[id] = (mask, handler)
            return { self.mouse[id] = nil }
        }
        e.observe = { handler in
            self.next += 1
            let id = self.next
            self.observers[id] = handler
            return { self.observers[id] = nil }
        }
        e.show = { self.shown.append($0); self.isOrdered = true }
        e.hide = { _ in self.isOrdered = false }
        e.announce = { self.announced.append($0) }
        return e
    }

    /// Pasa el tiempo disparando lo que toque, en orden.
    func advance(_ seconds: Double) {
        let end = date.addingTimeInterval(seconds)
        while let (id, timer) = timers.min(by: { ($0.value.at, $0.key) < ($1.value.at, $1.key) }), timer.at <= end {
            date = max(date, timer.at)
            timers[id] = nil
            timer.work()
        }
        date = end
    }
    func move(_ type: NSEvent.EventType) {
        for (mask, handler) in mouse.values where mask.contains(NSEvent.EventTypeMask(rawValue: 1 << type.rawValue)) { handler(type) }
    }
    func signal(_ s: MascotSignal) { for o in observers.values { o(s) } }
}

@MainActor private func make(_ world: World, front: MascotFront = .peek) -> MascotController {
    let c = MascotController(environment: world.environment)
    c.update(isOn: true, front: front, look: .color)
    return c
}

@MainActor private func content(_ c: MascotController) throws -> MascotContentView { try #require(c.panel?.contentView as? MascotContentView) }
/// El centro de la cabeza en la pantalla.
@MainActor private func center(_ c: MascotController) -> CGPoint { CGPoint(x: c.head.midX, y: c.head.midY) }

@MainActor private func drag(_ c: MascotController, _ world: World, to: CGPoint) throws {
    let view = try content(c)
    world.pointer = center(c)
    view.onDown()
    world.pointer = to
    view.onDrag()
    view.onUp()
}

/// Lo que dice, en marcha.
@MainActor private func speak(_ c: MascotController, _ n: Notice, onAction: @escaping (Notice.Action) -> Void = { _ in }) async -> Task<NoticeOutcome?, Never> {
    let task = Task { await c.say(n, onAction: onAction) }
    for _ in 0..<5 { await Task.yield() }
    return task
}

@MainActor @Suite struct MascotSpotTests {
    @Test func enColorVaEnMarronComoEnLosWidgets() {
        let p = PersonaPalette.mascot
        #expect(p.body == .init(0x1b1211) && p.light == .init(0x4a3830) && p.rim.a == 0)
        // Ni el párpado ni la sombra tiran a verde.
        for c in [p.lidTop, p.lidMiddle, p.lidBottom, p.shadow] { #expect(c.g <= c.r + 0.001) }
    }

    @Test func deFabricaAbajoALaDerechaConUnDocePorCientoTapado() throws {
        let head = try #require(MascotSpot.place(MascotMemory(), screens: [main, left])).head
        #expect(head.maxX == area.maxX - 28 && head.width == 118)
        #expect(abs((area.minY - head.minY) / head.height - 0.12) < 1e-9)
    }

    @Test func seRecuerdaPorPantallaEnTantoPorUnoYSinSalirse() throws {
        let head = CGRect(origin: CGPoint(x: left.area.minX + 300, y: left.area.minY + 400), size: MascotSpot.size)
        var memory = MascotMemory()
        memory.screen = left.id
        memory.spots[left.id] = MascotSpot.spot(head, in: left.area)
        let back = try #require(MascotSpot.place(memory, screens: [main, left]))
        #expect(back.screen == left && abs(back.head.minX - head.minX) < 0.001 && abs(back.head.minY - head.minY) < 0.001)
        // Sin esa pantalla, el sitio de fábrica en la principal.
        #expect(MascotSpot.place(memory, screens: [main])?.head == MascotSpot.factory(area))
        // El Dock pasa a un lado y el área encoge: sigue dentro.
        var narrow = left
        narrow.area = CGRect(x: left.area.minX + 80, y: left.area.minY, width: 200, height: 200)
        let inside = try #require(MascotSpot.place(memory, screens: [narrow])).head
        #expect(inside.minX >= narrow.area.minX && inside.maxX <= narrow.area.maxX && inside.maxY <= narrow.area.maxY)
    }

    @Test func aMenosDeCuarentaDelBordeSeHunde() {
        func spot(_ above: CGFloat) -> MascotMemory.Spot {
            MascotSpot.spot(CGRect(origin: CGPoint(x: area.minX + 100, y: area.minY + above), size: MascotSpot.size), in: area)
        }
        #expect(spot(39).sunk && !spot(40).sunk)
        #expect(MascotSpot.head(spot(10), in: area).minY == area.minY - MascotSpot.sunk)
    }

    @Test func lasCoordenadasDeCGWindowListSeDanLaVuelta() {
        // Una ventana en la pantalla de la izquierda, más alta que la principal: x negativa e y negativa.
        let list: [[String: Any]] = [
            info(7, CGRect(x: -1900, y: -98, width: 800, height: 600)),
            info(8, CGRect(x: 0, y: 0, width: 800, height: 600), layer: 25),
            info(9, CGRect(x: 0, y: 0, width: 800, height: 600), alpha: 0),
            info(10, CGRect(x: 0, y: 0, width: 200, height: 600)),
            info(11, CGRect(x: 0, y: 0, width: 800, height: 600), onScreen: false),
        ]
        let windows = MascotEnvironment.frontWindows(list, primaryHeight: 982)
        #expect(windows == [FrontWindow(number: 7, pid: 42, frame: CGRect(x: -1900, y: 480, width: 800, height: 600))])
    }

    private func info(_ number: Int, _ r: CGRect, layer: Int = 0, alpha: Double = 1, onScreen: Bool = true) -> [String: Any] {
        var info: [String: Any] = [kCGWindowNumber as String: number, kCGWindowOwnerPID as String: 42, kCGWindowLayer as String: layer,
                                   kCGWindowAlpha as String: alpha, kCGWindowBounds as String: r.dictionaryRepresentation]
        if onScreen { info[kCGWindowIsOnscreen as String] = true }
        return info
    }

    @Test func tapadaEsMasDeLaMitadPorUnaSola() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        #expect(!MascotSpot.isCovered(rect, by: [window(1, CGRect(x: 0, y: 0, width: 50, height: 100))]))
        #expect(MascotSpot.isCovered(rect, by: [window(1, CGRect(x: 0, y: 0, width: 51, height: 100))]))
        #expect(!MascotSpot.isCovered(rect, by: [window(1, CGRect(x: 0, y: 0, width: 40, height: 100)), window(2, CGRect(x: 60, y: 0, width: 40, height: 100))]))
    }

    @Test func seAsomaATresCuartosSinAcercarseALasEsquinas() throws {
        let frame = CGRect(x: area.minX + 100, y: area.minY, width: 800, height: 500)
        let head = try #require(MascotSpot.peek(frame, ratio: 0.75, area: area))
        #expect(head.midX == frame.minX + 600)
        // Se ve 0,60 del ancho.
        #expect(abs(head.maxY - frame.maxY - 118 * 0.6) < 1e-9)
        #expect(MascotSpot.peek(frame, ratio: 1, area: area)?.maxX == frame.maxX - 40)
        #expect(MascotSpot.peek(frame, ratio: 0, area: area)?.minX == frame.minX + 40)
        // Sin sitio encima, o estrecha, no se asoma.
        let high = CGRect(x: frame.minX, y: area.minY, width: 800, height: area.height - 70)
        #expect(MascotSpot.peek(high, ratio: 0.75, area: area) == nil)
        #expect(MascotSpot.peek(CGRect(x: frame.minX, y: area.minY, width: 197, height: 400), ratio: 0.5, area: area) == nil)
    }

    @Test func lasVentanasPropiasNoSirvenParaAsomarsePeroTapan() {
        let other = window(2, covering.frame)
        #expect(MascotSpot.peekTarget([covering], on: main, ownPID: 1, ratio: 0.75) == covering)
        #expect(MascotSpot.peekTarget([window(3, covering.frame, pid: 1)], on: main, ownPID: 1, ratio: 0.75) == nil)
        // Ajustes justo donde se asomaría.
        let settings = window(3, CGRect(x: covering.frame.minX, y: covering.frame.maxY - 100, width: 800, height: 300), pid: 1)
        #expect(MascotSpot.peekTarget([settings, other], on: main, ownPID: 1, ratio: 0.75) == nil)
        // Lo de la otra pantalla no cuenta.
        let away = window(4, CGRect(x: left.area.minX, y: left.area.minY, width: 600, height: 400))
        #expect(MascotSpot.peekTarget([away, other], on: main, ownPID: 1, ratio: 0.75) == other)
    }

    @Test func elPanelNoSeSaleYElGloboVaHaciaDentro() throws {
        let desk = try #require(MascotSpot.layout(head: MascotSpot.factory(area), clip: area, bubble: CGSize(width: 300, height: 62)))
        #expect(area.contains(desk.panel) && desk.panel.minY == area.minY)
        let bubble = try #require(desk.bubble)
        #expect(bubble.maxX <= desk.panel.width && desk.panel.minX + bubble.maxX <= area.maxX - 8)
        // Desde arriba a la izquierda: la cabeza queda cortada por abajo.
        #expect(desk.head.maxY > desk.panel.height)
        // Arriba del todo, el globo va debajo.
        let top = MascotSpot.fit(CGPoint(x: area.minX, y: area.maxY), in: area)
        let below = try #require(MascotSpot.layout(head: top, clip: area, bubble: CGSize(width: 200, height: 60)))
        #expect(below.panel.minY + below.bubble!.maxY < top.minY)
    }

    /// Suelta en medio del escritorio, la sombra se apaga antes de llegar al borde del panel.
    @MainActor @Test(arguments: [ColorScheme.light, .dark]) func laSombraCabeEntera(scheme: ColorScheme) throws {
        let layout = try #require(MascotSpot.layout(head: MascotSpot.fit(CGPoint(x: area.midX, y: area.midY), in: area), clip: area))
        let persona = Persona()
        persona.move(to: .peek(layout.head), animated: false)
        let size = layout.panel.size
        let renderer = ImageRenderer(content: MascotHead(persona: persona, model: MascotViewModel())
            .frame(width: size.width, height: size.height).environment(\.isRendering, true).environment(\.colorScheme, scheme))
        let rep = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        func alpha(_ x: Int, _ y: Int) -> CGFloat { rep.colorAt(x: x, y: y)?.alphaComponent ?? 1 }
        let w = rep.pixelsWide, h = rep.pixelsHigh
        #expect(alpha(w / 2, h / 2) == 1)
        let edge = (0..<w).flatMap { [alpha($0, 0), alpha($0, h - 1)] } + (0..<h).flatMap { [alpha(0, $0), alpha(w - 1, $0)] }
        #expect(edge.max()! <= 1.01 / 255, "\(edge.max()! * 255)")
    }

    @Test func losClicsSoloCuentanEnLaElipse() {
        let head = CGRect(x: 0, y: 0, width: 118, height: 111)
        #expect(MascotSpot.isOnHead(CGPoint(x: 59, y: 55), head) && MascotSpot.isOnHead(CGPoint(x: 2, y: 55), head))
        #expect(!MascotSpot.isOnHead(CGPoint(x: 8, y: 8), head) && !MascotSpot.isOnHead(CGPoint(x: 110, y: 105), head))
    }
}

@MainActor @Suite(.serialized, .timeLimit(.minutes(1))) struct MascotTests {
    @Test func saleAbajoEnElEscritorioSinTomarElTeclado() throws {
        let world = World()
        let c = make(world)
        let panel = try #require(c.panel)
        #expect(c.standing == .desk(covered: false) && c.isInSight && world.isOrdered)
        #expect(panel.level.rawValue == Int(CGWindowLevelForKey(.desktopIconWindow)) + 3)
        #expect(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .stationary, .ignoresCycle]) && !panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(!panel.canBecomeKey && !panel.canBecomeMain && panel.styleMask.contains(.nonactivatingPanel) && !panel.hidesOnDeactivate)
        #expect(panel.frame.minY == area.minY && area.contains(panel.frame))
        c.stop()
    }

    @Test func apagarlaNoDejaNada() async throws {
        let world = World()
        let c = make(world)
        c.mood = .asleep
        world.pointer = center(c)
        world.move(.mouseMoved)
        let task = await speak(c, notice())
        weak var panel = c.panel
        #expect(!world.timers.isEmpty && world.mouse.count == 2 && world.observers.count == 1)
        c.update(isOn: false, front: .peek, look: .color)
        #expect(await task.value == .dismissed)
        #expect(world.timers.isEmpty && world.mouse.isEmpty && world.observers.isEmpty && !world.isOrdered && c.panel == nil)
        #expect(c.runningTimers == 0 && c.runningMonitors == 0 && !c.persona.isOnScreen)
        #expect(panel?.contentView == nil)
        // Y se puede volver a encender.
        c.update(isOn: true, front: .peek, look: .light)
        #expect(c.isInSight && world.mouse.count == 2 && c.panel?.appearance?.name == .aqua)
        c.stop()
        #expect(world.timers.isEmpty && world.mouse.isEmpty)
    }

    @Test func conLaVentanaDeLaAppOLaPantallaBloqueadaSeQuita() {
        let world = World()
        let c = make(world)
        c.isAppOnScreen = true
        #expect(c.standing == .gone && !world.isOrdered && !c.isInSight && world.mouse.count == 1)
        c.isAppOnScreen = false
        #expect(c.isInSight && world.isOrdered)
        world.isLocked = true
        world.signal(.changed)
        let asked = world.asked
        world.advance(5)
        #expect(c.standing == .gone && !c.persona.isOnScreen && world.asked == asked, "bloqueada ni mira las ventanas")
        world.isLocked = false
        world.signal(.changed)
        #expect(c.isInSight)
        world.signal(.screensOff)
        #expect(c.standing == .gone)
        world.signal(.screensOn)
        #expect(c.isInSight)
        c.stop()
    }

    @Test func tapadaSeAsomaCuandoLaVentanaLlevaMedioSegundoQuieta() throws {
        let world = World()
        let c = make(world)
        world.windows = [covering]
        world.move(.leftMouseUp)
        #expect(c.standing == .settling(covering) && !world.isOrdered && !c.isInSight)
        world.advance(0.4)
        #expect(!world.isOrdered)
        world.advance(0.2)
        #expect(c.standing == .peek(covering) && world.isOrdered && c.isInSight)
        let panel = try #require(c.panel)
        #expect(panel.level == .floating && panel.frame.minY == covering.frame.maxY)
        #expect(panel.frame.maxY <= area.maxY && panel.collectionBehavior.contains(.transient))
        // Al destaparse su sitio, vuelve.
        world.windows = [window(1, covering.frame.offsetBy(dx: -600, dy: 0))]
        world.move(.leftMouseUp)
        #expect(c.standing == .desk(covered: false) && panel.frame.minY == area.minY && panel.collectionBehavior.contains(.stationary))
        c.stop()
    }

    @Test func siSuVentanaSeMueveNoSeQuedaNiUnInstanteEnElAire() throws {
        let world = World()
        let c = make(world)
        world.windows = [covering]
        world.advance(2)
        #expect(c.standing == .peek(covering))
        // Sin ratón de por medio (un atajo de teclado): lo ve la vigía de esa ventana.
        var moved = covering
        moved.frame.size.height -= 30
        world.windows = [moved]
        world.advance(0.21)
        #expect(c.standing == .settling(moved) && !world.isOrdered)
        // Mientras se arrastra no sale.
        for i in 1...5 {
            moved.frame.origin.x -= 2
            world.windows = [moved]
            world.advance(0.3)
            world.move(.leftMouseDragged)
            #expect(!world.isOrdered, "paso \(i)")
        }
        world.advance(0.7)
        #expect(c.standing == .peek(moved) && c.panel?.frame.minY == moved.frame.maxY)
        // Cerrada.
        world.windows = []
        world.advance(0.21)
        #expect(c.standing == .desk(covered: false))
        c.stop()
    }

    @Test func siPasaOtraDelanteSeAgachaYSaleEnLaNueva() {
        let world = World()
        let c = make(world)
        world.windows = [covering]
        world.advance(2)
        let other = window(2, CGRect(x: area.maxX - 900, y: area.minY, width: 700, height: 300))
        world.windows = [other, covering]
        world.signal(.changed)
        // El borde sigue ahí: se agacha en 0,12 s.
        #expect(world.isOrdered && c.standing == .gone)
        world.advance(0.13)
        #expect(!world.isOrdered && c.standing == .settling(other))
        world.advance(0.7)
        #expect(c.standing == .peek(other))
        c.stop()
    }

    @Test func sinSitioEncimaSeQuedaDetrasYParada() {
        let world = World()
        world.windows = [window(1, CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height))]
        let c = make(world)
        #expect(c.standing == .desk(covered: true) && !c.isInSight && !c.persona.isOnScreen && world.mouse.count == 1)
        #expect(c.panel?.level.rawValue == Int(CGWindowLevelForKey(.desktopIconWindow)) + 3)
        world.windows = []
        world.advance(1)
        #expect(c.isInSight && world.mouse.count == 2)
        c.stop()
    }

    @Test func encimaYDetrasSeQuedanEnSuSitio() {
        let world = World()
        world.windows = [covering]
        let above = make(world, front: .above)
        #expect(above.standing == .above && above.panel?.level == .floating && above.panel?.frame.minY == area.minY)
        // Aunque delante de la lista haya una ventana de la otra pantalla.
        world.windows = [window(2, CGRect(x: left.area.minX, y: left.area.minY, width: 600, height: 400)), window(1, main.frame)]
        world.advance(1)
        #expect(above.standing == .gone, "a pantalla completa, nunca")
        above.stop()
        world.windows = [covering]
        let behind = make(world, front: .behind)
        #expect(behind.standing == .desk(covered: true) && !behind.isInSight)
        behind.update(isOn: true, front: .above, look: .color)
        #expect(behind.standing == .above && behind.isInSight)
        behind.stop()
    }

    @Test func arrastrarNoEsPulsarYElSitioSeRecuerda() throws {
        let world = World()
        let c = make(world)
        var opened = 0
        c.onOpen = { opened += 1 }
        let view = try content(c)
        world.pointer = center(c)
        view.onDown()
        world.pointer.x += 3
        view.onDrag()
        view.onUp()
        #expect(opened == 1 && world.saved.isEmpty)
        // A la otra pantalla, en alto.
        try drag(c, world, to: CGPoint(x: left.area.minX + 500, y: left.area.minY + 600))
        #expect(opened == 1 && world.memory.screen == left.id && world.memory.spots[left.id]?.sunk == false)
        let panel = try #require(c.panel)
        #expect(left.area.contains(panel.frame))
        // Fuera de todo: no se sale.
        try drag(c, world, to: CGPoint(x: -99999, y: 99999))
        #expect(left.area.contains(c.head))
        // Cerca del borde de abajo se hunde.
        try drag(c, world, to: CGPoint(x: left.area.minX + 500, y: left.area.minY + 60))
        #expect(world.memory.spots[left.id]?.sunk == true && abs(c.head.minY - (left.area.minY - MascotSpot.sunk)) < 0.001)
        // Se quita esa pantalla y se vuelve a poner.
        world.screens = [main]
        world.signal(.changed)
        #expect(area.contains(panel.frame) && c.head == MascotSpot.factory(area))
        world.screens = [main, left]
        world.signal(.changed)
        #expect(left.area.contains(panel.frame))
        c.stop()
    }

    @Test func asomadaSoloSeMueveALoAncho() throws {
        let world = World()
        let c = make(world)
        world.windows = [covering]
        world.advance(2)
        let before = c.head
        try drag(c, world, to: CGPoint(x: covering.frame.minX + 200, y: area.maxY))
        #expect(c.head.minY == before.minY && abs(c.head.midX - covering.frame.minX - 200) < 1)
        #expect(abs(world.memory.ratio - 0.25) < 0.01 && world.memory.spots.isEmpty && c.standing == .peek(covering))
        try drag(c, world, to: CGPoint(x: covering.frame.maxX + 500, y: area.minY))
        #expect(c.head.maxX == covering.frame.maxX - 40)
        c.stop()
    }

    @Test func asomadaNoMiraHaciaAbajo() throws {
        let world = World()
        let c = make(world)
        world.windows = [covering]
        world.advance(2)
        #expect(c.standing == .peek(covering))
        world.pointer = CGPoint(x: c.head.midX, y: c.head.minY - 150)
        world.advance(0.1)
        world.move(.mouseMoved)
        let below = try #require(c.persona.motion.pointerPoint)
        world.pointer = CGPoint(x: c.head.midX, y: c.head.midY)
        world.advance(0.1)
        world.move(.mouseMoved)
        #expect(c.persona.motion.pointerPoint == below)
        world.pointer.y += 100
        world.advance(0.1)
        world.move(.mouseMoved)
        #expect(try #require(c.persona.motion.pointerPoint).y < below.y)
        c.stop()
    }

    @Test func alrededorDeLaCabezaLosClicsPasan() throws {
        let world = World()
        let c = make(world)
        let panel = try #require(c.panel), view = try content(c)
        world.pointer = CGPoint(x: panel.frame.minX + 3, y: panel.frame.maxY - 3)
        world.move(.mouseMoved)
        #expect(panel.ignoresMouseEvents)
        world.advance(0.1)
        world.pointer = center(c)
        world.move(.mouseMoved)
        #expect(!panel.ignoresMouseEvents)
        #expect(view.hitTest(CGPoint(x: view.headRect.midX, y: view.headRect.midY)) === view)
        #expect(view.hitTest(CGPoint(x: 2, y: view.bounds.height - 2)) == nil)
        c.stop()
    }

    @Test func dormidaSeDespiertaDiezSegundosConElPuntero() async throws {
        let world = World()
        let c = make(world)
        c.mood = .asleep
        #expect(c.persona.isAsleep)
        world.pointer = center(c)
        world.move(.mouseMoved)
        for _ in 0..<5 { await Task.yield() }
        #expect(!c.persona.isAsleep)
        world.pointer = .zero
        world.advance(9)
        #expect(!c.persona.isAsleep)
        world.advance(2)
        #expect(c.persona.isAsleep)
        // Despertar y volver a dormir de seguido: se queda dormida.
        c.mood = .awake
        c.mood = .asleep
        for _ in 0..<5 { await Task.yield() }
        #expect(c.persona.isAsleep)
        c.stop()
    }

    @Test func hablaCincoSegundosYAnuncia() async throws {
        let world = World()
        let c = make(world)
        let task = await speak(c, notice())
        #expect(world.announced == ["Sal en 8 minutos. Física, aula 12."])
        let view = try content(c), panel = try #require(c.panel)
        #expect(view.bubbleRect != nil && area.contains(panel.frame) && panel.level == .floating)
        // Dos seguidos: el segundo no se da por visto.
        #expect(await c.say(notice("b"), onAction: { _ in }) == .notShown)
        world.advance(4.9)
        #expect(view.bubbleRect != nil)
        world.advance(0.3)
        #expect(await task.value == .expired)
        #expect(view.bubbleRect == nil && panel.level.rawValue == Int(CGWindowLevelForKey(.desktopIconWindow)) + 3)
        // Y luego puede otro.
        let next = await speak(c, notice("c"))
        c.dismiss()
        c.dismiss()
        #expect(await next.value == .dismissed)
        c.stop()
    }

    @Test func conElPunteroEncimaEsperaHastaDoce() async {
        let world = World()
        let c = make(world)
        let task = await speak(c, notice())
        world.pointer = center(c)
        world.advance(11.8)
        #expect(c.runningTimers > 1)
        world.advance(0.4)
        #expect(await task.value == .expired)
        c.stop()
    }

    @Test func pulsarElGloboOLaCabezaHaceLoDelAviso() async throws {
        let world = World()
        let c = make(world)
        var actions: [Notice.Action] = [], opened = 0
        c.onOpen = { opened += 1 }
        for onBubble in [true, false] {
            let task = await speak(c, notice(), onAction: { actions.append($0) })
            let view = try content(c), panel = try #require(c.panel)
            let bubble = try #require(view.bubbleRect)
            world.pointer = onBubble ? CGPoint(x: panel.frame.minX + bubble.midX, y: panel.frame.minY + bubble.midY) : center(c)
            view.onDown()
            view.onUp()
            #expect(await task.value == .activated)
        }
        #expect(actions == [.openWindow, .openWindow] && opened == 0)
        // «Sal en N minutos» llega sin acción: se abre la ventana igual, como en Atoll.
        let task = await speak(c, notice(action: nil), onAction: { actions.append($0) })
        world.pointer = center(c)
        try content(c).onDown()
        try content(c).onUp()
        #expect(await task.value == .activated && actions.count == 3 && actions.last == .openWindow)
        c.stop()
    }

    @Test func miraALaMuescaAunqueNoEsteEnLaPrincipal() {
        let world = World()
        // La principal es la de la izquierda del portátil, que es el de la muesca.
        world.notch = CGPoint(x: main.area.maxX + 2000, y: main.frame.maxY)
        let c = make(world)
        c.glance(for: 5)
        #expect(c.persona.motion.gazeTarget.x > 0)
        c.stop()
    }

    @Test func conLaAppDelanteSeEnteraDelPunteroEnUnaDecima() throws {
        let world = World()
        let c = make(world)
        let panel = try #require(c.panel)
        world.pointer = CGPoint(x: panel.frame.minX - 200, y: panel.frame.minY)
        world.advance(1)
        // Con otra app delante, solo la mirada de cada segundo.
        #expect(c.runningTimers == 1)
        world.isAppActive = true
        world.signal(.changed)
        #expect(c.runningTimers == 2)
        // Sin un solo aviso del ratón.
        world.pointer = center(c)
        world.advance(0.1)
        #expect(!panel.ignoresMouseEvents)
        world.pointer = .zero
        world.advance(0.1)
        #expect(panel.ignoresMouseEvents)
        // Escondida no se repasa, aunque la app siga delante.
        c.isAppOnScreen = true
        #expect(c.runningTimers == 1)
        c.isAppOnScreen = false
        #expect(c.runningTimers == 2)
        // Vuelve debajo de un puntero que no se ha movido: acepta el clic sin esperar.
        world.pointer = center(c)
        world.advance(0.1)
        c.isAppOnScreen = true
        #expect(panel.ignoresMouseEvents)
        c.isAppOnScreen = false
        #expect(!panel.ignoresMouseEvents)
        world.isAppActive = false
        world.signal(.changed)
        #expect(c.runningTimers == 1)
        world.isAppActive = true
        world.signal(.changed)
        c.stop()
        #expect(world.timers.isEmpty)
    }

    @Test func siNoEstaALaVistaQueLoDigaOtro() async {
        let world = World()
        world.windows = [window(1, CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height))]
        let c = make(world)
        #expect(await c.say(notice(), onAction: { _ in }) == nil)
        world.windows = []
        world.advance(1)
        #expect(await c.say(notice(expires: world.date), onAction: { _ in }) == .notShown)
        c.isAppOnScreen = true
        #expect(await c.say(notice(), onAction: { _ in }) == nil)
        c.stop()
        #expect(await c.say(notice(), onAction: { _ in }) == nil && world.announced.isEmpty)
    }

    @Test func loQueCortaElAviso() async {
        // Cada cosa reanuda la espera una sola vez (si no, la prueba se cae). Nil: que lo recoja la ventana propia.
        let whole = window(1, CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height))
        let cuts: [(after: Double, NoticeOutcome?, (MascotController, World) -> Void)] = [
            (0.3, .notShown, { $1.isLocked = true; $1.advance(0.2) }),
            (4, .notShown, { $1.isLocked = true; $1.advance(0.2) }),
            (0.3, .dismissed, { c, _ in c.isAppOnScreen = true }),
            (0.3, .dismissed, { c, _ in c.dismiss(); c.stop() }),
            (0.3, nil, { $1.windows = [whole]; $1.signal(.changed) }),
            (3, .expired, { $1.windows = [whole]; $1.signal(.changed) }),
            (0.3, nil, { $1.screens = []; $1.signal(.changed) }),
            (3, .expired, { $1.screens = []; $1.signal(.changed) }),
        ]
        for (i, (after, outcome, cut)) in cuts.enumerated() {
            let world = World()
            let c = make(world)
            let task = await speak(c, notice())
            world.advance(after)
            cut(c, world)
            #expect(await task.value == outcome, "corte \(i)")
            world.advance(20)
            c.stop()
        }
        let world = World()
        let c = make(world)
        let task = await speak(c, notice())
        task.cancel()
        #expect(await task.value == .dismissed)
        c.stop()
    }

    @Test func asomadaHablaYSeCallaSiSuVentanaSeMueve() async throws {
        for (after, outcome) in [(0.3, nil), (3, NoticeOutcome.expired)] {
            let world = World()
            let c = make(world)
            world.windows = [covering]
            world.advance(2)
            let task = await speak(c, notice())
            let view = try content(c)
            #expect(c.panel?.frame.minY == covering.frame.maxY && view.bubbleRect != nil)
            world.advance(after)
            world.windows = []
            world.move(.leftMouseUp)
            #expect(await task.value == outcome)
            #expect(c.standing == .desk(covered: false))
            c.stop()
        }
    }

    @Test func alDespertarLaRayaSeFundeYNoVuelve() {
        var m = PersonaMotion(now: 0, random: { 0.5 })
        m.move(to: .peek(CGRect(x: 20, y: 20, width: 118, height: 111)), animated: false)
        m.sleep(over: 0.9)
        m.advance(to: 2)
        #expect(PersonaFrame(m).eyes[0].shut == 1)
        m.wake()
        var shut = [PersonaFrame(m).eyes[0].shut]
        for i in 1...120 {
            m.advance(to: 2 + Double(i) / 60)
            shut.append(PersonaFrame(m).eyes[0].shut)
        }
        // La raya solo se ve por encima de 0,8: baja poco a poco y, ida, no asoma con el rebote a 0,86.
        #expect(shut[0] == 1 && shut[6] > 0.9)
        let gone = shut.firstIndex { $0 <= 0.8 } ?? 0
        #expect(gone > 6 && shut[gone...].allSatisfy { $0 <= 0.8 })
        #expect(zip(shut, shut.dropFirst()).allSatisfy { $1 <= $0 })
    }

    @Test func conReducirMovimientoNoSeDesliza() async throws {
        for reduces in [false, true] {
            let world = World()
            world.reducesMotion = reduces
            let c = make(world)
            let view = try content(c)
            #expect((view.head.layer?.animation(forKey: "slide") == nil) == reduces)
            world.windows = [covering]
            world.advance(2)
            #expect((view.head.layer?.animation(forKey: "slide") == nil) == reduces, "al asomarse")
            c.stop()
        }
    }
}

private struct ConnectedAuth: AuthControlling {
    var hasClientFile: Bool { true }
    func importClientFile(_ url: URL) throws {}
    func state() async throws -> GoogleAuth.State { .connected }
    func connect() async throws -> Set<GoogleScope> { Set(GoogleScope.allCases) }
    func disconnect() async throws -> Bool { true }
}

private struct ClassSoon: GoogleReading {
    let start: Date
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot {
        let ok = SourceStatus(state: .ok, lastSuccess: now)
        return Snapshot(generatedAt: now, events: [DayEvent(id: "f", title: "Física", start: start, end: start.addingTimeInterval(3600))],
                        statuses: [.calendar: ok, .classroom: ok, .gmail: ok])
    }
}

/// La mascota conectada a la app.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1))) struct MascotLinkTests {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return c
    }()
    private func at(_ h: Int, _ m: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: 12, hour: h, minute: m))! }

    private func snapshot(_ state: SourceStatus.State = .ok) -> Snapshot {
        let status = SourceStatus(state: state, lastSuccess: at(12))
        return Snapshot(generatedAt: at(12), statuses: [.calendar: status, .classroom: status, .gmail: status])
    }

    private func model(_ world: World, connection: AppModel.Connection = .connected, settings: AppSettings = AppSettings()) -> AppModel {
        var env = AppEnvironment.inert
        env.now = { world.date }
        env.calendar = { calendar }
        return AppModel(testing: connection == .notConnected ? nil : snapshot(), plan: DayPlan(day: at(0), headline: "", detail: ""), settings: settings,
                        connection: connection, connectionError: nil, hasClientFile: true, isRefreshing: false, environment: env)
    }

    private func settle() async { for _ in 0..<10 { await Task.yield() } }

    @Test func elAnimo() {
        func mood(_ pose: DotsPose?, _ connection: AppModel.Connection = .connected, unread: Bool = false, silenced: Bool = false) -> MascotMood {
            .current(plan: pose.map { DayPlan(day: at(0), headline: "", detail: "", pose: $0) }, snapshot: snapshot(unread ? .offline : .ok),
                     connection: connection, isSilenced: silenced)
        }
        #expect(mood(.calm) == .happy)
        #expect(mood(.needsYou) == .awake && mood(nil) == .awake && mood(.calm, unread: true) == .awake && mood(.calm, .connecting) == .happy)
        #expect(mood(.calm, silenced: true) == .asleep && mood(.needsYou, silenced: true) == .asleep)
        // Un fallo manda sobre el sueño; sin conectar no es un fallo.
        #expect(mood(.offline) == .worried && mood(.calm, .needsReconnect, silenced: true) == .worried)
        #expect(mood(.offline, .notConnected) == .awake)
    }

    @Test func elAjusteLaEnciendeYLaApaga() async {
        let world = World()
        world.date = at(12)
        let model = model(world)
        let link = MascotLink(model: model, environment: world.environment)
        link.start()
        #expect(link.controller.panel != nil && link.controller.mood == .happy)
        model.settings.mascot = false
        await settle()
        #expect(link.controller.panel == nil && world.timers.isEmpty && world.mouse.isEmpty)
        model.settings.mascot = true
        await settle()
        #expect(link.controller.panel != nil)
        link.stop()
        #expect(world.timers.isEmpty && world.observers.isEmpty && link.controller.panel == nil)
        model.settings.mascotFront = .above
        await settle()
        #expect(link.controller.panel == nil, "parada ya no vuelve")
    }

    @Test func enLaPrimeraConfiguracionNoSaleYConElEjemploSi() async {
        let world = World()
        let model = model(world, connection: .notConnected)
        let link = MascotLink(model: model, environment: world.environment)
        link.start()
        #expect(link.controller.panel == nil)
        model.showSample()
        await settle()
        #expect(link.controller.panel != nil)
        link.stop()
    }

    @Test func seDuermeYSeDespiertaAlEntrarYSalirDelSilencioSinQueCambieNada() async {
        let world = World()
        world.date = at(22, 29)
        var settings = AppSettings()
        settings.quietFrom = 22 * 60 + 30
        settings.quietTo = 22 * 60 + 40
        let model = model(world, settings: settings)
        let link = MascotLink(model: model, environment: world.environment)
        link.start()
        #expect(link.controller.mood == .happy)
        world.advance(61)
        #expect(link.controller.mood == .asleep)
        world.advance(600)
        #expect(link.controller.mood == .happy)
        // Silenciada un rato: acaba a su hora, no al minuto siguiente.
        model.mute(for: 1)
        await settle()
        #expect(link.controller.mood == .asleep)
        world.advance(60.5)
        #expect(link.controller.mood == .happy)
        link.stop()
    }

    @Test func conLaVentanaDeLaAppALaVistaSeEsconde() {
        _ = NSApplication.shared
        let world = World()
        let app = model(world)
        let link = MascotLink(model: app, environment: world.environment)
        link.start()
        var state = MainWindow.State()
        var host = MainWindow.Host()
        host.state = { _ in state }
        host.sightChanged = { link.controller.isAppOnScreen = $0 }
        let main = MainWindow(model: WindowModel(app: app), autosaveName: nil, host: host)
        state = .init(isVisible: true, isUncovered: true)
        main.updateSight()
        #expect(link.controller.standing == .gone && !world.isOrdered)
        state.isUncovered = false
        main.updateSight()
        #expect(link.controller.isInSight && world.isOrdered)
        #expect(link.controller.panel?.canHide == false)
        link.stop()
    }

    /// Con la app, el encaminador y la mascota de verdad: un aviso cortado sale a la vista una sola vez.
    @Test(arguments: [(cut: 1.0, own: 1), (cut: 4.0, own: 0)]) func unAvisoCortadoNoSaleDosVecesNiSePierde(cut: Double, own: Int) async throws {
        let world = World()
        world.date = at(12)
        var shownByOwn: [String] = []
        var env = AppEnvironment(auth: ConnectedAuth(), reader: ClassSoon(start: at(12, 8)))
        env.now = { world.date }
        env.calendar = { calendar }
        let router = NoticeRouter(showAtoll: { _, _ in nil }, showOwn: { n, _ in shownByOwn.append(n.title); return .expired },
                                  dismissAtoll: {}, dismissOwn: {})
        env.showNotice = { await router.show($0, onAction: $1) }
        let model = AppModel(environment: env)
        let link = MascotLink(model: model, environment: world.environment)
        router.showMascot = { await link.controller.say($0, onAction: $1) }
        link.start()
        await model.startAndWait()
        await settle()
        await model.tick()
        await settle()
        #expect(world.announced.count == 1 && shownByOwn.isEmpty)
        world.advance(cut)
        world.windows = [window(9, main.frame)]
        world.signal(.changed)
        await model.noticeTask?.value
        #expect(shownByOwn.count == own)
        // Al minuto siguiente ya no se repite.
        world.advance(60)
        await model.tick()
        await settle()
        await model.noticeTask?.value
        #expect(world.announced.count == 1 && shownByOwn.count == own)
        link.stop()
    }

    @Test func losMenus() {
        _ = NSApplication.shared
        let model = model(World())
        let delegate = AppDelegate(model: model, sample: false)
        func titles(_ menu: NSMenu) -> [String] { menu.items.map { $0.isSeparatorItem ? "-" : $0.title } }
        let common = ["Abrir \(AppName.text)", "Actualizar", "Silenciar 1 hora"]
        let end = ["Ajustes…", "-", "Salir de \(AppName.text)"]
        #expect(titles(delegate.statusMenu()) == common + ["Esconder la mascota"] + end)
        #expect(titles(delegate.mascotMenu()) == common + end + ["-", "Esconder la mascota"])
        let hide = delegate.mascotMenu().items.last!
        NSApp.sendAction(hide.action!, to: hide.target, from: nil)
        #expect(!model.settings.mascot)
        #expect(titles(delegate.statusMenu()).contains("Enseñar la mascota"))
    }

    @Test func elGloboRepartePalabrasYNoPartLosMinutos() {
        #expect(MascotBubble.unbroken("Sal en 8 minutos, 1 h 30 min") == "Sal en 8\u{00A0}minutos, 1\u{00A0}h 30\u{00A0}min")
        #expect(MascotBubble.unbroken("Aula 12 del edificio") == "Aula 12 del edificio")
        let long = "Introducción a las ecuaciones diferenciales empieza dentro de 8 minutos"
        #expect(MascotBubble.titleWidth(long) < MascotBubble.maximum - 32)
    }
}

/// Segundos de procesador gastados por este proceso.
private func cpu() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
}

/// Solo a mano (TEST_RUNNER_LIVE_COST=1): enseña cuánto gasta, con la ventana de verdad muy fuera de la pantalla.
@MainActor @Suite(.serialized, .timeLimit(.minutes(3))) struct MascotCostTests {
    @Test func gasto() async throws {
        guard ProcessInfo.processInfo.environment["LIVE_COST"] != nil else { return }
        _ = NSApplication.shared
        var environment = MascotEnvironment()
        let far = MascotScreen(id: "lejos", frame: CGRect(x: -20000, y: -20000, width: 1512, height: 982),
                               area: CGRect(x: -20000, y: -19930, width: 1512, height: 874))
        final class Box { var pointer = CGPoint.zero; var windows: [FrontWindow] = []; var isAppActive = false }
        let box = Box(), real = MascotEnvironment()
        environment.screens = { [far] }
        // Las de verdad se piden igual, para que cuente lo que cuesta, pero mandan las inventadas.
        environment.windows = { _ = real.windows(); return box.windows }
        environment.window = { n in _ = real.window(n); return box.windows.first { $0.number == n } }
        environment.pointer = { box.pointer }
        environment.isAppActive = { box.isAppActive }
        environment.load = { MascotMemory() }
        environment.save = { _ in }
        environment.isScreenLocked = { false }
        environment.reduceMotion = { false }
        environment.show = { $0.alphaValue = 0; $0.orderBack(nil) }
        let c = MascotController(environment: environment)
        c.update(isOn: true, front: .peek, look: .color)
        let panel = try #require(c.panel)
        try? await Task.sleep(for: .seconds(2))
        #expect(!NSScreen.screens.contains { $0.frame.intersects(panel.frame) }, "nada en la pantalla: \(panel.frame)")

        func measure(_ what: String, moving: Bool = false) async {
            let frames = c.persona.framesDrawn, a = cpu(), start = Date()
            var t = 0.0
            while Date().timeIntervalSince(start) < 12 {
                if moving {
                    t += 1.0 / 60
                    box.pointer = CGPoint(x: c.head.midX + cos(t * 3) * 250, y: c.head.midY + 150 + sin(t * 3) * 100)
                    panel.contentView.map { ($0 as! MascotContentView).onHover() }
                    try? await Task.sleep(for: .milliseconds(16))
                } else {
                    try? await Task.sleep(for: .seconds(12))
                }
            }
            let passed = Date().timeIntervalSince(start)
            print("GASTO mascota \(what): \(String(format: "%.2f", (cpu() - a) / passed * 100)) % (\(String(format: "%.1f", Double(c.persona.framesDrawn - frames) / passed)) fotogramas/s)")
        }
        await measure("en reposo")
        box.isAppActive = true
        try? await Task.sleep(for: .seconds(2))
        await measure("en reposo, con la app delante")
        box.isAppActive = false
        await measure("con el puntero moviéndose cerca", moving: true)
        box.windows = [FrontWindow(number: 1, pid: 1, frame: CGRect(x: far.area.maxX - 800, y: far.area.minY, width: 800, height: 500))]
        try? await Task.sleep(for: .seconds(2))
        await measure("asomada")
        box.windows = [FrontWindow(number: 1, pid: 1, frame: far.area)]
        try? await Task.sleep(for: .seconds(2))
        await measure("tapada")
        c.isAppOnScreen = true
        await measure("escondida")
        c.stop()
    }

    /// Lo que cuesta de verdad pedir las ventanas y una sola.
    @Test func gastoDeMirarVentanas() {
        guard ProcessInfo.processInfo.environment["LIVE_COST"] != nil else { return }
        let real = MascotEnvironment()
        let first = real.windows().first
        func time(_ what: String, _ work: () -> Void) {
            let start = Date()
            for _ in 0..<200 { work() }
            print("GASTO \(what): \(String(format: "%.3f", Date().timeIntervalSince(start) / 200 * 1000)) ms")
        }
        time("todas las ventanas") { _ = real.windows() }
        if let first { time("una ventana") { _ = real.window(first.number) } }
        print("GASTO vigía de una ventana acierta: \(first.map { real.window($0.number)?.number == $0.number } ?? false)")
    }
}
