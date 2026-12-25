import SwiftUI

/// Lo que se ve, ya decidido. Las vistas no miran ni el reloj ni los datos.
struct ClockFocus: Equatable {
    var face: FocusFace
    var title: String
    var minutes: Int
    /// Lo que queda del total, de 1 a 0.
    var fractionLeft: Double
}

struct ClockContent: Equatable {
    var time = ""
    var line = ""
    var isNight = false
    var focus: ClockFocus?
    /// La última concentración, para deshacer el paso cuando ya no hay nada en marcha.
    var lastFocus: ClockFocus?
    var alert: ClockAlertText?
    var shiftX = 0.0, shiftY = 0.0
}

/// Por dónde va la concentración, en números que se pueden animar: así, al cambiar el minuto, el naranja, la barra y los ojos
/// van a su sitio en vez de saltar.
struct ClockPace: Equatable {
    /// La barra de La cara, de 0 a 1.
    var progress: Double
    /// El borde del naranja de Los bloques.
    var level: Double
    /// 1: se ha acabado el tiempo.
    var over: Double

    init(_ focus: ClockFocus) {
        progress = 1 - focus.fractionLeft
        level = ClockRules.level(fractionLeft: focus.fractionLeft)
        over = focus.fractionLeft <= 0 ? 1 : 0
    }

    typealias Moving = AnimatablePair<Double, AnimatablePair<Double, Double>>
    var animatableData: Moving {
        get { AnimatablePair(progress, AnimatablePair(level, over)) }
        set { (progress, level, over) = (newValue.first, newValue.second.first, newValue.second.second) }
    }
}

struct ClockAlertText: Equatable {
    var headline: String
    var detail: String
}

private func smooth(_ t: Double, _ a: Double = 0, _ b: Double = 1) -> Double {
    let x = max(0, min(1, (t - a) / (b - a)))
    return x * x * (3 - 2 * x)
}
private func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }

/// El fondo de la pantalla, con su luz. Ocupa el dibujo y lo que sobre alrededor.
struct ClockGround: View {
    var colors: ClockColors
    var ground: ClockColors.Ground
    var margin: CGSize
    /// Cuánto queda del verde encima, durante el paso a la concentración naranja.
    var dayOver = 0.0

