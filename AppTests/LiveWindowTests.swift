import AppKit
import NimbusCore
import NimbusWeather
import ObjectiveC
import SwiftUI
import Testing

// La ventana de verdad (`MainWindow`, su `NSWindow` y `StageView`), recorrida con ratón y teclado. Siempre transparente, fuera de la
// pantalla y sin activar la app: nadie la ve y nadie pierde el foco. Todo lo de fuera es inventado.

/// Las ventanas de estas pruebas se creen delante y con el teclado; las demás, como siempre. (`AppWindow` es `final`: se hace por debajo.)
@MainActor private enum KeyWindows {
    static let all = NSHashTable<NSWindow>.weakObjects()
    static let install: Void = {
        for name in ["isKeyWindow", "isMainWindow"] {
            let selector = NSSelectorFromString(name)
            typealias Ask = @convention(c) (AnyObject, Selector) -> Bool
            let original = unsafeBitCast(class_getMethodImplementation(NSWindow.self, selector)!, to: Ask.self)
            let mine: @convention(block) (NSWindow) -> Bool = { window in MainActor.assumeIsolated { all.contains(window) } || original(window, selector) }
            class_addMethod(AppWindow.self, selector, imp_implementationWithBlock(mine), "B@:")
        }
        // La app no está activa: sin esto, macOS se queda con el primer clic en un texto.
        let yes: @convention(block) (NSView, NSEvent?) -> Bool = { _, _ in true }
        method_setImplementation(class_getInstanceMethod(NSTextView.self, #selector(NSView.acceptsFirstMouse(for:)))!, imp_implementationWithBlock(yes))
    }()
}

@MainActor final class LiveWindow {
    enum Place: String, CaseIterable { case today, week, courses, weather, ask, reply, start }

    var now = WindowRenderCases.sampleNow
    var opened: [URL] = []
    var policies: [NSApplication.ActivationPolicy] = []
    var state = MainWindow.State()
    /// Lo que se ha pedido abrir fuera de la ventana.
    var outside: [String] = []
    let app: AppModel
    let model: WindowModel
    let main: MainWindow
    var window: AppWindow { main.window }
    var content: NSView { main.window.contentView! }
    var size: CGSize { content.bounds.size }

    init(dark: Bool = true, size: CGSize? = nil, closing: Duration = .milliseconds(20)) {
        _ = NSApplication.shared
        var environment = AppEnvironment.inert
        final class Box { weak var live: LiveWindow? }
        let box = Box(), start = now
        environment.now = { box.live?.now ?? start }
        environment.calendar = { RenderFixtures.calendar }
        environment.toastDuration = .seconds(3600)
        environment.openURL = { box.live?.opened.append($0) }
        app = AppModel(environment: environment)
        app.settings.look = dark ? .color : .light
        app.showSample()
        model = WindowModel(app: app)
        var host = MainWindow.Host()
        host.setPolicy = { box.live?.policies.append($0) }
        host.activate = {}
        host.isActive = { true }
        host.present = { window in
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.orderBack(nil)
            // Al ordenarla, macOS la mete en la pantalla.
            window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            box.live?.state = .init(isVisible: true, isKey: true, isUncovered: true)
        }
        host.dismiss = { window in
            window.orderOut(nil)
            box.live?.state = .init()
        }
        host.state = { _ in box.live?.state ?? .init() }
        host.hasOthers = { _ in false }
        host.closing = closing
        main = MainWindow(model: model, autosaveName: nil, host: host)
        KeyWindows.install
        KeyWindows.all.add(main.window)
        box.live = self
        app.onOpenSettings = { box.live?.outside.append("ajustes \($0.map { "\($0)" } ?? "")") }
        app.onOpenGuide = { box.live?.outside.append("guía \($0)") }
        if let size { main.window.setContentSize(size) }
        main.show()
    }

    func close() {
        main.hide()
        window.contentViewController = nil
    }

    func settle(_ seconds: Double = 0.5) async {
        // Con el Mac cargado, el tiempo pasa sin que la vista haya avanzado: cuentan también las vueltas.
        let end = Date().addingTimeInterval(seconds)
        var turns = Int(seconds / 0.04)
        repeat {
            content.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
            turns -= 1
        } while Date() < end || turns > 0
    }

    func go(_ place: Place) {
        if place == .start { app.hideSample(); return }
        if model.screen == .start || app.snapshot?.isSample != true { app.showSample() }
        switch place {
        case .today: model.go(.today)
        case .week: model.go(.week)
        case .courses: model.go(.courses)
        case .weather: model.go(.weather)
        case .ask: model.ask()
        case .reply: model.reply(to: app.snapshot!.mails[0].id)
        case .start: break
        }
    }

    // MARK: Ratón y teclado, por la puerta de siempre

    /// Desde arriba a la izquierda.
    private func mouse(_ type: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: NSPoint(x: p.x, y: size.height - p.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    /// Un campo de texto espera a que se suelte sin salir de `mouseDown`: soltar tiene que estar ya en la cola.
    func click(_ p: CGPoint) {
        NSApp.postEvent(mouse(.leftMouseUp, p), atStart: false)
        window.sendEvent(mouse(.leftMouseDown, p))
        if let up = NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .default, dequeue: true) { window.sendEvent(up) }
    }
    func key(_ characters: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                         context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
            if type == .keyDown, window.performKeyEquivalent(with: event) { break }
            window.sendEvent(event)
        }
        await settle(0.25)
    }

    // MARK: Mirar

    func views<T: NSView>(_ type: T.Type) -> [T] {
        func find(_ view: NSView) -> [T] { ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap(find) }
        return find(content)
    }

    struct Element {
        var object: AnyObject
        var name: String
        var role: NSAccessibility.Role?
        /// Desde arriba a la izquierda.
        var frame: CGRect
        var isEnabled: Bool
    }

    /// Lo que recorre VoiceOver.
    func elements() async -> [Element] {
        // SwiftUI no monta el árbol hasta que hay un lector de pantalla.
        _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true as NSNumber, with: "AXEnhancedUserInterface" as NSString)
        func walk(_ e: AnyObject) -> [AnyObject] {
            let children = (e.accessibilityChildren?() ?? nil) ?? []
            return [e] + children.flatMap { walk($0 as AnyObject) }
        }
        _ = walk(content)
        await settle(0.12)
        return walk(content).compactMap { e in
            guard let frame = e.accessibilityFrame?() else { return nil }
            let r = window.convertFromScreen(frame)
            return Element(object: e, name: (e.accessibilityLabel?() ?? nil) ?? "", role: e.accessibilityRole?() ?? nil,
                           frame: CGRect(x: r.minX, y: size.height - r.maxY, width: r.width, height: r.height), isEnabled: e.isAccessibilityEnabled?() ?? true)
        }
    }

    func shot() -> NSBitmapImageRep {
        let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
        content.cacheDisplay(in: content.bounds, to: rep)
        return rep
    }

    /// Qué parte de los puntos cambia de verdad de una imagen a otra. `box`: solo ahí, desde arriba a la izquierda.
    static func difference(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, in box: CGRect? = nil) -> Double {
        guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh, let x = a.bitmapData, let y = b.bitmapData else { return 1 }
        let scale = Double(a.pixelsWide) / a.size.width, per = a.bitsPerPixel / 8
        let r = box ?? CGRect(origin: .zero, size: a.size)
        let xs = max(0, Int(r.minX * scale))..<min(a.pixelsWide, Int(r.maxX * scale)), ys = max(0, Int(r.minY * scale))..<min(a.pixelsHigh, Int(r.maxY * scale))
        var changed = 0, total = 0
        for row in stride(from: ys.lowerBound, to: ys.upperBound, by: 2) {
            for column in stride(from: xs.lowerBound, to: xs.upperBound, by: 2) {
                let i = row * a.bytesPerRow + column * per, j = row * b.bytesPerRow + column * per
                total += 1
                if (0..<3).contains(where: { abs(Int(x[i + $0]) - Int(y[j + $0])) > 24 }) { changed += 1 }
            }
        }
        return total == 0 ? 0 : Double(changed) / Double(total)
    }

    func save(_ rep: NSBitmapImageRep, _ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["LIVE_SHOTS"] else { return }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }

    /// La cara y la postura a las que va el personaje.
    var face: [String: String] {
        let m = model.persona.motion.settled()
        func n(_ v: Double) -> String { String(format: "%.2f", v) }
        func r(_ v: Double) -> String { "\(Int(v.rounded()))" }
        var face = ["duerme": "\(model.persona.isAsleep)", "piensa": "\(m.isThinking)", "hilo": "\(m.isThreadOpen)", "cierra": n(m.value(.close)), "sonríe": n(m.value(.smile)),
                    "preocupado": n(m.value(.worry)), "cede": n(m.value(.yield)), "luz": n(m.value(.light)), "tinte": "\(model.persona.tint == nil)"]
        if let g = m.geometry { face["sitio"] = [g.cx, g.top, g.al, g.ar, g.px, g.py, g.e].map(r).joined(separator: " ") }
        return face
    }
}

@MainActor @Suite(.serialized, .timeLimit(.minutes(3))) struct LiveMovesTests {
    typealias Place = LiveWindow.Place

    /// Qué hay distinto entre dos ventanas que deberían ser iguales.
    private func compare(_ a: LiveWindow, _ b: LiveWindow, _ what: String) {
        #expect(a.model.screen == b.model.screen, "\(what)")
        for (key, value) in b.face where a.face[key] != value { Issue.record("\(what): \(key) \(a.face[key] ?? "") y debía ser \(value)") }
        func count(_ l: LiveWindow) -> [Int] { [l.views(NSTextField.self).count, l.views(DriftView.self).count, l.views(SkyMetalView.self).count, l.views(PulseView.self).count, l.views(BreathingGlowView.self).count] }
        #expect(count(a) == count(b), "\(what): campos, piedras, cielo, latidos, luz")
        // Lo que se mueve sin fin, y nada más.
        func moving(_ l: LiveWindow) -> [String] {
            func walk(_ layer: CALayer) -> [String] {
                let endless = (layer.animationKeys() ?? []).filter { layer.animation(forKey: $0)?.repeatCount == .infinity }
                return endless + (layer.sublayers ?? []).flatMap(walk)
            }
            return (l.content.layer.map(walk) ?? []).sorted()
        }
        #expect(moving(a) == moving(b), "\(what): lo que se mueve")
        let x = a.shot(), y = b.shot(), d = LiveWindow.difference(x, y)
        // La mirada va a su aire: es lo único que puede cambiar. En el arranque los ojos son enormes y mueven más puntos.
        let most = b.model.screen == .start ? 0.035 : 0.02
        if d > most { a.save(x, "\(what)-tras"); b.save(y, "\(what)-limpia") }
        #expect(d <= most, "\(what): cambia el \(String(format: "%.2f", d * 100)) % de los puntos")
        #expect(LiveWindow.difference(x, y, in: CGRect(x: a.size.width - 330, y: 8, width: 322, height: 36)) < 0.01, "\(what): la navegación")
    }

    @Test(arguments: Place.allCases) func tresIrYVenirATodaPrisa(_ last: Place) async {
        let rushed = LiveWindow(dark: true, size: CGSize(width: 900, height: 640))
        let order: [Place] = [.week, .weather, .ask, .today, .start, .reply, .courses, .weather, .ask]
        await rushed.settle(0.4)
        var sizes = [CGSize(width: 400, height: 520), CGSize(width: 1600, height: 1000), CGSize(width: 700, height: 560), CGSize(width: 1100, height: 700)]
        for (i, place) in (order + [last]).enumerated() {
            rushed.go(place)
            await rushed.settle(0.09)
            // En mitad del cambio.
            sizes.append(sizes.removeFirst())
            rushed.window.setContentSize(sizes[0])
            if i % 3 == 0 { rushed.app.settings.look = i % 2 == 0 ? .light : .color }
            await rushed.settle(0.09)
        }
        rushed.app.settings.look = .light
        rushed.window.setContentSize(CGSize(width: 900, height: 640))
        let calm = LiveWindow(dark: false, size: CGSize(width: 900, height: 640))
        calm.go(last)
        await rushed.settle(2)
        await calm.settle(0.6)
        compare(rushed, calm, "\(last)")
        rushed.close()
        calm.close()
    }


    /// La pantalla que se va sigue puesta 210 ms. Volver antes tiene que ser entrar otra vez, no quedarse con la que ya se había despedido.
    @Test func irYVolverAntesDeQueSeVaya() async {
        for place in Place.allCases where place != .start {
            let quick = LiveWindow(dark: false), calm = LiveWindow(dark: false)
            quick.go(place)
            calm.go(place)
            await quick.settle(1)
            quick.go(place == .today ? .week : .today)
            await quick.settle(0.04)
            quick.go(place)
            await quick.settle(1.4)
            compare(quick, calm, "volver-\(place)")
            quick.close()
            calm.close()
        }
    }

    /// Lo que ponga en el personaje una pantalla que ya no está se quita.
    @Test func elReflejoDelCieloSeQuedaEnTiempo() async {
        let l = LiveWindow(dark: false)
        l.go(.weather)
        await l.settle(0.6)
        #expect(l.model.persona.tint != nil)
        l.go(.today)
        await l.settle(0.04)
        // Como si su tarea empezara tarde, con la pantalla ya despedida.
        l.model.persona.tint = .red
        await l.settle(0.6)
        #expect(l.model.persona.tint == nil)
        l.close()
    }
}

/// Cada botón, con un clic de verdad.
@MainActor @Suite(.serialized, .timeLimit(.minutes(8))) struct LiveButtonsTests {
    /// Cada pantalla, también con algo en marcha, con una propuesta o con un aviso encima.
    private static let states: [(name: String, prepare: @MainActor (LiveWindow) async -> Void)] = [
        ("hoy", { $0.go(.today) }),
        ("hoy-en-marcha", { $0.model.startTask() }),
        ("hoy-aviso", { $0.model.finishTask() }),
        ("semana", { $0.go(.week) }),
        ("semana-propuesta", { $0.go(.week); $0.model.planWeek() }),
        ("semana-aviso", { $0.go(.week); $0.model.planWeek(); $0.model.reservePlan() }),
        ("cursos", { $0.go(.courses) }),
        ("cursos-aviso", { $0.go(.courses); $0.model.lessonDone($0.app.settings.courses[0].id) }),
        ("tiempo", { $0.go(.weather) }),
        ("tiempo-aviso", { $0.go(.weather); $0.model.say("Reservado solo aquí, no en Google.") {} }),
        ("preguntar", { $0.go(.ask) }),
        ("preguntar-respuesta", { $0.go(.ask); await $0.settle(0.3); $0.model.assistantModel.show($0.model.suggestions[0].kind) }),
        ("responder", { $0.go(.reply) }),
        ("arranque", { $0.go(.start) }),
    ]

    private struct Try { var effect: String; var shot: NSBitmapImageRep }

    private func attempt(_ state: Int, _ size: CGSize, _ act: @MainActor (LiveWindow) async -> Void) async -> Try {
        let l = LiveWindow(size: size)
        await Self.states[state].prepare(l)
        await l.settle(0.9)
        await act(l)
        await l.settle(0.9)
        let result = Try(effect: effect(l), shot: l.shot())
        l.close()
        return result
    }

    /// Los que abren un menú o el selector de archivos, no: saldría en la pantalla de verdad.
    private static let buttons: Set<NSAccessibility.Role> = [.button, .radioButton, .link, .checkBox]

    private static let menus: Set<String> = ["Más opciones"]

    /// Pulsar en el centro y en el borde hace lo mismo que la acción del propio botón.
    @Test(arguments: [CGSize(width: 400, height: 520), CGSize(width: 900, height: 640), CGSize(width: 1600, height: 1000)]) func cadaBotonResponde(_ size: CGSize) async {
        // Tarda minutos: entero, solo si se pide (TEST_RUNNER_LIVE_SIZE=400, 900 o 1600). Con el Mac cargado no cabe en su límite:
        // TEST_RUNNER_LIVE_PART=1/3, 2/3 y 3/3 lo reparten.
        let environment = ProcessInfo.processInfo.environment
        guard environment["LIVE_SIZE"].map({ $0 == "\(Int(size.width))" }) ?? false else { return }
        let part = (environment["LIVE_PART"] ?? "1/1").split(separator: "/").compactMap { Int($0) }
        for state in Self.states.indices where state % part[1] == part[0] - 1 {
            let name = "\(Self.states[state].name)-\(Int(size.width))"
            let scout = LiveWindow(size: size)
            await Self.states[state].prepare(scout)
            await scout.settle(0.9)
            let buttons = await scout.elements().filter { Self.buttons.contains($0.role ?? .unknown) && $0.isEnabled && $0.frame.width > 2 && !Self.menus.contains($0.name) && !$0.name.contains("archivo") && !$0.name.isEmpty
                && (Self.states[state].name.allSatisfy(\.isLetter) || !Screen.tabs.map(\.title).contains($0.name)) }
            let before = Try(effect: effect(scout), shot: scout.shot())
            scout.close()
            #expect(!buttons.isEmpty, "\(name)")
            print("BOTONES \(name): \(buttons.map { "\($0.name) \(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height))" })")
            // Nueve ventanas de las grandes a la vez van tan lentas que un envío pasa solo de sus 5 s mientras se mira.
            let atOnce = size.width > 1000 ? 3 : 9
            for start in stride(from: 0, to: buttons.count, by: atOnce) {
                await withTaskGroup(of: Void.self) { group in
                    for button in buttons[start..<min(start + atOnce, buttons.count)] {
                        group.addTask { @MainActor in await self.check(button, state, size, name, before) }
                    }
                }
            }
        }
    }

