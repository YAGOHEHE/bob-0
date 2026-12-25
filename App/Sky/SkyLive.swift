// El cielo en la ventana: un MTKView que solo anda cuando se le puede ver.
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import MetalKit
import SwiftUI

#if os(macOS)
struct SkyLive: NSViewRepresentable {
    var scene: SkyScene
    var transition: Double
    var reduceMotion: Bool

    func makeNSView(context: Context) -> SkyMetalView { SkyMetalView(gpu: SkyGPU.shared!) }
    func updateNSView(_ view: SkyMetalView, context: Context) { view.show(scene, transition: transition, reduceMotion: reduceMotion) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SkyMetalView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
    static func dismantleNSView(_ view: SkyMetalView, coordinator: ()) { view.stop() }
}
#else
struct SkyLive: UIViewRepresentable {
    var scene: SkyScene
    var transition: Double
    var reduceMotion: Bool

    func makeUIView(context: Context) -> SkyMetalView { SkyMetalView(gpu: SkyGPU.shared!) }
    func updateUIView(_ view: SkyMetalView, context: Context) {
        view.isAllowed = context.environment.isInSight && !context.environment.isCovered
        view.show(scene, transition: transition, reduceMotion: reduceMotion)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SkyMetalView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
    static func dismantleUIView(_ view: SkyMetalView, coordinator: ()) { view.stop() }
}
#endif

final class SkyMetalView: MTKView {
    private let gpu: SkyGPU
    private var skyScene: SkyScene?
    private var mix = SkyTransition()
    private var textures: [String: MTLTexture] = [:]
    private var loading: Set<String> = []
    private var low: MTLTexture?
    private var reduceMotion = false
    #if os(macOS)
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    #else
    /// La app a la vista según el modelo y sin nada encima.
    var isAllowed = true
    private var laidOut = CGSize.zero
    /// Lo pedido y aún sin dibujar: con la app en segundo plano no se puede, y toca al volver.
    private var owesFrame = true
    #if DEBUG
    fileprivate let born = CACurrentMediaTime()
    fileprivate var counted = (frames: 0, since: 0.0)
    #endif
    #endif
    /// El instante del último fotograma en marcha. Al pararse se queda en él y, en el iPad, al volver sigue desde ahí: parado se le ve.
    private var lastSeconds: Double?
    private var shift = 0.0
    /// Para las pruebas, que no pueden enseñar la ventana.
    var assumesVisible = false
    private(set) var framesDrawn = 0
    var loadedFiles: Set<String> { Set(textures.keys) }

    init(gpu: SkyGPU) {
        self.gpu = gpu
        super.init(frame: .zero, device: gpu.device)
        colorPixelFormat = .bgra8Unorm
        #if os(macOS)
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        #else
        (layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        #endif
        preferredFramesPerSecond = 30
        isPaused = true
        enableSetNeedsDisplay = true
        // Hasta el primer fotograma se ve lo que haya detrás.
        #if os(macOS)
        layer?.isOpaque = false
        #else
        layer.isOpaque = false
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        // Al girar, lo ya dibujado cubre el sitio nuevo recortado en vez de estirarse hasta que llega el fotograma siguiente.
        contentMode = .scaleAspectFill
        clipsToBounds = true
        PadMotion.shared.watch(self)
        #endif
    }

    required init(coder: NSCoder) { fatalError("sin storyboard") }

    #if os(macOS)
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    #endif

    private var clock: Double { CACurrentMediaTime() }

    func show(_ scene: SkyScene, transition: Double, reduceMotion: Bool) {
        let changed = scene != skyScene || reduceMotion != self.reduceMotion
        skyScene = scene
        self.reduceMotion = reduceMotion
        if changed { retarget(transition) }
        refresh()
    }

    func stop() {
        #if os(macOS)
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        #endif
        isPaused = true
        textures = [:]
        low = nil
        skyScene = nil
    }

    private func retarget(_ seconds: Double) {
        guard let skyScene, bounds.width >= 1, bounds.height >= 1 else { return }
        // Sin movimiento, o sin que se vea, se pasa de golpe.
        let duration = moves ? seconds : 0
        mix.set(SkyMath.state(skyScene, size: bounds.size), duration: duration, loaded: Set(textures.keys), now: clock)
        fetch()
        redraw()
    }

    /// Pide lo que falta y suelta lo que ya no se ve ni se va a ver.
    private func fetch() {
        let needed = mix.files
        textures = textures.filter { needed.contains($0.key) }
        for file in needed where textures[file] == nil && !loading.contains(file) {
            loading.insert(file)
            let gpu = gpu
            Task.detached(priority: .userInitiated) { [weak self] in
                let texture = UncheckedTexture(gpu.load(file))
                await self?.arrived(file, texture.value)
            }
        }
    }

    private func arrived(_ file: String, _ texture: MTLTexture?) {
        // Una que no se puede leer se queda en `loading`: no se reintenta en cada paso.
        guard let texture else { return }
        loading.remove(file)
        guard skyScene != nil, mix.files.contains(file) else { return }
        textures[file] = texture
        mix.arrived(loaded: Set(textures.keys), now: clock)
        redraw()
    }

    /// Anda: se ve, sin «Reducir movimiento» y, en el iPad, sin Bajo consumo ni nada encima.
    private var moves: Bool {
        #if os(macOS)
        canBeSeen && !reduceMotion
        #else
        canBeSeen && !reduceMotion && (assumesVisible || PadMotion.shared.runs && isAllowed)
        #endif
    }

    private func run(_ runs: Bool) {
        if runs == isPaused {
            isPaused = !runs
            enableSetNeedsDisplay = !runs
            #if !os(macOS)
            if runs, let lastSeconds { shift = lastSeconds - clock }
            #if DEBUG
            PadMotion.log("cielo \(runs ? "en marcha" : "parado"), \(framesDrawn) fotogramas")
            counted = (framesDrawn, clock)
            #endif
            #endif
        }
    }

    #if os(macOS)
    private func redraw() { needsDisplay = true }

    private var canBeSeen: Bool {
        if assumesVisible { return true }
        guard let window else { return false }
        return window.occlusionState.contains(.visible) && !window.isMiniaturized && !NSApp.isHidden && !isHiddenOrHasHiddenAncestor
    }

    private func refresh() {
        run(moves)
        if canBeSeen { redraw() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        guard let window else { isPaused = true; return }
        let center = NotificationCenter.default
        let watched: [(Notification.Name, AnyObject?)] = [
            (NSWindow.didChangeOcclusionStateNotification, window), (NSWindow.didMiniaturizeNotification, window),
            (NSWindow.didDeminiaturizeNotification, window), (NSApplication.didHideNotification, nil), (NSApplication.didUnhideNotification, nil),
        ]
        observers = watched.map { name, object in
            (center, center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } })
        }
        refresh()
    }

