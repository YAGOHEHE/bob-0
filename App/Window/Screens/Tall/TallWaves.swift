import SwiftUI
#if !os(macOS)
import UIKit
#endif

// El agua de la pila. La forma se hace una vez; lo que se mueve es la capa, con Core Animation: nada se redibuja.

/// Una onda suave arriba y recto por abajo (`onda` de `cursos-gen.py`), en puntos.
struct WaveForm: Equatable {
    /// La altura del agua en reposo.
    var level: CGFloat
    /// El tirador de la curva: sube y baja la mitad.
    var amplitude: CGFloat
    var length: CGFloat
    var phase: CGFloat

    /// Sobra una onda por cada lado para poder desplazarla.
    func path(in size: CGSize) -> CGPath {
        let path = CGMutablePath()
        let start = -2 * length - phase.truncatingRemainder(dividingBy: max(length, 1))
        var x = start
        path.move(to: CGPoint(x: x, y: level))
        while x < size.width + 2 * length, length > 0 {
            path.addQuadCurve(to: CGPoint(x: x + length / 2, y: level), control: CGPoint(x: x + length / 4, y: level - amplitude))
            path.addQuadCurve(to: CGPoint(x: x + length, y: level), control: CGPoint(x: x + 3 * length / 4, y: level + amplitude))
            x += length
        }
        path.addLine(to: CGPoint(x: x, y: max(size.height, level) + 40))
        path.addLine(to: CGPoint(x: start, y: max(size.height, level) + 40))
        path.closeSubpath()
        return path
    }
}

/// Cómo se pinta el agua: de arriba abajo (la grande) o de lado a lado (las franjas).
struct WaveFill: Equatable {
    var colors: [Color]
    var stops: [CGFloat]
    var from: UnitPoint
    var to: UnitPoint
}

struct TallWave: View {
    var form: WaveForm
    var fill: WaveFill
    /// Lo que tarda en pasar una onda entera; negativo, hacia el otro lado. Nil: quieta.
    var period: Double?

    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        #if os(macOS)
        still
        #else
        if isRendering {
            still
        } else {
            LiveWave(form: form, colors: fill.colors.map { UIColor($0).cgColor }, stops: fill.stops, from: fill.from, to: fill.to,
                     period: reduceMotion ? nil : period, animates: !reduceMotion)
        }
        #endif
    }

    private var still: some View {
        GeometryReader { proxy in
            LinearGradient(stops: zip(fill.colors, fill.stops).map { .init(color: $0, location: $1) }, startPoint: fill.from, endPoint: fill.to)
                .mask(alignment: .topLeading) { Path(form.path(in: proxy.size)).fill(Color.black).frame(width: proxy.size.width, height: proxy.size.height) }
        }
    }
}

#if !os(macOS)
private struct LiveWave: UIViewRepresentable {
    var form: WaveForm
    var colors: [CGColor]
    var stops: [CGFloat]
    var from: UnitPoint
    var to: UnitPoint
    var period: Double?
    /// El cambio de nivel se ve subir.
    var animates: Bool

    func makeUIView(context: Context) -> WaveView { WaveView() }

    func updateUIView(_ view: WaveView, context: Context) {
        view.set(form: form, colors: colors, stops: stops, from: CGPoint(x: from.x, y: from.y), to: CGPoint(x: to.x, y: to.y),
                 period: period, isSeen: context.environment.isInSight && !context.environment.isCovered, animates: animates)
    }
}

/// Un degradado quieto recortado por la onda, que es la que se desplaza. Con algo encima o la app sin estar delante se queda
/// donde iba, como lo demás; en Bajo consumo, quieta.
private final class WaveView: UIView, PadMotionListener {
    private let gradient = CAGradientLayer()
    private let shape = CAShapeLayer()
    private lazy var motion = EndlessMotion(shape, key: "wave", paths: ["transform.translation.x"])
    private var form: WaveForm?
    private var period: Double?
    private var isSeen = false
    private var drawn = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        gradient.mask = shape
        layer.addSublayer(gradient)
        PadMotion.shared.watch(self)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func set(form: WaveForm, colors: [CGColor], stops: [CGFloat], from: CGPoint, to: CGPoint, period: Double?, isSeen: Bool, animates: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors = colors
        gradient.locations = stops.map { NSNumber(value: Double($0)) }
        gradient.startPoint = from
        gradient.endPoint = to
        CATransaction.commit()
        let changed = form != self.form
        // Otra onda u otro paso: la animación que hubiera ya no vale.
        if form.length != self.form?.length || period != self.period { motion.lift() }
        let old = shape.presentation()?.path ?? shape.path
        self.form = form
        self.period = period
        self.isSeen = isSeen
        if changed {
            draw()
            // Con la misma clase de curva, Core Animation pasa de una forma a otra.
            if animates, let old, window != nil {
                let rise = CABasicAnimation(keyPath: "path")
                rise.fromValue = old
                rise.toValue = shape.path
                rise.duration = 0.3
                rise.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                shape.add(rise, forKey: "rise")
            }
        }
        move()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != drawn else { return }
        motion.lift()
        draw()
        move()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        move()
    }

    func motionChanged() { move() }

    private func draw() {
        drawn = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = bounds
        // Sin `frame`: parada a medio camino, la capa lleva puesto su desplazamiento.
        shape.bounds = bounds
        shape.position = CGPoint(x: bounds.midX, y: bounds.midY)
        shape.path = form?.path(in: bounds.size)
        CATransaction.commit()
    }

    /// Puesta y tocando, se deja: sigue por donde iba.
    private func move() {
        guard drawn != .zero, let form else { return }
        let all = PadMotion.shared, period = period ?? 0
        motion.set(period == 0 || all.isLowPower ? .resting : isSeen && all.isActive && window != nil ? .running : .held) {
            SlowAnimation.slide(period > 0 ? form.length : -form.length, period: abs(period))
        }
    }
}
#endif
