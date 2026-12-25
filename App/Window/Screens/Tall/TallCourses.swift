import NimbusCore
import SwiftUI

// Cursos en vertical (`MEDIDAS.md`, apartado 5, dibujos 20 a 25 y 27). Tres caras por turnos; el nombre y el botón,
// en el mismo sitio en las tres. El sitio de cada cosa lo dice `CoursesTall`.

/// Los pasos de la animación al marcar (`cursos-paso`).
enum CourseMarkPhase: Equatable { case rest, pressed, jump, land }

struct TallCourses: View {
    var model: WindowModel
    var stage: TallStage
    @State private var phase = CourseMarkPhase.rest
    @State private var lastMark = Date.distantPast
    @Environment(\.theme) private var theme
    @Environment(\.self) private var environment
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tones = CoursesTall.tones(model.app.settings.courses)
        let order = CoursesTall.order(model.courses.map { card in
            var card = card
            card.tone = tones[card.id] ?? card.tone
            return card
        }, front: model.courseInFront)
        Group {
            if let course = order.big {
                face(course, others: order.others)
            } else {
                empty
            }
        }
        .animation(isRendering ? nil : reduceMotion ? .easeOut(duration: 0.3) : .stage(0.3), value: phase)
    }

    @ViewBuilder private func face(_ course: CourseCard, others: [CourseCard]) -> some View {
        let f = CoursesTall.fraction(done: course.done, total: course.total)
        let finished = course.total > 0 && course.done >= course.total
        // Sin saber las lecciones no hay nada que llenar ni que recorrer.
        let shown: CoursesFace = course.total == 0 ? .bob : model.coursesFace
        ZStack(alignment: .topLeading) {
            switch shown {
            case .bob: bobFace(course, f: f, others: others)
            case .pile: pileFace(course, f: f, others: others)
            case .path: pathFace(course, f: f, others: others)
            }
        }
        // Al traer otro delante, lo escrito cambia mientras Bob-0 va a su sitio, y los demás se recolocan.
        .animation(isRendering ? nil : reduceMotion ? .easeOut(duration: 0.2) : .stage(0.35), value: course.id)
        // Terminado, sonríe mientras se esté mirando.
        .task(id: finished && phase == .rest) {
            guard finished, phase == .rest else { return }
            model.persona.smile(for: 3600)
        }
        .onChange(of: finished && shown == .bob, initial: true) { _, soft in model.persona.hasSoftLids = soft }
        .onDisappear {
            if finished { model.persona.smile(for: 0.1) }
            model.persona.hasSoftLids = false
        }
    }

    // MARK: Bob-0 que sube

    @ViewBuilder private func bobFace(_ course: CourseCard, f: CGFloat, others: [CourseCard]) -> some View {
        let pose = CoursesTall.body(f)
        let crest = CoursesTall.crest(f, isLight: theme.isLight) + hop.height
        let lift: CGFloat = f >= 1 ? 0 : hop.height
        let eyes = CGPoint(x: pose.eyes.x, y: pose.eyes.y + lift)
        let colors = TallColors(theme)

        if f < 1 { TallEyes(model: model, rect: stage.onBody(52, eyes.y, 326, max(44, min(172, 836 - eyes.y)))) }
        bobTexts(course, f: f, color: theme.over, isCopy: false).id(course.id).transition(.blockFace)
        // En Claro, donde Bob-0 queda detrás, la letra se vuelve clara.
        if theme.isLight, crest < 575 {
            bobTexts(course, f: f, color: theme.eye, isCopy: true)
                .mask(alignment: .topLeading) { bodyShape(cx: pose.cx, crest: crest).fill(Color.black) }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        let onBody = theme.isLight && f >= 1
        editButton(fill: onBody ? Color.white.opacity(0.16) : theme.isLight ? Color(red: 47 / 255, green: 86 / 255, blue: 160 / 255, opacity: 0.13) : colors.veil,
                   ink: onBody ? theme.eye : theme.over)
        markButton(course, others: others, onBody: true)
        waiting(others, face: .bob)

        lookPoint(stage.target(CoursesTall.gaze(f), eyes: eyes, eye: pose.eye))
            .personaTall(stage.bob(top: crest, cx: pose.cx, left: 500, right: 640, curve: 420, eyes: eyes, eye: pose.eye,
                                   seconds: phase == .rest ? 0.6 : 0.25))
    }

    private func bodyShape(cx: CGFloat, crest: CGFloat) -> Path {
        let x = stage.mid(cx), top = stage.up(crest), left = stage.pt(500), right = stage.pt(640), rise = stage.pt(420), k: CGFloat = 0.5523
        var p = Path()
        p.move(to: CGPoint(x: x - left, y: top + rise))
        p.addCurve(to: CGPoint(x: x, y: top), control1: CGPoint(x: x - left, y: top + rise * (1 - k)), control2: CGPoint(x: x - left * k, y: top))
        p.addCurve(to: CGPoint(x: x + right, y: top + rise), control1: CGPoint(x: x + right * k, y: top), control2: CGPoint(x: x + right, y: top + rise * (1 - k)))
        p.addLine(to: CGPoint(x: x + right, y: stage.size.height))
        p.addLine(to: CGPoint(x: x - left, y: stage.size.height))
        p.closeSubpath()
        return p
    }

    /// Todo lo escrito de la cara; en Claro se dibuja dos veces.
    private func bobTexts(_ course: CourseCard, f: CGFloat, color: Color, isCopy: Bool) -> some View {
        let base = CoursesTall.numberBase(f)
        let size = fitted("\(course.done)", size: (base - 207) / 0.736, width: 462, weight: theme.clockWeight, figure: true)
        let numberWidth = natural("\(course.done)", size: size, weight: theme.clockWeight, figure: true)
        let single = course.done < 10 && f < 1
        return ZStack(alignment: .topLeading) {
            name(course, color: color, hidden: isCopy)
            if course.total == 0 {
                plainPhrase("Sin \(course.isPlan ? "sesiones" : "lecciones") todavía.", at: CGPoint(x: stage.x(56), y: stage.y(230)),
                            size: 58, width: 600, lines: 3, weight: theme.titleWeight, color: color)
                    .tallPiece(1)
            } else {
                number(course, size: size, color: color)
                    .offset(x: stage.x(28), y: stage.up(base) - 0.85 * stage.pt(size))
                    .tallPiece(0, still: true)
                if single {
                    let x = 28 + numberWidth + 24
                    if canUndo {
                        if !isCopy { undoButton(at: CGPoint(x: stage.x(x), y: stage.y(308)), onPaper: false) }
                    } else {
                        phrase(course, shape: .three, at: CGPoint(x: stage.x(x), y: stage.y(232)), size: 50, lineHeight: 1.2, width: 788 - x, color: color)
                    }
                    let of = fitted("de \(course.total)", size: 200, width: 788 - x, weight: theme.titleWeight)
                    of_(course, size: of, color: color)
                        .offset(x: stage.x(x), y: stage.up(base - 6 - 0.872 * of))
                } else {
                    if f >= 1 {
                        finishedLabel(width: 264, color: color).offset(x: stage.right(524), y: stage.y(340))
                        if !isCopy { undoButton(at: CGPoint(x: stage.right(526), y: stage.y(410)), onPaper: false) }
                    } else if canUndo {
                        if !isCopy { undoButton(at: CGPoint(x: stage.right(526), y: stage.y(308)), onPaper: false) }
                    } else {
                        phrase(course, shape: .four, at: CGPoint(x: stage.right(526), y: stage.y(238)), size: 36, lineHeight: 42.0 / 36, width: 282, color: color)
                    }
                    of_(course, size: fitted("de \(course.total)", size: 112, width: 268, weight: theme.titleWeight), color: color)
                        .offset(x: stage.right(520), y: stage.up(466))
                }
            }
        }
        .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
    }

    // MARK: La pila

    @ViewBuilder private func pileFace(_ course: CourseCard, f: CGFloat, others: [CourseCard]) -> some View {
        let level = CoursesTall.level(f) + hop.level
        let bob = CoursesTall.pileBob(level: CoursesTall.level(f))
        let finished = f >= 1
        // Sin nadie esperando, el bloque llega a la barra.
        // Con más de cuatro esperando no hay franjas: el papel acaba antes de las tarjetas.
        let bottom: CGFloat = others.isEmpty && model.courseProposal == nil ? 1084 : others.count > 4 || model.courseProposal != nil ? CoursesTall.foot : 886
        let top = stage.y(CoursesTall.blockTop)
        let block = CGRect(x: TallStage.margin, y: top, width: stage.blockWidth, height: max(0, stage.up(bottom) - top))
        let surface = max(-20, stage.up(level) - top)
        let water = water(surface: surface, height: block.height)
        let head = CGRect(x: stage.right(bob.x), y: stage.up(bob.y + hop.height), width: stage.pt(CoursesTall.pileHead),
                          height: stage.pt(CoursesTall.pileHead) * 0.94)
        let radius = stage.pt(44)
        let amplitude = stage.pt(hop.wave)
        // Con franjas debajo, el bloque sigue recto por detrás de la primera.
        let isStacked = !others.isEmpty && others.count <= 4 && model.courseProposal == nil
        let foot = isStacked ? 0 : radius
        let shape = UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: foot, bottomTrailingRadius: foot, topTrailingRadius: radius, style: .circular)

        LiftShadow(radius: radius).padPlace(block).tallPiece(1)
        if !isStacked { blockShadow(block, radius: radius) }
        shape.fill(theme.paper).padPlace(block).allowsHitTesting(false).tallPiece(1)
        if !finished {
            TallWave(form: WaveForm(level: surface - stage.pt(5), amplitude: amplitude * 0.9, length: stage.pt(430), phase: stage.pt(250)),
                     fill: water.back, period: 13)
                .clipShape(shape)
                .padPlace(block)
                .tallPiece(1)
        }
        bobSlot(head)
        lookPoint(TallStage.target(CGVector(dx: -0.7, dy: 0.1), ofHead: head))
        if !bob.dives { pileBobCopy }
        TallWave(form: WaveForm(level: surface, amplitude: amplitude, length: stage.pt(520), phase: stage.pt(60)), fill: water.front, period: -9)
            .clipShape(shape)
            .padPlace(block)
            .tallPiece(1)
        if bob.dives {
            pileBobCopy
            if !finished {
                // Un velo de menta sobre lo que queda bajo el agua.
                TallWave(form: WaveForm(level: surface, amplitude: amplitude, length: stage.pt(520), phase: stage.pt(60)), fill: water.over, period: -9)
                    .clipShape(shape)
                    .padPlace(block)
                    .opacity(0.1)
            }
        }
        EdgeLight(shape: shape).padPlace(block).tallPiece(1)

        TallEyes(model: model, rect: CGRect(x: head.minX + head.width * 0.12, y: head.minY + head.width * 0.28, width: head.width * 0.7, height: head.width * 0.34))
        editButton(fill: paperSoft, ink: theme.ink)
        ZStack(alignment: .topLeading) {
            name(course, color: theme.ink)
            pileTexts(course, f: f)
        }
        .id(course.id)
        .transition(.blockFace)
        markButton(course, others: others, onBody: false)
        if isStacked {
            strips(others)
        } else {
            waiting(others, face: .pile)
        }
    }

    @ViewBuilder private func pileTexts(_ course: CourseCard, f: CGFloat) -> some View {
        let rest = CoursesTall.level(f)
        let dry = rest > 620
        let of = "de \(course.total)"
        let size = fitted("\(course.done)", size: 304, width: dry ? min(342, 409 - 16 - natural(of, size: 58, weight: theme.titleWeight)) : 342,
                          weight: theme.clockWeight, figure: true)
        number(course, size: size, color: theme.ink)
            .offset(x: stage.x(40), y: stage.up(800 - 0.85 * size))
            .tallPiece(0, still: true)
        if dry {
            let x = 40 + natural("\(course.done)", size: size, weight: theme.clockWeight, figure: true) + 16
            let small = fitted(of, size: 58, width: 409 - x, weight: theme.titleWeight)
            of_(course, size: small, color: theme.ink).offset(x: stage.x(x), y: stage.up(800 - 0.872 * small))
        } else {
            of_(course, size: 58, color: theme.ink).offset(x: stage.right(CoursesTall.buttonX), y: stage.up(632))
        }
        if f >= 1 {
            finishedLabel(width: 296, color: theme.ink).offset(x: stage.x(56), y: stage.y(196))
            undoButton(at: CGPoint(x: stage.x(56), y: stage.y(280)), onPaper: true)
        } else if canUndo {
            undoButton(at: CGPoint(x: stage.x(56), y: stage.up(CoursesTall.pileUndoY(level: rest))), onPaper: true)
        } else {
            phrase(course, shape: .four, at: CGPoint(x: stage.x(58), y: stage.up(CoursesTall.pilePhraseY(level: rest))), size: 36, lineHeight: 42.0 / 36,
                   width: 264, color: theme.ink)
        }
    }

    private var pileBobCopy: some View { bobCopy(shadow: 0.16) }

    /// El agua de delante, la de detrás y el velo de cuando Bob-0 bucea.
    private func water(surface: CGFloat, height: CGFloat) -> (back: WaveFill, front: WaveFill, over: WaveFill) {
        let mint = CoursePaint.paint(.mint, theme)
        let h = max(height, 1)
        let start = min(1, max(0, surface / h))
        let middle = start + (1 - start) * min(0.9, stage.pt(90) / max(h - surface, 1))
        let back = mint.top.mix(with: mint.middle, by: 0.3, in: .perceptual)
        return (WaveFill(colors: [back, back], stops: [0, 1], from: .top, to: .bottom),
                WaveFill(colors: [mint.top.opacity(0.9), mint.middle, mint.bottom], stops: [start, max(start, middle), 1], from: .top, to: .bottom),
                WaveFill(colors: [mint.middle, mint.middle], stops: [0, 1], from: .top, to: .bottom))
    }

    /// Las franjas de los que esperan, cada una con su nivel y su onda quieta.
    private func strips(_ others: [CourseCard]) -> some View {
        let top = stage.up(CoursesTall.foot), bottom = stage.up(1084)
        let height = (bottom - top) / CGFloat(others.count)
        return ForEach(others.enumerated().map { TallWaitingArea.Place($1, at: $0, still: reduceMotion) }) { place in
            let i = place.index, card = place.card
            let isLast = i == others.count - 1
            let rect = CGRect(x: TallStage.margin, y: top + height * CGFloat(i), width: stage.blockWidth,
                              // Por debajo de la siguiente, hasta pasadas sus esquinas y las propias.
                              height: height + (isLast ? 0 : stage.pt(others.count <= 2 ? 90 : 61)))
            TallWaitingStrip(model: model, stage: stage, card: card, height: height, rect: rect, index: i, isLast: isLast, isSmall: others.count > 2)
                .padPlace(rect)
                .tallPiece(2 + i)
                // Sin esperar: la primera tapa el pie recto del bloque.
                .transition(.opacity.animation(.easeOut(duration: 0.1)))
                .accessibilitySortPriority(Double(1) - Double(i) * 0.1)
        }
    }

    // MARK: El camino

    @ViewBuilder private func pathFace(_ course: CourseCard, f: CGFloat, others: [CourseCard]) -> some View {
        let weeks = course.isPlan ? model.app.settings.courses.first { $0.id == course.id }.map { CoursesTall.weeks(steps: $0.steps, done: course.done) } : nil
        let stones = CoursesTall.stones(done: course.done, total: course.total, weeks: weeks)
        let path = CoursePath.fitting(stones.total)
        let place = path.place(done: stones.done, of: stones.total)
        let w = path.headWidth
        let center = CGPoint(x: place.head.x + hop.width, y: place.head.y + hop.height)
        let head = CGRect(x: stage.right(center.x - w / 2), y: stage.up(center.y - 0.47 * w), width: stage.pt(w), height: stage.pt(w) * 0.94)
        let top = stage.y(CoursesTall.blockTop)
        let bottom: CGFloat = others.isEmpty && model.courseProposal == nil ? 1084 : CoursesTall.foot
        let block = CGRect(x: TallStage.margin, y: top, width: stage.blockWidth, height: max(0, stage.up(bottom) - top))
        let radius: CGFloat = theme.isLight ? 48 : 36

        blockShadow(block, radius: radius)
        RoundedRectangle(cornerRadius: radius, style: .circular).fill(theme.paper).padPlace(block).allowsHitTesting(false).tallPiece(1)

        editButton(fill: paperSoft, ink: theme.ink)
        ZStack(alignment: .topLeading) {
            name(course, color: theme.ink)
            pathTexts(course, f: f)
        }
        .id(course.id)
        .transition(.blockFace)
        CourseStones(path: path, place: place, stage: stage)
            // Solo donde hay piedras: ocupan la ventana entera y taparían ajustes y «Deshacer».
            .modifier(OpensPlan(model: model, course: course, area: stonesArea(path, place)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CourseText.progress(course))
            .tallPiece(2)

        bobSlot(head)
        lookPoint(TallStage.target(CGVector(dx: 0.5, dy: 0.1), ofHead: head))
        bobCopy(shadow: 0.2)
        TallEyes(model: model, rect: CGRect(x: head.minX, y: head.midY - head.width * 0.3, width: head.width, height: head.width * 0.4))
        markButton(course, others: others, onBody: false)
        waiting(others, face: .path)
    }

    @ViewBuilder private func pathTexts(_ course: CourseCard, f: CGFloat) -> some View {
        let size = fitted("\(course.done)", size: 376, width: 330, weight: theme.clockWeight, figure: true)
        number(course, size: size, color: theme.ink)
            .offset(x: stage.x(38), y: stage.up(498 - 0.85 * size))
            .tallPiece(0, still: true)
        of_(course, size: fitted("de \(course.total)", size: 64, width: 340, weight: theme.titleWeight), color: theme.ink)
            .offset(x: stage.x(56), y: stage.up(521))
        if f >= 1 {
            finishedLabel(width: 340, color: theme.ink).offset(x: stage.x(56), y: stage.up(604))
            undoButton(at: CGPoint(x: stage.x(56), y: stage.up(684)), onPaper: true)
        } else if canUndo {
            undoButton(at: CGPoint(x: stage.x(56), y: stage.up(612)), onPaper: true)
        } else {
            phrase(course, shape: .two, at: CGPoint(x: stage.x(58), y: stage.up(600)), size: 33, lineHeight: 41.0 / 33, width: 350, color: theme.paper2)
        }
    }

    /// La caja de todas las piedras, en la ventana.
    private func stonesArea(_ path: CoursePath, _ place: CoursePath.Placement) -> CGRect {
        let half = stage.pt(path.stone) / 2
        return (place.done + place.left).reduce(CGRect.null) { box, p in
            box.union(CGRect(x: stage.right(p.x) - half, y: stage.up(p.y) - half, width: 2 * half, height: 2 * half))
        }
    }

    // MARK: Común a las tres

    /// El nombre, siempre en el mismo sitio. De un plan, al tocarlo se abre.
    @ViewBuilder private func name(_ course: CourseCard, color: Color, hidden: Bool = false) -> some View {
        let text = CourseText.name(course)
        let one = fitted(text, size: 92, width: 650, weight: theme.titleWeight)
        Group {
            if one >= 66 {
                TallText(text, size: stage.pt(one), weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
                    .modifier(OpensPlan(model: model, course: course))
                    .offset(x: stage.x(56), y: stage.y(70))
            } else {
                FittedText(fit: TextFit.fit(text, size: stage.pt(54), min: stage.pt(40), lines: 2, extraLines: 2, weight: theme.titleWeight,
                                            width: stage.pt(650), tracking: -0.026, lineHeight: 1, prefersTwo: true),
                           weight: theme.titleWeight, tracking: -0.026, lineHeight: 1)
                    .frame(width: stage.pt(650), alignment: .leading)
                    // Antes de moverlo: después, lo que se toca se queda en la esquina.
                    .modifier(OpensPlan(model: model, course: course))
                    .offset(x: stage.x(56), y: stage.y(72))
            }
        }
        .foregroundStyle(color)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHidden(hidden)
        .accessibilitySortPriority(5)
        .tallPiece(1)
    }

    private func number(_ course: CourseCard, size: CGFloat, color: Color) -> some View {
        CourseNumber(value: course.done, size: stage.pt(size), weight: theme.clockWeight)
            .foregroundStyle(color)
            .modifier(OpensPlan(model: model, course: course))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CourseText.progress(course))
            .accessibilitySortPriority(4)
    }

    private func of_(_ course: CourseCard, size: CGFloat, color: Color) -> some View {
        TallText("de \(course.total)", size: stage.pt(size), weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.02)
            .foregroundStyle(color)
            .accessibilityHidden(true)
            .tallPiece(1)
    }

    private func finishedLabel(width: CGFloat, color: Color) -> some View {
        TallText("Terminado.", size: stage.pt(fitted("Terminado.", size: 58, width: width, weight: theme.titleWeight)), weight: theme.titleWeight,
                 tracking: -0.026, lineHeight: 1.1)
            .foregroundStyle(color)
            .tallPiece(1)
    }

    /// La frase del curso: la de ritmo, partida como en el dibujo; otra cualquiera, como quepa.
    @ViewBuilder private func phrase(_ course: CourseCard, shape: CoursesTall.PhraseShape, at point: CGPoint, size: CGFloat, lineHeight: CGFloat,
                                     width: CGFloat, color: Color) -> some View {
        let count = shape == .four ? 4 : shape == .three ? 3 : 2
        if let lines = CoursesTall.paceLines(course.phrase, shape) {
            let widest = lines.map { natural($0, size: size, weight: 560, tracking: -0.012) }.max() ?? 0
            let fit = widest > width ? size * width / widest : size
            TallText(lines: lines, size: stage.font(fit), weight: 560, tracking: -0.012, lineHeight: lineHeight)
                .foregroundStyle(color)
                .offset(x: point.x, y: point.y)
                .accessibilitySortPriority(3)
                .tallPiece(1)
                .transition(.blockFace)
        } else {
            plainPhrase(course.phrase, at: point, size: size, width: min(width, 290), lines: count, weight: 560, color: color, lineHeight: lineHeight)
                .accessibilitySortPriority(3)
                .tallPiece(1)
                .transition(.blockFace)
        }
    }

    private func plainPhrase(_ text: String, at point: CGPoint, size: CGFloat, width: CGFloat, lines: Int, weight: Double, color: Color,
                             lineHeight: CGFloat = 1.17) -> some View {
        let fit = TextFit.fit(CoursesTall.glue(text), size: stage.font(size), min: stage.font(size * 0.78), lines: lines, extraLines: lines + 1, weight: weight,
                              width: stage.pt(width), tracking: -0.012, lineHeight: lineHeight)
        return TallText(lines: fit.lines, size: fit.size, weight: weight, tracking: -0.012, lineHeight: lineHeight)
            .foregroundStyle(color)
            .offset(x: point.x, y: point.y)
    }

    /// El papel apagado de los botones pequeños sobre papel.
    private var paperSoft: Color {
        theme.isLight ? Color(red: 47 / 255, green: 86 / 255, blue: 160 / 255, opacity: 0.13) : Color(red: 233 / 255, green: 224 / 255, blue: 208 / 255)
    }

    private func editButton(fill: Color, ink: Color) -> some View {
        let side = stage.touch(64)
        return Button { model.editCourses() } label: {
            SlidersGlyph(size: side * 30 / 64)
                .foregroundStyle(ink)
                .frame(width: side, height: side)
                .background(fill, in: Circle())
                .contentShape(Circle())
                .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Editar cursos")
        .offset(x: stage.right(724), y: stage.y(88))
        .accessibilitySortPriority(2)
        .tallPiece(1)
    }

    private var canUndo: Bool {
        phase != .jump && phase != .pressed && model.isUndoInPlace
    }

    @ViewBuilder private func undoButton(at point: CGPoint, onPaper: Bool) -> some View {
        if canUndo {
            Button("Deshacer") { model.toast?.undo?() }
                .buttonStyle(.pill(height: stage.touch(64), fontSize: stage.font(26), padding: 0, fills: true))
                .environment(\.theme, undoTheme(onPaper: onPaper))
                .frame(width: stage.pt(210))
                .offset(x: point.x, y: point.y)
                .transition(.blockFace)
        }
    }

    private func undoTheme(onPaper: Bool) -> Theme {
        var colors = theme
        colors.button = onPaper ? paperSoft : TallColors(theme).veil
        colors.buttonInk = onPaper ? theme.ink : theme.over
        return colors
    }

    private func markButton(_ course: CourseCard, others: [CourseCard], onBody: Bool) -> some View {
        let finished = course.total > 0 && course.done >= course.total
        let next = others.first { !$0.isFinished && $0.total > 0 } ?? others.first
        let title = phase == .jump || phase == .land ? "Hecha"
            : course.total == 0 ? CourseText.addLessons : finished ? (next == nil ? "Añadir un curso" : "Siguiente curso") : CourseText.button(course)
        var colors = theme
        // Sobre el cuerpo de Bob-0, el botón es de papel.
        if onBody { colors.button = theme.paper; colors.buttonInk = theme.ink }
        let rect = CGRect(x: stage.right(CoursesTall.buttonX), y: stage.up(CoursesTall.buttonY), width: stage.pt(CoursesTall.button.width),
                          height: stage.touch(CoursesTall.button.height))
        return Button {
            if course.total == 0 { model.fillLessons(course.id) }
            else if finished { if let next { model.showCourse(next.id) } else { model.editCourses() } }
            else { mark(course, at: CGPoint(x: rect.midX, y: rect.midY)) }
        } label: {
            ZStack { Text(title).id(title).transition(.blockFace) }
        }
        .buttonStyle(.pill(height: rect.height, fontSize: stage.font(30), padding: 16, fills: true))
        .environment(\.theme, colors)
        .scaleEffect(phase == .pressed ? 0.95 : 1)
        .background { if onBody { BoxShadow(radius: rect.height / 2) } }
        .accessibilityLabel("\(title), \(CourseText.name(course))")
        .padPlace(rect)
        .accessibilitySortPriority(2.5)
        .tallPiece(2)
    }

    @ViewBuilder private func waiting(_ others: [CourseCard], face: CoursesFace) -> some View {
        if !others.isEmpty || model.courseProposal != nil {
            let y: CGFloat = face == .bob ? CoursesTall.waitingY : CoursesTall.foot + 16
            let rect = CGRect(x: TallStage.margin, y: stage.up(y), width: stage.blockWidth, height: stage.up(1084) - stage.up(y))
            TallWaitingArea(model: model, stage: stage, others: others, face: face, size: rect.size)
                .padPlace(rect)
                .accessibilitySortPriority(1)
                .tallPiece(3)
        }
    }

    private func lookPoint(_ point: CGPoint) -> some View {
        Color.clear.frame(width: 2, height: 2).personaSlot(.rest).position(point).accessibilityHidden(true)
    }

    /// El sitio de Bob-0 en la pila y en el camino. Con movimiento reducido no va de uno a otro: aparece en el nuevo.
    private func bobSlot(_ head: CGRect) -> some View {
        Color.clear.frame(width: head.width, height: head.height).personaSlot(.peek).position(x: head.midX, y: head.midY)
            .transaction { if reduceMotion { $0.animation = nil } }
            .accessibilityHidden(true)
    }

    /// La pila y el camino van sobre un bloque opaco: Bob-0 se dibuja otra vez encima de él, en el mismo sitio.
    private func bobCopy(shadow: Double) -> some View {
        var colors = PersonaPalette(theme: theme, tint: nil, environment: environment)
        colors.shadow = PersonaPalette.RGB(0x3c2814, alpha: shadow)
        return PersonaView(persona: model.persona, colors: colors)
            .frame(width: stage.size.width, height: stage.size.height)
    }

    private func blockShadow(_ rect: CGRect, radius: CGFloat) -> some View {
        DropShadow(color: theme.shadowTone, radius: radius).padPlace(rect).tallPiece(1)
    }

    // MARK: Sin cursos

    /// El botón de papel, sobre el cuerpo de Bob-0.
    private var onBodyTheme: Theme {
        var colors = theme
        colors.button = theme.paper
        colors.buttonInk = theme.ink
        return colors
    }

    private var empty: some View {
        let proposal = model.courseProposal
        let title = proposal.map { "¿Añado «\($0.name)»?" } ?? "Ningún curso todavía."
        let titleSize: CGFloat = proposal == nil ? 112 : 84
        // La explicación va debajo de los renglones que haya salido el título.
        let fit = TextFit.fit(title, size: stage.font(titleSize), min: stage.font(titleSize * 0.78), lines: 3, extraLines: 4,
                              weight: theme.titleWeight, width: stage.pt(700), tracking: -0.012, lineHeight: 1.02)
        let below = max(stage.y(420), stage.y(90) + CGFloat(fit.lines.count) * fit.size * 1.02 + stage.pt(28))
        return ZStack(alignment: .topLeading) {
            TallEyes(model: model, rect: stage.onBody(52, 660, 326, 160))
            plainPhrase(title, at: CGPoint(x: stage.x(56), y: stage.y(90)),
                        size: titleSize, width: 700, lines: 3, weight: theme.titleWeight, color: theme.over, lineHeight: 1.02)
                .accessibilityAddTraits(.isHeader)
                .tallPiece(0)
            plainPhrase(proposal == nil ? "Añade los cursos que haces por tu cuenta. El avance lo apuntas tú." : "Sale en tu calendario y no está apuntado.",
                        at: CGPoint(x: stage.x(58), y: below), size: 33, width: 620, lines: 2, weight: 540, color: theme.over, lineHeight: 1.25)
                .tallPiece(1)
            Button(proposal == nil ? "Añadir un curso" : "Añadir") {
                if let proposal { model.addProposedCourse(proposal) } else { model.editCourses() }
            }
            .buttonStyle(.pill(height: stage.touch(88), fontSize: stage.font(30), padding: 16, fills: true))
            .environment(\.theme, onBodyTheme)
            .frame(width: stage.pt(363))
            .offset(x: stage.right(CoursesTall.buttonX), y: stage.up(CoursesTall.buttonY))
            .tallPiece(2)
            if let proposal {
                Button("No") { model.declineProposedCourse(proposal) }
                    .buttonStyle(.pill(.soft, height: stage.touch(64), fontSize: stage.font(26), padding: 16, fills: true))
                    .environment(\.theme, TallColors.quiet(theme))
                    .frame(width: stage.pt(210))
                    .offset(x: stage.right(578), y: stage.up(820))
                    .tallPiece(3)
            }
            lookPoint(CGPoint(x: stage.right(600), y: stage.up(760)))
        }
        .personaTall(stage.bob(top: 640, cx: 370, left: 500, right: 640, curve: 420, eyes: CGPoint(x: 56, y: 668), seconds: 0.6))
    }

    // MARK: Marcar

    /// Cuánto se aparta Bob-0 (y sube la onda) en cada paso, desde donde se va a quedar, en puntos del dibujo.
    private var hop: (width: CGFloat, height: CGFloat, level: CGFloat, wave: CGFloat) {
        let face = model.coursesFace
        switch phase {
        case .rest, .pressed: return (0, 0, 0, 11)
        case .jump:
            return face == .bob ? (0, -28, 0, 11) : face == .pile ? (0, -23, 11, 26) : (34, -64, 0, 11)
        case .land:
            return face == .bob ? (0, 6, 0, 11) : face == .pile ? (0, 3, -7, 19) : (0, 7, 0, 11)
        }
    }

    private func mark(_ course: CourseCard, at button: CGPoint) {
        // Un doble toque no cuenta dos lecciones.
        guard phase == .rest, Date().timeIntervalSince(lastMark) > 0.6 else { return }
        lastMark = Date()
        guard !reduceMotion, !isRendering else { return commit(course) }
        model.persona.look(at: button, for: 0.9)
        phase = .pressed
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            commit(course)
            phase = .jump
            try? await Task.sleep(for: .milliseconds(300))
            model.persona.smile()
            phase = .land
            try? await Task.sleep(for: .milliseconds(500))
            phase = .rest
        }
    }

    /// Apunta la lección. El aviso común no sale aquí: en su lugar, «Deshacer» en el sitio de la frase.
    private func commit(_ course: CourseCard) {
        model.lessonDoneInPlace(course.id)
        if let text = model.toast?.text { AccessibilityNotification.Announcement(text).post() }
    }

    // MARK: Medir

    /// En puntos del dibujo.
    private func natural(_ text: String, size: CGFloat, weight: Double, figure: Bool = false, tracking: CGFloat? = nil) -> CGFloat {
        TextFit.width(text, font: AppFont.ctFont(size, weight, width: figure ? 92 : 100), tracking: (tracking ?? (figure ? -0.03 : -0.026)) * size)
    }

    private func fitted(_ text: String, size: CGFloat, width: CGFloat, weight: Double, figure: Bool = false) -> CGFloat {
        let w = natural(text, size: size, weight: weight, figure: figure)
        return w > width ? size * max(width, 1) / w : size
    }
}

