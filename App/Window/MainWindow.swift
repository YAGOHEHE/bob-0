import AppKit
import NimbusCore
import SwiftUI

/// Esc llega aquí cuando ninguna vista lo ha querido para sí.
final class AppWindow: NSWindow {
    var onCancel: () -> Void = {}
    override func cancelOperation(_ sender: Any?) { onCancel() }

    // Con texto a medias (chino, japonés…) las teclas son primero del método de entrada: elegir entre candidatos con las flechas
    // cambiaba de día en Semana, y Esc podía irse de la pantalla en vez de quitar lo que se estaba escribiendo.
    override func performKeyEquivalent(with event: NSEvent) -> Bool { compose(event) || super.performKeyEquivalent(with: event) }
    override func sendEvent(_ event: NSEvent) { if !compose(event) { super.sendEvent(event) } }

    private func compose(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, !event.modifierFlags.contains(.command),
              let editor = firstResponder as? NSTextView, editor.hasMarkedText() else { return false }
        return editor.inputContext?.handleEvent(event) == true
    }
}

/// La ventana de la app: su forma, cuándo se ve y su menú.
@MainActor final class MainWindow: NSObject, NSWindowDelegate, NSMenuItemValidation {
    /// Lo que toca de la app y de la pantalla. Aparte para probar sin enseñar nada.
    @MainActor struct Host {
        var setPolicy: (NSApplication.ActivationPolicy) -> Void = { NSApp.setActivationPolicy($0) }
        var activate: () -> Void = { NSApp.activate() }
        var isActive: () -> Bool = { NSApp.isActive }
        var present: (NSWindow) -> Void = { $0.makeKeyAndOrderFront(nil) }
        /// En pantalla completa, esconderla dejaría su espacio vacío a la vista: se cierra.
        var dismiss: (NSWindow) -> Void = { $0.styleMask.contains(.fullScreen) ? $0.close() : $0.orderOut(nil) }
        /// La barra de menús está llena y el icono no cabe: sin él, el Dock es la única forma de volver a la app.
        var isIconHidden: () -> Bool = { false }
        /// Ha empezado o ha dejado de verse.
        var sightChanged: (Bool) -> Void = { _ in }
        /// Lo que tarda en irse de la pantalla al cerrarla.
        var closing: Duration = .milliseconds(400)
        /// Ya se puede salir, tras haber pedido esperar.
        var finishQuitting: () -> Void = { NSApp.reply(toApplicationShouldTerminate: true) }
        /// Ajustes o la guía siguen abiertos.
        var hasOthers: (NSWindow) -> Bool = { main in NSApp.windows.contains { $0 !== main && $0.styleMask.contains(.titled) && ($0.isVisible || $0.isMiniaturized) } }
        var state: (NSWindow) -> State = {
            State(isVisible: $0.isVisible, isMiniaturized: $0.isMiniaturized, isKey: $0.isKeyWindow, isUncovered: $0.occlusionState.contains(.visible))
        }
    }

    struct State: Equatable {
        var isVisible = false, isMiniaturized = false, isKey = false, isUncovered = false
        /// De verdad a la vista: ni escondida, ni en el Dock, ni tapada del todo.
        var isInSight: Bool { isVisible && !isMiniaturized && isUncovered }
    }

    static let minimumSize = NSSize(width: 400, height: 520)
    static let firstSize = NSSize(width: 900, height: 640)
    /// La barra de arriba, con los tres botones centrados en ella.
    static let barHeight: CGFloat = 52
    static let firstButtonX: CGFloat = 19, buttonStep: CGFloat = 20

    let window: AppWindow
    private let stage: NSHostingController<StageView>
    private let model: WindowModel
    private let host: Host
    private var observers: [NSObjectProtocol] = []
    private var isShown = false
    private var isRegular = false

