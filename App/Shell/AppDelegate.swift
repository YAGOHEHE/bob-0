import AppKit
import Carbon
import NimbusCore
import SwiftUI

/// La barra de menús y las ventanas: la principal, los ajustes y la guía.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model: AppModel
    private let startsWithSample: Bool
    private var statusItem: NSStatusItem?
    private var mainWindow: MainWindow?
    private var settingsWindow: NSWindow?
    private var guideWindow: NSWindow?
    private var isReady = false
    private var wantsWindow = false
    private var windowModel: WindowModel?
    /// El enlace que ha llegado antes de haber ventana.
    private var pendingLink: WidgetLink?
    private var iconCheck: Task<Void, Never>?
    private var mascot: MascotLink?

    init(model: AppModel, sample: Bool) {
        self.model = model
        startsWithSample = sample
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.imagePosition = .imageLeading
        statusItem = item

        // Antes de arrancar: la ventana tiene que enterarse de lo que pase con la cuenta desde el principio.
        let windowModel = WindowModel(app: model)
        self.windowModel = windowModel
        var host = MainWindow.Host()
        host.isIconHidden = { [weak item] in
            guard let window = item?.button?.window else { return false }
            return StatusIcon.isHidden(window.frame, rightOfNotch: window.screen?.auxiliaryTopRightArea)
        }
        let mascot = MascotLink(model: model, environment: MascotEnvironment())
        mascot.controller.onOpen = { [weak self] in self?.showWindow() }
        mascot.controller.menu = { [weak self] in self?.mascotMenu() }
        model.environment.connectMascot(mascot.controller)
        self.mascot = mascot
        host.sightChanged = { [weak mascot] in mascot?.controller.isAppOnScreen = $0 }
        let main = MainWindow(model: windowModel, host: host)
        mainWindow = main
        NSApp.mainMenu = main.mainMenu()

        model.onOpenWindow = { [weak self] in self?.showWindow() }
        model.isWindowInFront = { [weak main] in main?.isInFront == true }
        model.onGreetInWindow = { [weak windowModel] in windowModel?.greet($0) }
        model.onOpenSettings = { [weak self] in self?.showSettings($0) }
        model.onOpenGuide = { [weak self] in self?.showGuide($0) }
        model.onNeedsSetup = { [weak self] in self?.showWindow() }
        if let pendingLink { windowModel.open(pendingLink) }
        pendingLink = nil
        MacTransfer.sweep()
        model.start()
        if startsWithSample { model.showSample() }
        mascot.start()
        observe()
        isReady = true
        if wantsWindow || !Self.startedWithMac(NSAppleEventManager.shared().currentAppleEvent) { showWindow() }
        watchIcon()
    }

    /// Quien abre la app quiere verla. Si la abre el Mac al iniciar la sesión, se queda en su icono.
    static func startedWithMac(_ event: NSAppleEventDescriptor?) -> Bool {
        event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let link = urls.lazy.compactMap(WidgetLink.init).first else { return }
        guard isReady else {
            wantsWindow = true
            pendingLink = link
            return
        }
        showWindow()
        windowModel?.open(link)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { mainWindow?.quit() ?? .terminateNow }

    /// Llega cuando ya se sale de verdad, después de esperar a la respuesta que estuviera saliendo.
    func applicationWillTerminate(_ notification: Notification) {
        mascot?.stop()
        MacTransfer.sweep()
        model.environment.leaveNotices()
    }

    /// Con la app oculta la ventana no cambia de estado por sí sola.
    func applicationDidHide(_ notification: Notification) { mainWindow?.updateSight() }
    func applicationDidUnhide(_ notification: Notification) { mainWindow?.updateSight() }

    private func showWindow() { mainWindow?.show() }

    // MARK: Icono

    /// Otros iconos, otra pantalla: el sitio cambia en cualquier momento.
    private func watchIcon() {
        let center = NotificationCenter.default
        for (name, object) in [(NSWindow.didMoveNotification, statusItem?.button?.window as AnyObject?), (NSApplication.didChangeScreenParametersNotification, nil)] {
            center.addObserver(self, selector: #selector(iconMoved), name: name, object: object)
        }
        iconMoved()
    }

    /// El sistema tarda un momento en colocarlo.
    @objc private func iconMoved() {
        iconCheck?.cancel()
        iconCheck = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.mainWindow?.iconDidMove() }
        }
    }

    /// El botón derecho del Dock ofrece lo mismo que el del icono.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { actions() }

    /// El botón derecho del icono de la barra.
    func statusMenu(offersMascot: Bool = true) -> NSMenu {
        let menu = actions(offersMascot: offersMascot)
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "Salir de \(AppName.text)", action: #selector(quit), keyEquivalent: "")
        quit.target = self
        quit.speakName()
        return menu
    }

    /// El de la mascota: el mismo, con «Esconder la mascota» aparte al final y no en medio.
    func mascotMenu() -> NSMenu {
        let menu = statusMenu(offersMascot: false)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Esconder la mascota", action: #selector(toggleMascot), keyEquivalent: "").target = self
        return menu
    }

    private func observe() {
        withObservationTracking { updateIcon() } onChange: { [weak self] in Task { @MainActor in self?.observe() } }
    }

    private func updateIcon() {
        guard let button = statusItem?.button else { return }
        let now = Date()
        let pose = StatusIcon.pose(plan: model.plan, connection: model.connection, isRefreshing: model.isRefreshing,
                                   isSample: model.snapshot?.isSample == true, mutedUntil: model.settings.mutedUntil, now: now)
        button.image = StatusIcon.image(pose)
        button.title = StatusIcon.countdown(model.snapshot, now: now) ?? ""
        func label(_ name: String) -> String { model.plan.map { "\(name): \($0.headline)" } ?? name }
        button.setAccessibilityLabel([label(model.settings.spokenCharacterName), StatusIcon.spokenCountdown(model.snapshot, now: now)].compactMap { $0 }.joined(separator: ", "))
        button.toolTip = label(model.settings.characterName)
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true { showMenu() }
        else { mainWindow?.toggle() }
    }

    private func showMenu() {
        guard let statusItem else { return }
        statusItem.menu = statusMenu()
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func actions(offersMascot: Bool = true) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector, enabled: Bool = true) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled
            item.speakName()
        }
        let connected = model.connection == .connected || model.connection == .needsReconnect
        add("Abrir \(AppName.text)", #selector(openWindow))
        add("Actualizar", #selector(refresh), enabled: connected && !model.isRefreshing && model.snapshot?.isSample != true)
        if let until = model.settings.mutedUntil, until > Date() { add("Quitar silencio", #selector(unmute)) }
        else { add("Silenciar 1 hora", #selector(mute)) }
        if offersMascot { add(model.settings.mascot ? "Esconder la mascota" : "Enseñar la mascota", #selector(toggleMascot)) }
        add("Ajustes…", #selector(openSettings))
        return menu
    }

    @objc private func openWindow() { showWindow() }
    @objc private func refresh() { Task { await model.refresh() } }
    @objc private func mute() { model.mute(for: 60) }
    @objc private func unmute() { model.mute(for: nil) }
    @objc private func openSettings() { showSettings(nil) }
    @objc private func toggleMascot() { model.settings.mascot.toggle() }
    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: Ajustes

    private func showSettings(_ tab: SettingsTab?) {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: SettingsView.size), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: SettingsView(model: model, tab: tab ?? .general))
            window.title = "Ajustes de \(AppName.text)"
            window.setContentSize(SettingsView.size)
            window.center()
            settingsWindow = window
        } else if let tab {
            // Otra identidad para que la vista empiece en la pestaña pedida.
            settingsWindow?.contentViewController = NSHostingController(rootView: SettingsView(model: model, tab: tab).id(UUID()))
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: Guía

    private func showGuide(_ section: GuideSection) {
        let controller = NSHostingController(rootView: GuideView(section: section))
        if guideWindow == nil {
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: GuideView.size), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.title = "Conectar con Google"
            window.center()
            guideWindow = window
        }
        guideWindow?.contentViewController = controller
        guideWindow?.setContentSize(GuideView.size)
        NSApp.activate()
        guideWindow?.makeKeyAndOrderFront(nil)
    }
}
