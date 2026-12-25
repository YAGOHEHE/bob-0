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
    #if !os(macOS)
    @Environment(\.isCovered) private var isCovered
    #endif

    /// Se ve: la ventana a la vista y, en el iPad, la app delante y sin nada encima.
    private var isSeen: Bool {
        #if os(macOS)
        isInSight
        #else
        isInSight && !isCovered && PadMotion.shared.isActive
        #endif
    }

    /// En el iPad, sin verse, `LayerMotion` la para donde iba: con el centro de control abierto la app sigue a la vista.
    private var breathes: Bool {
        #if os(macOS)
        isInSight && !isCalm && !persona.pose.isPill
        #else
        !isCalm && !persona.pose.isPill
        #endif
    }

    /// «Reducir movimiento» o, en el iPad, Bajo consumo: ni respira ni parpadea.
    private var isCalm: Bool {
        #if os(macOS)
        reduceMotion
        #else
        reduceMotion || PadMotion.shared.isLowPower
        #endif
    }

    var body: some View {
        let base = colors ?? PersonaPalette(theme: environment.theme, tint: persona.tint, environment: environment)
        let palette = persona.hasSoftLids ? base.softLids() : base
        Group {
            if isRendering {
                PersonaCanvas(frame: persona.settledFrame(), palette: palette, shutsAsStrokes: shutsAsStrokes)
            } else {
                PersonaBreathing(rise: breathes ? 4 : 0, period: persona.isAsleep ? 5.5 : 8) {
                    PersonaLive(persona: persona, palette: palette, shutsAsStrokes: shutsAsStrokes)
                }
                #if !os(macOS)
                // Al subir para respirar asomaba el fondo por debajo: el lienzo sigue un poco más allá del borde.
                .padding(.bottom, -PersonaGeometry.under)
                #endif
                .environment(\.isInSight, isSeen)
                // Sin ventana a la vista no hay parpadeos ni relojes.
                .onChange(of: isSeen, initial: true) { persona.isOnScreen = isSeen }
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { persona.stage = $0 }
        .onChange(of: isCalm, initial: true) { persona.reducedMotion = isCalm }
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
