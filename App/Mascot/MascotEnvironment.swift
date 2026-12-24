import AppKit
import NimbusCore

enum MascotMood: Equatable { case awake, happy, asleep, worried }

/// Una ventana ajena: sin título ni nada de dentro.
struct FrontWindow: Equatable {
    var number: Int
    var pid: pid_t
    /// AppKit, origen abajo a la izquierda.
    var frame: CGRect
}

/// Lo que avisa el sistema.
enum MascotSignal: Equatable { case changed, screensOff, screensOn }

/// Todo lo que toca fuera de sí misma, para probarla sin ventanas en la pantalla.
@MainActor struct MascotEnvironment {
    typealias Cancel = @MainActor () -> Void

    /// La primera es la principal.
    var screens: () -> [MascotScreen] = { NSScreen.screens.map { MascotScreen(id: $0.displayKey, frame: $0.frame, area: $0.visibleFrame) } }
    /// De delante atrás.
    var windows: () -> [FrontWindow] = { MascotEnvironment.live([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) }
    /// Solo una, para vigilar la ventana a la que se asoma sin pedirlas todas. Nil: ya no está a la vista.
    var window: (Int) -> FrontWindow? = { MascotEnvironment.live(.optionIncludingWindow, CGWindowID($0)).first }
    var ownPID: pid_t = getpid()
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    var isAppActive: () -> Bool = { NSApplication.shared.isActive }
    /// El centro del borde de arriba de la pantalla donde salen los avisos de la muesca.
    var notch: () -> CGPoint? = { NotchGeometry.current().map { CGPoint(x: $0.midX, y: $0.screenFrame.maxY) } }
    var load: () -> MascotMemory = {
        UserDefaults.standard.data(forKey: "mascot.memory").flatMap { try? JSONDecoder().decode(MascotMemory.self, from: $0) } ?? MascotMemory()
    }
    var save: (MascotMemory) -> Void = { UserDefaults.standard.set(try? JSONEncoder().encode($0), forKey: "mascot.memory") }
    var now: () -> Date = { Date() }
    /// Espera y llama. Devuelve cómo cancelarlo.
    var after: (Double, @escaping @MainActor () -> Void) -> Cancel = { seconds, work in
        let task = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { work() }
        }
        return { task.cancel() }
    }
    var isScreenLocked: () -> Bool = { SessionState.isScreenLocked }
    var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Para el ratón no hace falta ningún permiso. El global no ve lo de la propia app: eso llega por el local.
    var watchMouse: (NSEvent.EventTypeMask, @escaping @MainActor (NSEvent.EventType) -> Void) -> Cancel = { mask, handler in
        func tell(_ event: NSEvent) {
            let type = event.type
            MainActor.assumeIsolated { handler(type) }
        }
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: tell)
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { event in
            tell(event)
            return event
        }
        return {
            global.map(NSEvent.removeMonitor)
            local.map(NSEvent.removeMonitor)
        }
    }
    var observe: (@escaping @MainActor (MascotSignal) -> Void) -> Cancel = MascotEnvironment.liveSignals
    var show: (NSWindow) -> Void = { $0.orderFrontRegardless() }
    var hide: (NSWindow) -> Void = { $0.orderOut(nil) }
    var announce: (String) -> Void = NotchEnvironment().announce

    private static func live(_ options: CGWindowListOption, _ id: CGWindowID) -> [FrontWindow] {
        let list = CGWindowListCopyWindowInfo(options, id) as? [[String: Any]] ?? []
        return frontWindows(list, primaryHeight: NSScreen.screens.first?.frame.height ?? 0)
    }

    /// Las que cuentan: de capa 0, que se vean y de más de 200×120. Nunca se leen los títulos.
    static func frontWindows(_ list: [[String: Any]], primaryHeight: CGFloat) -> [FrontWindow] {
        list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 0) > 0,
                  // Pidiendo una sola, la que no está a la vista viene sin este dato.
                  info[kCGWindowIsOnscreen as String] as? Bool == true,
                  let number = info[kCGWindowNumber as String] as? Int,
                  let pid = info[kCGWindowOwnerPID as String] as? Int,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bounds), r.width > 200, r.height > 120 else { return nil }
            return FrontWindow(number: number, pid: pid_t(pid), frame: MascotSpot.appKit(r, primaryHeight: primaryHeight))
        }
    }

    private static func liveSignals(_ handler: @escaping @MainActor (MascotSignal) -> Void) -> Cancel {
        var tokens: [(NotificationCenter, NSObjectProtocol)] = []
        func watch(_ center: NotificationCenter, _ name: Notification.Name, _ signal: MascotSignal) {
            tokens.append((center, center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { handler(signal) } }))
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification] {
            watch(workspace, name, .changed)
        }
        watch(workspace, NSWorkspace.screensDidSleepNotification, .screensOff)
        watch(workspace, NSWorkspace.screensDidWakeNotification, .screensOn)
        for name in [NSApplication.didChangeScreenParametersNotification, NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            watch(.default, name, .changed)
        }
        let distributed = DistributedNotificationCenter.default()
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] { watch(distributed, .init(name), .changed) }
        return { for (center, token) in tokens { center.removeObserver(token) } }
    }
}

private extension NSScreen {
    /// El mismo aunque se desenchufe y se vuelva a poner.
    var displayKey: String {
        let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return "\(number)" }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
