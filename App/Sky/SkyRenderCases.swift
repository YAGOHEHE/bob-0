import AppKit
import NimbusWeather
import SwiftUI

/// El cielo de cada clima a las horas de referencia, con el mismo arco de sol que `captura.mjs`.
@MainActor enum SkyRenderCases {
    static let hours = [515, 795, 1090, 1165, 1330]
    static let names: [(Sky, String)] = [(.clear, "despejado"), (.partlyCloudy, "claros"), (.cloudy, "nublado"), (.rain, "lluvia"),
                                         (.storm, "tormenta"), (.fog, "niebla"), (.snow, "nieve")]

    /// Sale a las 8:24 y se pone a las 19:37.
    static func scene(_ sky: Sky, minute m: Int, size: CGSize) -> SkyScene {
        let rise = 504.0, set = 1177.0, m = Double(m), W = Double(size.width), H = Double(size.height)
        let hz = H * 0.72, x0 = W * 0.06, x1 = W * 0.8, u = (m - (rise + set) / 2) / ((set - rise) / 2)
        let day = m >= rise && m <= set
        let altitude = m < rise ? -(rise - m) / 4 : m > set ? -(m - set) / 4 : 40 * sin(.pi * (m - rise) / (set - rise))
        let sun = CGPoint(x: x0 + (x1 - x0) * (u + 1) / 2, y: hz - (hz - H * 0.17) * (1 - u * u))
        let k = (m - set) / 260
        let moon = CGPoint(x: W * (0.82 + 0.1 * max(0, k)), y: hz - (hz - H * 0.2) * min(1, max(0, k) * 1.6))
        return SkyScene(sky: sky, minute: m, sunAltitude: altitude, sun: sun, moon: day ? nil : moon, moonPhase: 0.3, wind: 0.45)
    }

    static func all() -> [(name: String, view: AnyView)] {
        let size = CGSize(width: 1160, height: 760)
        var cases: [(String, AnyView)] = []
        for (sky, name) in names {
            for m in hours {
                let view = SkyView(scene: scene(sky, minute: m, size: size))
                    .frame(width: size.width, height: size.height)
                    .environment(\.isRendering, true)
                cases.append((String(format: "cielo-%@-%02d%02d", name, m / 60, m % 60), AnyView(view)))
            }
        }
        return cases
    }
}
