import NimbusCore
import SwiftUI

/// Los dos puntos de la barra, girados. Un ojo es un trazo de punta redonda: sin largo es un punto; con largo, un párpado.
struct EyePose: Equatable {
    var turn = 0.0, spacing = 21.0, thickness = 12.0, length = 0.0, curve = 0.0, x = 0.0, y = 0.0

    static let dots = EyePose(turn: 90, spacing: 13, thickness: 8)
    static let look = EyePose()
    static let happy = EyePose(thickness: 3.8, length: 5.4, curve: 4.6)
    static let hurry = EyePose(spacing: 22, thickness: 13)
    static let asleep = EyePose(thickness: 3.4, length: 5)
    static let down = EyePose(spacing: 20, thickness: 10, y: 3)

    static func face(_ f: Notice.Face) -> EyePose {
        switch f {
        case .look: return .look
        case .happy: return .happy
        case .hurry: return .hurry
        case .down: return .down
        }
    }

    func gazing(_ dx: Double, _ dy: Double) -> EyePose { var p = self; p.x += dx; p.y += dy; return p }
}

private struct EyeStroke: Shape {
    var thickness: Double, length: Double, curve: Double

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { .init(thickness, .init(length, curve)) }
        set { thickness = newValue.first; length = newValue.second.first; curve = newValue.second.second }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        let a = max(length, 0.01)
        p.move(to: .init(x: r.midX - a, y: r.midY + curve / 2))
        p.addCurve(to: .init(x: r.midX + a, y: r.midY + curve / 2),
                   control1: .init(x: r.midX - a * 0.72, y: r.midY - curve * 0.86),
                   control2: .init(x: r.midX + a * 0.72, y: r.midY - curve * 0.86))
        return p.strokedPath(.init(lineWidth: max(thickness, 0.5), lineCap: .round))
    }
}

struct Eyes: View {
    let pose: EyePose
    var closed = false

    var body: some View {
        ZStack {
            ForEach([-1.0, 1.0], id: \.self) { side in
                EyeStroke(thickness: pose.thickness, length: pose.length, curve: pose.curve)
                    .fill(.white)
                    .frame(width: 18, height: 18)
                    .scaleEffect(y: closed ? 0.12 : 1)
                    .rotationEffect(.degrees(-pose.turn))
                    .offset(x: side * pose.spacing / 2)
            }
        }
        .rotationEffect(.degrees(pose.turn))
        .offset(x: pose.x, y: pose.y)
        .accessibilityHidden(true)
    }
}
