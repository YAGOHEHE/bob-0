#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

// Lo que se repite sin fin lo mueve Core Animation en el servidor de dibujo. Con `repeatForever` de SwiftUI la app
// volvería a dibujar en cada fotograma mientras la ventana estuviera a la vista, aunque no pasara nada.
// Con la ventana tapada del todo, en el Dock o escondida (`isInSight`) las animaciones se quitan. En el iPad, ver `PadMotion`.

extension EnvironmentValues {
    /// La pone `StageView` con la visibilidad real de la ventana.
    @Entry var isInSight = true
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

/// Las animaciones sin fin, iguales en el Mac y en el iPad.
enum SlowAnimation {
    /// Cuánto se aparta y crece la luz al respirar.
    static let drift = CGSize(width: 0.063, height: 0.054), growth = 1.12

    private static var ease: CAMediaTimingFunction { CAMediaTimingFunction(name: .easeInEaseOut) }

    /// Hacia arriba: en las capas del Mac la vertical crece hacia arriba y en las de UIKit hacia abajo.
    #if os(macOS)
    private static let up = 1.0
    #else
    private static let up = -1.0
    #endif

    private static func endless(_ animation: CAAnimation, _ duration: Double) -> CAAnimation {
        animation.duration = duration
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        #if !os(macOS)
        // Son vaivenes de segundos: sin esto una pantalla de 120 los dibujaría a 120 todo el rato.
        let calm = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        animation.preferredFrameRateRange = calm
        (animation as? CAAnimationGroup)?.animations?.forEach { $0.preferredFrameRateRange = calm }
        #endif
        return animation
    }

    static func pulse(low: Double, period: Double) -> CAAnimation {
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = [1, low, 1]
        animation.timingFunctions = [ease, ease]
        return endless(animation, period)
    }

    /// Corre `distance` puntos de lado y vuelve a empezar. Con una onda entera no se nota el salto.
    static func slide(_ distance: CGFloat, period: Double) -> CAAnimation {
        let animation = CABasicAnimation(keyPath: "transform.translation.x")
        animation.fromValue = 0
        animation.toValue = distance
        return endless(animation, period)
    }

    /// Sube `rise` puntos y vuelve.
    static func breath(rise: CGFloat, period: Double) -> CAAnimation {
        let animation = CAKeyframeAnimation(keyPath: "transform.translation.y")
        animation.values = [0, rise * up, 0]
        animation.timingFunctions = [ease, ease]
        return endless(animation, period)
    }

    /// Lo mismo, de ida y vuelta.
    static func sway(rise: Double, period: Double) -> CAAnimation {
        let animation = CABasicAnimation(keyPath: "transform.translation.y")
        animation.fromValue = 0
        animation.toValue = rise * up
        animation.autoreverses = true
        animation.timingFunction = ease
        return endless(animation, period / 2)
    }

    static func glow(from position: CGPoint, in size: CGSize, start: CFTimeInterval) -> CAAnimation {
        let move = CABasicAnimation(keyPath: "position"), grow = CABasicAnimation(keyPath: "transform.scale")
        move.fromValue = position
        move.toValue = CGPoint(x: position.x + size.width * drift.width, y: position.y + size.height * drift.height)
        grow.fromValue = 1
        grow.toValue = growth
        let both = CAAnimationGroup()
        both.animations = [move, grow]
        both.timingFunction = ease
        both.autoreverses = true
        both.beginTime = start
        return endless(both, 11)
    }
}

#if os(macOS)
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
        layer?.add(SlowAnimation.pulse(low: low, period: period), forKey: "pulse")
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
    static let drift = SlowAnimation.drift, growth = SlowAnimation.growth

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
        glow.add(SlowAnimation.glow(from: glow.position, in: drawn, start: start), forKey: "breathing")
    }
}
#else

// En el iPad, lo mismo con UIView y las mismas animaciones. Además de `isInSight`, se paran con algo encima (`isCovered`), sin la
// app delante y en Bajo consumo (`PadMotion`).

extension EnvironmentValues {
    /// Hay algo encima de la app (una hoja, el modo reloj): lo de debajo no se mueve.
    @Entry var isCovered = false
}

@MainActor protocol PadMotionListener: AnyObject { func motionChanged() }

/// Lo que en el iPad detiene todo movimiento: la app sin estar delante (centro de control, selector, segundo plano) y Bajo consumo.
@MainActor @Observable final class PadMotion {
    static let shared = PadMotion()

