import Foundation
import NimbusCore
import WidgetKit
import notify

/// Los widgets del iPad desde la app: la app guarda en su carpeta, como en el Mac, y aquí se pasa al llavero compartido.
@MainActor enum PadWidgets {
    private static var courier: WidgetCourier?

    static func attach(_ env: inout AppEnvironment) {
        guard let shelf = KeychainShelf.shared(),
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let folder = support.appendingPathComponent("Nimbus/Widgets", isDirectory: true)
        let courier = WidgetCourier(shelf: WidgetShelf(store: shelf), folder: folder)
        Self.courier = courier
        courier.start()
        env.widgetStore = FileStore(directory: folder)
        env.reloadWidgets = { kinds in
            courier.publish()
            kinds.forEach { WidgetCenter.shared.reloadTimelines(ofKind: $0.rawValue) }
        }
    }

    /// Lo pulsado con la app delante: la extensión avisa y se recoge del llavero.
    static func watch(_ model: AppModel) {
        var token: Int32 = 0
        notify_register_dispatch(WidgetInbox.notification, &token, .main) { [weak model] _ in
            MainActor.assumeIsolated { if let model { collect(into: model) } }
        }
    }

    static func collect(into model: AppModel) {
        courier?.collect()
        model.applyWidgetPresses()
    }
}
