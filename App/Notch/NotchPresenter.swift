import AppKit
import NimbusCore
import SwiftUI

enum NoticeOutcome: Equatable {
    case activated, expired, dismissed
    /// No se ha llegado a enseñar (pantalla bloqueada, ya pasado u otro aviso en pantalla): no hay que darlo por visto.
    case notShown
}

/// Todo lo que el aviso toca fuera de sí mismo, para poder probarlo sin ventanas en la pantalla.
@MainActor struct NotchEnvironment {
    var geometry: () -> NotchGeometry? = { NotchGeometry.current() }
    var isScreenLocked: () -> Bool = { SessionState.isScreenLocked }
    var now: () -> Date = { Date() }
    var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Se mira dónde está el puntero de verdad: los avisos de entrar y salir se pierden si la ventana cambia de forma debajo de él.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    var sleep: (Double) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1e9)) }
    var orderFront: (NSWindow) -> Void = { $0.orderFrontRegardless() }
    var orderOut: (NSWindow) -> Void = { $0.orderOut(nil) }
    var announce: (String) -> Void = { text in
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }
}

/// Lo que comparten el aviso propio y la oreja que acompaña al de Atoll: el panel y el ritmo de los ojos.
@MainActor enum NoticeMotion {
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.76)
    static let eyes = Animation.spring(response: 0.34, dampingFraction: 0.68)

    static func animate(_ a: Animation, reduce: Bool, _ change: () -> Void) {
        withAnimation(reduce ? .easeOut(duration: 0.15) : a, change)
    }

    static func blink(sleep: (Double) async -> Void, closed: (Bool) -> Void) async {
        withAnimation(.easeIn(duration: 0.07)) { closed(true) }
        await sleep(0.1)
        withAnimation(.easeOut(duration: 0.12)) { closed(false) }
    }

    /// Un panel transparente que no activa la app, por encima de Atoll, que puede estar abierto aunque el aviso no salga por él.
    static func panel(_ frame: CGRect, behavior: NSWindow.CollectionBehavior) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        panel.collectionBehavior = behavior
        return panel
    }
}

final class NoticeHostingView<Content: View>: NSHostingView<Content> {
    var onSwipeUp: () -> Void = {}
    private var travelled: CGFloat = 0

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Deslizar con dos dedos hacia arriba. Se mide el movimiento de los dedos, con o sin desplazamiento natural.
    override func scrollWheel(with event: NSEvent) {
        guard event.momentumPhase == [] else { return }
        if event.phase == .began { travelled = 0 }
        let up = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
        travelled = max(0, travelled + up * (event.hasPreciseScrollingDeltas ? 1 : 10))
        if travelled > 30 { travelled = 0; onSwipeUp() }
    }
}

@MainActor final class NotchPresenter {
    private let env: NotchEnvironment
    private(set) var isShowing = false
    private(set) var window: NSPanel?
    private(set) var state: NoticeViewState?
    private var geometry: NotchGeometry?
    private var outcome: NoticeOutcome?
    private var hoverMargin = 0.0
    private var reduce = false
    private var onAction: (Notice.Action) -> Void = { _ in }

    init(environment: NotchEnvironment? = nil) { env = environment ?? NotchEnvironment() }

    /// Enseña un aviso y vuelve cuando ya se ha recogido del todo. `onAction` se llama en el momento de pulsar.
    func show(_ n: Notice, onAction: @escaping (Notice.Action) -> Void) async -> NoticeOutcome {
        guard !isShowing, !env.isScreenLocked(), n.expires > env.now(), let geo = env.geometry() else { return .notShown }
        isShowing = true
        defer { isShowing = false }
        self.onAction = onAction
        outcome = nil
        hoverMargin = 12
        reduce = env.reduceMotion()
        geometry = geo

        let s = NoticeViewState(notice: n)
        s.onActivate = { [weak self] in self?.activate() }
        s.onDismiss = { [weak self] in self?.dismiss() }
        state = s
        let panel = makePanel(geo, state: s)
        window = panel
        env.orderFront(panel)

        await run(s)
        await retract(s, panel)
        state = nil
        window = nil
        return outcome ?? .expired
    }

    /// Recoge el aviso que esté en pantalla, por ejemplo al abrir la ventana.
    func dismiss() {
        guard isShowing, outcome == nil else { return }
        outcome = .dismissed
    }

    private func activate() {
        guard isShowing, outcome == nil, let n = state?.notice else { return }
        outcome = .activated
        if let a = n.action { onAction(a) }
    }

    private func makePanel(_ geo: NotchGeometry, state: NoticeViewState) -> NSPanel {
        let panel = NoticeMotion.panel(geo.windowFrame, behavior: [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle])
        let host = NoticeHostingView(rootView: NoticeView(state: state, notch: geo.notch))
        host.sizingOptions = []
        host.onSwipeUp = { [weak self] in self?.dismiss() }
        panel.contentView = host
        panel.setFrame(geo.windowFrame, display: false)
        return panel
    }

