import AppKit
import NimbusCore
import Observation
import SwiftUI

/// El personaje de la app, con el aspecto que toque.
struct MascotHead: View {
    let persona: Persona
    let model: MascotViewModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        PersonaView(persona: persona, shutsAsStrokes: true, colors: scheme == .light ? nil : .mascot)
            .environment(\.theme, scheme == .light ? .light : .color)
            .environment(\.isInSight, model.isInSight)
    }
}

extension PersonaPalette {
    /// La mascota en Color va como la cabeza de los widgets, en marrón: fuera de la ventana no hay fondo verde que reflejar.
    static let mascot: PersonaPalette = {
        var p = PersonaPalette(body: RGB(0x1b1211), eye: RGB(0xfff5e4), isLight: false, tint: RGB(0x4a3830))
        p.light = RGB(0x4a3830)
        p.deep = p.body
        p.rim = p.light.opacity(0)
        p.shadow = RGB(0x000000, alpha: 0.42)
        return p
    }()
}

@MainActor @Observable final class MascotViewModel {
    /// Sin verse no respira, no parpadea y no pide fotogramas.
    var isInSight = false
}

/// El globo: papel, título y, si cabe entero en un renglón, el detalle.
struct MascotBubble: View {
    let notice: Notice
    @Environment(\.colorScheme) private var scheme

    static let maximum: CGFloat = 300
    private static let pad = CGSize(width: 16, height: 10)

    private static func width(_ text: String, _ size: CGFloat, _ weight: Double) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: AppFont.ctFont(size, weight) as NSFont]).width)
    }

    private static let titleAttributes: [NSAttributedString.Key: Any] = [.font: AppFont.ctFont(17, 640) as NSFont, .kern: -0.25]

    /// Sin separar un número de su unidad: «8 minutos» va junto.
    static func unbroken(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?<=\d) (?=(minutos?|min|horas?|h|días?)\b)"#, with: "\u{00A0}", options: .regularExpression)
    }

    private static func lines(_ title: String, in width: CGFloat) -> CGFloat {
        let font = AppFont.ctFont(17, 640) as NSFont
        let box = (title as NSString).boundingRect(with: CGSize(width: width, height: 1000), options: .usesLineFragmentOrigin, attributes: titleAttributes)
        return max(1, (box.height / NSLayoutManager().defaultLineHeight(for: font)).rounded())
    }

    /// Lo más estrecho que no le añade renglones: así salen parecidos y no queda una palabra sola abajo.
    static func titleWidth(_ title: String) -> CGFloat {
        let title = unbroken(title), inside = maximum - 2 * pad.width
        let whole = ceil((title as NSString).size(withAttributes: titleAttributes).width) + 2
        guard whole > inside else { return whole }
        let count = lines(title, in: inside)
        // Con más de tres ya se encoge la letra: todo el ancho.
        guard count <= 3 else { return inside }
        var low = inside / count / 2, high = inside
        while high - low > 1 {
            let middle = (low + high) / 2
            if lines(title, in: middle) > count { low = middle } else { high = middle }
        }
        return min(inside, ceil(high) + 2)
    }

    static func showsDetail(_ n: Notice) -> Bool { !n.detail.isEmpty && width(n.detail, 13, 520) <= maximum - 2 * pad.width }

    static func size(_ n: Notice) -> CGSize {
        let inside = maximum - 2 * pad.width
        let title = titleWidth(n.title), detail = showsDetail(n) ? width(unbroken(n.detail), 13, 520) : 0
        let count = min(3, lines(unbroken(n.title), in: title))
        return CGSize(width: min(inside, max(title, detail)) + 2 * pad.width + 2,
                      height: count * 22 + (detail > 0 ? 19 : 0) + 2 * pad.height)
    }

    var body: some View {
        let theme = scheme == .light ? Theme.light : Theme.color
        let size = Self.size(notice)
        VStack(spacing: 2) {
            Text(Self.unbroken(notice.title)).font(.app(17, 640)).tracking(-0.25).foregroundStyle(theme.ink)
                .lineLimit(3).minimumScaleFactor(0.85)
                .frame(width: Self.titleWidth(notice.title))
            if Self.showsDetail(notice) {
                Text(Self.unbroken(notice.detail)).font(.app(13, 520)).foregroundStyle(theme.paper2).lineLimit(1)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Self.pad.width)
        .frame(width: size.width, height: size.height)
        .background(theme.paper.shadow(.drop(color: Color(.sRGB, red: 10 / 255, green: 16 / 255, blue: 34 / 255, opacity: 0.3), radius: 8, y: 6)),
                    in: RoundedRectangle(cornerRadius: 20))
    }
}

