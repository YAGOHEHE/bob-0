#if os(macOS)
import AppKit
#endif
import SwiftUI

#if os(macOS)
/// La respiración la mueve Core Animation en el servidor de dibujo: la app no redibuja ni gasta por ella.
struct PersonaBreathing<Content: View>: NSViewRepresentable {
    var rise: CGFloat
    var period: Double
    @ViewBuilder var content: Content

    func makeNSView(context: Context) -> PersonaBreathingView {
        PersonaBreathingView(content: AnyView(content.environment(\.self, context.environment)))
    }

    func updateNSView(_ view: PersonaBreathingView, context: Context) {
        view.host.rootView = AnyView(content.environment(\.self, context.environment))
        view.breathe(rise: rise, period: period)
    }
}

final class PersonaBreathingView: NSView {
    let host: NSHostingView<AnyView>
    private var rise: CGFloat = 0
    private var period = 8.0

    init(content: AnyView) {
        host = NSHostingView(rootView: content)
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

    func breathe(rise: CGFloat, period: Double) {
        guard rise != self.rise || period != self.period else { return }
        self.rise = rise
        self.period = period
        animate()
    }

    private func animate() {
        guard let layer = host.layer else { return }
        layer.removeAnimation(forKey: "breathing")
        guard rise > 0, window != nil else { return }
        layer.add(SlowAnimation.breath(rise: rise, period: period), forKey: "breathing")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        animate()
    }
}
#else

struct PersonaBreathing<Content: View>: View {
    var rise: CGFloat
    var period: Double
    @ViewBuilder var content: Content

    var body: some View {
        LayerMotion(path: "transform.translation.y", isOn: rise > 0, measures: [rise, period], animation: { SlowAnimation.breath(rise: rise, period: period) },
                    content: content)
            .allowsHitTesting(false)
    }
}
#endif
