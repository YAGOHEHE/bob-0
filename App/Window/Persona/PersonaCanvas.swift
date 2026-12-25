import SwiftUI

/// El cuerpo y la cara van en capas aparte: al mirar o parpadear, el cuerpo no se vuelve a dibujar.
struct PersonaCanvas: View {
    let frame: PersonaFrame
    let palette: PersonaPalette
    /// Dormido, dos rayas en vez de los ojos entornados. Solo la mascota.
    var shutsAsStrokes = false

    var body: some View {
        ZStack {
            PersonaBodyLayer(shape: frame.body, palette: palette).equatable()
            PersonaFaceLayer(eyes: frame.eyes, line: frame.line, palette: palette, shutsAsStrokes: shutsAsStrokes).equatable()
        }
        .opacity(frame.opacity)
    }
}

extension PersonaFrame.Body {
    /// Rectángulo de esquinas elípticas, como `border-radius` con dos radios.
    func outline(in r: CGRect) -> Path {
        let s = self
        let k = 0.5522847498
        var p = Path()
        p.move(to: CGPoint(x: r.minX + s.xl, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - s.xr, y: r.minY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + s.yt), control1: CGPoint(x: r.maxX - s.xr * (1 - k), y: r.minY), control2: CGPoint(x: r.maxX, y: r.minY + s.yt * (1 - k)))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - s.yb))
        p.addCurve(to: CGPoint(x: r.maxX - s.xr, y: r.maxY), control1: CGPoint(x: r.maxX, y: r.maxY - s.yb * (1 - k)), control2: CGPoint(x: r.maxX - s.xr * (1 - k), y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + s.xl, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.minX, y: r.maxY - s.yb), control1: CGPoint(x: r.minX + s.xl * (1 - k), y: r.maxY), control2: CGPoint(x: r.minX, y: r.maxY - s.yb * (1 - k)))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + s.yt))
        p.addCurve(to: CGPoint(x: r.minX + s.xl, y: r.minY), control1: CGPoint(x: r.minX, y: r.minY + s.yt * (1 - k)), control2: CGPoint(x: r.minX + s.xl * (1 - k), y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// El lienzo sobresale un poco para que al respirar no se vea el borde de abajo.
private let bleed: CGFloat = 12

private struct PersonaBodyLayer: View, Equatable {
    let shape: PersonaFrame.Body?
    let palette: PersonaPalette

    nonisolated static func == (a: Self, b: Self) -> Bool { MainActor.assumeIsolated { a.shape == b.shape && a.palette == b.palette } }

    var body: some View {
        Canvas { context, _ in
            guard let shape else { return }
            context.translateBy(x: bleed + shape.rect.midX, y: bleed + shape.rect.midY)
            context.rotate(by: .degrees(shape.rotation))
            let w = shape.rect.width, h = shape.rect.height
            let box = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
            let outline = shape.outline(in: box)

            var shadowed = context
            shadowed.addFilter(.shadow(color: palette.shadow.color, radius: 22, x: 0, y: 14, options: .shadowOnly))
            shadowed.fill(outline, with: .color(.black))
            context.fill(outline, with: .color(palette.body.color))

            // La luz, aparte: en la pastilla casi se apaga.
            var lit = context
            lit.clip(to: outline)
            lit.opacity = shape.light
            lit.drawLayer { layer in
                layer.translateBy(x: box.minX + w * 0.4, y: box.minY + h * 0.01)
                layer.scaleBy(x: w * 0.62, y: h * 0.62)
                let base = palette.body
                let gradient = Self.gradient([(0, palette.light), (0.38, palette.light.mixed(base, 0.62)), (0.66, base), (1.12, palette.deep)], reach: 1.12)
                layer.fill(Path(CGRect(x: -4, y: -4, width: 8, height: 8)), with: .radialGradient(gradient, center: .zero, startRadius: 0, endRadius: 1.12))

            }
            // El canto: sombra hacia dentro, desde arriba.
            var rim = context
            rim.clip(to: outline)
            rim.opacity = shape.light
            rim.addFilter(.blur(radius: 2.5))
            var hole = Path(box.insetBy(dx: -40, dy: -40))
            hole.addPath(shape.outline(in: box.insetBy(dx: -1, dy: -1).offsetBy(dx: 0, dy: 2)))
            rim.fill(hole, with: .color(palette.rim.color), style: FillStyle(eoFill: true))
        }
        .padding(-bleed)
    }

    /// CSS mezcla estos degradados en oklab: se le dan a SwiftUI con pasos intermedios ya mezclados.
    static func gradient(_ stops: [(Double, PersonaPalette.RGB)], reach: Double) -> Gradient {
        var result: [Gradient.Stop] = []
        for (a, b) in zip(stops, stops.dropFirst()) {
            for i in 0..<6 {
                let k = Double(i) / 6
                result.append(.init(color: a.1.mixed(b.1, k).color, location: (a.0 + (b.0 - a.0) * k) / reach))
            }
        }
        if let last = stops.last { result.append(.init(color: last.1.color, location: last.0 / reach)) }
        return Gradient(stops: result)
    }
}

private struct PersonaFaceLayer: View, Equatable {
    let eyes: [PersonaFrame.Eye]
    let line: PersonaFrame.Line?
    let palette: PersonaPalette
    let shutsAsStrokes: Bool

    nonisolated static func == (a: Self, b: Self) -> Bool {
        MainActor.assumeIsolated { a.eyes == b.eyes && a.line == b.line && a.palette == b.palette && a.shutsAsStrokes == b.shutsAsStrokes }
    }

    /// Solo el trozo de ventana donde hay cara: cada fotograma pinta pocos puntos. De 32 en 32 para no cambiar de tamaño a cada paso.
    private var area: CGRect {
        var area = line?.rect ?? .null
        for eye in eyes { area = area.union(CGRect(x: eye.center.x - eye.size, y: eye.center.y - eye.size, width: eye.size * 2, height: eye.size * 2)) }
        guard !area.isNull else { return .zero }
        let x = (area.minX / 32).rounded(.down) * 32, y = (area.minY / 32).rounded(.down) * 32
        return CGRect(x: x, y: y, width: (area.maxX / 32).rounded(.up) * 32 - x, height: (area.maxY / 32).rounded(.up) * 32 - y)
    }

    var body: some View {
        let area = area
        GeometryReader { _ in
            Canvas { context, _ in
                context.translateBy(x: -area.minX, y: -area.minY)
                if let line { draw(line, in: context) }
                for eye in eyes { draw(eye, in: context) }
            }
            .frame(width: area.width, height: area.height)
            .offset(x: area.minX, y: area.minY)
        }
    }

    private func draw(_ line: PersonaFrame.Line, in context: GraphicsContext) {
        var group = context
        group.opacity = line.opacity
        group.drawLayer { layer in
            let r = line.rect, radius = r.height / 2
            layer.fill(Path(roundedRect: r, cornerRadius: radius), with: .color(palette.eye.opacity(0.22).color))
            let done = CGRect(x: r.minX, y: r.minY, width: r.width * line.progress, height: r.height)
            if done.width > 0 { layer.fill(Path(roundedRect: done, cornerSize: CGSize(width: min(radius, done.width / 2), height: radius)), with: .color(palette.eye.color)) }
        }
    }

    private func draw(_ eye: PersonaFrame.Eye, in context: GraphicsContext) {
        let e = eye.size
        guard e > 0 else { return }
        var c = context
        c.translateBy(x: eye.center.x, y: eye.center.y)
        c.rotate(by: .radians(eye.angle))
        c.scaleBy(x: eye.scaleX, y: 1)
        // Al final del sueño el ojo se funde en su raya.
        let stroke = shutsAsStrokes ? min(1, max(0, (eye.shut - 0.8) / 0.2)) : 0
        if stroke > 0 {
            var line = c
            line.opacity = stroke
            line.fill(Path(roundedRect: CGRect(x: -e / 2, y: -e * 0.1, width: e, height: e * 0.2), cornerRadius: e * 0.1), with: .color(palette.eye.color))
            if stroke == 1 { return }
            c.opacity = 1 - stroke
        }
        // Desde aquí, la caja del ojo va de (0, 0) a (e, e).
        c.translateBy(x: -e / 2, y: -e / 2)
        let box = CGRect(x: 0, y: 0, width: e, height: e), circle = Path(ellipseIn: box)

        var shadow = c
        shadow.addFilter(.blur(radius: e * 0.075))
        shadow.fill(Path(ellipseIn: box.insetBy(dx: e * 0.05, dy: e * 0.05).offsetBy(dx: 0, dy: e * 0.1)), with: .color(palette.deep.color))

        func lidColor(_ color: PersonaPalette.RGB) -> PersonaPalette.RGB { eye.calm > 0 && !palette.isSoft ? color.mixed(palette.body, eye.calm * 0.48) : color }
        c.fill(circle, with: .linearGradient(PersonaBodyLayer.gradient([(0.08, lidColor(palette.lidTop)), (0.52, lidColor(palette.lidMiddle)), (1, lidColor(palette.lidBottom))], reach: 1),
                                             startPoint: .zero, endPoint: CGPoint(x: 0, y: e)))

        // Dos elipses recortan el ojo: el párpado, desde arriba, y la sonrisa, desde abajo.
        func ellipse(_ rx: Double, _ ry: Double, _ y: Double) -> Path { Path(ellipseIn: CGRect(x: e / 2 - rx * e, y: (y - ry) * e, width: 2 * rx * e, height: 2 * ry * e)) }
        var white = c
        white.clip(to: circle)
        white.clip(to: ellipse(0.9 * 0.995, 0.6 * 0.995, eye.lid), options: .inverse)
        white.clip(to: ellipse(0.66 * 0.992, 0.58 * 0.992, eye.smile), options: .inverse)
        let glint = CGPoint(x: eye.glint.x * e, y: eye.glint.y * e)
        let far = hypot(max(glint.x, e - glint.x), max(glint.y, e - glint.y))
        white.fill(circle, with: .radialGradient(PersonaBodyLayer.gradient([(0.5, palette.eye), (0.74, palette.eye.mixed(palette.eyeEdge, 0.4)), (1, palette.eyeEdge)], reach: 1),
                                                 center: glint, startRadius: 0, endRadius: far))
        // La sombra que deja el párpado justo debajo.
        var lid = white
        lid.translateBy(x: e / 2, y: eye.lid * e)
        lid.scaleBy(x: 0.9 * e, y: 0.6 * e)
        let soft = Gradient(stops: [.init(color: palette.body.opacity(0.55).color, location: 0.99 / 1.14),
                                    .init(color: palette.body.opacity(0.16).color, location: 1.05 / 1.14),
                                    .init(color: palette.body.opacity(0).color, location: 1)])
        lid.fill(Path(ellipseIn: CGRect(x: -1.14, y: -1.14, width: 2.28, height: 2.28)), with: .radialGradient(soft, center: .zero, startRadius: 0, endRadius: 1.14))
    }
}