    private func check(_ button: LiveWindow.Element, _ state: Int, _ size: CGSize, _ name: String, _ before: Try) async {
        let f = button.frame
        let pressed = await attempt(state, size) { l in
            let same = await l.elements().filter { Self.buttons.contains($0.role ?? .unknown) && $0.name == button.name }
            let one = same.min { hypot($0.frame.midX - f.midX, $0.frame.midY - f.midY) < hypot($1.frame.midX - f.midX, $1.frame.midY - f.midY) }
            if one?.object.accessibilityPerformPress?() != true { print("SIN PULSAR \(name) \(button.name)") }
        }
        // Las piedras del asistente dicen a VoiceOver que ocupan toda la capa: su centro no es el suyo. Se pulsan en `AssistantViewTests`.
        // Contra lo que mide de verdad: en una pantalla pequeña, la de 1600 no llega.
        guard f.width < before.shot.size.width - 10 || f.height < 120 else { return }
        // La caja de un curso de la lista cuenta también su sombra.
        let left = button.name.hasPrefix("Ver ") && f.height > 100 ? f.minX + 42 : f.minX
        let works = pressed.effect != before.effect || LiveWindow.difference(pressed.shot, before.shot) > 0.0004
        if !works { print("NADA \(name): «\(button.name)»") }
        for (spot, point) in [("el centro", CGPoint(x: f.midX, y: f.midY)), ("el borde", CGPoint(x: max(left, 0) + 5, y: f.midY))] {
            let clicked = await attempt(state, size) { $0.click(point) }
            let d = LiveWindow.difference(clicked.shot, pressed.shot)
            // En Hoy pequeña el aviso va, a propósito, encima de la píldora de preguntar.
            if name == "hoy-aviso-400", button.name == "Preguntar" { continue }
            #expect(clicked.effect == pressed.effect && d < 0.15, "\(name): «\(button.name)» no responde en \(spot) \(Int(point.x)),\(Int(point.y)), cambia \(d)")
        }
    }
}

