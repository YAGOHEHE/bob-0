import AudioToolbox
import NimbusCore
import Observation
import SwiftUI
import UIKit

/// El modo reloj en marcha: mira el cargador, el giro y la hora, y cuida de la pantalla y del brillo.
@MainActor @Observable final class ClockController {
    private(set) var gate = ClockGate()
    private(set) var content = ClockContent()
    private(set) var isTrayUp = false
    /// El párpado mientras parpadea.
    private(set) var blink: Double?
    /// Ocupa la pantalla entera y en apaisado: sin eso no hay modo reloj, ni su botón.
    private(set) var fits = false
    var isOn: Bool { gate.isOn }

    @ObservationIgnored private let window: WindowModel
    /// Hay algo encima que no conviene tapar.
    @ObservationIgnored var isCovered: () -> Bool = { false }
    /// Al entrar y al salir. Con el reloj delante, lo de debajo se para como con la ventana tapada en el Mac.
    @ObservationIgnored var onChange: () -> Void = {}
    /// Lo que hay que deshacer al salir está hecho.
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var isPluggedIn = false
    /// El aviso con «Deshacer» de «Hecho» espera debajo a que se salga.
    @ObservationIgnored private var holdsToast = false
    /// Cuándo ha cambiado la pantalla por un toque o por el aviso. «Vale», «Hecho» y la bandeja comparten sitio: el segundo toque
    /// de uno doble no puede dar a lo que acaba de salir.
    @ObservationIgnored private var swapped = 0.0
    private var hasJustSwapped: Bool { ProcessInfo.processInfo.systemUptime - swapped < 0.7 }
    private func swap() { swapped = ProcessInfo.processInfo.systemUptime }
    @ObservationIgnored private var size = CGSize.zero
    @ObservationIgnored private var isInFront = true
    @ObservationIgnored private var alert: LeaveAlert?
    @ObservationIgnored private var seenAlerts: Set<String> = []
    @ObservationIgnored private var soundedAlerts: Set<String> = []
    @ObservationIgnored private var brightness: BrightnessKeeper
    @ObservationIgnored private var hasSeenScreen = false
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var blinking: Task<Void, Never>?
    @ObservationIgnored private var trayTask: Task<Void, Never>?
    private static let brightnessKey = "clock.brightness"

    #if DEBUG
    /// `--plugged`: el simulador no sabe de cargadores.
    @ObservationIgnored private let pretendsPlugged = ProcessInfo.processInfo.arguments.contains("--plugged")
    /// Un estado puesto a mano, para las capturas.
    private(set) var demo: ClockDemo? = ClockDemo.requested
    #endif

    init(window: WindowModel) {
        self.window = window
        brightness = BrightnessKeeper(saved: UserDefaults.standard.object(forKey: Self.brightnessKey) as? Double)
    }

