import AppKit
import SwiftUI

/// La silueta de la muesca, con las esquinas de arriba hacia fuera.
struct NotchShape: Shape {
    var width: Double, height: Double, radius: Double

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { .init(width, .init(height, radius)) }
        set { width = newValue.first; height = newValue.second.first; radius = newValue.second.second }
    }

    func path(in r: CGRect) -> Path {
        let a = r.midX - width / 2, b = r.midX + width / 2, t = 6.0, q = min(radius, height / 2)
        var p = Path()
        p.move(to: .init(x: a - t, y: 0))
        p.addQuadCurve(to: .init(x: a, y: t), control: .init(x: a, y: 0))
        p.addLine(to: .init(x: a, y: height - q))
        p.addQuadCurve(to: .init(x: a + q, y: height), control: .init(x: a, y: height))
        p.addLine(to: .init(x: b - q, y: height))
        p.addQuadCurve(to: .init(x: b, y: height - q), control: .init(x: b, y: height))
        p.addLine(to: .init(x: b, y: t))
        p.addQuadCurve(to: .init(x: b + t, y: 0), control: .init(x: b, y: 0))
        p.closeSubpath()
        return p
    }
}

/// Dónde está la muesca. En una pantalla sin ella se usa un hueco del mismo tamaño, pegado arriba al centro.
struct NotchGeometry: Equatable {
    var screenFrame: CGRect
    var midX: CGFloat
    var notch: CGSize

    static let width: CGFloat = 420
    static let bodyHeight: CGFloat = 54

    var windowFrame: CGRect {
        let w = Self.width + 24, h = notch.height + Self.bodyHeight + 30
        return CGRect(x: midX - w / 2, y: screenFrame.maxY - h, width: w, height: h)
    }

    init(screenFrame: CGRect, topInset: CGFloat, leftArea: CGFloat?, rightArea: CGFloat?) {
        let left = leftArea ?? screenFrame.width / 2 - 92, right = rightArea ?? screenFrame.width / 2 - 92
        self.screenFrame = screenFrame
        notch = CGSize(width: screenFrame.width - left - right, height: max(topInset, 32))
        midX = screenFrame.minX + left + notch.width / 2
    }

    /// La pantalla con muesca si la hay; si no, la principal.
    @MainActor static func current() -> NotchGeometry? {
        guard let s = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return nil }
        return NotchGeometry(screenFrame: s.frame, topInset: s.safeAreaInsets.top, leftArea: s.auxiliaryTopLeftArea?.width, rightArea: s.auxiliaryTopRightArea?.width)
    }
}