    var body: some View {
        let w = ClockDesign.size.width + 2 * margin.width, h = ClockDesign.size.height + 2 * margin.height
        ZStack(alignment: .topLeading) {
            cssGradient(colors.ground(ground), in: CGSize(width: w, height: h)).frame(width: w, height: h)
            if dayOver > 0 { cssGradient(colors.ground(.day), in: CGSize(width: w, height: h)).frame(width: w, height: h).opacity(dayOver) }
            EllipticalGradient(colors: [light.color, light.opacity(0).color], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                .frame(width: w * 0.9, height: h * 0.9)
                .offset(x: -w * 0.22, y: -h * 0.52)
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .clipped()
        .offset(x: -margin.width, y: -margin.height)
    }

    private var light: PersonaPalette.RGB {
        let a = colors.light(ground)
        guard dayOver > 0 else { return a }
        let b = colors.light(.day)
        var m = a.mixed(b, dayOver)
        m.a = mix(a.a, b.a, dayOver)
        return m
    }
}

/// La hora grande y el renglón de debajo.
private struct ClockHour: View {
    var content: ClockContent
    var color: Color
    var drop = 0.0
    var weight = 650.0

    var body: some View {
        ZStack(alignment: .topLeading) {
            ClockLine(text: content.time, size: 436, weight: weight, width: 92, tracking: -0.03, color: color, x: 597 - 0.012 * 436, baseline: 316 + 0.842 * 436 + 70 * drop, align: .center)
            ClockLine(text: content.line, size: fitted, weight: 600, tracking: -0.022, color: color, x: 597, baseline: 733 + 0.842 * 62 + 50 * drop, align: .center)
        }
    }

    private var fitted: CGFloat {
        let width = ClockType.width(content.line, ClockType.font(62, 600), tracking: -0.022 * 62)
        return width > 1130 ? 62 * 1130 / width : 62
    }
}

/// El reloj y las dos concentraciones, y todo lo que hay entre medias: `t` va de 0 (el reloj) a 1 (la concentración).
struct ClockStage: View, Animatable {
    var t: Double
    /// Nil: el de `content`, sin más.
    var pace: ClockPace?
    var content: ClockContent
    var colors: ClockColors
    var margin: CGSize
    var blink: Double?
    var done: () -> Void

    nonisolated var animatableData: AnimatablePair<Double, ClockPace.Moving> {
        get { AnimatablePair(t, pace?.animatableData ?? .zero) }
        set {
            t = newValue.first
            pace?.animatableData = newValue.second
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if t <= 0 {
                ClockGround(colors: colors, ground: .day, margin: margin)
                ClockBobView(bob: .day, palette: colors.palette(.day), margin: margin, blink: blink)
                ClockHour(content: content, color: colors.eye.color)
            } else if let focus = content.focus ?? content.lastFocus {
                switch focus.face {
                case .face: face(focus, pace ?? ClockPace(focus))
                case .blocks: blocks(focus, pace ?? ClockPace(focus))
                }
            }
        }
        .frame(width: ClockDesign.size.width, height: ClockDesign.size.height, alignment: .topLeading)
    }

    /// Cuánto se ve la hora mientras se va.
    private var hour: Double { 1 - smooth(t, 0, 0.26) }

    // MARK: La cara

    @ViewBuilder private func face(_ focus: ClockFocus, _ pace: ClockPace) -> some View {
        let k = smooth(t, 0, 0.8), enter = smooth(t, 0.45, 0.9), end = smooth(t, 0.6, 1)
        let progress = pace.progress, task = colors.task.color

        ClockGround(colors: colors, ground: .orange, margin: margin, dayOver: 1 - k)
        ClockBobView(bob: ClockBob.day.mixed(.focused(progress: progress).mixed(.over, pace.over), k), palette: ClockColors.mix(colors.palette(.day), colors.palette(.orange), k), margin: margin, blink: blink)
        if hour > 0 { ClockHour(content: content, color: colors.eye.color, drop: 1 - hour).opacity(hour) }
        if t >= 0.3 {
            ClockThread(progress: progress * enter, width: mix(52, 1082, smooth(t, 0.3, 0.85)), color: task).offset(x: 56, y: 384)
                .accessibilityHidden(true)
        }
        number(focus.minutes, color: task).opacity(enter).offset(y: 40 * (1 - enter))
        ZStack(alignment: .topLeading) {
            ClockTitle(text: focus.title, x: 790, y: 474, width: 360, color: colors.eye.color)
            ClockBigButton(title: "Hecho", fill: colors.eye.color, ink: colors.ink.color, action: done)
        }
        .opacity(end)
    }

    /// Los minutos y «min» en el mismo renglón. Con 100 o más, encoge hasta caber.
    private func number(_ minutes: Int, color: Color) -> some View {
        let digits = String(minutes)
        func widths(_ size: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
            let small = size * 0.357
            return (ClockType.width(digits, ClockType.font(size, 650, width: 92), tracking: -0.03 * size), small * 0.12,
                    ClockType.width("min", ClockType.font(small, 650, width: 92), tracking: -0.02 * small))
        }
        let natural = widths(392), total = natural.0 + natural.1 + natural.2
        let size: CGFloat = total > 690 ? 392 * 690 / total : 392
        let w = widths(size), x = 51 - 0.012 * size
        return ZStack(alignment: .topLeading) {
            ClockLine(text: digits, size: size, weight: 650, width: 92, tracking: -0.03, color: color, x: x, baseline: 768)
            ClockLine(text: "min", size: size * 0.357, weight: 650, width: 92, tracking: -0.02, color: color, x: x + w.0 + w.1, baseline: 768)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(digits) minutos")
    }

    // MARK: Los bloques

    @ViewBuilder private func blocks(_ focus: ClockFocus, _ pace: ClockPace) -> some View {
        let kb = smooth(t, 0, 0.5), enter = smooth(t, 0.45, 0.9), end = smooth(t, 0.6, 1)
        let level = mix(834, pace.level, smooth(t, 0.3, 1))
        let top = edge(level)
        let head = ClockBob.head(top: ClockRules.headTop(level: level))
        let paint = colors.block(.orange), side = blockSide
        let width = ClockDesign.size.width + 2 * side, height = ClockDesign.size.height + margin.height - top
        let shape = UnevenRoundedRectangle(cornerRadii: .init(topLeading: 52, topTrailing: 52), style: .circular)

        ClockGround(colors: colors, ground: .day, margin: margin)
        ClockBobView(bob: ClockBob.day.mixed(head, kb), palette: colors.palette(.day), margin: margin, blink: blink)
        if hour > 0 { ClockHour(content: content, color: colors.eye.color, drop: 1 - hour).opacity(hour) }
        shape.fill(paint.colors[1].color)
            .frame(width: width, height: max(0, height))
            .shadow(color: Color(.sRGB, red: 4 / 255, green: 20 / 255, blue: 15 / 255, opacity: 0.42), radius: 14, y: -4)
            .offset(x: -side, y: top)
        if enter > 0 { layer(focus, color: colors.over.color).opacity(enter) }
        ZStack(alignment: .topLeading) {
            cssGradient(paint.colors, in: CGSize(width: width, height: height), middle: 0.55)
                .frame(width: width, height: max(0, height))
                .offset(x: -side, y: top)
            // Lo mismo, en tinta, solo dentro del naranja.
            layer(focus, color: paint.ink.color)
                .mask(alignment: .topLeading) { shape.frame(width: width, height: max(0, height)).offset(x: -side, y: top) }
                .accessibilityHidden(true)
        }
        .mask(alignment: .topLeading) { shape.frame(width: width, height: max(0, height)).offset(x: -side, y: top) }
        .allowsHitTesting(false)
        ClockBigButton(title: "Hecho", fill: colors.paper.color, ink: colors.ink.color, shadow: Color(.sRGB, red: 120 / 255, green: 46 / 255, blue: 8 / 255, opacity: 0.45), action: done)
            .opacity(end)
    }

    /// Lo que sale por cada lado del dibujo: hasta el borde de la pantalla y los 4 puntos que se mueve.
    private var blockSide: Double { max(0, margin.width - 4) }

    /// El borde en la pantalla: con más alto que el dibujo, el naranja lleno llega arriba y el vacío sale por abajo.
    private func edge(_ level: Double) -> Double {
        if level < 400 { return level - margin.height * (1 - level / 400) }
        return level + margin.height * max(0, (level - 768) / 66)
    }

    private func layer(_ focus: ClockFocus, color: Color) -> some View {
        let digits = String(focus.minutes), weight = colors.isLight ? 570.0 : 650.0, heading = colors.isLight ? 610.0 : 660.0
        let natural = ClockType.width(digits, ClockType.font(600, weight, width: 92), tracking: -0.03 * 600)
        return ZStack(alignment: .topLeading) {
            ClockLine(text: digits, size: natural > 690 ? 600 * 690 / natural : 600, weight: weight, width: 92, tracking: -0.03, color: color, x: 43, baseline: 492)
                .accessibilityLabel("\(digits) minutos")
            ClockLine(text: "min", size: 120, weight: heading, tracking: -0.03, color: color, x: 49, baseline: 519 + 0.842 * 120)
                .accessibilityHidden(true)
            ClockTitle(text: focus.title, x: 51, y: 635, width: 706, color: color)
        }
        .frame(width: ClockDesign.size.width, height: ClockDesign.size.height, alignment: .topLeading)
    }
}

/// Las horas de silencio: sin color, los ojos cerrados y la hora fina, en el mismo sitio.
struct ClockNight: View {
    var content: ClockContent
    var margin: CGSize

    var body: some View {
        var bob = ClockBob.day
        bob.top = 66
        bob.py = 236
        let eye = PersonaPalette.RGB(0x58290f).color, ground = PersonaPalette.RGB(0x120806).color
        return ZStack(alignment: .topLeading) {
            ground.frame(width: ClockDesign.size.width + 2 * margin.width, height: ClockDesign.size.height + 2 * margin.height)
                .offset(x: -margin.width, y: -margin.height)
            Canvas { context, _ in
                context.translateBy(x: margin.width, y: margin.height)
                context.fill(bob.outline, with: .color(.black))
                for (center, scale) in bob.eyes {
                    var c = context
                    c.translateBy(x: center.x, y: center.y)
                    c.rotate(by: .degrees(bob.tilt))
                    c.scaleBy(x: scale, y: 1)
                    let h = bob.e * 0.152
                    c.fill(Path(roundedRect: CGRect(x: -bob.e / 2, y: -h / 2, width: bob.e, height: h), cornerRadius: h / 2), with: .color(eye))
                }
            }
            .frame(width: ClockDesign.size.width + 2 * margin.width, height: ClockDesign.size.height + 2 * margin.height)
            .offset(x: -margin.width, y: -margin.height)
            .accessibilityHidden(true)
            ClockLine(text: content.time, size: 436, weight: 430, width: 92, tracking: -0.03, color: PersonaPalette.RGB(0x7f3e1d).color,
                      x: 597 - 0.012 * 436, baseline: 316 + 0.842 * 436, align: .center)
        }
        .frame(width: ClockDesign.size.width, height: ClockDesign.size.height, alignment: .topLeading)
    }
}

/// «Sal en 10 minutos»: toda la pantalla en amarillo, con la forma de la cara que estuviera puesta.
struct ClockAlert: View {
    var alert: ClockAlertText
    var isBlocks: Bool
    var colors: ClockColors
    var margin: CGSize
    var blink: Double?
    var ok: () -> Void

    var body: some View {
        let width = ClockType.width(alert.headline, ClockType.font(144, 650, width: 92), tracking: -0.03 * 144)
        let size: CGFloat = width > 1094 ? 144 * 1094 / width : 144
        ZStack(alignment: .topLeading) {
            if isBlocks {
                let paint = colors.block(.yellow), side = max(0, margin.width - 4)
                let block = CGSize(width: ClockDesign.size.width + 2 * side, height: ClockDesign.size.height - 334 + margin.height)
                ClockGround(colors: colors, ground: .day, margin: margin)
                ClockBobView(bob: .head(top: 66, look: false), palette: colors.palette(.day), margin: margin, blink: blink)
                UnevenRoundedRectangle(cornerRadii: .init(topLeading: 52, topTrailing: 52), style: .circular)
                    .fill(cssGradient(paint.colors, in: block, middle: 0.55))
                    .frame(width: block.width, height: block.height)
                    .shadow(color: .black.opacity(0.3), radius: 14, y: -4)
                    .offset(x: -side, y: 334)
                ClockLine(text: alert.headline, size: size, weight: 650, width: 92, tracking: -0.03, color: paint.ink.color, x: 50, baseline: 416 + 0.842 * 144)
                ClockTitle(text: alert.detail, x: 51, y: 635, width: 706, color: paint.ink.color)
                ClockBigButton(title: "Vale", fill: colors.paper.color, ink: colors.ink.color, shadow: .black.opacity(0.25), action: ok)
            } else {
                ClockGround(colors: colors, ground: .yellow, margin: margin)
                ClockBobView(bob: .day, palette: colors.palette(.yellow), margin: margin, blink: blink)
                ClockLine(text: alert.headline, size: size, weight: 650, width: 92, tracking: -0.03, color: PersonaPalette.RGB(0xffcb57).color, x: 50, baseline: 416 + 0.842 * 144)
                ClockTitle(text: alert.detail, x: 51, y: 635, width: 706, color: colors.eye.color)
                ClockBigButton(title: "Vale", fill: colors.eye.color, ink: colors.ink.color, action: ok)
            }
        }
        .frame(width: ClockDesign.size.width, height: ClockDesign.size.height, alignment: .topLeading)
    }
}

/// La bandeja que sube al tocar.
struct ClockTray: View {
    var title: String
    /// «Empezar» o «Dejarlo». Nil: no hay qué.
    var action: String?
    var colors: ClockColors
    var margin: CGSize
    var act: () -> Void
    var leave: () -> Void

    var body: some View {
        HStack(spacing: 20) {
            Text(title).font(Font(ClockType.font(52, 640))).kerning(-1.35).foregroundStyle(colors.ink.color)
                .lineLimit(2).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading)
            if let action { button(action, fill: colors.suavePaper.color, ink: colors.ink.color, act) }
            button("Salir", fill: colors.ink.color, ink: colors.paper.color, leave)
        }
        .padding(.horizontal, 56)
        // Lo que la pantalla tenga de más alto que el dibujo: si no, en 13 pulgadas asoma medio «Hecho».
        .frame(width: ClockDesign.size.width, height: 178 + max(0, margin.height - 8))
        .padding(.horizontal, max(0, margin.width - 4))
        .padding(.bottom, margin.height)
        .background(UnevenRoundedRectangle(cornerRadii: .init(topLeading: 52, topTrailing: 52), style: .circular).fill(colors.paper.color)
            .shadow(color: .black.opacity(0.4), radius: 14, y: -4))
        // Un toque en la bandeja no es un toque en la pantalla.
        .contentShape(Rectangle())
        .onTapGesture {}
    }

    private func button(_ title: String, fill: Color, ink: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Font(ClockType.font(46, 620))).kerning(-0.46).foregroundStyle(ink)
                .frame(width: 250, height: 118)
                .background(Capsule(style: .circular).fill(fill))
                .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(.plain)
    }
}
