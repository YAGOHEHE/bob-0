import AppKit
import SwiftUI

// Lo que se repite sin fin lo mueve Core Animation en el servidor de dibujo. Con `repeatForever` de SwiftUI la app
// volvería a dibujar en cada fotograma mientras la ventana estuviera a la vista, aunque no pasara nada.
// Con la ventana tapada del todo, en el Dock o escondida (`isInSight`) las animaciones se quitan.

extension EnvironmentValues {
    /// La pone `StageView` con la visibilidad real de la ventana.
    @Entry var isInSight = true
}

/// Un latido: baja a `low` y vuelve en `period` segundos. Ocupa lo que se le dé.
struct Pulse<Content: View>: NSViewRepresentable {
    var low = 0.35
    var period = 2.0
    @ViewBuilder var content: Content

    func makeNSView(context: Context) -> PulseView { PulseView(low: low, period: period, content: AnyView(content.environment(\.self, context.environment))) }
    func updateNSView(_ view: PulseView, context: Context) {
        view.host.rootView = AnyView(content.environment(\.self, context.environment))
        view.isMoving = context.environment.isInSight
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PulseView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

final class PulseView: NSView {
    let host: NSHostingView<AnyView>
    private let low: Double, period: Double
    var isMoving = true { didSet { if isMoving != oldValue { beat() } } }

    init(low: Double, period: Double, content: AnyView) {
        host = NSHostingView(rootView: content)
        self.low = low
        self.period = period
        super.init(frame: .zero)
        wantsLayer = true
        host.sizingOptions = []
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
        beat()
    }

    private func beat() {
        layer?.removeAnimation(forKey: "pulse")
        guard window != nil, isMoving else { return }
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = [1, low, 1]
        animation.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        animation.duration = period
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        layer?.add(animation, forKey: "pulse")
    }
}

/// Dónde cae la luz del fondo, en veces la ventana. En una ventana estrecha la navegación llega hasta la esquina iluminada y
/// su letra no se leería bien: en Color la luz baja y se queda a la izquierda, detrás de la hora, que es grande.
struct GlowPlace: Equatable {
    var center = CGPoint(x: 0.23, y: -0.07), size = CGSize(width: 0.9, height: 0.9)

    init(width: CGFloat, isLight: Bool) {
        // En Claro la luz es blanca y la letra oscura: debajo de ella se lee mejor.
        guard !isLight else { return }
        let k = min(max((640 - width) / 220, 0), 1)
        center = CGPoint(x: 0.23 - 0.25 * k, y: -0.07 + 0.19 * k)
        size.height = 0.9 - 0.46 * k
    }
}

/// La luz del fondo, que va y viene en 22 segundos.
struct BreathingGlow: NSViewRepresentable {
    var color: Color
    var place: GlowPlace

    func makeNSView(context: Context) -> BreathingGlowView { BreathingGlowView(place: place) }
    func updateNSView(_ view: BreathingGlowView, context: Context) {
        view.place = place
        view.color = color.resolve(in: context.environment).cgColor
        view.isMoving = context.environment.isInSight
    }
}

final class BreathingGlowView: NSView {
    /// Cuánto se aparta y crece al respirar.
    static let drift = CGSize(width: 0.063, height: 0.054), growth = 1.12

    private let glow = CAGradientLayer()
    private var drawn = CGSize.zero
    var place: GlowPlace { didSet { if place != oldValue { drawn = .zero; needsLayout = true } } }
    /// Al cambiar el tamaño de la ventana se repone la animación: con el mismo principio, sigue por donde iba.
    private let start = CACurrentMediaTime()
    var isMoving = true { didSet { if isMoving != oldValue { breathe() } } }

    var color: CGColor? {
        didSet {
            guard let color, color != oldValue else { return }
            still { glow.colors = [color, color.copy(alpha: 0) ?? color] }
        }
    }

    init(place: GlowPlace) {
        self.place = place
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        glow.type = .radial
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        layer?.addSublayer(glow)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        guard bounds.size != drawn else { return }
        drawn = bounds.size
        still {
            glow.bounds = CGRect(x: 0, y: 0, width: drawn.width * place.size.width, height: drawn.height * place.size.height)
            glow.position = CGPoint(x: drawn.width * place.center.x, y: drawn.height * place.center.y)
        }
        breathe()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        breathe()
    }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    private func breathe() {
        glow.removeAnimation(forKey: "breathing")
        guard window != nil, isMoving, drawn != .zero else { return }
        let move = CABasicAnimation(keyPath: "position"), grow = CABasicAnimation(keyPath: "transform.scale")
        move.fromValue = NSValue(point: glow.position)
        move.toValue = NSValue(point: CGPoint(x: glow.position.x + drawn.width * Self.drift.width, y: glow.position.y + drawn.height * Self.drift.height))
        grow.fromValue = 1
        grow.toValue = Self.growth
        let both = CAAnimationGroup()
        both.animations = [move, grow]
        both.duration = 11
        both.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        both.autoreverses = true
        both.repeatCount = .infinity
        both.beginTime = start
        both.isRemovedOnCompletion = false
        glow.add(both, forKey: "breathing")
    }
}