    private(set) var isActive: Bool
    private(set) var isLowPower: Bool
    var runs: Bool { isActive && !isLowPower }

    @ObservationIgnored private let listeners = NSHashTable<AnyObject>.weakObjects()

    private init() {
        isActive = UIApplication.shared.applicationState == .active
        isLowPower = Self.readsLowPower
        let watched: [(Notification.Name, Bool?)] = [
            (UIApplication.didBecomeActiveNotification, true), (UIApplication.willResignActiveNotification, false),
            (UIApplication.didEnterBackgroundNotification, false), (.NSProcessInfoPowerStateDidChange, nil),
        ]
        for (name, active) in watched {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.changed(active: active) }
            }
        }
    }

    private static var readsLowPower: Bool {
        #if DEBUG
        // El simulador no tiene Bajo consumo.
        if ProcessInfo.processInfo.arguments.contains("--low-power") { return true }
        #endif
        return ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    func watch(_ listener: PadMotionListener) { listeners.add(listener) }

    private func changed(active: Bool?) {
        if let active, active != isActive { isActive = active }
        if Self.readsLowPower != isLowPower { isLowPower.toggle() }
        #if DEBUG
        Self.log("app \(isActive ? "delante" : "fuera")\(isLowPower ? ", bajo consumo" : "")")
        #endif
        listeners.allObjects.forEach { ($0 as? PadMotionListener)?.motionChanged() }
    }

    #if DEBUG
    static let isLogging = ProcessInfo.processInfo.arguments.contains("--motion-stats")
    static func log(_ text: String) {
        guard isLogging else { return }
        print("[mov \(String(format: "%.2f", CACurrentMediaTime()))] \(text)")
        fflush(stdout)
    }
    #endif
}

/// Una animación sin fin puesta en una capa. Con una hoja encima o el centro de control abierto la app se sigue viendo: al pararse se
/// queda donde iba, y al volver sigue desde ahí.
@MainActor final class EndlessMotion {
    enum Phase { case running, held, resting }

    private let layer: CALayer, key: String, paths: [String]
    private var began = 0.0
    /// Por dónde iba, en segundos desde el principio.
    private var elapsed = 0.0
    private var rest: [String: Any] = [:]

    init(_ layer: CALayer, key: String, paths: [String]) {
        self.layer = layer; self.key = key; self.paths = paths
    }

    func set(_ phase: Phase, _ animation: () -> CAAnimation) {
        let runs = layer.animation(forKey: key) != nil
        switch phase {
        case .running where !runs:
            settle()
            let animation = animation()
            began = CACurrentMediaTime() - elapsed
            animation.beginTime = began
            layer.add(animation, forKey: key)
        case .held where runs:
            elapsed = CACurrentMediaTime() - began
            let shown = layer.presentation()
            layer.removeAnimation(forKey: key)
            Self.still {
                for path in paths {
                    rest[path] = layer.value(forKeyPath: path)
                    if let value = shown?.value(forKeyPath: path) { layer.setValue(value, forKeyPath: path) }
                }
            }
        case .resting where runs || elapsed > 0:
            layer.removeAnimation(forKey: key)
            settle()
            elapsed = 0
        default: return
        }
        #if DEBUG
        PadMotion.log("\(key) \(phase)")
        #endif
    }

    /// Quita la animación y deja la capa en su sitio, sin olvidar por dónde iba: antes de cambiar sus medidas.
    func lift() {
        if layer.animation(forKey: key) != nil {
            elapsed = CACurrentMediaTime() - began
            layer.removeAnimation(forKey: key)
        }
        settle()
    }

    private func settle() {
        guard !rest.isEmpty else { return }
        Self.still { rest.forEach { layer.setValue($1, forKeyPath: $0) } }
        rest = [:]
    }

    static func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}

/// Algo de SwiftUI con una animación sin fin de Core Animation puesta en su capa: la mueve el servidor de dibujo y la app no redibuja.
/// No recibe toques.
struct LayerMotion<Content: View>: UIViewControllerRepresentable {
    /// Lo que se mueve de la capa.
    var path: String
    var isOn: Bool
    /// Las medidas del movimiento: si cambian, se pone de nuevo.
    var measures: [Double]
    var animation: () -> CAAnimation
    var content: Content

    func makeUIViewController(context: Context) -> LayerMotionController {
        LayerMotionController(path: path, content: AnyView(content.environment(\.self, context.environment)))
    }