/// El número enorme: al marcar, la última cifra rueda.
struct CourseNumber: View {
    var value: Int
    var size: CGFloat
    var weight: Double
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(AttributedString("\(value)", tracking: -0.03 * size))
            .font(.app(size, weight, width: 92))
            .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(value)))
            .fixedSize()
            .offset(y: AppFont.baselineShift(size, weight, width: 92, lineHeight: 1))
            .frame(height: size)
            .animation(isRendering ? nil : .stage(0.4), value: value)
    }
}

/// De un plan, tocar el nombre, el número o el camino lo abre.
struct OpensPlan: ViewModifier {
    var model: WindowModel
    var course: CourseCard
    /// Lo que se toca, si no es todo lo que ocupa.
    var area: CGRect?

    func body(content: Content) -> some View {
        if course.isPlan {
            content
                .contentShape(area.map { AnyShape(Path($0)) } ?? AnyShape(Rectangle()))
                .onTapGesture { model.openPlan(course.id) }
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.openPlan(course.id) }
                .accessibilityAction(named: CourseText.seePlan) { model.openPlan(course.id) }
        } else {
            content
        }
    }
}

/// Las piedras del camino: hechas, por hacer y la meta.
struct CourseStones: View {
    var path: CoursePath
    var place: CoursePath.Placement
    var stage: TallStage
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Stone { var center: CGPoint, isDone: Bool, isGoal: Bool }

