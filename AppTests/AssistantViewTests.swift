import AppKit
import NimbusAI
import NimbusCore
import SwiftUI
import Testing

/// Se cree delante y con el teclado, sin estar en ninguna pantalla.
private final class HiddenWindow: NSWindow {
    var onCancel: () -> Void = {}
    override func cancelOperation(_ sender: Any?) { onCancel() }
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var isVisible: Bool { true }
    override var canBecomeKey: Bool { true }
}

/// La pantalla de verdad en una ventana que nunca se enseña: se pulsa, se teclea y se lee como lo haría una persona.
@MainActor private final class Glass {
    let window: HiddenWindow
    let model: WindowModel

    let size: CGSize
    /// Tabular no ha salido nunca del papel.
    private(set) var wasTrapped = true

    init(_ setup: AssistantRenderCases.Setup, size: CGSize = CGSize(width: 760, height: 600)) {
        _ = NSApplication.shared
        self.size = size
        model = AssistantRenderCases.model(setup)
        window = HiddenWindow(contentRect: NSRect(x: -20000, y: -20000, width: size.width, height: size.height), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let model = model
        window.onCancel = { model.back() }
        window.contentView = NSHostingView(rootView: StageView(model: model).frame(width: size.width, height: size.height))
    }

    func settle(_ seconds: Double = 0.5) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            window.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Desde arriba a la izquierda, como en las medidas.
    func click(_ x: CGFloat, _ y: CGFloat) async {
        let point = NSPoint(x: x, y: window.contentView!.bounds.height - y)
        // Sin estar en pantalla, SwiftUI solo atiende los que llegan a la vista.
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            if type == .leftMouseDown { window.contentView?.mouseDown(with: event) } else { window.contentView?.mouseUp(with: event) }
        }
        await settle(0.3)
    }

    func key(_ characters: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) async {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                     context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
        await settle(0.3)
        if !(window.firstResponder is NSTextView) { wasTrapped = false }
    }
}

