import AppKit
import NimbusWeather
import SwiftUI

/// Lo que se ve por la ventana.
struct SkyScene: Equatable, Sendable {
    var sky: NimbusWeather.Sky
    /// Minutos desde medianoche, en la hora de la ciudad.
    var minute: Double
    /// Altura del sol en grados; negativa, bajo el horizonte.
    var sunAltitude: Double
    /// En puntos, desde arriba a la izquierda. Van donde el arco de la pantalla.
    var sun: CGPoint
    var moon: CGPoint?
    /// 0 nueva, 0,5 llena.
    var moonPhase: Double
    var wind: Double = 0
    /// Con qué tinta se lee encima: oscura solo con niebla y nieve de día.
    var usesDarkInk: Bool { SkyMath.state(self, size: CGSize(width: 1, height: 1)).usesDarkInk }
}

/// Las fotos en movimiento, con Metal. Parado no gasta nada: se para al tapar u ocultar la ventana y con «Reducir movimiento».
struct SkyView: View {
    var scene: SkyScene
    /// Cuánto tarda en pasar de lo que se ve a `scene`. 0, al instante: al arrastrar el sol.
    var transition: Double = 1.2

    @Environment(\.isRendering) private var isRendering
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // Hasta el primer fotograma, y en un Mac sin Metal, se ve esto.
            SkyFallback.gradient(scene)
            if isRendering {
                GeometryReader { box in
                    if box.size.width >= 1, box.size.height >= 1 {
                        Image(decorative: SkyRenderer.image(scene: scene, size: box.size, scale: displayScale, seconds: SkyRenderer.stillSeconds), scale: displayScale)
                            .resizable()
                    }
                }
            } else if SkyGPU.shared != nil {
                SkyLive(scene: scene, transition: transition, reduceMotion: reduceMotion)
            }
        }
        .accessibilityHidden(true)
    }
}

/// El degradado de reserva: el azul o el gris de cada clima, según la altura del sol.
enum SkyFallback {
    static func colors(_ scene: SkyScene) -> [SIMD3<Double>] {
        let day: [SIMD3<Double>], night: [SIMD3<Double>] = [SIMD3(0.04, 0.06, 0.12), SIMD3(0.10, 0.13, 0.21)]
        switch scene.sky {
        case .clear, .partlyCloudy: day = [SIMD3(0.18, 0.37, 0.66), SIMD3(0.55, 0.70, 0.86)]
        case .cloudy: day = [SIMD3(0.33, 0.36, 0.40), SIMD3(0.55, 0.58, 0.62)]
        case .rain: day = [SIMD3(0.22, 0.26, 0.31), SIMD3(0.40, 0.45, 0.51)]
        case .storm: day = [SIMD3(0.12, 0.14, 0.18), SIMD3(0.29, 0.33, 0.39)]
        case .fog: day = [SIMD3(0.76, 0.78, 0.80), SIMD3(0.84, 0.85, 0.86)]
        case .snow: day = [SIMD3(0.75, 0.79, 0.85), SIMD3(0.85, 0.88, 0.92)]
        }
        let k = SkyMath.smooth(-8, 20, scene.sunAltitude)
        return zip(night, day).map { $0 + ($1 - $0) * k }
    }

    static func gradient(_ scene: SkyScene) -> LinearGradient {
        LinearGradient(colors: colors(scene).map { Color(.sRGB, red: $0.x, green: $0.y, blue: $0.z) }, startPoint: .top, endPoint: .bottom)
    }
}
