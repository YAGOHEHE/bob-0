import NimbusWeather
import SwiftUI

/// Todo lo que va detrás del personaje: el cielo, el filtro tras las letras, el arco y el punto del sol.
struct WeatherBackdrop: Equatable {
    /// Nil: no hay datos o no hay sitio; un cielo liso que no pretende ser el de aquí.
    var scene: SkyScene?
    var transition: Double = 1.2
    var ink: WeatherInk
    var filter: Filter?
    var arcs: Arcs?
    var sun: Sun?
    /// La lámina de abajo: tras ella el personaje solo se ve a través del cristal.
    var sheet: CGRect = .zero
    var sheetRadius: CGFloat = 0
    /// El alto de la sombra de nube que oscurece arriba, tras las cápsulas (talla vertical del iPad).
    var topShade: CGFloat = 0
    /// Cuánto se aclara la foto en Claro (talla vertical del iPad).
    var wash: Double = 0
    var halo: Halo?
    /// El velo azulado de la noche y de la lluvia (talla vertical del iPad, dibujos 31 y 32).
    var veil: Veil?

    enum Veil: CaseIterable { case night, rain }
    struct Halo: Equatable {
        var point: CGPoint
        var radius: CGFloat
        /// En Claro, dorado; si no, blanco.
        var isWarm: Bool
    }

    /// Un oscurecido suave y local detrás de las letras, como el filtro degradado de un fotógrafo.
    struct Filter: Equatable {
        var centre: CGPoint
        var size: CGSize
        var opacity: Double
    }
    struct Arcs: Equatable {
        var day, night: [CGPoint]
        var dayOpacity, nightOpacity: Double
    }
    struct Sun: Equatable {
        var point: CGPoint
        /// Se ve el sol o la luna de verdad: el punto sobra.
        var isSeen: Bool
        var hole: CGFloat
    }
}

