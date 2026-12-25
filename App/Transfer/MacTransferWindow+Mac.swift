import AppKit
import SwiftUI

/// La ventana de «Llevar a mi iPad» y AirDrop. Una sola a la vez.
@MainActor final class MacTransferWindow: NSObject, NSWindowDelegate, NSSharingServiceDelegate {
    private static var current: MacTransferWindow?

    static func show(_ model: AppModel, step: MacTransfer.Step = .intro) {
        current?.window.close()
        let new = MacTransferWindow(model: model, step: step)
        current = new
        new.window.center()
        new.window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private let window: NSWindow
    private let transfer: MacTransfer
    private var sharing: NSSharingService?
    private var answer: (@MainActor (String?) -> Void)?

    private init(model: AppModel, step: MacTransfer.Step) {
        transfer = MacTransfer(model: model, step: step)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: MacTransferView.size), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "Llevar a mi iPad"
        window.isMovableByWindowBackground = true
        window.delegate = self
        let host = NSHostingController(rootView: MacTransferView(transfer: transfer))
        host.safeAreaRegions = []
        window.contentViewController = host
        window.setContentSize(MacTransferView.size)
        transfer.close = { [weak self] in self?.window.close() }
        transfer.openURL = { NSWorkspace.shared.open($0) }
        transfer.share = { [weak self] file, done in self?.airDrop(file, done) }
    }

    private func airDrop(_ file: URL, _ done: @escaping @MainActor (String?) -> Void) {
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: [file]) else {
            return done("AirDrop no está disponible. Actívalo en el Centro de control.")
        }
        service.delegate = self
        sharing = service
        answer = done
        service.perform(withItems: [file])
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) { reply(sharingService, nil) }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: any Error) {
        let cancelled = (error as NSError).code == NSUserCancelledError
        reply(sharingService, cancelled ? "Has cancelado AirDrop." : "AirDrop no ha podido entregarlo. Acerca el iPad y prueba otra vez.")
    }

    func sharingService(_ sharingService: NSSharingService, sourceWindowForShareItems items: [Any],
                        sharingContentScope: UnsafeMutablePointer<NSSharingService.SharingContentScope>) -> NSWindow? { window }

    private func reply(_ service: NSSharingService, _ problem: String?) {
        guard service === sharing else { return }
        sharing = nil
        let done = answer
        answer = nil
        done?(problem)
    }

    func windowWillClose(_ notification: Notification) {
        transfer.finish()
        if Self.current === self { Self.current = nil }
    }
}
