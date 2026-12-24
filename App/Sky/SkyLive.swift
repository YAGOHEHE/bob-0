// El cielo en la ventana: un MTKView que solo anda cuando se le puede ver.
import AppKit
import MetalKit
import SwiftUI

struct SkyLive: NSViewRepresentable {
    var scene: SkyScene
    var transition: Double
    var reduceMotion: Bool

    func makeNSView(context: Context) -> SkyMetalView { SkyMetalView(gpu: SkyGPU.shared!) }
    func updateNSView(_ view: SkyMetalView, context: Context) { view.show(scene, transition: transition, reduceMotion: reduceMotion) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SkyMetalView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
    static func dismantleNSView(_ view: SkyMetalView, coordinator: ()) { view.stop() }
}

final class SkyMetalView: MTKView {
    private let gpu: SkyGPU
    private var skyScene: SkyScene?
    private var mix = SkyTransition()
    private var textures: [String: MTLTexture] = [:]
    private var loading: Set<String> = []
    private var low: MTLTexture?
    private var reduceMotion = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    /// Para las pruebas, que no pueden enseñar la ventana.
    var assumesVisible = false
    private(set) var framesDrawn = 0
    var loadedFiles: Set<String> { Set(textures.keys) }

    init(gpu: SkyGPU) {
        self.gpu = gpu
        super.init(frame: .zero, device: gpu.device)
        colorPixelFormat = .bgra8Unorm
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        preferredFramesPerSecond = 30
        isPaused = true
        enableSetNeedsDisplay = true
        // Hasta el primer fotograma se ve lo que haya detrás.
        layer?.isOpaque = false
    }

    required init(coder: NSCoder) { fatalError("sin storyboard") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private var clock: Double { CACurrentMediaTime() }

    func show(_ scene: SkyScene, transition: Double, reduceMotion: Bool) {
        let changed = scene != skyScene || reduceMotion != self.reduceMotion
        skyScene = scene
        self.reduceMotion = reduceMotion
        if changed { retarget(transition) }
        refresh()
    }

    func stop() {
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        isPaused = true
        textures = [:]
        low = nil
        skyScene = nil
    }

    private func retarget(_ seconds: Double) {
        guard let skyScene, bounds.width >= 1, bounds.height >= 1 else { return }
        // Sin movimiento, o sin que se vea, se pasa de golpe.
        let duration = reduceMotion || !canBeSeen ? 0 : seconds
        mix.set(SkyMath.state(skyScene, size: bounds.size), duration: duration, loaded: Set(textures.keys), now: clock)
        fetch()
        needsDisplay = true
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
        needsDisplay = true
    }

    private var canBeSeen: Bool {
        if assumesVisible { return true }
        guard let window else { return false }
        return window.occlusionState.contains(.visible) && !window.isMiniaturized && !NSApp.isHidden && !isHiddenOrHasHiddenAncestor
    }

    private func refresh() {
        let runs = canBeSeen && !reduceMotion
        if runs == isPaused {
            isPaused = !runs
            enableSetNeedsDisplay = !runs
        }
        if canBeSeen { needsDisplay = true }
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
        if mix.target == nil { retarget(0) } else { mix.resize(SkyMath.state(skyScene, size: bounds.size)); needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard canBeSeen else { return }
        let now = clock
        let seconds = reduceMotion ? SkyRenderer.stillSeconds : now.truncatingRemainder(dividingBy: 3600)
        guard let state = mix.current(now: now) else { return }
        // Al acabar una mezcla sobran las fotos de donde se venía.
        if !mix.isMoving, textures.count > mix.files.count { fetch() }
        guard let drawable = currentDrawable else { return }
        let width = drawable.texture.width, height = drawable.texture.height
        let (lw, lh) = SkyGPU.lowSize(width: width, height: height, snow: state[.nieve])
        if low?.width != lw || low?.height != lh { low = gpu.makeTarget(width: lw, height: lh, format: .rgba8Unorm) }
        guard let low, let frame = SkyFrame(state, loaded: Set(textures.keys), size: bounds.size, low: SIMD2(Double(lw), Double(lh)),
                                            full: SIMD2(Double(width), Double(height)), seconds: seconds, still: reduceMotion),
              let commands = gpu.queue.makeCommandBuffer() else { return }
        gpu.encode(frame, textures: textures, low: low, target: drawable.texture, into: commands)
        commands.present(drawable)
        commands.commit()
        framesDrawn += 1
    }
}

/// Las texturas se pueden pasar entre hilos; el protocolo no lo declara.
private struct UncheckedTexture: @unchecked Sendable {
    var value: MTLTexture?
    init(_ value: MTLTexture?) { self.value = value }
}
