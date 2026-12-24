import AppKit
import NimbusCore
import SwiftUI

/// Bob-0 suelto por el escritorio: su ventana, dónde está y lo que hace. Las cuentas, en `MascotSpot`.
@MainActor final class MascotController {
    enum Standing: Equatable {
        /// Sin ventana: apagada, pantalla bloqueada, la ventana de la app a la vista...
        case gone
        /// En su sitio del escritorio. `covered`: tapada por algo, parada del todo.
        case desk(covered: Bool)
        case above
        /// Esperando a que esa ventana lleve un rato quieta.
        case settling(FrontWindow)
        case peek(FrontWindow)
    }

    private enum Clock { case tick, settle, watch, duck, speech, wake, follow }
    private enum Monitor { case move, drag }
    private struct Speech {
        var notice: Notice
        var view: NSView
        var onAction: (Notice.Action) -> Void
        var start: Date
        var done: CheckedContinuation<NoticeOutcome?, Never>
    }
    private struct Drag { var from, grab: CGPoint; var moved = false }

    static let duckTime = 0.12, stillTime = 0.5, lift: CGFloat = 10

    var onOpen: () -> Void = {}
    /// El mismo menú que el icono de la barra, con «Esconder la mascota».
    var menu: () -> NSMenu? = { nil }
    var mood: MascotMood = .awake { didSet { if mood != oldValue { applyMood() } } }
    /// La ventana de Bob-0 se ve.
    var isAppOnScreen = false { didSet { if isAppOnScreen != oldValue { evaluate() } } }

    let persona = Persona()
    private let env: MascotEnvironment
    private let view = MascotViewModel()
    private var isOn = false
    private var front = MascotFront.peek
    private var look = AppSettings.Look.automatic
    private var memory = MascotMemory()
    private(set) var panel: MascotPanel?
    private(set) var standing = Standing.gone
    /// La cabeza, en la pantalla, y la pantalla en la que está.
    private(set) var head = CGRect.zero
    private var screen: MascotScreen?
    private var speech: Speech?
    private var drag: Drag?
    private var placed: MascotSpot.Layout?
    private var isNear = false
    private var timers: [Clock: MascotEnvironment.Cancel] = [:]
    private var monitors: [Monitor: MascotEnvironment.Cancel] = [:]
    private var signals: MascotEnvironment.Cancel?
    private var screensOff = false
    private var isDucking = false
    private var stillSince = Date.distantPast
    private var lastMove = Date.distantPast, lastDragLook = Date.distantPast
    private var followed = CGPoint.zero
    private var isHoverAwake = false
    private var nextSmile = Date.distantPast

    init(environment: MascotEnvironment) { env = environment }

    private var content: MascotContentView? { panel?.contentView as? MascotContentView }
    /// A la vista: se mueve, mira y puede hablar.
    var isInSight: Bool { view.isInSight }
    /// Para las pruebas: nada en marcha.
    var runningTimers: Int { timers.count }
    var runningMonitors: Int { monitors.count + (signals == nil ? 0 : 1) }

    // MARK: Encender y apagar

    func update(isOn: Bool, front: MascotFront, look: AppSettings.Look) {
        let changed = front != self.front
        self.front = front
        self.look = look
        panel?.appearance = MainWindow.appearanceName(for: look).flatMap { NSAppearance(named: $0) }
        guard isOn else { return stop() }
        if !self.isOn {
            self.isOn = true
            memory = env.load()
            signals = env.observe { [weak self] in self?.receive($0) }
            monitors[.drag] = env.watchMouse([.leftMouseDragged, .leftMouseUp]) { [weak self] in self?.mouseElsewhere($0) }
            nextSmile = env.now().addingTimeInterval(20)
            applyMood()
            tick()
        } else if changed {
            evaluate()
        }
    }

    /// Al salir de la app.
    func stop() {
        isOn = false
        finish(.dismissed)
        for cancel in timers.values { cancel() }
        timers = [:]
        for cancel in monitors.values { cancel() }
        monitors = [:]
        signals?()
        signals = nil
        drag = nil
        isDucking = false
        isHoverAwake = false
        standing = .gone
        setInSight(false)
        if let panel {
            env.hide(panel)
            panel.contentView = nil
            panel.close()
        }
        panel = nil
        placed = nil
        isNear = false
    }

    // MARK: Habla