    var body: some View {
        let all = place.done.map { Stone(center: $0, isDone: true, isGoal: false) }
            + place.left.enumerated().map { Stone(center: $0.element, isDone: false, isGoal: $0.offset == place.left.count - 1) }
        let done = theme.isLight ? Color(red: 43 / 255, green: 99 / 255, blue: 207 / 255) : Color(red: 0, green: 115 / 255, blue: 93 / 255)
        let left = theme.isLight ? Color(red: 219 / 255, green: 229 / 255, blue: 246 / 255) : Color(red: 230 / 255, green: 219 / 255, blue: 200 / 255)
        let d = stage.pt(path.stone)
        ZStack(alignment: .topLeading) {
            // La identidad, por su número desde el principio: al marcar, la que toca se llena.
            ForEach(Array(all.enumerated()), id: \.offset) { _, stone in
                Circle()
                    .fill(stone.isDone ? done : stone.isGoal ? Color.clear : left)
                    .overlay { if stone.isGoal && !stone.isDone { Circle().strokeBorder(done, lineWidth: stage.pt(6)) } }
                    .frame(width: d, height: d)
                    .position(x: stage.right(stone.center.x), y: stage.up(stone.center.y))
            }
        }
        .animation(isRendering || reduceMotion ? nil : .easeOut(duration: 0.25), value: place)
    }
}
