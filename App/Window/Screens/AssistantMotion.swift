import AppKit
import SwiftUI

// El balanceo de las piedras. Lo mueve Core Animation, como en `SlowMotion.swift`: con `repeatForever` la app volvería a
// dibujar en cada fotograma mientras la ventana estuviera a la vista.

/// Sube `rise` puntos y vuelve, sin fin. Lo de dentro solo se ve: no recibe clics, que van a lo que haya en la vista de fuera.
struct Drift<Content: View>: NSViewRepresentable {
    var isOn: Bool
    var rise = 4.0
    var period = 8.0
    @ViewBuilder var content: Content

    func makeNSView(context: Context) -> DriftView {
        DriftView(rise: rise, period: period, isOn: isOn, content: AnyView(content.environment(\.self, context.environment)))
    }
    func updateNSView(_ view: DriftView, context: Context) {
        view.host.rootView = AnyView(content.environment(\.self, context.environment))
        view.isOn = isOn
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: DriftView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

final class DriftView: NSView {
    static let key = "drift"
    let host: NSHostingView<AnyView>
    private let rise: Double, period: Double
    var isOn: Bool { didSet { if isOn != oldValue { move() } } }

    init(rise: Double, period: Double, isOn: Bool, content: AnyView) {
        host = NSHostingView(rootView: content)
        self.rise = rise; self.period = period; self.isOn = isOn
        super.init(frame: .zero)
        wantsLayer = true
        host.sizingOptions = []
        // La ventana llega hasta arriba: sin esto lo de dentro bajaría lo que mide la barra de título.
        host.safeAreaRegions = []
        host.wantsLayer = true
        addSubview(host)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        host.frame = bounds
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        move()
    }

    /// Fuera de una ventana, o apagado, no queda ninguna animación puesta.
    private func move() {
        layer?.removeAnimation(forKey: Self.key)
        guard isOn, window != nil else { return }
        let animation = CABasicAnimation(keyPath: "transform.translation.y")
        animation.fromValue = 0
        animation.toValue = rise
        animation.duration = period / 2
        animation.autoreverses = true
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        layer?.add(animation, forKey: Self.key)
    }
}
