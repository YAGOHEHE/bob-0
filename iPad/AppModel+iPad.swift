import NimbusCore
import UIKit

extension AppModel {
    static let locationSettingsURL = URL(string: UIApplication.openSettingsURLString)!

    /// Temporizador, cambio de hora o de zona y pulsaciones de los widgets. La vuelta al frente la cuenta `PadShell`.
    func watchSystem() {
        startClock()
        observers = [NotificationCenter.default.addObserver(forName: UIApplication.significantTimeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = Task { await self?.tick() } }
        }]
        watchWidgetPresses()
    }
}