    func start() {
        guard loop == nil else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        watch(UIDevice.batteryStateDidChangeNotification) { $0.refresh() }
        // Antes de perder el primer plano, el brillo vuelve.
        watch(UIApplication.willResignActiveNotification) { $0.isInFront = false; $0.dim() }
        watch(UIApplication.didBecomeActiveNotification) { $0.isInFront = true; $0.refresh() }
        watch(UIApplication.willTerminateNotification) { $0.isInFront = false; $0.dim() }
        #if DEBUG
        // `--start-task <segundos>`: empieza la tarea de Hoy, para ver el paso sin tocar la pantalla.
        let arguments = ProcessInfo.processInfo.arguments
        if let i = arguments.firstIndex(of: "--start-task"), arguments.indices.contains(i + 1), let wait = Double(arguments[i + 1]) {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                self?.window.startTask()
            }
        }
        #endif
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func watch(_ name: Notification.Name, _ then: @escaping @MainActor (ClockController) -> Void) {
        _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { then(self) } }
        }
    }

    func setSize(_ size: CGSize) {
        guard size != self.size else { return }
        self.size = size
        let c = conditions()
        if fits != (c.isLandscape && c.isFullScreen) { fits.toggle() }
        refresh()
    }

    // MARK: Lo que hace la persona

    /// El botón de Hoy.
    func enter() {
        scene?.windows.forEach { $0.endEditing(true) }
        gate.pressButton(conditions())
        refresh()
    }

    /// «Salir», o un enlace que pide otra pantalla. La tarea sigue contando.
    func leave() {
        gate.leave()
        refresh()
    }

    func tap() {
        guard content.alert == nil, !hasJustSwapped else { return }
        isTrayUp = true
        trayTask?.cancel()
        trayTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.isTrayUp = false
        }
    }

    var trayTitle: String {
        if content.focus != nil { return "Son \(ClockRules.theClock(window.app.environment.now(), window.calendar))" }
        return window.today.task?.title ?? "Nada pendiente"
    }
    var trayAction: String? { content.focus != nil ? "Dejarlo" : window.today.task == nil ? nil : "Empezar" }

    func trayAct() {
        isTrayUp = false
        swap()
        if content.focus != nil { window.leaveTask() } else if let id = window.today.task?.id { window.startTask(id) }
        refresh()
    }

    func done() {
        guard !hasJustSwapped, let id = window.runningSession?.taskID else { return }
        isTrayUp = false
        swap()
        window.finishTask(id)
        holdsToast = window.toast != nil
        window.holdToast(true)
        refresh()
    }

    func dismissAlert() {
        guard !hasJustSwapped else { return }
        if let alert { seenAlerts.insert(alert.id) }
        refresh()
    }

    // MARK: Ponerse al día

    private var scene: UIWindowScene? { UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first }

    private func conditions() -> ClockConditions {
        var c = ClockConditions()
        let battery = UIDevice.current.batteryState
        // Recién abierta puede no saberse todavía: vale lo último que se supo.
        if battery != .unknown { isPluggedIn = battery != .unplugged }
        c.isPluggedIn = isPluggedIn
        #if DEBUG
        if pretendsPlugged { c.isPluggedIn = true }
        #endif
        c.isLandscape = size.width > size.height
        if let screen = scene?.screen.bounds.size {
            // En vista partida o en una ventana no se ocupa la pantalla.
            c.isFullScreen = abs(max(size.width, size.height) - max(screen.width, screen.height)) < 2 && abs(min(size.width, size.height) - min(screen.width, screen.height)) < 2
        }
        c.isInFront = isInFront && size != .zero && UIApplication.shared.applicationState == .active
        c.isBusy = !window.app.isStarted || window.screen == .start || isCovered() || isTyping
        return c
    }

    private var isTyping: Bool {
        func first(_ view: UIView) -> UIView? {
            if view.isFirstResponder { return view }
            for child in view.subviews { if let found = first(child) { return found } }
            return nil
        }
        return scene?.windows.contains { first($0) is UITextInput } ?? false
    }

    func refresh() {
        #if DEBUG
        if let demo {
            content = demo.content
            isTrayUp = demo.tray != nil
            if demo.isNight { dim() }
            return
        }
        #endif
        var next = gate
        next.update(conditions())
        if next != gate { gate = next }
        guard gate.isOn else {
            if isRunning { stop() }
            dim()
            return
        }
        // Mientras se ve no corre el segundero de la ventana.
        if isRunning { window.tick() }
        update()
        dim()
        if !isRunning { run() }
    }

    private func run() {
        isRunning = true
        UIApplication.shared.isIdleTimerDisabled = true
        startBlinking()
        onChange()
    }

    /// Se sale por el camino que sea: «Salir», desenchufar, girar, un enlace. Lo que se estaba viendo se queda hasta que acabe de irse.
    private func stop() {
        isRunning = false
        UIApplication.shared.isIdleTimerDisabled = false
        blinking?.cancel()
        blinking = nil
        blink = nil
        trayTask?.cancel()
        isTrayUp = false
        alert = nil
        onChange()
        if holdsToast, let toast = window.toast { window.say(toast.text, undo: toast.undo) }
        holdsToast = false
    }

    private func update() {
        let now = window.app.environment.now(), calendar = window.calendar, settings = window.app.settings
        var new = ClockContent()
        let quiet = ClockRules.isQuiet(from: settings.quietFrom, to: settings.quietTo, now: now, calendar: calendar)
        new.time = ClockRules.clock(now, calendar)
        // Sin nada leído todavía no se dice que no hay nada.
        new.line = window.app.snapshot.map { ClockRules.line(events: $0.events, now: now, calendar: calendar) } ?? ""
        new.focus = focus(now: now)
        new.isNight = ClockScreen.choose(hasSession: new.focus != nil, isQuiet: quiet) == .night
        new.lastFocus = new.focus ?? content.focus ?? content.lastFocus
        (new.shiftX, new.shiftY) = ClockRules.burnInOffset(now: now)

        alert = window.app.snapshot.flatMap { LeaveAlert.next(current: alert, seen: seenAlerts, snapshot: $0, settings: settings, now: now, calendar: calendar) }
        #if DEBUG
        // `--no-alert`: para ver el paso aunque el ejemplo tenga algo a punto de empezar.
        if ProcessInfo.processInfo.arguments.contains("--no-alert") { alert = nil }
        #endif
        if let alert {
            new.alert = ClockAlertText(headline: alert.headline(now: now), detail: alert.detail)
            if isInFront && soundedAlerts.insert(alert.id).inserted {
                AudioServicesPlayAlertSound(1007)
                isTrayUp = false
            }
        }
        if (new.alert == nil) != (content.alert == nil) { swap() }
        if new != content { content = new }
    }

    private func focus(now: Date) -> ClockFocus? {
        guard let session = window.runningSession, let face = FocusFace.current(in: window) else { return nil }
        let left = session.secondsLeft(now: now), total = max(window.focus(of: session.taskID)?.total ?? session.seconds, left)
        let shown = window.today.task.flatMap { $0.id == session.taskID ? $0.title : nil }
        let previous = content.focus?.title
        return ClockFocus(face: face, title: shown ?? previous ?? "Tu tarea", minutes: ClockRules.minutes(left), fractionLeft: ClockRules.fractionLeft(left: left, total: total))
    }

    /// Baja el brillo de noche y lo devuelve en cuanto deja de tocar.
    private func dim() {
        guard let screen = scene?.screen else { return }
        if !hasSeenScreen {
            hasSeenScreen = true
            brightness.recover(current: screen.brightness)
            remember()
        }
        let settings = window.app.settings
        var wants = gate.isOn && isInFront && ClockRules.isQuiet(from: settings.quietFrom, to: settings.quietTo, now: window.app.environment.now(), calendar: window.calendar)
        #if DEBUG
        if demo?.isNight == true { wants = isInFront }
        #endif
        if let value = brightness.update(wantsDim: wants, current: screen.brightness) {
            screen.brightness = value
            remember()
        }
    }

    private func remember() {
        if let saved = brightness.saved { UserDefaults.standard.set(saved, forKey: Self.brightnessKey) }
        else { UserDefaults.standard.removeObject(forKey: Self.brightnessKey) }
    }

    /// Solo parpadea; de noche o con «Reducir movimiento», ni eso.
    private func startBlinking() {
        blinking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 5...10)))
                for lid: Double? in [40, 92, 40, nil] {
                    guard !Task.isCancelled, let self else { return }
                    blink = content.isNight || UIAccessibility.isReduceMotionEnabled ? nil : lid
                    try? await Task.sleep(for: .milliseconds(55))
                }
            }
        }
    }
}
