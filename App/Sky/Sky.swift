import SwiftUI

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