    private func run(_ s: NoticeViewState) async {
        // El saludo mira, se pone contento un momento si todo va bien, y vuelve a mirar.
        let n = s.notice, face = n.kind == .greeting ? EyePose.look : EyePose.face(n.face)
        await wait(0.03)
        animate(spring) { s.isOut = true }
        await wait(0.16)
        // El saludo empieza dormido: abre los ojos, parpadea dos veces y entonces habla.
        if n.kind == .greeting {
            animate(eyeSpring) { s.eyes = .asleep }
            await wait(0.75)
            animate(eyeSpring) { s.eyes = .look }
            await wait(0.3)
            await blink(s)
            await wait(0.14)
        }
        guard outcome == nil else { return }
        animate(eyeSpring) { s.eyes = face }
        withAnimation(.easeOut(duration: 0.2)) { s.showsText = true }
        env.announce(Self.spoken(n))
        await wait(0.55)
        await blink(s)

        if n.kind == .greeting {
            if outcome == nil, n.face == .happy { animate(eyeSpring) { s.eyes = .happy } }
            await wait(0.6)
            await wait(1.1, holding: true)
            if outcome == nil { animate(eyeSpring) { s.eyes = face } }
            await wait(0.35)
            await blink(s)
            await wait(2.2, holding: true)
        } else {
            let gaze = Self.gaze(n.kind)
            if outcome == nil { animate(eyeSpring) { s.eyes = face.gazing(gaze.x, gaze.y) } }
            await wait(0.45)
            await wait(1.3, holding: true)
            if outcome == nil { animate(eyeSpring) { s.eyes = face } }
            await wait(0.3)
            await blink(s)
            await wait(1.4, holding: true)
        }
    }

    private func retract(_ s: NoticeViewState, _ panel: NSPanel) async {
        if outcome == .activated {
            animate(eyeSpring) { s.eyes = .happy }
            await env.sleep(0.45)
        }
        withAnimation(.easeOut(duration: 0.12)) { s.showsText = false; s.isHovering = false }
        animate(eyeSpring) { s.eyes = .dots }
        await env.sleep(0.1)
        animate(.spring(response: 0.36, dampingFraction: 0.9)) { s.isOut = false }
        await env.sleep(0.45)
        env.orderOut(panel)
        panel.contentView = nil
        // Un respiro antes de que pueda salir otro.
        await env.sleep(0.15)
    }

    /// Espera en pasos cortos y se corta en cuanto hay resultado. Con `holding`, el puntero encima retiene el aviso, pero como mucho 12 s en total.
    private func wait(_ seconds: Double, holding: Bool = false) async {
        var left = seconds
        while left > 0.001, outcome == nil {
            await env.sleep(0.05)
            if Task.isCancelled { outcome = outcome ?? .dismissed; return }
            if env.isScreenLocked() { outcome = outcome ?? .notShown; return }
            if let n = state?.notice, env.now() >= n.expires { outcome = outcome ?? .expired; return }
            let over = isPointerOver
            if state?.isHovering != over { withAnimation(.easeOut(duration: 0.15)) { state?.isHovering = over } }
            if holding, over, hoverMargin > 0.001 { hoverMargin -= 0.05 } else { left -= 0.05 }
        }
    }

    private var isPointerOver: Bool {
        guard let g = geometry, state?.isOut == true else { return false }
        let p = env.pointer(), f = g.windowFrame
        return abs(p.x - f.midX) < NotchGeometry.width / 2 && p.y > f.maxY - g.notch.height - NotchGeometry.bodyHeight && p.y <= f.maxY + 1
    }

    private var spring: Animation { NoticeMotion.spring }
    private var eyeSpring: Animation { NoticeMotion.eyes }

    private func animate(_ a: Animation, _ change: () -> Void) {
        NoticeMotion.animate(a, reduce: reduce, change)
    }

    private func blink(_ s: NoticeViewState) async {
        guard !reduce, outcome == nil else { return }
        await NoticeMotion.blink(sleep: env.sleep) { s.eyesClosed = $0 }
    }

    static func gaze(_ kind: Notice.Kind) -> (x: Double, y: Double) {
        switch kind {
        case .greeting: return (0, 0)
        case .leaveSoon: return (5, -4)
        case .problem: return (2, 1)
        case .dueSoon, .mail, .course: return (5, 1)
        }
    }

    static func spoken(_ n: Notice) -> String {
        [n.title, n.detail].filter { !$0.isEmpty }
            .map { $0.hasSuffix(".") || $0.hasSuffix("?") ? $0 : $0 + "." }
            .joined(separator: " ")
    }
}