    init(model: WindowModel, autosaveName: String? = "MainWindow", host: Host? = nil) {
        self.model = model
        self.host = host ?? Host()
        stage = NSHostingController(rootView: StageView(model: model))
        window = AppWindow(contentRect: NSRect(origin: .zero, size: Self.firstSize), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                           backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.titlebarAppearsTransparent = true
        // No se ve, pero sale en Mission Control y en el menú Ventana.
        window.titleVisibility = .hidden
        window.title = AppName.text
        window.contentMinSize = Self.minimumSize
        window.onCancel = { [weak model] in model?.back() }
        window.delegate = self

        // La ventana manda sobre su tamaño, y el contenido llega hasta arriba.
        stage.sizingOptions = []
        stage.safeAreaRegions = []
        let root = NSViewController()
        root.view = NSView(frame: NSRect(origin: .zero, size: Self.firstSize))
        root.addChild(stage)
        window.contentViewController = root
        window.setContentSize(Self.firstSize)
        window.center()
        // Recupera el tamaño y el sitio guardados, si los hay.
        if let autosaveName { window.setFrameAutosaveName(autosaveName) }

        // AppKit recoloca los botones cuando le parece: se vuelven a poner.
        if let box = window.standardWindowButton(.closeButton)?.superview?.superview {
            for view in [box] + [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap({ window.standardWindowButton($0) }) {
                view.postsFrameChangedNotifications = true
                observers.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: view, queue: nil) { [weak self] _ in
                    MainActor.assumeIsolated { self?.layoutTitleBar() }
                })
            }
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: nil) { [weak self] note in
            let closing = note.object as AnyObject?
            // Al recibirlo la que se cierra aún cuenta como visible.
            MainActor.assumeIsolated { if closing !== self?.window { Task { self?.settlePolicy() } } }
        })
        observe()
        layoutTitleBar()
    }

    // MARK: Enseñar y esconder

    var isInFront: Bool {
        let state = host.state(window)
        return state.isInSight && state.isKey && host.isActive()
    }

    func show() {
        isShown = true
        isRegular = true
        host.setPolicy(.regular)
        if window.isMiniaturized { window.deminiaturize(nil) }
        // Antes de ponerla delante, para que no se vea un instante lo de antes.
        model.windowDidOpen()
        putStage()
        host.present(window)
        layoutTitleBar()
        host.activate()
        updateSight()
    }

    /// El icono de la barra: si estaba delante se esconde; si no, pasa delante.
    func toggle() { if isInFront { hide() } else { show() } }

    func hide() {
        host.dismiss(window)
        didClose()
    }

    /// Salir en los 5 s de deshacer dejaba la respuesta sin enviar y sin decirlo, y en mitad del envío, con la duda de si salió.
    /// Se espera a que acabe; «Deshacer» sigue valiendo mientras tanto.
    func quit() -> NSApplication.TerminateReply {
        guard model.isSendingReply else { return .terminateNow }
        Task {
            while model.isSendingReply { try? await Task.sleep(for: .milliseconds(100)) }
            host.finishQuitting()
        }
        return .terminateLater
    }

    private func didClose() {
        isShown = false
        model.windowDidClose()
        settlePolicy()
        setInSight(false)
        Task {
            try? await Task.sleep(for: host.closing)
            if !isShown { stage.view.removeFromSuperview() }
        }
    }

    /// La escena solo está puesta con la ventana abierta: el fondo y los dos puntos de la hora se mueven siempre, y con la
    /// ventana cerrada o escondida seguían gastando un 7 % de procesador. Fuera de la ventana se paran y no se pierde nada.
    private func putStage() {
        guard stage.view.superview == nil, let root = window.contentView else { return }
        stage.view.frame = root.bounds
        stage.view.autoresizingMask = [.width, .height]
        root.addSubview(stage.view)
        window.recalculateKeyViewLoop()
    }
    var hasStage: Bool { stage.view.window != nil }

    /// Al arrancar y cada vez que el icono de la barra cambia de sitio.
    func iconDidMove() {
        guard host.isIconHidden() else { return settlePolicy() }
        guard !isRegular else { return }
        isRegular = true
        host.setPolicy(.regular)
    }

    /// Sin ventana la app es solo el icono de la barra, si se ve. Con Ajustes abiertos todavía no: se irían detrás de todo y sin menú.
    private func settlePolicy() {
        guard isRegular, !isShown, !host.hasOthers(window), !host.isIconHidden() else { return }
        isRegular = false
        host.setPolicy(.accessory)
    }

    func updateSight() { setInSight(host.state(window).isInSight) }

    private func setInSight(_ inSight: Bool) {
        guard model.app.isWindowInSight != inSight else { return }
        model.app.isWindowInSight = inSight
        model.setInSight(inSight)
        host.sightChanged(inSight)
    }

    func windowWillClose(_ notification: Notification) { didClose() }
    func windowDidChangeOcclusionState(_ notification: Notification) { updateSight() }
    func windowDidMiniaturize(_ notification: Notification) { updateSight() }
    func windowDidDeminiaturize(_ notification: Notification) { updateSight() }
    func windowDidResize(_ notification: Notification) { layoutTitleBar() }
    func windowDidExitFullScreen(_ notification: Notification) { layoutTitleBar() }
    func windowDidBecomeKey(_ notification: Notification) { layoutTitleBar() }

    // MARK: Forma

    /// La barra de sistema mide 28 y no deja mover los botones más abajo: se agranda ella. Una barra de herramientas
    /// también lo haría, pero se quedaría con los clics de todo lo que hay arriba.
    func layoutTitleBar() {
        guard !window.styleMask.contains(.fullScreen),
              let close = window.standardWindowButton(.closeButton), let box = close.superview?.superview else { return }
        var frame = box.frame
        frame.size.height = Self.barHeight
        frame.origin.y = window.frame.height - Self.barHeight
        if box.frame != frame { box.frame = frame }
        for (i, type) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
            guard let button = window.standardWindowButton(type) else { continue }
            let origin = NSPoint(x: Self.firstButtonX + CGFloat(i) * Self.buttonStep, y: (Self.barHeight - button.frame.height) / 2)
            if button.frame.origin != origin { button.setFrameOrigin(origin) }
        }
    }

    static func appearanceName(for look: AppSettings.Look) -> NSAppearance.Name? {
        switch look {
        case .automatic: nil
        case .color: .darkAqua
        case .light: .aqua
        }
    }

    private func observe() {
        withObservationTracking { apply() } onChange: { [weak self] in Task { @MainActor in self?.observe() } }
    }

    private func apply() {
        window.appearance = Self.appearanceName(for: model.app.settings.look).flatMap { NSAppearance(named: $0) }
        // Cambiar el aspecto devuelve algún botón a su sitio de fábrica, y sin avisar.
        layoutTitleBar()
    }

    // MARK: Menú

    func mainMenu() -> NSMenu {
        let main = NSMenu()
        @discardableResult func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            main.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
            return menu
        }
        func item(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil, tag: Int = 0) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            item.tag = tag
            item.speakName()
            return item
        }
        submenu(AppName.text, [
            item("Acerca de \(AppName.text)", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Ajustes…", #selector(openSettings), ",", target: self),
            .separator(),
            item("Ocultar \(AppName.text)", #selector(NSApplication.hide(_:)), "h"),
            item("Ocultar otras", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Mostrar todo", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Salir de \(AppName.text)", #selector(NSApplication.terminate(_:)), "q"),
        ])
        submenu("Edición", [
            item("Deshacer", Selector(("undo:")), "z"), item("Rehacer", Selector(("redo:")), "Z"), .separator(),
            item("Cortar", #selector(NSText.cut(_:)), "x"), item("Copiar", #selector(NSText.copy(_:)), "c"),
            item("Pegar", #selector(NSText.paste(_:)), "v"), item("Seleccionar todo", #selector(NSText.selectAll(_:)), "a"),
        ])
        submenu("Ver", Screen.tabs.enumerated().map { i, screen in item(screen.title, #selector(goToTab(_:)), "\(i + 1)", target: self, tag: i) } + [
            .separator(),
            item("Preguntar", #selector(ask), "k", target: self),
            item("Actualizar", #selector(refresh), "r", target: self),
            // Sin destino: primero lo recibe quien tenga el foco, y si no lo quiere, la ventana.
            item("Volver", #selector(NSResponder.cancelOperation(_:)), "\u{1b}", []),
            .separator(),
            item("Pantalla completa", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        NSApp.windowsMenu = submenu("Ventana", [
            item("Minimizar", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            item("Cerrar", #selector(NSWindow.performClose(_:)), "w"),
            .separator(),
            item("Traer todo al frente", #selector(NSApplication.arrangeInFront(_:))),
        ])
        NSApp.helpMenu = submenu("Ayuda", [item("Cómo conectar Google", #selector(openGuide), target: self)])
        return main
    }

    @objc func goToTab(_ sender: NSMenuItem) {
        show()
        model.go(Screen.tabs[sender.tag])
    }
    @objc func ask() {
        show()
        model.ask()
    }
    @objc func refresh() { Task { await model.app.refresh() } }
    @objc func openSettings() { model.app.onOpenSettings(nil) }
    @objc func openGuide() { model.app.openGuide() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(goToTab(_:)), #selector(ask): model.screen != .start
        case #selector(refresh):
            (model.app.connection == .connected || model.app.connection == .needsReconnect) && !model.app.isRefreshing && model.app.snapshot?.isSample != true
        default: true
        }
    }
}

extension NSMenuItem {
    /// VoiceOver leería «Bob guion cero».
    func speakName() {
        if title.contains(AppName.text) { setAccessibilityLabel(title.replacingOccurrences(of: AppName.text, with: AppName.spoken)) }
    }
}

private extension WindowModel {
    /// Una respuesta de verdad que aún no ha terminado de salir.
    var isSendingReply: Bool {
        switch sending {
        case .holding(let mailID), .sending(let mailID): !mailID.hasPrefix(SampleData.idPrefix)
        default: false
        }
    }
}