    func updateUIViewController(_ controller: LayerMotionController, context: Context) {
        controller.host.rootView = AnyView(content.environment(\.self, context.environment))
        controller.set(isOn: isOn, isSeen: context.environment.isInSight && !context.environment.isCovered, measures: measures, animation: animation)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController: LayerMotionController, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

final class LayerMotionController: UIViewController, PadMotionListener {
    let host: UIHostingController<AnyView>
    private let path: String
    private lazy var motion = EndlessMotion(host.view.layer, key: "slow", paths: [path])
    private var isOn = false, isSeen = false
    private var measures: [Double] = []
    private var animation: (() -> CAAnimation)?

    init(path: String, content: AnyView) {
        self.path = path
        host = UIHostingController(rootView: content)
        super.init(nibName: nil, bundle: nil)
        PadMotion.shared.watch(self)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let view = WindowedView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.moved = { [weak self] in self?.apply() }
        self.view = view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // La app llega hasta los bordes: sin esto lo de dentro se apartaría de la barra de estado.
        host.safeAreaRegions = []
        host.sizingOptions = []
        host.view.backgroundColor = .clear
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Sin `frame`: parada a medio camino, la capa lleva puesto su desplazamiento.
        host.view.bounds.size = view.bounds.size
        host.view.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
    }

    func set(isOn: Bool, isSeen: Bool, measures: [Double], animation: @escaping () -> CAAnimation) {
        loadViewIfNeeded()
        self.animation = animation
        if measures != self.measures { motion.set(.resting, animation) }
        self.isOn = isOn
        self.isSeen = isSeen
        self.measures = measures
        apply()
    }

    func motionChanged() { apply() }

    /// Puesta y tocando, se deja: sigue por donde iba.
    private func apply() {
        guard let animation else { return }
        let motion = PadMotion.shared
        self.motion.set(!isOn || motion.isLowPower ? .resting : isSeen && motion.isActive && view.window != nil ? .running : .held, animation)
    }
}

/// Avisa al entrar o salir de la ventana.
private final class WindowedView: UIView {
    var moved: () -> Void = {}
    override func didMoveToWindow() {
        super.didMoveToWindow()
        moved()
    }
}

/// Un latido: baja a `low` y vuelve en `period` segundos. Ocupa lo que se le dé.
struct Pulse<Content: View>: View {
    var low = 0.35
    var period = 2.0
    @ViewBuilder var content: Content

    var body: some View {
        LayerMotion(path: "opacity", isOn: true, measures: [low, period], animation: { SlowAnimation.pulse(low: low, period: period) }, content: content)
            .allowsHitTesting(false)
    }
}

/// La luz del fondo, que va y viene en 22 segundos.
struct BreathingGlow: UIViewRepresentable {
    var color: Color
    var place: GlowPlace

    func makeUIView(context: Context) -> BreathingGlowView { BreathingGlowView(place: place) }
    func updateUIView(_ view: BreathingGlowView, context: Context) {
        view.place = place
        view.color = color.resolve(in: context.environment).cgColor
        view.isAllowed = context.environment.isInSight && !context.environment.isCovered
    }
}

final class BreathingGlowView: UIView, PadMotionListener {
    private let glow = CAGradientLayer()
    private lazy var motion = EndlessMotion(glow, key: "breathing", paths: ["position", "transform.scale"])
    private var drawn = CGSize.zero
    var place: GlowPlace { didSet { if place != oldValue { drawn = .zero; setNeedsLayout() } } }
    var isAllowed = true { didSet { if isAllowed != oldValue { breathe() } } }

    var color: CGColor? {
        didSet {
            guard let color, color != oldValue else { return }
            EndlessMotion.still { glow.colors = [color, color.copy(alpha: 0) ?? color] }
        }
    }

    init(place: GlowPlace) {
        self.place = place
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = true
        glow.type = .radial
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(glow)
        PadMotion.shared.watch(self)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != drawn else { return }
        motion.lift()
        drawn = bounds.size
        EndlessMotion.still {
            glow.bounds = CGRect(x: 0, y: 0, width: drawn.width * place.size.width, height: drawn.height * place.size.height)
            glow.position = CGPoint(x: drawn.width * place.center.x, y: drawn.height * place.center.y)
        }
        breathe()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        breathe()
    }

    func motionChanged() { breathe() }

    private func breathe() {
        guard drawn != .zero else { return }
        let motion = PadMotion.shared
        self.motion.set(motion.isLowPower ? .resting : isAllowed && motion.isActive && window != nil ? .running : .held) {
            SlowAnimation.glow(from: glow.position, in: drawn, start: 0)
        }
    }
}
#endif