/// Lo que se ve distinto tras una acción, en palabras.
@MainActor private func effect(_ l: LiveWindow) -> String {
    let m = l.model
    return ["\(m.screen)", "\(m.assistant)", "\(m.toast?.text ?? "")", "\(m.today)", "\(m.week)", "\(m.courses)", "\(String(describing: m.weekDay))", "\(String(describing: m.courseInFront))",
            "\(m.sending)", "\(m.assistantModel.step)", m.assistantModel.question, "\(l.opened)", "\(l.outside)", "\(l.app.snapshot?.isSample == true)", "\(l.app.connection)"].joined(separator: "|")
}

@MainActor @Suite(.serialized, .timeLimit(.minutes(3))) struct LiveKeysTests {
    @Test func atajosDelMenu() async {
        let l = LiveWindow()
        await l.settle(0.4)
        let menu = l.main.mainMenu()
        func press(_ key: String, _ code: UInt16) -> Bool {
            menu.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: l.window.windowNumber, context: nil,
                                                             characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)!)
        }
        for (i, (screen, code)) in zip(Screen.tabs, [UInt16(18), 19, 20, 21]).enumerated() {
            #expect(press("\(i + 1)", code) && l.model.screen == screen)
        }
        #expect(press("k", 40) && l.model.screen == .assistant)
        #expect(press(",", 43) && l.outside.count == 1)
        // Con el ejemplo no hay nada que actualizar.
        #expect(!l.main.validateMenuItem(menu.items.flatMap { $0.submenu?.items ?? [] }.first { $0.keyEquivalent == "r" }!))
        l.window.performClose(nil)
        #expect(l.policies == [.regular, .regular, .regular, .regular, .regular, .regular, .accessory] && !l.app.isWindowInSight)
        await l.settle(0.1)
        #expect(!l.main.hasStage)
        l.close()
    }

    @Test func tabularNoSeQuedaAtrapadoYEscVuelve() async {
        for place in [LiveWindow.Place.today, .week, .courses, .weather, .ask, .reply] {
            let l = LiveWindow()
            l.go(place)
            await l.settle(0.9)
            let before = effect(l)
            for _ in 0..<6 { await l.key("\t", 48) }
            #expect(effect(l) == before, "\(place): tabular no hace nada más que mover el foco")
            for _ in 0..<3 where l.model.screen != .today { await l.key("\u{1b}", 53) }
            #expect(l.model.screen == .today, "\(place): Esc")
            l.close()
        }
    }

    @Test func pulsarElPapelDejaEscribir() async throws {
        for size in [CGSize(width: 900, height: 640), CGSize(width: 420, height: 600)] {
            let l = LiveWindow(size: size)
            l.go(.reply)
            await l.settle(1.2)
            let paper = try #require(l.views(NSTextView.self).first)
            let r = paper.convert(paper.visibleRect.intersection(paper.bounds), to: nil)
            for point in [CGPoint(x: r.midX, y: size.height - r.midY), CGPoint(x: r.minX + 8, y: size.height - r.maxY + 8), CGPoint(x: r.maxX - 8, y: size.height - r.minY - 6)] {
                l.click(point)
                await l.settle(0.3)
                let isWriting = l.window.firstResponder === paper
                #expect(isWriting, "\(size) \(point)")
                l.window.makeFirstResponder(nil)
                await l.settle(0.2)
            }
            l.close()
        }
    }

    /// Un método de entrada de mentira en el sitio del de verdad: con texto a medias, Intro lo confirma y no sigue.
    @MainActor private final class FakeInput {
        static var isOn = false
        static let install: Void = {
            let method = class_getInstanceMethod(NSTextInputContext.self, #selector(NSTextInputContext.handleEvent(_:)))!
            typealias Handle = @convention(c) (NSTextInputContext, Selector, NSEvent) -> Bool
            let original = unsafeBitCast(method_getImplementation(method), to: Handle.self)
            let mine: @convention(block) (NSTextInputContext, NSEvent) -> Bool = { context, event in
                if isOn, event.type == .keyDown, context.client.hasMarkedText() {
                    if event.keyCode == 36 { context.client.insertText("你好", replacementRange: NSRange(location: NSNotFound, length: 0)) }
                    if event.keyCode == 53 { context.client.setMarkedText("", selectedRange: NSRange(), replacementRange: NSRange(location: NSNotFound, length: 0)) }
                    return true
                }
                return original(context, #selector(NSTextInputContext.handleEvent(_:)), event)
            }
            method_setImplementation(method, imp_implementationWithBlock(mine))
        }()
    }

    @Test func losMetodosDeEntrada() {
        #expect(!InputMethod.composes("com.apple.keylayout.Spanish-ISO") && !InputMethod.composes(""))
        #expect(InputMethod.composes("com.apple.inputmethod.SCIM.ITABC") && InputMethod.composes("com.sogou.inputmethod.sogou.pinyin"))
    }

    @Test func enChinoIntroConfirmaElTextoYNoEnvia() async throws {
        FakeInput.install
        FakeInput.isOn = true
        defer { FakeInput.isOn = false }
        for place in [LiveWindow.Place.today, .week, .ask, .reply] {
            let l = LiveWindow()
            l.go(place)
            await l.settle(0.9)
            let field: NSView = try #require(place == .reply ? l.views(NSTextView.self).first : l.views(NSTextField.self).first)
            let r = field.convert(field.visibleRect.intersection(field.bounds), to: nil)
            l.click(CGPoint(x: r.midX, y: l.size.height - r.midY))
            await l.settle(0.2)
            guard let editor = l.window.firstResponder as? NSTextView else { Issue.record("\(place): sin campo, \(String(describing: l.window.firstResponder))"); continue }
            let before = editor.string, day = l.model.weekDay
            editor.setMarkedText("ni hao", selectedRange: NSRange(location: 6, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            #expect(editor.hasMarkedText(), "\(place)")
            await l.settle(0.1)
            // Con la tinta del campo, no la de serie: en blanco sobre un campo claro no se leería.
            let marked = editor.textStorage?.attributes(at: editor.markedRange().location, effectiveRange: nil) ?? [:]
            #expect(marked[.backgroundColor] == nil && marked[.underlineStyle] != nil, "\(place): \(marked)")
            l.save(l.shot(), "a-medias-\(place)")
            // Las flechas son del método de entrada.
            await l.key("\u{f702}", 123)
            #expect(l.model.weekDay == day, "\(place): una flecha cambia de día con texto a medias")
            await l.key("\r", 36)
            // En la carta, donde estaba el cursor.
            let after = editor.string
            #expect(place == .reply ? after.contains("你好") && after.count == before.count + 2 : after == "你好", "\(place): \(after)")
            #expect(l.model.screen == (place == .today ? .today : place == .week ? .week : .assistant) && l.model.sending == .idle, "\(place): Intro no envía")
            if place == .ask { #expect(l.model.assistantModel.step == .suggestions && l.model.assistantModel.question == "你好") }
            // Esc quita lo que está a medias y no se va de la pantalla.
            editor.setMarkedText("zai", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            let screen = l.model.screen
            await l.key("\u{1b}", 53)
            #expect(l.model.screen == screen && editor.string == after, "\(place): Esc a medias")
            guard place != .reply else { l.close(); continue }
            await l.key("\r", 36)
            #expect(l.model.screen == .assistant && l.model.assistantModel.step != .suggestions, "\(place): ya confirmado, Intro pregunta")
            l.close()
        }
    }

}

@MainActor @Suite(.serialized, .timeLimit(.minutes(3))) struct LiveLifeTests {
    fileprivate static func footprint() -> Double {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return Double(info.phys_footprint) / 1_000_000
    }
    fileprivate static func cpu() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    }
    private func has(_ name: String, in object: Any) -> Bool {
        guard let value = Mirror(reflecting: object).descendant(name) else { Issue.record("no existe \(name)"); return false }
        return Mirror(reflecting: value).children.first != nil
    }
    private func layers(_ l: LiveWindow) -> Int {
        func count(_ layer: CALayer) -> Int { 1 + (layer.sublayers ?? []).reduce(0) { $0 + count($1) } }
        return l.content.layer.map(count) ?? 0
    }

    /// Sin enseñarla: dónde nace, y qué recuerda.
    @Test func naceCentradaYVuelveDondeEstaba() throws {
        let name = "PruebaDeVentana"
        func make(_ name: String?) -> MainWindow {
            let model = WindowModel(testing: AppModel(environment: .inert), now: Date())
            return MainWindow(model: model, autosaveName: name)
        }
        NSWindow.removeFrame(usingName: name)
        defer { NSWindow.removeFrame(usingName: name) }
        let first = make(name)
        // Con dos pantallas macOS elige aquella en la que se está trabajando.
        let area = try #require(NSScreen.screens.map(\.visibleFrame).first { $0.contains(first.window.frame) }, "nace entera en una pantalla")
        #expect(first.window.frame.size == NSSize(width: 900, height: 640))
        #expect(abs(first.window.frame.midX - area.midX) < 1)
        let moved = NSRect(x: area.minX + 40, y: area.minY + 30, width: 700, height: 560)
        first.window.setFrame(moved, display: false)
        first.window.saveFrame(usingName: name)
        first.window.setFrameAutosaveName("")
        let second = make(name)
        #expect(second.window.frame == moved)
        second.window.setFrameAutosaveName("")
        // Guardada en una pantalla que ya no está: a la derecha, a la izquierda, arriba y abajo.
        for old in ["2600 200 900 640 1512 0 1920 1080 ", "-1500 900 900 640 -1920 0 1920 1080 ", "100 1500 900 640 0 982 1920 1080 ", "100 -3000 900 640 0 -3000 1920 1080 "] {
            UserDefaults.standard.set(old, forKey: "NSWindow Frame \(name)")
            let lost = make(name).window
            // Transparente: al ordenarla es cuando macOS la mete en la pantalla.
            lost.alphaValue = 0
            lost.ignoresMouseEvents = true
            lost.orderBack(nil)
            let frame = lost.frame
            lost.orderOut(nil)
            lost.setFrameAutosaveName("")
            #expect(NSScreen.screens.contains { $0.visibleFrame.contains(NSPoint(x: frame.midX, y: frame.maxY - 26)) }, "\(old): \(frame)")
        }
    }

    @Test func cerrarYAbrirVeinteVecesNoDejaNada() async {
        var l: LiveWindow? = LiveWindow()
        weak var model = l!.model
        weak var persona = l!.model.persona
        weak var window = l!.window
        await l!.settle(0.5)
        var memory: [Double] = [], counts: [Int] = []
        for i in 0..<24 {
            l!.go(LiveWindow.Place.allCases[i % 6])
            await l!.settle(0.3)
            l!.main.hide()
            await l!.settle(0.08)
            for _ in 0..<50 where l!.main.hasStage { await l!.settle(0.02) }
            #expect(!l!.main.hasStage, "vuelta \(i)")
            #expect(!has("clock", in: l!.model), "vuelta \(i)")
            #expect(!has("timer", in: l!.model.persona), "vuelta \(i)")
            l!.main.show()
            await l!.settle(0.12)
            if i % 6 == 5 {
                l!.go(.today)
                await l!.settle(0.6)
                memory.append(Self.footprint())
                counts.append(layers(l!))
            }
        }
        print("REABRIR memoria \(memory) capas \(counts)")
        #expect(memory.last! - memory[0] < 60, "\(memory)")
        #expect(Set(counts).count == 1, "\(counts)")
        l!.close()
        await l!.settle(0.6)
        l = nil
        try? await Task.sleep(for: .milliseconds(800))
        #expect(model == nil && persona == nil, "algo retiene el modelo")
        _ = window
    }

}

/// Solo a mano (TEST_RUNNER_LIVE_COST=1): tarda dos minutos y no comprueba nada, enseña cuánto gasta.
@MainActor @Suite(.serialized, .timeLimit(.minutes(3))) struct LiveCostTests {
    /// Cuánto queda en memoria tras pasar por Tiempo.
    @Test func memoriaTrasElTiempo() async throws {
        guard ProcessInfo.processInfo.environment["LIVE_COST"] != nil else { return }
        let l = LiveWindow(size: CGSize(width: 900, height: 640))
        func say(_ what: String) { print("MEMORIA \(what): \(Int(LiveLifeTests.footprint())) MB, gráfica \((SkyGPU.shared?.device.currentAllocatedSize ?? 0) / 1_000_000) MB, cielos \(l.views(SkyMetalView.self).count)") }
        await l.settle(1)
        say("hoy")
        for i in 0..<4 {
            l.go(.weather)
            await l.settle(0.4)
            if i % 2 == 0 { l.views(SkyMetalView.self).forEach { $0.assumesVisible = true; $0.viewDidUnhide() } }
            await l.settle(1.5)
            say("tiempo \(i % 2 == 0 ? "a la vista" : "sin verse")")
            l.go(.today)
            await l.settle(2)
            say("hoy")
        }
        l.close()
        await l.settle(2)
        say("cerrada")
    }

    @Test func perfilDeHoy() async throws {
        guard ProcessInfo.processInfo.environment["LIVE_COST"] != nil else { return }
        let l = LiveWindow(size: CGSize(width: 900, height: 640))
        await l.settle(2)
        let a = LiveLifeTests.cpu(), t = Date(), frames = l.model.persona.framesDrawn
        try? await Task.sleep(for: .seconds(14))
        print("FOTOGRAMAS hoy: \(Double(l.model.persona.framesDrawn - frames) / 14) por segundo, pantalla a \(CGDisplayCopyDisplayMode(CGMainDisplayID())?.refreshRate ?? 0)")
        print("GASTO hoy 14 s: \((LiveLifeTests.cpu() - a) / Date().timeIntervalSince(t) * 100) %")
        l.close()
    }

    @Test func gastoEnReposo() async throws {
        guard ProcessInfo.processInfo.environment["LIVE_COST"] != nil else { return }
        for size in [CGSize(width: 900, height: 640)] {
            for place in LiveWindow.Place.allCases {
                let l = LiveWindow(size: size)
                l.go(place)
                await l.settle(1.5)
                l.views(SkyMetalView.self).forEach { $0.assumesVisible = true; $0.viewDidUnhide() }
                func measure(_ what: String) async {
                    let frames = l.views(SkyMetalView.self).first?.framesDrawn ?? 0
                    let a = LiveLifeTests.cpu(), t = Date()
                    try? await Task.sleep(for: .seconds(4))
                    let passed = Date().timeIntervalSince(t)
                    print("GASTO \(place) \(what): \(String(format: "%.1f", (LiveLifeTests.cpu() - a) / passed * 100)) % cielo \(Double((l.views(SkyMetalView.self).first?.framesDrawn ?? 0) - frames) / passed) fps memoria \(Int(LiveLifeTests.footprint())) MB")
                }
                await measure("a la vista")
                l.state.isUncovered = false
                l.main.updateSight()
                l.views(SkyMetalView.self).forEach { $0.assumesVisible = false; $0.viewDidUnhide() }
                await measure("tapada")
                l.main.hide()
                await measure("cerrada")
                l.close()
            }
        }
    }
}
