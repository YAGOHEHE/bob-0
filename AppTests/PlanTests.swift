import AppKit
import NimbusCore
import SwiftUI
import Testing

// Los planes de estudio en la ventana. El plan es el inventado de `PlanRenderCases`.

private let planSizes: [(CGFloat, CGFloat)] = [(400, 520), (420, 562), (420, 600), (679, 900), (680, 520), (760, 520), (760, 600), (999, 700), (1000, 520), (1240, 650), (1240, 780), (1800, 1100)]

@Suite struct PlanLayoutTests {
    private func check(_ l: PlanLayout, _ name: String) {
        let window = CGRect(origin: .zero, size: l.window)
        for rect in [l.back, l.title, l.card, l.list, l.head] { #expect(window.contains(rect), "\(name): \(rect)") }
        let blocks = [l.back, l.title, l.card, l.list]
        for (i, a) in blocks.enumerated() {
            for b in blocks.dropFirst(i + 1) { #expect(!a.intersects(b), "\(name): \(a) y \(b)") }
        }
        // La cabeza asoma sobre el bloque del paso, que le tapa la parte de abajo, y no pisa lo escrito.
        #expect(l.head.maxY > l.card.minY && l.head.minY < l.card.minY && l.head.minY >= 40, "\(name): \(l.head)")
        #expect(!l.head.intersects(l.title) && !l.head.intersects(l.back) && !l.head.intersects(l.list), "\(name)")
        #expect(l.title.width >= 140 && l.title.height >= 40, "\(name): \(l.title)")
        // En una columna, la mitad de lo que queda bajo la cabeza.
        #expect(l.card.height >= 185 && l.card.width >= 300, "\(name): \(l.card)")
        #expect(l.list.height >= 120 && l.list.width >= 270, "\(name): \(l.list)")
    }

    @Test func nadaSePisaNiSaleDeLaVentana() {
        for (w, h) in planSizes {
            var layout = PlanLayout(width: w, height: h, gap: w > 999 ? 20 : 14)
            check(layout, "\(w)x\(h)")
            for texts in [0, 100, 250, 2000] as [CGFloat] {
                layout.fitCard(texts)
                check(layout, "\(w)x\(h) con \(texts)")
            }
        }
    }

    @Test func enPequenaUnaColumnaYSiNoLadoALado() {
        for (w, h) in planSizes {
            let l = PlanLayout(width: w, height: h, gap: 14)
            if w < 680 { #expect(l.list.minY > l.card.maxY && l.list.width == l.card.width) }
            else { #expect(l.list.minX > l.card.maxX) }
        }
    }

    private var boards: [PlanBoard] { [PlanRenderCases.board(PlanRenderCases.started), PlanRenderCases.board(PlanRenderCases.inBlock), PlanRenderCases.board(PlanRenderCases.finished)] }

    private func plain(_ s: String) -> String { s.replacingOccurrences(of: "\u{00A0}", with: " ").split(separator: " ").joined(separator: " ") }

    @Test func ningunTextoDelPasoSeCorta() {
        for (w, h) in planSizes {
            let l = PlanLayout(width: w, height: h, gap: 14)
            let width = l.card.width - 2 * l.pad, isSmall = l.size == .small
            for board in boards {
                for row in [nil] + board.rows.map(Optional.some) {
                    let texts = PlanText.texts(board, row: row, isSmall: isSmall).filter { !$0.1.isEmpty }
                    let fit = PlanStepFit.make(texts, width: width, height: l.card.height - 2 * l.pad - l.button - 20, type: l.type, titleWeight: 660, trims: isSmall)
                    // Como mucho cuatro textos, y la práctica y el título nunca faltan.
                    #expect(fit.pieces.count <= 4)
                    for role in [PlanStepFit.Role.title, .practice] where texts.contains(where: { $0.0 == role }) {
                        #expect(fit.pieces.contains { $0.role == role }, "\(w)x\(h): falta \(role)")
                    }
                    for piece in fit.pieces {
                        let shown = plain(piece.fit.lines.joined(separator: " "))
                        let mine = texts.filter { $0.0 == piece.role || piece.role == .practice && $0.0 == .rest }.map { plain($0.1) }
                        let full = mine.joined(separator: " ")
                        // Entero; la práctica puede ir sin el resto del título.
                        #expect(shown == full || piece.role == .practice && mine.contains(shown), "\(w)x\(h): \(shown) / \(full)")
                        #expect(piece.fit.size >= 14)
                        let font = AppFont.ctFont(piece.fit.size, PlanStepFit.weight(piece.role, title: 660))
                        let tracking = piece.role == .title || piece.role == .figure ? -0.022 * piece.fit.size : 0
                        for line in piece.fit.lines {
                            #expect(TextFit.width(line, font: font, tracking: tracking) <= width + 0.5, "\(w)x\(h): \(line)")
                            #expect(!line.hasPrefix("+ ") && !line.hasPrefix("· "), "\(line)")
                        }
                        if piece.role == .title && row != nil { #expect(piece.fit.lines.count <= 3) }
                    }
                }
            }
        }
    }

    /// Manda lo que toca, no el nombre del plan.
    @Test func elTituloDelPasoNuncaMideMenosQueElNombreDelPlan() {
        for (w, h) in planSizes {
            let l = PlanLayout(width: w, height: h, gap: 14)
            #expect(l.type.titleMin >= l.titleSize && l.type.done >= l.titleSize, "\(w)x\(h)")
            #expect(l.type.bodyMin >= 15 && l.type.small >= 14)
        }
    }

    @Test func unNombreLargoNoQuedaMenorQueLoDeDebajo() {
        let name = "Cartografía, relieve, rumbos, proyecciones y trabajo de campo"
        for (w, h) in [(760, 600), (1240, 780), (1240, 650), (1800, 1100)] as [(CGFloat, CGFloat)] {
            let l = PlanLayout(width: w, height: h, gap: w > 999 ? 20 : 14)
            let fit = l.nameFit(name, weight: 660)
            #expect(fit.lines.count == 2 && fit.size > l.countSize, "\(w)x\(h): \(fit)")
            #expect(CGFloat(fit.lines.count) * fit.size * 1.1 + l.countSize * 1.2 + 2 <= l.title.height + 1, "\(w)x\(h): \(fit)")
        }
        // Sin alto para dos, y en una columna, uno.
        for (w, h) in [(760, 520), (420, 600)] as [(CGFloat, CGFloat)] {
            #expect(PlanLayout(width: w, height: h, gap: 14).nameFit(name, weight: 660).lines.count == 1)
        }
        // Uno corto sigue en un renglón y a su tamaño.
        let large = PlanLayout(width: 1240, height: 780, gap: 20)
        let short = large.nameFit("Cartografía en un año", weight: 660)
        #expect(short.lines == ["Cartografía en un año"] && short.size >= 28)
        // Una palabra que no se puede partir se queda entera en un renglón.
        for (w, h) in [(700, 600), (1000, 700)] as [(CGFloat, CGFloat)] {
            #expect(PlanLayout(width: w, height: h, gap: w > 999 ? 20 : 14).nameFit("Electromagnetismo: ondas y materia", weight: 660).lines == ["Electromagnetismo"], "\(w)x\(h)")
        }
    }

    @Test func antesDeEncogerSeQuitaLaNota() {
        let row = boards[0].rows[0]
        let texts = PlanText.texts(boards[0], row: row)
        #expect(texts.last?.0 == .note)
        let all = PlanStepFit.make(texts, width: 560, height: 2000, type: .large, titleWeight: 660)
        #expect(all.pieces.last?.role == .note && all.pieces.first { $0.role == .title }?.fit.size == 56)
        let less = PlanStepFit.make(texts, width: 560, height: all.height - 1, type: .large, titleWeight: 660)
        #expect(!less.pieces.contains { $0.role == .note } && less.pieces.first { $0.role == .title }?.fit.size == 56)
    }

    @Test func lasFrasesDelBloque() {
        let going = PlanRenderCases.board(PlanRenderCases.inBlock)
        let block = going.row(going.now!)!
        let now = PlanText.texts(going, row: block)
        #expect(now[0].1 == "Semanas 13 y 14 · sesión 8 de 20" && !now.contains { $0.1.contains("en este bloque") })
        let later = going.rows[going.now! + 1]
        #expect(plain(PlanText.note(later)).hasPrefix("Sesiones 81 a 95, desde el "))
        let single = boards[0].rows[3]
        #expect(plain(PlanText.note(single)).hasPrefix("Sesión 4, prevista para el "))
        #expect(PlanText.rest(block).hasPrefix("Rehacer los mapas") && PlanText.rest(boards[0].rows[2]) == "")
        #expect(PlanText.doneGroup(Array(going.sections.prefix(3))) == "Semanas 1 a 3, hechas")
        #expect(PlanText.doneGroup(Array(going.sections.prefix(1))) == "Semana 1, hecha")
        #expect(PlanText.subtitle(going) == "Fase 2 · 67 de 210 sesiones")
    }

    @Test func conUnaSesionHechaElHiloAsoma() {
        #expect(LittleThread.filled(0, line: 500, dot: 44, lead: 10) == 0)
        #expect(LittleThread.filled(1.0 / 210, line: 500, dot: 44, lead: 10) > 32)
        #expect(LittleThread.filled(1, line: 500, dot: 44, lead: 10) == 500)
    }

    @Test func losBotonesCabenEnSuBloque() {
        for (w, h) in planSizes {
            let l = CoursesLayout(width: w, height: h, gap: 14, count: 3), m = l.bigMetrics
            let width = l.big.width - 2 * m.pad
            for mark in ["Sesión 3 hecha", "Sesión 210 hecha"] {
                let pair = PlanButtons(mark: mark, metrics: m, width: width)
                let widths = [mark, CourseText.seePlan].map { PillButtonStyle.width($0, height: pair.height, fontSize: pair.fontSize, padding: pair.padding) }
                if pair.rows == 1 { #expect(widths[0] + widths[1] + 8 <= width, "\(w)x\(h)") } else { #expect(widths.max()! <= width, "\(w)x\(h)") }
            }
        }
    }

    @Test func seLeeEnColorYEnClaro() {
        func rgb(_ color: Color) -> [Double] {
            let c = NSColor(color).usingColorSpace(.sRGB)!
            return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map(Double.init)
        }
        /// Lo de arriba sobre lo de abajo.
        func blend(_ top: Color, _ bottom: [Double], _ alpha: Double? = nil) -> [Double] {
            let t = rgb(top), a = alpha ?? t[3]
            return (0..<3).map { t[$0] * a + bottom[$0] * (1 - a) } + [1]
        }
        func luminance(_ c: [Double]) -> Double {
            func linear(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(c[0]) + 0.7152 * linear(c[1]) + 0.0722 * linear(c[2])
        }
        func contrast(_ ink: Color, _ ground: [Double]) -> Double {
            let a = luminance(blend(ink, ground)), b = luminance(ground)
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }
        for theme in [Theme.color, .light] {
            let name = theme.isLight ? "claro" : "color"
            // Encima del fondo: el nombre, la cuenta y las fases.
            for ground in theme.ground.map(rgb) {
                #expect(contrast(theme.over, ground) >= 4.5 && contrast(theme.over2, ground) >= 4.5, "\(name) fondo")
            }
            // La fila de ahora.
            #expect(contrast(theme.buttonInk, rgb(theme.button)) >= 4.5, "\(name) ahora")
            for tone in [Tone.paper, .orange, .mint, .veil] {
                let p = CoursePaint.paint(tone, theme)
                for ground in [p.top, p.middle, p.bottom].map(rgb) {
                    #expect(contrast(p.ink, ground) >= 4.5 && contrast(p.ink2, ground) >= 4.5, "\(name) \(tone)")
                    // La fila elegida o señalada, y el segundo botón.
                    for alpha in [0.08, 0.09] { #expect(contrast(p.ink, blend(p.ink, ground, alpha)) >= 4.5, "\(name) \(tone) elegida") }
                    // Lo hecho, a tres cuartos de tinta.
                    if tone != .paper { #expect(contrast(p.ink.opacity(0.75), ground) >= 4.5, "\(name) \(tone) hecho") }
                }
            }
        }
    }

    @Test func enUnPlanSeDiceSesion() {
        let card = BoardMaker().courses(PlanRenderCases.input([PlanRenderCases.course(2)]))[0]
        #expect(CourseText.button(card) == "Sesión 3 hecha")
        #expect(CourseText.spoken(card).hasSuffix("2 de 210 sesiones hechas"))
        let covered = BoardMaker().courses(PlanRenderCases.input([PlanRenderCases.course(2), PlanRenderCases.covered]))[1]
        #expect(CourseText.button(covered) == "Lección 7 hecha")
        #expect(CourseText.spoken(covered).hasSuffix("dentro de Cartografía en un año"))
    }

    @Test func loQueVaDentroDeUnPlanNoSePoneDelante() {
        let cards = BoardMaker().courses(PlanRenderCases.input([PlanRenderCases.covered, PlanRenderCases.course(2)]))
        #expect(CoursesLayout.order(cards, front: nil).big?.id == PlanRenderCases.planID)
    }
}

@MainActor @Suite struct PlanModelTests {
    private let id = PlanRenderCases.planID

    private func model(_ done: Int = 2) -> (AppModel, WindowModel) {
        let app = RenderFixtures.model(courses: [PlanRenderCases.course(done), PlanRenderCases.covered])
        let model = WindowModel(app: app)
        model.go(.courses)
        model.openPlan(id)
        return (app, model)
    }

    private func wait(_ done: () -> Bool) async {
        for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func seAbreConLaSemanaDeAhoraYEscLoCierra() {
        let (_, model) = model()
        #expect(model.plan?.courseID == id && model.plan?.now == 2 && model.planOpen == [0] && model.planStep == nil)
        #expect(model.planPhases == [0] && !model.planShowsDone)
        model.back()
        #expect(model.plan == nil && model.screen == .courses)
        model.back()
        #expect(model.screen == .today)
    }

    @Test func lasPestanasSiguenFuncionando() {
        for tab in [Screen.today, .week, .weather] {
            let (_, model) = model()
            model.go(tab)
            #expect(model.screen == tab && model.plan == nil)
            model.go(.courses)
            #expect(model.plan == nil)
        }
        let (_, model) = model()
        model.go(.courses)
        #expect(model.plan != nil)
        // Preguntar y volver no lo cierra.
        model.ask()
        model.back()
        #expect(model.screen == .courses && model.plan != nil)
    }

    @Test func verElPlanDesdePreguntarLoAbre() {
        let (_, model) = model()
        model.go(.today)
        model.perform(.showCourse(id))
        #expect(model.screen == .courses && model.plan?.courseID == id)
        model.perform(.showCourse(PlanRenderCases.covered.id))
        #expect(model.screen == .courses && model.plan == nil)
    }

    @Test func conLasFlechasSeRecorreYSeAbreLaSemana() {
        let (_, model) = model()
        #expect(model.moveStep(1)?.id == 3 && model.planStep == 3)
        #expect(model.moveStep(-1)?.id == 2 && model.planStep == nil)
        for _ in 0..<3 { model.moveStep(1) }
        #expect(model.planStep == 5 && model.planOpen.contains(1))
        model.selectStep(0)
        #expect(model.moveStep(-1) == nil && model.planStep == 0)
    }

    @Test func voyPorAquiYDeshacer() {
        let (app, model) = model()
        model.selectStep(61)
        model.goHere(61)
        let first = model.plan?.row(61)?.first
        #expect(first == 80 && app.settings.courses[0].doneLessons == 80)
        #expect(model.plan?.now == 61 && model.planStep == nil && model.plan.map { model.planOpen.contains($0.nowSection!) } == true)
        #expect(model.toast?.text == "Vas por la sesión 81.")
        model.toast?.undo?()
        #expect(app.settings.courses[0].doneLessons == 2 && model.plan?.now == 2)
        // Hacia atrás también.
        model.goHere(0)
        #expect(app.settings.courses[0].doneLessons == 0 && model.plan?.now == 0)
        model.toast?.undo?()
        #expect(app.settings.courses[0].doneLessons == 2)
    }

    @Test func laSesionHechaPasaDeSemanaYSeDeshace() {
        let (app, model) = model(4)
        model.selectStep(1)
        model.lessonDone(id)
        #expect(model.toast?.text == "Sesión 5 hecha.")
        #expect(model.plan?.now == 5 && model.planStep == nil && model.planOpen.contains(1))
        model.toast?.undo?()
        #expect(app.settings.courses[0].doneLessons == 4 && model.plan?.now == 4)
    }

    @Test func alQuitarElPlanAbiertoSeVuelveALosCursos() async {
        let (app, model) = model()
        app.settings.courses.removeAll { $0.id == id }
        await wait { model.plan == nil }
        #expect(model.plan == nil && model.screen == .courses && model.courses.map(\.id) == [PlanRenderCases.covered.id])
        #expect(CoursesLayout.order(model.courses, front: model.courseInFront).big?.id == PlanRenderCases.covered.id)
    }

    @Test func alQuedarseSinPasosTambien() async {
        let (app, model) = model()
        app.settings.courses[0].steps = []
        await wait { model.plan == nil }
        #expect(model.plan == nil && model.courses.count == 2)
    }

    @Test func alElegirSeAbreSuFaseYLasHechas() {
        let (_, model) = model(17)
        #expect(model.planPhases == [0] && model.planOpen == [3])
        model.selectStep(0)
        #expect(model.planShowsDone && model.planOpen.contains(0))
        model.selectStep(61)
        #expect(model.planPhases.contains(1))
    }

    @Test func conElPlanTerminadoArribaEsElUltimo() {
        let (_, model) = model(210)
        #expect(model.plan?.now == nil && model.planPhases.isEmpty && model.planOpen.isEmpty)
        #expect(model.moveStep(1) == nil && model.planStep == nil)
        #expect(model.moveStep(-1)?.id == 74 && model.planStep == 74)
    }

    @Test func trasUnSaludoElPlanNoSeQuedaAbierto() {
        let (_, model) = model()
        model.greet(.sameDay)
        model.back()
        #expect(model.screen == .today && model.plan == nil)
        model.go(.courses)
        #expect(model.plan == nil)
    }

    @Test func quitarUnPlanAvisaDeQueSePierdeEntero() {
        #expect(SettingsView.lost(isPlan: true).contains("plan entero"))
        #expect(SettingsView.lost(isPlan: false) == "Se pierde el avance apuntado.")
    }
}

/// En la ventana de verdad (transparente y fuera de la pantalla): el desplazamiento y el teclado, que `--render` no dibuja.
@MainActor @Suite(.serialized, .timeLimit(.minutes(3))) struct LivePlanTests {
    private func open(_ done: Int, _ size: CGSize) async -> LiveWindow {
        let l = LiveWindow(size: size)
        l.app.settings.courses = [PlanRenderCases.course(done)]
        await l.settle(0.3)
        l.model.go(.courses)
        await l.settle(0.6)
        l.model.openPlan(PlanRenderCases.planID)
        await l.settle(1.2)
        return l
    }

    @Test func loDeAhoraEstaALaVistaYLasFlechasYEscFuncionan() async {
        for size in [CGSize(width: 400, height: 520), CGSize(width: 900, height: 640), CGSize(width: 1240, height: 780)] {
            let l = await open(PlanRenderCases.inBlock, size)
            l.save(l.shot(), "plan-\(Int(size.width))")
            let elements = await l.elements()
            let window = CGRect(origin: .zero, size: size)
            // En una columna el de ahora ya está arriba: la lista empieza por el siguiente.
            let ahead = elements.first { size.width < 680 ? $0.name.hasPrefix("Levantamiento") : $0.name.hasSuffix("toca ahora") }
            #expect(ahead.map { window.contains(CGPoint(x: $0.frame.midX, y: $0.frame.minY + 12)) } == true, "\(size): \(String(describing: ahead?.frame))")
            for name in ["Volver", "Sesión 68 hecha"] {
                #expect(elements.contains { $0.name == name && window.contains($0.frame) }, "\(size): \(name)")
            }
            await l.key("\u{f701}", 125)
            #expect(l.model.planStep == 61, "\(size): abajo")
            l.save(l.shot(), "plan-\(Int(size.width))-abajo")
            await l.key("\u{f700}", 126)
            #expect(l.model.planStep == nil, "\(size): arriba")
            await l.key("\u{1b}", 53)
            #expect(l.model.plan == nil && l.model.screen == .courses, "\(size): Esc")
            l.close()
        }
    }

    @Test func conElRatonSeAbreUnaSemanaSeEligeUnPasoYSeVuelve() async throws {
        let l = await open(PlanRenderCases.going, CGSize(width: 1240, height: 780))
        func press(_ starts: String) async throws {
            let e = try #require(await l.elements().first { $0.name.hasPrefix(starts) && $0.role == .button }, "\(starts)")
            l.click(CGPoint(x: e.frame.midX, y: e.frame.midY))
            await l.settle(0.8)
        }
        try await press("Semana 2:")
        #expect(l.model.planOpen.contains(1))
        try await press("Semana 2:")
        try await press("Escalas y coordenadas")
        #expect(l.model.planStep == 0)
        try await press("Ver la de ahora")
        #expect(l.model.planStep == nil)
        try await press("Sesión 3 hecha")
        #expect(l.app.settings.courses[0].doneLessons == 3 && l.model.plan?.now == 3)
        try await press("Volver")
        #expect(l.model.plan == nil && l.model.screen == .courses)
        try await press("Ver el plan")
        #expect(l.model.plan != nil)
        l.close()
    }

    /// El segundo clic de un doble clic cae en el botón que acaba de salir ahí: no apunta nada.
    @Test func unDobleClicNoApuntaUnaSesionDeMas() async throws {
        func twice(_ l: LiveWindow, _ name: String, wait: Double) async throws {
            let e = try #require(await l.elements().first { $0.name.hasPrefix(name) && $0.role == .button }, "\(name)")
            let point = CGPoint(x: e.frame.midX, y: e.frame.midY)
            l.click(point)
            await l.settle(wait)
            l.click(point)
            await l.settle(0.8)
        }
        for size in [CGSize(width: 680, height: 520), CGSize(width: 900, height: 640)] {
            for wait in [0.08, 0.3] {
                let l = await open(PlanRenderCases.going, size)
                l.model.closePlan()
                await l.settle(0.8)
                try await twice(l, "Ver el plan", wait: wait)
                #expect(l.model.plan != nil && l.app.settings.courses[0].doneLessons == 2, "\(size) \(wait): Ver el plan")
                l.close()
            }
        }
        for size in [CGSize(width: 900, height: 640), CGSize(width: 1240, height: 780)] {
            let l = await open(PlanRenderCases.going, size)
            l.model.selectStep(10)
            await l.settle(1)
            try await twice(l, "Ver la de ahora", wait: 0.1)
            #expect(l.app.settings.courses[0].doneLessons == 2, "\(size): Ver la de ahora")
            l.model.selectStep(10)
            await l.settle(1)
            try await twice(l, "Voy por aquí", wait: 0.1)
            #expect(l.app.settings.courses[0].doneLessons == 10, "\(size): Voy por aquí")
            l.close()
        }
    }
}