/// No recibe el teclado nunca.
final class MascotPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Recibe el ratón y coloca el personaje y el globo. Lo que se sale de la ventana no se pinta: así se asoma.
final class MascotContentView: NSView {
    let head: NSView
    private(set) var bubble: NSView?
    /// Dentro de la vista, desde abajo a la izquierda.
    private(set) var headRect = CGRect.zero

    var onDown: () -> Void = {}
    var onDrag: () -> Void = {}
    var onUp: () -> Void = {}
    var onRightClick: (NSEvent) -> Void = { _ in }
    var onSwipe: () -> Void = {}
    var onHover: () -> Void = {}
    private var travelled: CGFloat = 0

    init(head: NSView) {
        self.head = head
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        head.wantsLayer = true
        addSubview(head)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Abrir \(AppName.spoken)")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func place(_ layout: MascotSpot.Layout, bubble view: NSView?) {
        let size = layout.panel.size
        headRect = CGRect(x: layout.head.minX, y: size.height - layout.head.maxY, width: layout.head.width, height: layout.head.height)
        head.layer?.removeAllAnimations()
        head.frame = CGRect(origin: .zero, size: size)
        if view !== bubble {
            bubble?.removeFromSuperview()
            bubble = view
            if let view { addSubview(view) }
        }
        if let rect = layout.bubble { bubble?.frame = rect.insetBy(dx: -MascotSpot.bubbleShadow, dy: -MascotSpot.bubbleShadow) }
    }

    /// El globo sin el sitio de su sombra.
    var bubbleRect: CGRect? { bubble.map { $0.frame.insetBy(dx: MascotSpot.bubbleShadow, dy: MascotSpot.bubbleShadow) } }

    /// El personaje sube desde `from` puntos más abajo (o baja hasta ahí). Lo mueve el servidor de dibujo.
    func slide(from: CGFloat, to: CGFloat, duration: Double) {
        let animation = CABasicAnimation(keyPath: "transform.translation.y")
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: to == 0 ? .easeOut : .easeIn)
        // Al agacharse se queda abajo hasta que se quita la ventana.
        animation.fillMode = .both
        animation.isRemovedOnCompletion = to == 0
        head.layer?.add(animation, forKey: "slide")
    }

    func fadeIn() {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 0
        animation.toValue = 1
        animation.duration = 0.2
        layer?.add(animation, forKey: "fade")
    }

    func isTarget(_ p: CGPoint) -> Bool { MascotSpot.isOnHead(p, headRect) || bubbleRect?.contains(p) == true }

    override func hitTest(_ point: NSPoint) -> NSView? { isTarget(convert(point, from: superview)) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { onRightClick(event) } else { onDown() }
    }
    override func mouseDragged(with event: NSEvent) { onDrag() }
    override func mouseUp(with event: NSEvent) { onUp() }
    override func rightMouseDown(with event: NSEvent) { onRightClick(event) }
    override func mouseMoved(with event: NSEvent) { onHover() }
    override func mouseEntered(with event: NSEvent) { onHover() }
    override func mouseExited(with event: NSEvent) { onHover() }
    override func accessibilityPerformPress() -> Bool {
        onDown()
        onUp()
        return true
    }

    // Deslizar con dos dedos, hacia donde sea.
    override func scrollWheel(with event: NSEvent) {
        guard event.momentumPhase == [] else { return }
        if event.phase == .began { travelled = 0 }
        travelled += hypot(event.scrollingDeltaX, event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 1 : 10)
        if travelled > 30 { travelled = 0; onSwipe() }
    }
}
