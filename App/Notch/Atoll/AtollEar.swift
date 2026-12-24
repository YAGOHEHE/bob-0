import AppKit
import NimbusCore
import Observation
import SwiftUI

/// Lo que se ve de la oreja en cada instante. Los tiempos los marca AtollPresenter.
@MainActor @Observable final class AtollEarState {
    /// Cuánto ha salido de la muesca, de 0 a 1.
    var out = 0.0
    var eyes = EyePose.dots
    var eyesClosed = false
    @ObservationIgnored var onActivate: () -> Void = {}
}

/// El negro a la izquierda de la muesca: curva hacia fuera arriba y la esquina de abajo redonda, que sobre el negro
/// de Atoll no se nota y, si Atoll enseña otra cosa más estrecha y la oreja asoma, no parece un fallo.
/// Su borde derecho es el de `rect`.
struct AtollEarShape: Shape {
    var width: Double

    var animatableData: Double {
        get { width }
        set { width = newValue }
    }

    func path(in r: CGRect) -> Path {
        guard width > 0.5 else { return Path() }
        let left = r.maxX - width, t = min(6, width)
        var p = Path()
        p.move(to: .init(x: left - t, y: r.minY))
        p.addQuadCurve(to: .init(x: left, y: r.minY + t), control: .init(x: left, y: r.minY))
        let b = min(8, width / 2)
        p.addLine(to: .init(x: left, y: r.maxY - b))
        p.addQuadCurve(to: .init(x: left + b, y: r.maxY), control: .init(x: left, y: r.maxY))
        p.addLine(to: .init(x: r.maxX, y: r.maxY))
        p.addLine(to: .init(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Ocupa todo el aviso (`layout.hitArea`): la oreja se ve y el resto solo recoge la pulsación.
struct AtollEarView: View {
    static let eyesScale = 0.6
    static let eyesCenter = 18.0

    let state: AtollEarState
    let layout: AtollLayout
    var label = ""

    var body: some View {
        let ear = layout.ear, full = Double(ear.width), width = full * state.out
        let shape = AtollEarShape(width: width)
        ZStack(alignment: .topLeading) {
            // Casi nada, pero no nada: por donde no se pinta, el clic pasaría de largo.
            Color.black.opacity(0.01)
            ZStack(alignment: .topLeading) {
                shape.fill(.black)
                // Van con el borde que avanza: asoman desde la muesca.
                Eyes(pose: state.eyes, closed: state.eyesClosed)
                    .scaleEffect(Self.eyesScale)
                    .frame(width: Self.eyesCenter * 2, height: ear.height)
                    .offset(x: full - width)
                    .frame(width: full, height: ear.height, alignment: .leading)
                    .clipShape(shape)
            }
            .frame(width: full, height: ear.height)
            .offset(x: ear.minX - layout.hitArea.minX)
        }
        .frame(width: layout.hitArea.width, height: layout.hitArea.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { state.onActivate() }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { state.onActivate() }
        .environment(\.colorScheme, .dark)
    }
}

@MainActor enum AtollEar {
    static func panel(_ layout: AtollLayout, state: AtollEarState, label: String, onSwipeUp: @escaping () -> Void) -> NSPanel {
        // Donde se vea la frase tienen que verse los ojos, también si la pantalla completa se nos escapa.
        let panel = NoticeMotion.panel(layout.hitArea, behavior: [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle])
        panel.ignoresMouseEvents = false
        let host = NoticeHostingView(rootView: AtollEarView(state: state, layout: layout, label: label))
        host.sizingOptions = []
        host.onSwipeUp = onSwipeUp
        panel.contentView = host
        panel.setFrame(layout.hitArea, display: false)
        return panel
    }

    /// El icono pequeño de Atoll, con los mismos ojos. Con música recorta los lados: todo va en los 20×20 del centro.
    static func icon(_ face: Notice.Face) -> Data {
        let view = Eyes(pose: EyePose.face(face))
            .frame(width: 40, height: 30)
            .scaleEffect(0.55)
            .frame(width: 26, height: 20)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        guard let image = renderer.cgImage else { return Data() }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) ?? Data()
    }
}
