import NimbusCore
import NimbusWeather
import SwiftUI

// Hoy en vertical (`MEDIDAS.md`, apartado 2). Qué va dónde, en `TallTodayLayout`; lo que va detrás de Bob-0, en `TallTodayBehind`.

struct TallToday: View {
    var model: WindowModel
    var stage: TallStage
    var state: TallTodayState
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @Environment(\.piecePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @AppStorage(PadExpiry.key) private var mutedDay = ""
    @Environment(\.padExpiry) private var padExpiry

    private var board: TodayBoard { model.today }

    var body: some View {
        let colors = TallColors(theme)
        let real = board.drawing(now: model.now, calendar: model.calendar)
        let drawing = state.shown(real)
        let amberUp = state.isAmberUp(real)
        let _ = mutedDay
        let expiry = PadExpiry.notice(padExpiry, isRendering: isRendering, now: model.now, calendar: model.calendar)
        let layout = TallTodayLayout(board: board, drawing: drawing, expiring: expiry != nil)

        ZStack(alignment: .topLeading) {
            TallEyes(model: model, rect: stage.onBody(layout.eyesTouch.minX, layout.eyesTouch.minY, layout.eyesTouch.width, layout.eyesTouch.height))
                .accessibilitySortPriority(-1)

            hour(layout, amberUp: amberUp).accessibilitySortPriority(4)
            if layout.saysNoHour {
                // Con el aviso de que caduca, Bob-0 asoma a la derecha: en grande le tapaba la frente.
                TallText("Nada más", "con hora.", size: stage.pt(layout.expiry == nil ? 150 : 108), weight: theme.titleWeight, tracking: -0.026, lineHeight: 142.0 / 150)
                    .foregroundStyle(theme.over)
                    .offset(x: stage.x(44), y: stage.y(42))
                    .accessibilityAddTraits(.isHeader)
                    .tallPiece(0, still: true)
            } else if let next = board.next {
                nextText(next, layout, colors, amberUp: amberUp)
                    .tallPiece(1)
                    .accessibilitySortPriority(3)
            }
            credit(layout, amberUp: amberUp)

            // A dónde mira y, sin cuerpo entero, dónde va la cabeza.
            Color.clear.personaGaze(gaze(layout)).accessibilityHidden(true)
            if case let .head(r) = layout.bob {
                let rect = CGRect(x: stage.mid(r.minX), y: stage.up(r.minY), width: stage.pt(r.width), height: stage.pt(r.height))
                Color.clear.personaSlot(.peek).padPlace(rect).accessibilityHidden(true)
            }

            if let y = layout.nothingY, let empty = board.empty { nothing(empty, y: y, hasBelow: layout.tomorrow != nil).tallPiece(1) }
            if let block = layout.tomorrow, let tomorrow = board.tomorrow { TallTomorrow(tomorrow: tomorrow, rect: rect(block), isOnBody: true, stage: stage).tallPiece(2) }

            if let block = layout.waiting, let first = board.waiting {
                let all = board.allWaiting
                let card = state.waiting(first, all)
                TallWaiting(model: model, card: card, more: max(0, all.count - 1), rect: rect(block, extra: 0), style: layout.waitingStyle, isOnBody: layout.blocksOnBody, stage: stage) {
                    state.pass(all)
                }
                .tallPiece(3)
                .accessibilitySortPriority(1)
                // Encima de la sombra de la tarea. Al dejarla, sale cuando el bloque ya se ha encogido.
                .zIndex(2)
                .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(reduceMotion ? 0 : 0.2)), removal: .opacity))
            }
            if let block = layout.task, let task = board.task {
                // Montado, sigue 60 por debajo del siguiente.
                let extra: CGFloat = layout.taskStyle == .mounted && layout.waiting != nil ? 60 : 0
                TallTask(model: model, card: task, rect: rect(block, extra: extra), extra: stage.pt(extra), style: layout.taskStyle, isOnBody: layout.blocksOnBody,
                         stage: stage, state: state)
                    .tallPiece(2)
                    .accessibilitySortPriority(2)
                    // En marcha crece por encima de quien espera.
                    .zIndex(layout.taskStyle == .running ? 3 : 1)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 40)))
            }
            if let block = layout.expiry, let expiry {
                TallExpiry(expiry: expiry, now: model.now, rect: rect(block), stage: stage,
                           how: { model.app.onShowRenewal() }, later: { mutedDay = PadExpiry.day(model.now, model.calendar) })
                    .tallPiece(2)
                    .accessibilitySortPriority(2.8)
                    // Se va antes de que llegue lo que estaba debajo.
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.12))))
            }
        }
        // Con «Avísame mañana», todo va a su sitio.
        .animation(isRendering ? nil : reduceMotion ? .easeInOut(duration: 0.3) : .stage(0.6), value: expiry != nil)
        .modifier(Posture(pose: pose(layout)))
        .onAppear { state.go(to: real, tone: board.next?.tone, animated: false, reduceMotion: reduceMotion) }
        .onChange(of: Moment(drawing: real, now: model.now)) { old, new in
            // Si el reloj ha dado un salto, la app no estaba delante: lo que toque, ya puesto.
            let wasHere = model.isInSight && phase == .shown && new.now.timeIntervalSince(old.now) < 90
            state.go(to: new.drawing, tone: board.next?.tone, animated: !isRendering && wasHere, reduceMotion: reduceMotion)
        }
        .onChange(of: expiry != nil, initial: true) { _, expiring in
            // Asoma con cara de apuro.
            if phase != .leaving { model.persona.worry(expiring) }
        }
        .onChange(of: phase) { _, phase in if phase == .leaving { model.persona.worry(false) } }
        .onChange(of: board.task?.isRunning) { _, running in if running != true { state.isAdjusting = false } }
    }

    /// Otro nombre u otro sitio: se va lo de antes y llega lo nuevo, sin letras cruzadas.
    private struct NextID: Hashable {
        var next: String
        var name: TallTodayLayout.NameStyle
    }

    private struct Moment: Equatable {
        var drawing: TodayDrawing
        var now: Date
    }

    private func pose(_ layout: TallTodayLayout) -> TallPose? {
        guard case let .body(top, cx, side, curve, eyes, eye, lid) = layout.bob else { return nil }
        // Entre dibujos, Bob-0 cambia de altura en 0,6 s.
        return stage.bob(top: top, cx: cx, left: side, curve: curve, eyes: eyes, eye: eye, lid: lid, seconds: 0.6)
    }

    private func gaze(_ layout: TallTodayLayout) -> CGPoint {
        if case let .head(r) = layout.bob {
            return TallStage.target(layout.gaze, ofHead: CGRect(x: stage.mid(r.minX), y: stage.up(r.minY), width: stage.pt(r.width), height: stage.pt(r.height)))
        }
        return pose(layout).map { TallStage.target(layout.gaze, of: $0) } ?? .zero
    }

    private struct Posture: ViewModifier {
        var pose: TallPose?
        func body(content: Content) -> some View {
            content.transformPreference(PersonaPlacementKey.self) { if let pose { $0.tall = pose } }
        }
    }

    private func rect(_ block: TallTodayLayout.Block, extra: CGFloat = 0) -> CGRect { stage.block(block.y, block.height + extra) }

    // MARK: Lo siguiente

    @ViewBuilder private func hour(_ layout: TallTodayLayout, amberUp: Bool) -> some View {
        if let next = board.next, !layout.saysNoHour {
            let full = stage.pt(layout.clockSize)
            // La hora no pasa de 754 de ancho; la base de las cifras no se mueve.
            let size = min(full, full * stage.pt(754) / max(1, TallClock.width(next.clock, size: full, weight: theme.clockWeight)))
            let y = stage.y(layout.clock.y) + (full - size) * 280 / 328
            let edge = amberEdge(amberUp) - y
            Button { if let url = next.url { openURL(url) } } label: {
                // Dos veces, en crema y en tinta, cada una hasta donde llega el amarillo mientras sube.
                ZStack(alignment: .topLeading) {
                    TallClock(clock: next.clock, size: size, weight: theme.clockWeight)
                        .foregroundStyle(theme.over)
                        .clipShape(HorizonClip(y: edge, isAbove: true))
                    TallClock(clock: next.clock, size: size, weight: theme.clockWeight)
                        .foregroundStyle(theme.paint(state.amberTone(next)).ink)
                        .clipShape(HorizonClip(y: edge, isAbove: false))
                }
                .contentShape(Rectangle())
                .modifier(WatchedFocus())
            }
            .buttonStyle(.plain)
            .offset(x: stage.x(layout.clock.x), y: y)
            .accessibilityLabel(next.isNow ? "Acaba a las \(next.clock)" : "A las \(next.clock)")
            .tallPiece(0, still: true)
        }
    }

    @ViewBuilder private func nextText(_ next: NextCard, _ layout: TallTodayLayout, _ colors: TallColors, amberUp: Bool) -> some View {
        let ink = theme.paint(state.amberTone(next))
        Group {
            if layout.isNameOnBody {
                // Dos colores: con el amarillo, la tinta va detrás de Bob-0 y aquí solo lo que cae encima de él.
                nextText(next, layout, colors.ink, colors.ink2).clippedToBob(model.persona, isOn: amberUp)
            } else {
                horizon(amberUp) { isAbove in
                    nextText(next, layout, isAbove ? theme.over : ink.ink, isAbove ? theme.over2 : ink.ink2)
                }
            }
        }
        // Al cambiar de sitio no viaja: lo de antes se va y aparece donde toca.
        .id(NextID(next: next.id, name: layout.isNameOnBody ? .beside : layout.name))
        .transition(.blockFace)
    }

    private func nextText(_ next: NextCard, _ layout: TallTodayLayout, _ color: Color, _ color2: Color) -> some View {
        TallNext(next: next, layout: layout, stage: stage, color: color, color2: color2, hasCredit: TallNext.hasCredit(next, model))
            .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
    }

    /// Por dónde va el borde de arriba del amarillo, en puntos de la ventana.
    private func amberEdge(_ amberUp: Bool) -> CGFloat {
        amberUp ? stage.y(36) : TallAmber.rect(TallTodayLayout.amberEnd(board, now: model.now, calendar: model.calendar), stage).maxY
    }

    /// Lo escrito sobre el fondo, dos veces: en crema y en tinta, cada una hasta donde llega el amarillo mientras sube.
    private func horizon<V: View>(_ amberUp: Bool, @ViewBuilder _ content: (_ isAbove: Bool) -> V) -> some View {
        let edge = amberEdge(amberUp)
        func side(_ isAbove: Bool) -> some View {
            content(isAbove).frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading).clipShape(HorizonClip(y: edge, isAbove: isAbove))
        }
        return ZStack(alignment: .topLeading) {
            side(true)
            side(false).accessibilityHidden(true).allowsHitTesting(false)
        }
    }

    /// La licencia de Open-Meteo pide el enlace junto al dato: a continuación, en el mismo renglón. Si no cabe, debajo.
    @ViewBuilder private func credit(_ layout: TallTodayLayout, amberUp: Bool) -> some View {
        if let next = board.next, TallNext.hasCredit(next, model), let detail = TallNext.detail(next, layout, stage, hasCredit: true) {
            let ends = detail.lines.map { detail.origin.x + TextFit.width($0, font: AppFont.ctFont(detail.size, 520)) }
            let after = (ends.last ?? 0) + 14
            let y = CreditLinks.y(below: detail.origin.y, line: detail.lines.count - 1, size: detail.size, lineHeight: detail.height)
            let links = Group {
                switch TallNext.creditPlace(ends: ends, layout, stage) {
                case .after:
                    // En el mini rozan el ojo: más juntos.
                    let isTight = pose(layout).map { CreditLinks.isNear($0, end: after + CreditLinks.width, top: y) } ?? false
                    CreditLinks(spacing: isTight ? 2 : 4).offset(x: after - (isTight ? 6 : 0), y: y)
                case .stacked:
                    CreditLinks(isStacked: true).offset(x: (ends.suffix(2).max() ?? 0) + 14, y: y - 20)
                case .below:
                    CreditLinks().offset(x: detail.origin.x, y: y + detail.size * detail.height - stage.pt(4))
                }
            }
            Group {
                if layout.isNameOnBody {
                    links.foregroundStyle(layout.name == .due ? theme.paint(state.amberTone(next)).ink : TallColors(theme).ink2)
                } else {
                    horizon(amberUp) { links.foregroundStyle($0 ? theme.over2 : theme.paint(state.amberTone(next)).ink2) }
                }
            }
            .id(NextID(next: next.id, name: layout.name))
            .tallPiece(1)
            .transition(.blockFace)
        }
    }

    // MARK: Sin nada

    private func nothing(_ empty: String, y: CGFloat, hasBelow: Bool) -> some View {
        // En el dibujo entra a 62 justo, con 23 de margen por la derecha.
        let width = stage.size.width - stage.x(48 + 23)
        var fit = TextFit.fit(empty, size: stage.font(62), min: stage.font(62) - 3, lines: 1, extraLines: 1, weight: theme.titleWeight, width: width, tracking: -0.026)
        if fit.lines.count > 1 || fit.lines.first?.hasSuffix("…") == true {
            fit = TextFit.fit(empty, size: stage.font(48), min: stage.font(34), lines: 2, extraLines: 2, weight: theme.titleWeight, width: width, tracking: -0.026)
        }
        let height = fit.lines.count > 1 ? 50.0 / 48 : 1.02
        return TallLines(lines: fit.lines, size: fit.size, weight: theme.titleWeight, tracking: -0.026, lineHeight: height)
            .foregroundStyle(TallColors(theme).ink)
            // Con dos renglones sube un poco si debajo está lo de mañana; si no, sobra sitio.
            .offset(x: stage.x(48), y: stage.up(fit.lines.count == 1 ? y : hasBelow ? y - 20 : y + 6))
            .accessibilityAddTraits(.isHeader)
    }
}
