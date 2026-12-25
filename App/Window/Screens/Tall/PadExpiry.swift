import NimbusCore
import SwiftUI

/// Cuándo sale en Hoy el aviso de que la app caduca. «Avísame mañana» lo quita hasta el día siguiente.
enum PadExpiry {
    static let key = "padExpiryMutedDay"
    static func day(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    static func notice(_ expiry: Expiry?, mutedDay: String?, now: Date, calendar: Calendar) -> Expiry? {
        guard let expiry, expiry.isNear(now: now, calendar), mutedDay != day(now, calendar) else { return nil }
        return expiry
    }

    /// `expiry`, el del entorno. En `--render` no se calla con «Avísame mañana».
    @MainActor static func notice(_ expiry: Expiry?, isRendering: Bool, now: Date, calendar: Calendar) -> Expiry? {
        notice(expiry, mutedDay: isRendering ? nil : UserDefaults.standard.string(forKey: key), now: now, calendar: calendar)
    }
}

extension EnvironmentValues {
    /// Hasta cuándo vale la app: en el iPad, `PadSettingsHooks.expiry`, la misma fecha que dicen Ajustes y los avisos. Nil en el Mac.
    @Entry var padExpiry: Expiry?
}