    /// Lo dice ella. Nil: no está a la vista, o la tapan antes de la mitad; que lo diga otro.
    func say(_ n: Notice, onAction: @escaping (Notice.Action) -> Void) async -> NoticeOutcome? {
        guard isInSight, !isDucking, drag == nil, panel != nil else { return nil }
        // Dos a la vez no: el segundo se queda sin ver.
        guard speech == nil, n.expires > env.now() else { return .notShown }
        guard layout(bubble: MascotBubble.size(n), lift: Self.lift) != nil else { return nil }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                if Task.isCancelled { return done.resume(returning: .dismissed) }
                begin(n, onAction: onAction, done: done)
            }
        } onCancel: {
            Task { @MainActor [weak self] in if self?.speech?.notice.id == n.id { self?.finish(.dismissed) } }
        }
    }

    func dismiss() { finish(.dismissed) }

    /// Mira hacia la muesca, donde está saliendo el aviso: puede no estar en la pantalla principal.
    func glance(for seconds: Double) {
        guard isInSight, speech == nil, let panel, let notch = env.notch() else { return }
        persona.look(at: CGPoint(x: notch.x - panel.frame.minX, y: panel.frame.maxY - notch.y), for: seconds)
    }

    private func begin(_ n: Notice, onAction: @escaping (Notice.Action) -> Void, done: CheckedContinuation<NoticeOutcome?, Never>) {
        let host = NSHostingView(rootView: MascotBubble(notice: n).padding(MascotSpot.bubbleShadow))
        host.sizingOptions = []
        speech = Speech(notice: n, view: host, onAction: onAction, start: env.now(), done: done)
        arrange()
        if !env.reduceMotion() { content?.slide(from: -Self.lift, to: 0, duration: 0.2) }
        if mood == .asleep { wakeUp() }
        if let box = panelHead { persona.look(at: CGPoint(x: box.midX, y: box.minY + box.width * 0.463), for: 12) }
        env.announce(NotchPresenter.spoken(n))
        schedule(.speech, 0.1) { [weak self] in self?.listen() }
    }

    /// 5 s; con el puntero encima espera, hasta 12.
    private func listen() {
        guard let s = speech else { return }
        let now = env.now(), passed = now.timeIntervalSince(s.start)
        if env.isScreenLocked() { return finish(.notShown) }
        if now >= s.notice.expires || passed >= 12 || (passed >= 5 && !isPointerOver) { return finish(.expired) }
        schedule(.speech, 0.1) { [weak self] in self?.listen() }
    }

    private func activate() {
        guard let s = speech else { return }
        // Sin acción, como en Atoll: se abre la ventana.
        s.onAction(s.notice.action ?? .openWindow)
        finish(.activated)
    }

    /// Algo ajeno corta el aviso. Visto la mitad de sus 5 s, ya está dicho; si no, nil: que salga en la ventana propia.
    private func interrupt() {
        guard let s = speech else { return }
        finish(env.now().timeIntervalSince(s.start) >= 2.5 ? .expired : nil)
    }

    /// El único sitio que reanuda la espera: quitar el aviso antes de reanudar es lo que impide hacerlo dos veces.
    private func finish(_ outcome: NoticeOutcome?) {
        guard let s = speech else { return }
        speech = nil
        timers[.speech]?()
        timers[.speech] = nil
        if isOn {
            persona.look(at: nil, for: 0)
            if mood == .asleep, !isHoverAwake { persona.sleep() }
            if standing != .gone, !isDucking {
                arrange()
                if !env.reduceMotion() { content?.slide(from: Self.lift, to: 0, duration: 0.2) }
            }
        }
        s.done.resume(returning: outcome)
    }

    // MARK: Dónde está

    private func receive(_ signal: MascotSignal) {
        switch signal {
        case .screensOff: screensOff = true
        case .screensOn: screensOff = false
        case .changed: break
        }
        evaluate()
        follow()
    }

    private func tick() {
        evaluate()
        guard isOn else { return }
        pointerMoved()
        follow()
        if mood == .happy, isInSight, env.now() >= nextSmile {
            nextSmile = env.now().addingTimeInterval(45)
            persona.smile(for: 2.4)
        }
        schedule(.tick, 1) { [weak self] in self?.tick() }
    }

    /// Mira lo que hay delante y decide dónde toca estar.
    func evaluate() {
        guard isOn, !isDucking else { return }
        let isOff = env.isScreenLocked() || screensOff
        if isOff || isAppOnScreen {
            if drag != nil { persona.look(at: nil, for: 0) }
            drag = nil
            return go(.gone, lost: isOff ? .notShown : .dismissed)
        }
        guard drag == nil else { return }
        guard let spot = MascotSpot.place(memory, screens: env.screens()) else { return go(.gone) }
        screen = spot.screen
        let windows = env.windows()
        let covered = MascotSpot.isCovered(MascotSpot.visible(spot.head, in: spot.screen.area), by: windows)
        let isFull = MascotSpot.isFullScreen(windows, on: spot.screen)
        switch front {
        case .behind: go(.desk(covered: covered || isFull))
        case .above: go(isFull ? .gone : .above)
        case .peek:
            if !covered {
                go(.desk(covered: false))
            } else if !isFull, let target = MascotSpot.peekTarget(windows, on: spot.screen, ownPID: env.ownPID, ratio: memory.ratio) {
                go(.peek(target))
            } else {
                go(.desk(covered: true))
            }
        }
    }

    /// `lost`: cómo acaba el aviso que hubiera. Nil: según lo que se haya visto.
    private func go(_ wanted: Standing, lost: NoticeOutcome? = nil) {
        func cut() { if let lost { finish(lost) } else { interrupt() } }
        if case .peek(let old) = standing, wanted != standing {
            cut()
            // Si la ventana se ha movido o cerrado, el borde ya no está: agacharse se vería en el aire.
            if wanted != .gone, env.window(old.number)?.frame == old.frame { return duck() }
            leave()
        }
        switch wanted {
        case .gone:
            cut()
            leave()
        case .peek(let window):
            if standing == .peek(window) { return arrange() }
            if standing == .settling(window) {
                if env.now().timeIntervalSince(stillSince) >= Self.stillTime { return rise(window) }
            } else {
                cut()
                leave()
                standing = .settling(window)
                stillSince = env.now()
            }
            schedule(.settle, 0.1) { [weak self] in self?.evaluate() }
        case .desk, .above:
            let before = standing
            standing = wanted
            let isCovered = wanted == .desk(covered: true)
            if isCovered { cut() }
            arrange()
            guard let panel else { return }
            setInSight(!isCovered)
            let isAppearing = before == .gone || isSettling(before)
            if isAppearing, !isCovered { appear() }
            if isAppearing || before != wanted { env.show(panel) }
        case .settling: break
        }
    }

    private func isSettling(_ s: Standing) -> Bool { if case .settling = s { true } else { false } }

    private func rise(_ window: FrontWindow) {
        standing = .peek(window)
        arrange()
        setInSight(true)
        guard let panel else { return }
        appear()
        env.show(panel)
        watch(window)
    }

    /// Sale de debajo del borde. Suelta en mitad del escritorio no hay borde, y con «Reducir movimiento» no se mueve: aparece.
    private func appear() {
        guard let content else { return }
        let isOnEdge = isPeeking || screen.map { head.minY < $0.area.minY } == true
        if env.reduceMotion() || !isOnEdge { return content.fadeIn() }
        content.slide(from: -(content.headRect.maxY), to: 0, duration: 0.3)
    }

    private func duck() {
        standing = .gone
        isDucking = true
        timers[.watch]?()
        timers[.watch] = nil
        if !env.reduceMotion(), let content { content.slide(from: 0, to: -content.headRect.maxY, duration: Self.duckTime) }
        schedule(.duck, env.reduceMotion() ? 0 : Self.duckTime) { [weak self] in
            guard let self else { return }
            isDucking = false
            leave()
            evaluate()
        }
    }

    private func leave() {
        standing = .gone
        for clock in [Clock.settle, .watch, .duck] { timers[clock]?(); timers[clock] = nil }
        isDucking = false
        if let panel { env.hide(panel) }
        // Al volver se coloca de nuevo, sin lo que quedara a medio mover.
        content?.head.layer?.removeAllAnimations()
        placed = nil
        setInSight(false)
    }

    /// Mientras se asoma, su ventana se mira más a menudo: con el teclado o un gestor de ventanas no hay ratón que avise.
    private func watch(_ window: FrontWindow) {
        schedule(.watch, 0.2) { [weak self] in
            guard let self, standing == .peek(window) else { return }
            if env.window(window.number)?.frame != window.frame { evaluate() }
            if standing == .peek(window) { watch(window) }
        }
    }

    // MARK: Su ventana

    /// Dónde va la cabeza, lo que no puede rebasar el panel y el panel que resulta.
    private func layout(bubble: CGSize?, lift: CGFloat) -> (head: CGRect, layout: MascotSpot.Layout)? {
        var rect: CGRect, clip: CGRect
        let screens = env.screens()
        if case .peek(let window) = standing, let screen {
            guard let peek = MascotSpot.peek(window.frame, ratio: memory.ratio, area: screen.area) else { return nil }
            rect = peek
            clip = CGRect(x: screen.area.minX, y: window.frame.maxY, width: screen.area.width, height: screen.area.maxY - window.frame.maxY)
        } else {
            guard let spot = MascotSpot.place(memory, screens: screens) else { return nil }
            rect = drag?.moved == true ? head : spot.head
            clip = (drag?.moved == true ? screen : spot.screen)?.area ?? spot.screen.area
        }
        let base = rect
        rect.origin.y += lift
        return MascotSpot.layout(head: rect, clip: clip, bubble: bubble).map { (base, $0) }
    }

    private func arrange() {
        let bubble = speech.map { MascotBubble.size($0.notice) }
        guard let result = layout(bubble: bubble, lift: speech == nil ? 0 : Self.lift) else { return interrupt() }
        let panel = panel ?? makePanel()
        head = result.head
        // Mientras habla va delante de todo: en el escritorio, cualquier ventana podría taparle el globo.
        let floating = speech != nil || standing == .above || isPeeking
        let level = floating ? NSWindow.Level.floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 3)
        if panel.level != level { panel.level = level }
        // Asomada, en Mission Control se quedaría flotando: `transient` la esconde allí.
        let behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, isPeeking ? .transient : .stationary, .ignoresCycle, .fullScreenNone]
        if panel.collectionBehavior != behavior { panel.collectionBehavior = behavior }
        guard let content else { return }
        // Cada segundo se vuelve a mirar: si nada cambia, ni se redibuja ni se corta lo que se esté moviendo.
        if panel.frame != result.layout.panel || placed != result.layout || content.bubble !== speech?.view {
            placed = result.layout
            content.place(result.layout, bubble: speech?.view)
            persona.move(to: .peek(result.layout.head), animated: false)
            panel.setFrame(result.layout.panel, display: false)
            content.layoutSubtreeIfNeeded()
        }
        updatePointer()
    }

    private var isPeeking: Bool { if case .peek = standing { true } else { false } }
    private var panelHead: CGRect? {
        guard let panel, let content else { return nil }
        return CGRect(x: content.headRect.minX, y: panel.frame.height - content.headRect.maxY, width: content.headRect.width, height: content.headRect.height)
    }

    private func makePanel() -> MascotPanel {
        let panel = MascotPanel(contentRect: CGRect(origin: head.origin, size: MascotSpot.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        // Ocultar Bob-0 (⌘H) esconde sus ventanas, no a la mascota.
        panel.canHide = false
        panel.animationBehavior = .none
        panel.ignoresMouseEvents = true
        panel.appearance = MainWindow.appearanceName(for: look).flatMap { NSAppearance(named: $0) }
        let host = NSHostingView(rootView: MascotHead(persona: persona, model: view))
        host.sizingOptions = []
        let content = MascotContentView(head: host)
        content.onDown = { [weak self] in self?.press() }
        content.onDrag = { [weak self] in self?.dragged() }
        content.onUp = { [weak self] in self?.release() }
        content.onRightClick = { [weak self] in self?.rightClick($0) }
        content.onSwipe = { [weak self] in self?.dismiss() }
        content.onHover = { [weak self] in self?.pointerMoved() }
        panel.contentView = content
        self.panel = panel
        return panel
    }

    private func setInSight(_ inSight: Bool) {
        view.isInSight = inSight
        persona.isOnScreen = inSight
        if inSight, monitors[.move] == nil {
            monitors[.move] = env.watchMouse([.mouseMoved]) { [weak self] _ in self?.pointerMoved() }
            // Puede volver debajo de un puntero quieto, y de eso no avisa nadie.
            updatePointer()
        } else if !inSight {
            monitors[.move]?()
            monitors[.move] = nil
            panel?.ignoresMouseEvents = true
            if isNear { persona.pointer(nil) }
            isNear = false
        }
        follow()
    }

    /// Con Bob-0 delante, el vigía global no ve el ratón y al local solo le llega parte: se mira diez veces por segundo.
    private func follow() {
        guard isInSight, env.isAppActive() else {
            timers[.follow]?()
            timers[.follow] = nil
            return
        }
        guard timers[.follow] == nil else { return }
        schedule(.follow, 0.1) { [weak self] in
            guard let self else { return }
            // Quieto no se repite: cada orden vuelve a dibujar el personaje.
            let p = env.pointer()
            if p != followed {
                followed = p
                pointerMoved()
            }
            follow()
        }
    }

    private func schedule(_ clock: Clock, _ seconds: Double, _ work: @escaping @MainActor () -> Void) {
        timers[clock]?()
        timers[clock] = env.after(seconds) { [weak self] in
            self?.timers[clock] = nil
            work()
        }
    }

    // MARK: Ratón

    private var isPointerOver: Bool {
        guard isInSight, let panel, let content else { return false }
        let p = env.pointer()
        return panel.frame.contains(p) && content.isTarget(CGPoint(x: p.x - panel.frame.minX, y: p.y - panel.frame.minY))
    }

    /// Fuera de la cabeza y del globo, los clics pasan a lo de debajo.
    private func updatePointer() {
        let ignores = !(drag != nil || isPointerOver)
        if panel?.ignoresMouseEvents != ignores { panel?.ignoresMouseEvents = ignores }
    }

    private func pointerMoved() {
        guard isInSight, let panel else { return }
        updatePointer()
        if mood == .asleep, !isHoverAwake, speech == nil, drag == nil, isPointerOver { hoverWake() }
        // Treinta veces por segundo bastan: la mirada va con muelle.
        let now = env.now()
        guard speech == nil, drag == nil, now.timeIntervalSince(lastMove) >= 1.0 / 30 else { return }
        lastMove = now
        let p = env.pointer()
        let near = hypot(p.x - head.midX, p.y - head.midY) < 500
        // Lejos no se le dice nada más que una vez: cada orden vuelve a dibujarlo.
        guard near || isNear else { return }
        isNear = near
        // Asomada no mira hacia abajo: la ventana le cortaría los ojos.
        let y = isPeeking ? max(p.y, head.midY) : p.y
        persona.pointer(near ? CGPoint(x: p.x - panel.frame.minX, y: panel.frame.maxY - y) : nil)
    }

    private func mouseElsewhere(_ type: NSEvent.EventType) {
        guard type == .leftMouseDragged else { return evaluate() }
        let now = env.now()
        guard now.timeIntervalSince(lastDragLook) >= 0.05 else { return }
        lastDragLook = now
        evaluate()
        pointerMoved()
    }

    private func press() {
        let p = env.pointer()
        drag = Drag(from: p, grab: CGPoint(x: p.x - head.minX, y: p.y - head.minY))
    }

    private func dragged() {
        guard var d = drag else { return }
        let p = env.pointer()
        if !d.moved {
            guard hypot(p.x - d.from.x, p.y - d.from.y) > 4 else { return }
            d.moved = true
            drag = d
            finish(.dismissed)
            // Al cogerla mira arriba y abre los ojos.
            wakeUp()
            if let box = panelHead { persona.look(at: CGPoint(x: box.midX, y: box.minY - 400), for: 1000) }
        }
        let screens = env.screens()
        if case .peek(let window) = standing, let screen {
            // Asomada, solo a lo ancho del borde.
            memory.ratio = MascotSpot.ratio(centerX: p.x - d.grab.x + MascotSpot.width / 2, in: window.frame)
            if let peek = MascotSpot.peek(window.frame, ratio: memory.ratio, area: screen.area) {
                memory.ratio = MascotSpot.ratio(centerX: peek.midX, in: window.frame)
            }
        } else if let under = MascotSpot.screen(at: p, in: screens) {
            screen = under
            head = MascotSpot.fit(CGPoint(x: p.x - d.grab.x, y: p.y - d.grab.y), in: under.area)
        }
        arrange()
    }

    private func release() {
        guard let d = drag else { return }
        guard d.moved else {
            drag = nil
            updatePointer()
            if speech != nil { activate() } else { onOpen() }
            return
        }
        if !isPeeking, let screen {
            memory.screen = screen.id
            memory.spots[screen.id] = MascotSpot.spot(head, in: screen.area)
        }
        drag = nil
        env.save(memory)
        persona.look(at: nil, for: 0)
        persona.blink()
        if mood == .asleep { persona.sleep() }
        arrange()
        evaluate()
    }

    private func rightClick(_ event: NSEvent) {
        if speech != nil { return dismiss() }
        guard let content, let menu = menu() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: content)
    }

    // MARK: Ánimo

    private func applyMood() {
        isHoverAwake = false
        timers[.wake]?()
        timers[.wake] = nil
        persona.content(mood == .happy)
        persona.worry(mood == .worried)
        if mood == .asleep { persona.sleep() } else { wakeUp() }
    }

    private func wakeUp() {
        Task { [weak self] in
            // Puede haberse vuelto a dormir antes de empezar.
            guard let self, mood != .asleep || isHoverAwake || speech != nil || drag != nil else { return }
            await persona.wake()
        }
    }

    private func hoverWake() {
        isHoverAwake = true
        wakeUp()
        schedule(.wake, 10) { [weak self] in
            guard let self else { return }
            isHoverAwake = false
            if mood == .asleep, speech == nil, drag == nil { persona.sleep() }
        }
    }
}
