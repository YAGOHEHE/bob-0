import NimbusCore
import SwiftUI
import WidgetKit

extension EnvironmentValues {
    /// Fuera de WidgetKit no hay modo de dibujo: aquí se puede forzar el apagado.
    @Entry var widgetMode = WidgetMode.full
    /// El botón que apunta una lección. Lo pone la extensión, que es quien tiene el App Intent; sin él, solo se dibuja.
    @Entry var widgetLessonButton: ((UUID, Bool, AnyView) -> AnyView)? = nil
}

/// El contenido de un widget, sin su fondo.
struct WidgetContentView: View {
    let layout: WidgetLayout
    @Environment(\.widgetLessonButton) private var lessonButton

    var body: some View {
        ZStack(alignment: .topLeading) {
            WidgetMarksView(marks: layout.marks, style: layout.style, size: layout.size)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(layout.state.spoken)
            ForEach(Array(layout.taps.enumerated()), id: \.offset) { _, tap in
                button(tap)
                    .accessibilityLabel(tap.spoken)
                    .offset(x: tap.frame.minX, y: tap.frame.minY)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
    }

    @ViewBuilder private func button(_ tap: WidgetTap) -> some View {
        let face = AnyView(WidgetMarksView(marks: tap.marks, style: layout.style, size: layout.size)
            .offset(x: -tap.frame.minX, y: -tap.frame.minY)
            .frame(width: tap.frame.width, height: tap.frame.height, alignment: .topLeading)
            .contentShape(Rectangle()))
        switch tap.action {
        case .link(let link): Link(destination: link.url) { face }
        case .lesson(let course, let undo):
            if let lessonButton { lessonButton(course, undo, face) } else { face }
        }
    }
}

private struct WidgetMarksView: View {
    let marks: [WidgetMark]
    let style: WidgetStyle
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                switch mark {
                case .box(let rect, let radius, let fill, let shadow):
                    WidgetBoxView(fill: fill, radius: radius)
                        .frame(width: rect.width, height: rect.height)
                        .background { if let shadow { WidgetShadowView(color: shadow, radius: radius) } }
                        .offset(x: rect.minX, y: rect.minY)
                case .text(let label): WidgetLabelView(label: label)
                case .head(let head):
                    WidgetHeadView(head: head, style: style).frame(width: size.width, height: size.height)
                        .mask { Path { path in
                            path.addRect(CGRect(origin: .zero, size: size))
                            for hole in head.holes { path.addRoundedRect(in: hole, cornerSize: CGSize(width: head.holeRadius, height: head.holeRadius), style: .circular) }
                        }.fill(style: FillStyle(eoFill: true)) }
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

/// La sombra de `0 10px 16px -9px`. En un `Canvas`, que se dibuja igual en el widget y en `--render`; `.blur` no.
private struct WidgetShadowView: View {
    let color: Color
    let radius: CGFloat
    private static let room: CGFloat = 20

    var body: some View {
        Canvas { context, size in
            let box = CGRect(x: Self.room, y: Self.room, width: size.width - 2 * Self.room, height: size.height - 2 * Self.room)
            context.addFilter(.blur(radius: 6))
            context.fill(Path(roundedRect: box.insetBy(dx: 9, dy: 9).offsetBy(dx: 0, dy: 10), cornerRadius: max(0, radius - 9)), with: .color(color))
        }
        .padding(-Self.room)
    }
}

/// Degradado con la inclinación de CSS.
struct WidgetBoxView: View {
    let fill: WidgetFill
    var radius: CGFloat = 0

    var body: some View {
        GeometryReader { box in
            let a: Double = fill.angle * .pi / 180
            let w = max(1, Double(box.size.width)), h = max(1, Double(box.size.height))
            let length: Double = abs(w * sin(a)) + abs(h * cos(a))
            let dx = sin(a) * length / 2 / w, dy = -cos(a) * length / 2 / h
            let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
            ZStack {
                shape.fill(LinearGradient(stops: fill.stops, startPoint: UnitPoint(x: 0.5 - dx, y: 0.5 - dy), endPoint: UnitPoint(x: 0.5 + dx, y: 0.5 + dy)))
                if let sheen = fill.sheen {
                    // `radial-gradient(90% 52% at 50% 0, …)`.
                    Ellipse().fill(EllipticalGradient(colors: [sheen, sheen.opacity(0)], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5))
                        .frame(width: w * 1.8, height: h * 2 * fill.sheenDepth)
                        .position(x: w / 2, y: 0)
                        .clipShape(shape)
                }
            }
        }
    }
}

private struct WidgetLabelView: View {
    let label: WidgetLabel

    var body: some View {
        let text = VStack(alignment: label.align, spacing: 0) {
            ForEach(Array(label.lines.enumerated()), id: \.offset) { _, line in
                spaced(line)
                    .font(.app(label.size, label.weight, contextual: label.tracking == 0))
                    .foregroundStyle(label.ink)
                    .lineLimit(1)
                    .fixedSize()
                    .offset(y: AppFont.baselineShift(label.size, label.weight, lineHeight: label.lineHeight))
                    .frame(height: label.size * label.lineHeight)
            }
        }
        .frame(width: label.frame.width, height: label.frame.height, alignment: Alignment(horizontal: label.align, vertical: .top))
        Group {
            if label.isAccent { text.widgetAccentable() } else { text }
        }
        .offset(x: label.frame.minX, y: label.frame.minY)
    }

    /// El espaciado, en todos menos en el último: SwiftUI recorta el texto a su ancho ya restado y el signo saldría
    /// con un tajo. Tampoco en el signo menos.
    private func spaced(_ line: String) -> Text {
        var done = Text(verbatim: ""), run = ""
        for (i, character) in zip(line.indices, line) {
            if character != WidgetFit.untracked, line.index(after: i) != line.endIndex {
                run.append(character)
            } else {
                done = done + Text(verbatim: run).tracking(label.tracking * label.size) + Text(verbatim: String(character))
                run = ""
            }
        }
        return done
    }
}

private struct WidgetHeadView: View {
    let head: WidgetHead
    let style: WidgetStyle
    @Environment(\.self) private var environment

    var body: some View {
        var frame = frame
        // Dormido son dos rayas: con el párpado de la app solo quedaría una rendija.
        let lines = head.face == .asleep ? frame.eyes : []
        if !lines.isEmpty { frame.eyes = [] }
        return ZStack {
            PersonaCanvas(frame: frame, palette: palette)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, eye in
                Capsule().fill(palette.eye.color)
                    .frame(width: eye.size * eye.scaleX, height: eye.size * 0.2)
                    .rotationEffect(.radians(eye.angle))
                    .position(eye.center)
            }
        }
        .accessibilityHidden(true)
    }

    private var frame: PersonaFrame {
        var motion = PersonaMotion(now: 0, random: { 0.5 })
        motion.reducedMotion = true
        motion.move(to: .peek(head.box), animated: false)
        switch head.face {
        case .open: break
        case .happy: motion.smile(for: 1)
        case .asleep: motion.sleep(over: 0)
        }
        if head.gaze != .zero { motion.look(at: .unit(head.gaze.x, head.gaze.y), for: 1_000_000) }
        var frame = PersonaFrame(motion.settled())
        if !head.hasBody {
            frame.body = nil
            // Sueltos van como en el catálogo, derechos y con el izquierdo algo estrecho y bajo, no como en la cabeza girada.
            let e = head.box.width / 2.38
            for (i, (x, y, narrow)) in zip(frame.eyes.indices, [(0.46, 0.57, 0.92), (1.88, 0.5, 1.0)]) {
                frame.eyes[i].center = CGPoint(x: head.box.minX + x * e, y: head.box.minY + y * e)
                frame.eyes[i].size = e
                frame.eyes[i].angle = 0
                frame.eyes[i].scaleX = narrow
            }
        }
        // Apagado no hay brillos: el cuerpo es un tono liso.
        if style.muted { frame.body?.light = 0 }
        return frame
    }

    private var palette: PersonaPalette {
        let light = PersonaPalette.RGB(style.cueLightHex)
        var palette = PersonaPalette(theme: style.theme, tint: WidgetStyle.rgb(style.cueLightHex), environment: environment)
        let body = PersonaPalette.RGB(style.cueHex)
        palette.body = body
        palette.deep = body
        palette.light = light
        palette.shadow = body.opacity(0)
        palette.rim = light.opacity(0)
        // Los ojos sueltos no tienen cuerpo del que salga el párpado ni sobre el que hacer sombra. Sonriendo, el párpado
        // dejaría ver el disco del ojo bajo la sonrisa.
        if !head.hasBody || head.face == .happy {
            palette.lidTop = body.opacity(0)
            palette.lidMiddle = body.opacity(0)
            palette.lidBottom = body.opacity(0)
            // Y sin la sombra del ojo, que es otro disco; el cuerpo ya va pintado liso por debajo.
            palette.deep = body.opacity(0)
        }
        if style.muted {
            // Sin color: el cuerpo, oscuro translúcido; los ojos, blancos.
            let dark = PersonaPalette.RGB(0x18202c, alpha: head.hasBody ? 0.42 : 0)
            palette.body = dark
            palette.deep = dark.opacity(0)
            palette.eye = PersonaPalette.RGB(0xffffff)
            palette.eyeEdge = PersonaPalette.RGB(0xffffff)
            palette.lidTop = dark.opacity(0)
            palette.lidMiddle = dark.opacity(0)
            palette.lidBottom = dark.opacity(0)
        }
        return palette
    }
}

/// El fondo del widget: va en `containerBackground`, y el sistema lo quita cuando apaga.
struct WidgetBackdropView: View {
    let backdrop: WidgetBackdrop
    let style: WidgetStyle
    var photo: WidgetPhoto?
    var metrics = WidgetMetrics.current

    /// En el Mac la foto ya llega revelada para su hora. En el iPad es la de fábrica: de noche se deja ver el degradado.
    private func photoStrength(_ sky: SkyPiece) -> Double { metrics == .pad && sky.top.reduce(0, +) < 0.5 ? 0.35 : 1 }

    /// El velo, del color contrario a la tinta. Sin revelar, una nube blanca se comería la letra: cuanto más clara la foto, más velo.
    private func veil(_ sky: SkyPiece) -> [Color] {
        if sky.darkInk { return [.white.opacity(0.12), .white.opacity(0.42)] }
        let more = metrics == .pad && photoStrength(sky) == 1 ? min(1, max(0, ((photo?.brightness ?? 0) - 0.35) / 0.35)) : 0
        return [WidgetStyle.rgb(0x10224e, 0.16 + 0.32 * more), WidgetStyle.rgb(0x101e46, 0.5 + 0.2 * more)]
    }

    var body: some View {
        switch backdrop {
        case .fill(let fill): WidgetBoxView(fill: fill)
        case .ground:
            ZStack {
                WidgetBoxView(fill: WidgetFill(stops: [.init(color: style.ground[0], location: 0), .init(color: style.ground[1], location: 0.5),
                                                      .init(color: style.ground[2], location: 1)], angle: 170))
                // `radial-gradient(70% 90% at 12% -10%, …)`.
                GeometryReader { box in
                    // Color liso con máscara: un degradado hasta el mismo color transparente deja anillos.
                    Ellipse().fill(style.glow)
                        .mask { EllipticalGradient(colors: [.white, .white.opacity(0)], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5) }
                        .frame(width: box.size.width * 1.4, height: box.size.height * 1.8)
                        .position(x: box.size.width * 0.12, y: -box.size.height * 0.1)
                }
            }
            .clipped()
        case .sky(let sky):
            ZStack {
                WidgetBoxView(fill: WidgetFill(stops: [.init(color: WidgetLayout.color(sky.top), location: 0), .init(color: WidgetLayout.color(sky.bottom), location: 1)]))
                if let photo {
                    Color.clear.overlay { Image(widgetPhoto: photo).resizable().aspectRatio(contentMode: .fill) }.clipped()
                        .opacity(photoStrength(sky))
                }
                LinearGradient(colors: veil(sky), startPoint: .top, endPoint: .bottom)
            }
        }
    }
}
