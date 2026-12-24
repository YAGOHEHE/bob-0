import SwiftUI

/// Solo dibuja. No recibe clics: encima va el botón de cada pantalla.
struct PersonaView: View {
    let persona: Persona
    var shutsAsStrokes = false
    /// Nil: la que sale del tema, pensada para el fondo de la ventana.
    var colors: PersonaPalette?
    @Environment(\.self) private var environment
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isInSight) private var isInSight

    var body: some View {
        let palette = colors ?? PersonaPalette(theme: environment.theme, tint: persona.tint, environment: environment)
        Group {
            if isRendering {
                PersonaCanvas(frame: persona.settledFrame(), palette: palette, shutsAsStrokes: shutsAsStrokes)
            } else {
                PersonaBreathing(rise: !isInSight || reduceMotion || persona.pose.isPill ? 0 : 4, period: persona.isAsleep ? 5.5 : 8) {
                    PersonaLive(persona: persona, palette: palette, shutsAsStrokes: shutsAsStrokes)
                }
                // Sin ventana a la vista no hay parpadeos ni relojes.
                .onChange(of: isInSight, initial: true) { persona.isOnScreen = isInSight }
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { persona.stage = $0 }
        .onChange(of: reduceMotion, initial: true) { persona.reducedMotion = reduceMotion }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension Persona.Pose {
    var isPill: Bool { if case .pill = self { true } else { false } }
}

private struct PersonaLive: View {
    let persona: Persona
    let palette: PersonaPalette
    let shutsAsStrokes: Bool
    @Environment(\.isInSight) private var isInSight

    var body: some View {
        // Sesenta por segundo bastan: en una pantalla de 120, parpadear y mirar a los lados gastaba el doble en reposo.
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !persona.isAnimating || !isInSight)) { _ in
            let _ = persona.revision
            PersonaCanvas(frame: persona.frame(), palette: palette, shutsAsStrokes: shutsAsStrokes)
        }
    }
}