struct WeatherBackdropView: View {
    var backdrop: WeatherBackdrop
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let scene = backdrop.scene {
                SkyView(scene: scene, transition: backdrop.transition)
            } else {
                // Gris azulado, sin sol ni nubes: aquí no se sabe qué cielo hay.
                LinearGradient(colors: [Color(.sRGB, red: 0.19, green: 0.25, blue: 0.34), Color(.sRGB, red: 0.36, green: 0.43, blue: 0.52),
                                        Color(.sRGB, red: 0.48, green: 0.54, blue: 0.61)], startPoint: .top, endPoint: .bottom)
            }
            if backdrop.wash > 0 {
                // La foto aclarada en modo trama, como en `33`.
                LinearGradient(colors: [Color(.sRGB, red: 0.576, green: 0.714, blue: 0.925), Color(.sRGB, red: 0.64, green: 0.76, blue: 0.945)],
                               startPoint: .top, endPoint: .bottom)
                    .blendMode(.screen)
                    .opacity(backdrop.wash)
            }
            veils
            if let halo = backdrop.halo { haloView(halo) }
            if backdrop.topShade > 0 {
                LinearGradient(stops: [.init(color: Color(.sRGB, red: 0.56, green: 0.61, blue: 0.70), location: 0),
                                       .init(color: Color(.sRGB, red: 0.66, green: 0.70, blue: 0.78), location: 0.22),
                                       .init(color: Color(.sRGB, red: 0.87, green: 0.89, blue: 0.93, opacity: 0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: backdrop.topShade)
                    .blendMode(.multiply)
            }
            if let filter = backdrop.filter, filter.opacity > 0.005 { scrim(filter) }
            if let arcs = backdrop.arcs { lines(arcs) }
            if let sun = backdrop.sun {
                ZStack {
                    Circle().fill(WeatherInk.cream.opacity(0.24)).frame(width: 30, height: 30)
                    Circle().fill(backdrop.ink.sky).frame(width: 16, height: 16)
                }
                .opacity(sun.isSeen ? 0 : 1)
                .position(sun.point)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: backdrop.veil)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var veils: some View {
        if let veil = backdrop.veil {
            LinearGradient(stops: Self.stops(veil), startPoint: .top, endPoint: .bottom)
                .id(veil)
                .transition(.opacity)
        }
    }

    private static func stops(_ veil: WeatherBackdrop.Veil) -> [Gradient.Stop] {
        // Sacados de las fotos: lo que le falta al cielo de la app para quedar como el dibujado.
        func stop(_ r: Double, _ g: Double, _ b: Double, _ at: Double) -> Gradient.Stop {
            .init(color: Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: 0.4), location: at)
        }
        return switch veil {
        case .night: [stop(33, 46, 86, 0), stop(55, 68, 115, 0.1), stop(101, 116, 161, 0.47), stop(149, 160, 200, 0.7), stop(149, 160, 200, 1)]
        case .rain: [stop(70, 90, 110, 0), stop(110, 126, 140, 0.1), stop(104, 122, 137, 0.35), stop(62, 90, 112, 0.6), stop(80, 108, 130, 1)]
        }
    }

    /// El sol grande del dibujo: un disco y su luz.
    private func haloView(_ halo: WeatherBackdrop.Halo) -> some View {
        func stop(_ r: Double, _ g: Double, _ b: Double, _ a: Double, _ at: Double) -> Gradient.Stop {
            .init(color: Color(.sRGB, red: r, green: g, blue: b, opacity: a), location: at)
        }
        let stops = halo.isWarm
            ? [stop(1, 1, 1, 1, 0), stop(1, 0.99, 0.95, 1, 0.125), stop(1, 0.91, 0.65, 1, 0.145), stop(1, 0.92, 0.69, 0.72, 0.2),
               stop(1, 0.94, 0.78, 0.36, 0.36), stop(1, 0.96, 0.86, 0.12, 0.6), stop(1, 0.98, 0.92, 0, 1)]
            : [stop(1, 1, 1, 1, 0), stop(1, 1, 1, 1, 0.13), stop(1, 1, 1, 0.6, 0.18), stop(1, 1, 1, 0.22, 0.32), stop(1, 1, 1, 0.07, 0.56), stop(1, 1, 1, 0, 1)]
        return Circle()
            .fill(RadialGradient(stops: stops, center: .center, startRadius: 0, endRadius: halo.radius))
            .frame(width: 2 * halo.radius, height: 2 * halo.radius)
            .position(halo.point)
    }

    private func scrim(_ filter: WeatherBackdrop.Filter) -> some View {
        Canvas { context, _ in
            let tone = Color(.sRGB, red: 0.043, green: 0.102, blue: 0.188)
            let stops: [(Double, Double)] = [(0, 1), (0.34, 0.92), (0.54, 0.66), (0.74, 0.32), (0.89, 0.09), (1, 0)]
            context.translateBy(x: filter.centre.x, y: filter.centre.y)
            context.scaleBy(x: filter.size.width / 2, y: filter.size.height / 2)
            context.opacity = filter.opacity
            context.fill(Path(CGRect(x: -1, y: -1, width: 2, height: 2)),
                         with: .radialGradient(Gradient(stops: stops.map { .init(color: tone.opacity($0.1), location: $0.0) }),
                                               center: .zero, startRadius: 0, endRadius: 1))
        }
    }

    private func lines(_ arcs: WeatherBackdrop.Arcs) -> some View {
        Canvas { context, _ in
            context.drawLayer { layer in
                let style = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                for (points, opacity) in [(arcs.day, arcs.dayOpacity), (arcs.night, arcs.nightOpacity)] where points.count > 1 {
                    var path = Path()
                    path.addLines(points)
                    layer.stroke(path, with: .color(backdrop.ink.sky.opacity(opacity)), style: style)
                }
                // Alrededor del sol la línea se apaga.
                if let sun = backdrop.sun {
                    layer.blendMode = .destinationOut
                    let r = sun.hole
                    layer.fill(Path(ellipseIn: CGRect(x: sun.point.x - r, y: sun.point.y - r, width: 2 * r, height: 2 * r)),
                               with: .radialGradient(Gradient(stops: [.init(color: .black, location: 0.62), .init(color: .clear, location: 1)]),
                                                     center: sun.point, startRadius: 0, endRadius: r))
                }
            }
        }
    }
}

/// Lo que queda del personaje fuera de la lámina, también por sus esquinas redondas: lo de detrás lo dibuja el cristal, desenfocado.
struct OutsideSheet: Shape {
    /// Vacío: entero.
    var sheet: CGRect
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        // De sobra por los lados: la sombra y la respiración se salen.
        let box = rect.insetBy(dx: -200, dy: -200)
        guard !sheet.isEmpty else { return Path(box) }
        // Un punto por dentro, para que no quede una rendija con el borde del cristal.
        let s = sheet.insetBy(dx: 1, dy: 1), r = min(radius, s.height / 2)
        var path = Path()
        path.move(to: CGPoint(x: box.minX, y: box.minY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.minY))
        path.addLine(to: CGPoint(x: box.maxX, y: s.minY + r))
        path.addLine(to: CGPoint(x: s.maxX, y: s.minY + r))
        path.addArc(center: CGPoint(x: s.maxX - r, y: s.minY + r), radius: r, startAngle: .degrees(0), endAngle: .degrees(-90), clockwise: true)
        path.addArc(center: CGPoint(x: s.minX + r, y: s.minY + r), radius: r, startAngle: .degrees(-90), endAngle: .degrees(-180), clockwise: true)
        path.addLine(to: CGPoint(x: box.minX, y: s.minY + r))
        path.closeSubpath()
        return path
    }
}

/// Una lámina de cristal. Si la cabeza queda detrás, se difumina como a través del vidrio.
struct SkyGlass: View {
    var ink: WeatherInk
    var radius: CGFloat
    /// La cabeza, en las coordenadas de la lámina.
    var head: CGRect?
    var behind: Color = .black
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        shape.fill(reduceTransparency ? ink.solidGlass : ink.glass)
            .overlay {
                if let head, !reduceTransparency {
                    Canvas { context, _ in
                        context.addFilter(.blur(radius: 20))
                        context.fill(Path(ellipseIn: head.insetBy(dx: head.width * 0.03, dy: head.height * 0.02)), with: .color(behind.opacity(ink.isPale ? 0.3 : 0.64)))
                    }
                    .clipShape(shape)
                }
            }
            .overlay { shape.strokeBorder(LinearGradient(colors: [ink.glassEdge, .clear], startPoint: .top, endPoint: .center), lineWidth: 1) }
            .accessibilityHidden(true)
    }
}
