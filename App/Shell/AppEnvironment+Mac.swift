import AppKit
import NimbusCore
import NimbusGoogle
import ServiceManagement

extension AppEnvironment {
    static func live() -> AppEnvironment {
        let auth = GoogleAuth(openBrowser: { url in await MainActor.run { NSWorkspace.shared.open(url) } })
        let atoll = AtollPresenter()
        let router = NoticeRouter(atoll: atoll, own: NotchPresenter())
        var env = persistent(auth: auth, reader: GoogleReader(tokens: auth))
        env.replySender = MailSender(tokens: auth)
        // Con un iPad, lo que se descarta no se retira en Google: se llevaría su permiso.
        if let store = env.store { auth.spared.when { store.loadSettings().pad.sentAt != nil } }
        env.bringToFront = { NSApp.activate() }
        // Sin firma el grupo no lleva equipo delante: no hay widgets, y abrir la carpeta haría que macOS preguntase.
        if let group = Bundle.main.object(forInfoDictionaryKey: "NimbusGroup") as? String, !group.isEmpty, group != "local.nimbus",
           let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            env.widgetStore = FileStore(directory: folder)
        }
        env.showNotice = { await router.show($0, onAction: $1) }
        env.dismissNotice = { router.dismiss() }
        env.setNoticeOutlet = { router.outlet = $0 }
        env.connectMascot = { mascot in
            router.showMascot = { await mascot.say($0, onAction: $1) }
            router.dismissMascot = { mascot.dismiss() }
            atoll.onPresented = { mascot.glance(for: 5) }
        }
        env.atollStatus = {
            AtollStatus(running: !NSRunningApplication.runningApplications(withBundleIdentifier: "com.Ebullioscopic.Atoll").isEmpty, trouble: atoll.trouble)
        }
        env.sweepNotices = { await atoll.sweep() }
        // Dura lo que la app: no hace falta guardar el observador.
        _ = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { note in
            guard (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == AtollEnvironment.atollID else { return }
            MainActor.assumeIsolated { _ = Task { await atoll.launched() } }
        }
        env.leaveNotices = { atoll.leave() }
        env.loginItemEnabled = {
            let status = SMAppService.mainApp.status
            return status == .enabled || status == .requiresApproval
        }
        env.setLoginItem = { on in
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        }
        env.openURL = { NSWorkspace.shared.open($0) }
        env.isScreenLocked = { SessionState.isScreenLocked }
        env.idleSeconds = { SessionState.idleSeconds }
        return env
    }
}