@MainActor @Suite(.serialized, .timeLimit(.minutes(1))) struct AssistantViewTests {
    private let reply = AssistantMode.reply(mailID: "m", at: nil)

    @Test func pulsarUnaPiedraResponde() async {
        let g = Glass(.init())
        await g.settle(0.8)
        let layout = AssistantLayout(window: g.size, gap: 14, kind: .plain, hasPie: false)
        let stones = AskScreen.scene(g.model.assistantModel).stones
        for (stone, suggestion) in zip(stones, AskScreen.pile(g.model.suggestions).map(\.0)) {
            g.model.assistantModel.step = .suggestions
            await g.settle(0.9)
            let box = layout.stone(stone.place)
            await g.click(box.midX, box.midY)
            #expect(g.model.assistantModel.step == .local(suggestion.kind), "\(suggestion.text)")
        }
    }

    @Test func escribirSinPulsarElCampoNoPierdeLaPrimeraLetra() async {
        let g = Glass(.init(prepare: { $0.show(.now) }))
        await g.settle(0.8)
        await g.key("h", 4)
        await g.key("a", 0)
        #expect(g.model.assistantModel.question == "ha")
        await g.key("\r", 36)
        #expect(g.model.assistantModel.step == .chooseAI && g.model.assistantModel.pending == "ha")
        // Esc, de paso en paso, sin saltarse ninguno.
        await g.key("\u{1b}", 53)
        #expect(g.model.screen == .assistant && g.model.assistantModel.step == .suggestions && g.model.assistantModel.question == "ha")
        await g.key("\u{1b}", 53)
        #expect(g.model.screen == .today)
    }

    @Test func introTrasUnaRespuestaHaceElBotonPrincipal() async {
        let g = Glass(.init(prepare: { $0.show(.now) }))
        await g.settle(0.8)
        await g.key("\r", 36)
        #expect(g.model.screen == .today)
    }

    @Test func enLaCartaTabularSaleDelPapelEIntroNoEnvia() async {
        let g = Glass(.init(mode: reply))
        await g.settle(0.8)
        let draft = g.model.draft(for: "m")!, before = g.model.assistantModel.text(for: draft)
        await g.key("\r", 36)
        #expect(g.model.sending == .idle)
        for _ in 0..<4 { await g.key("\t", 48) }
        #expect(g.model.assistantModel.text(for: draft) == before)
        #expect(!g.wasTrapped)
        await g.key("\u{1b}", 53)
        #expect(g.model.screen == .today && g.model.sending == .idle)
    }

    /// Con un método de entrada, la primera tecla llega al campo como tecla y no como letra suelta en la pregunta.
    @Test func laPrimeraTeclaEnChinoVaAlCampo() async throws {
        let before = InputMethod.isActive
        InputMethod.isActive = { true }
        defer { InputMethod.isActive = before }
        let g = Glass(.init(prepare: { $0.show(.now) }))
        await g.settle(0.8)
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: g.window.windowNumber,
                                                  context: nil, characters: "n", charactersIgnoringModifiers: "n", isARepeat: false, keyCode: 45))
        // Por la cola, para que sea el suceso en curso, como al teclear.
        NSApp.postEvent(event, atStart: true)
        let current = try #require(NSApp.nextEvent(matching: .keyDown, until: .distantPast, inMode: .default, dequeue: true))
        g.window.sendEvent(current)
        #expect(g.model.assistantModel.question.isEmpty, "todavía no es una letra")
        await g.settle(0.5)
        #expect(g.model.assistantModel.question == "n", "una vez, ni perdida ni repetida")
    }

    private func drifts(_ view: NSView) -> [DriftView] { (view as? DriftView).map { [$0] } ?? view.subviews.flatMap(drifts) }

    @Test func lasPiedrasSeBalanceanSoloMientrasSeVen() async {
        let g = Glass(.init())
        g.model.setInSight(true)
        await g.settle(0.8)
        func areMoving() -> Bool { drifts(g.window.contentView!).contains { $0.layer?.animation(forKey: DriftView.key) != nil } }
        #expect(drifts(g.window.contentView!).count == 1 && areMoving())
        // Tapada del todo o en el Dock, nada se mueve; al volver, sí.
        g.model.setInSight(false)
        await g.settle(0.1)
        #expect(!areMoving())
        g.model.setInSight(true)
        await g.settle(0.1)
        #expect(areMoving())
        g.model.go(.today)
        await g.settle(0.05)
        #expect(drifts(g.window.contentView!).allSatisfy { $0.layer?.animation(forKey: DriftView.key) == nil })
        await g.settle(0.6)
        #expect(drifts(g.window.contentView!).isEmpty)
    }

    @Test func conOtraDireccionElClicAvisaYElSegundoEnvia() async {
        var snapshot = AssistantRenderCases.snapshot()
        snapshot.mails[0].replyTo = ["otra@evil.example"]
        let size = CGSize(width: 400, height: 520)
        let g = Glass(.init(mode: reply, snapshot: snapshot), size: size)
        await g.settle(0.9)
        // «Enviar» es la mitad izquierda del renglón de botones, encima del enlace del pie.
        let button = CGPoint(x: 26 + 85, y: 520 - 46 - 27)
        await g.click(button.x, button.y)
        #expect(g.model.outbox.state == .idle && g.model.isSendArmed("m") && g.model.toast == nil)
        await g.settle(0.6)
        func texts(_ view: NSView) -> [NSTextView] { (view as? NSTextView).map { [$0] } ?? view.subviews.flatMap(texts) }
        // Al salir el aviso el papel encoge, y sigue enseñando el principio.
        #expect(texts(g.window.contentView!).map(\.visibleRect.minY) == [0])
        await g.click(button.x, button.y)
        // Este modelo es el de dibujar: lo que sale se mira en la bandeja.
        #expect(g.model.outbox.state == .holding(mailID: "m") && g.model.outbox.reply?.recipients == ["otra@evil.example"])
        g.model.undoSend()
    }

    @Test func enElSaludoIntroOTocarLlevaAHoy() async {
        var g = Glass(.init(mode: .greeting(.sameDay)))
        await g.settle(0.6)
        await g.key("\r", 36)
        #expect(g.model.screen == .today)
        g = Glass(.init(mode: .greeting(.sameDay)))
        await g.settle(0.6)
        await g.click(200, 500)
        #expect(g.model.screen == .today)
    }
}