    override func viewDidHide() { super.viewDidHide(); refresh() }
    override func viewDidUnhide() { super.viewDidUnhide(); refresh() }

    override func setFrameSize(_ newSize: NSSize) {
        let old = frame.size
        super.setFrameSize(newSize)
        guard newSize != old, let skyScene, bounds.width >= 1, bounds.height >= 1 else { return }
        if mix.target == nil { retarget(0) } else { mix.resize(SkyMath.state(skyScene, size: bounds.size)); redraw() }
    }

    #else
    private func redraw() {
        owesFrame = true
        setNeedsDisplay()
    }

    /// Se puede dibujar: en pantalla y con la app delante (en segundo plano la gráfica no admite órdenes).
    private var canBeSeen: Bool {
        if assumesVisible { return true }
        return window != nil && !isHidden && UIApplication.shared.applicationState != .background
    }

    private func refresh() {
        // Al pararse a media mezcla se queda en el final, no a medias.
        if !moves, mix.isMoving { retarget(0) }
        run(moves)
        // Parado con la misma imagen delante no hace falta repetirla.
        if canBeSeen, moves || owesFrame { redraw() }
    }

    func motionChanged() { refresh() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refresh()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOut, let skyScene, bounds.width >= 1, bounds.height >= 1 else { return }
        laidOut = bounds.size
        if mix.target == nil { retarget(0) } else { mix.resize(SkyMath.state(skyScene, size: bounds.size)); redraw() }
    }

    #endif

    override func draw(_ dirtyRect: CGRect) {
        guard canBeSeen else { return }
        let now = clock
        let running = moves
        let seconds = reduceMotion ? SkyRenderer.stillSeconds : running ? (now + shift).truncatingRemainder(dividingBy: 3600) : lastSeconds ?? SkyRenderer.stillSeconds
        if running { lastSeconds = seconds }
        guard let state = mix.current(now: now) else { return }
        // Al acabar una mezcla sobran las fotos de donde se venía.
        if !mix.isMoving, textures.count > mix.files.count { fetch() }
        guard let drawable = currentDrawable else { return }
        let width = drawable.texture.width, height = drawable.texture.height
        let (lw, lh) = SkyGPU.lowSize(width: width, height: height, snow: state[.nieve])
        if low?.width != lw || low?.height != lh { low = gpu.makeTarget(width: lw, height: lh, format: .rgba8Unorm) }
        guard let low, let frame = SkyFrame(state, loaded: Set(textures.keys), size: bounds.size, low: SIMD2(Double(lw), Double(lh)),
                                            full: SIMD2(Double(width), Double(height)), seconds: seconds, still: !running),
              let commands = gpu.queue.makeCommandBuffer() else { return }
        gpu.encode(frame, textures: textures, low: low, target: drawable.texture, into: commands)
        commands.present(drawable)
        #if !os(macOS) && DEBUG
        note(commands, size: (width, height), now: now)
        #endif
        commands.commit()
        framesDrawn += 1
        #if !os(macOS)
        owesFrame = false
        #endif
    }
}

#if !os(macOS)
extension SkyMetalView: PadMotionListener {}
#endif

#if !os(macOS) && DEBUG
extension SkyMetalView {
    /// Con `--motion-stats`: lo que tarda el primer fotograma y los fotogramas por segundo.
    fileprivate func note(_ commands: MTLCommandBuffer, size: (Int, Int), now: Double) {
        guard PadMotion.isLogging else { return }
        if framesDrawn == 0 {
            let born = born
            commands.addCompletedHandler { done in
                let gpu = (done.gpuEndTime - done.gpuStartTime) * 1000, total = (CACurrentMediaTime() - born) * 1000
                Task { @MainActor in PadMotion.log("cielo primer fotograma \(Int(total)) ms (gpu \(Int(gpu)) ms) \(size.0)x\(size.1)") }
            }
            counted = (0, now)
        } else if !isPaused, now - counted.since >= 5 {
            PadMotion.log(String(format: "cielo %.1f fps, %dx%d", Double(framesDrawn - counted.frames) / (now - counted.since), size.0, size.1))
            counted = (framesDrawn, now)
        }
    }
}
#endif

/// Las texturas se pueden pasar entre hilos; el protocolo no lo declara.
private struct UncheckedTexture: @unchecked Sendable {
    var value: MTLTexture?
    init(_ value: MTLTexture?) { self.value = value }
}
