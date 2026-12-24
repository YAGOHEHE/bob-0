import AppKit
import NimbusCore
import SwiftUI
import Testing

private func card(_ n: Int, _ tone: Tone = .veil, done: Int = 1, total: Int = 10, paused: Bool = false) -> CourseCard {
    CourseCard(id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))!, name: "Curso \(n)", done: done, total: total,
               progress: total > 0 ? Double(done) / Double(total) : 0, tone: tone, phrase: "", isPaused: paused, isFinished: total > 0 && done == total)
}

@Suite struct CoursesLayoutTests {
    private static let windows: [(CGFloat, CGFloat)] = [(400, 520), (420, 600), (420, 562), (679, 900), (680, 520), (760, 600), (999, 700), (1000, 520), (1240, 650), (1240, 780), (1800, 1100)]

    @Test func nadaSePisaNiSaleDeLaVentana() {
        for (w, h) in Self.windows {
            for count in 0...9 {
                let l = CoursesLayout(width: w, height: h, gap: w > 0 ? 14 : 0, count: count)
                let window = CGRect(x: 0, y: 0, width: w, height: h)
                let blocks = [l.big, l.second, l.third, l.list].compactMap { $0 }
                for rect in blocks {
                    #expect(window.contains(rect), "\(w)x\(h), \(count)")
                    #expect(rect.width > 100 && rect.height > 40, "\(w)x\(h), \(count): \(rect)")
                }
                for (i, a) in blocks.enumerated() {
                    for b in blocks.dropFirst(i + 1) { #expect(!a.intersects(b), "\(w)x\(h), \(count)") }
                }
                #expect(l.head.minY >= 40 && l.head.maxX <= w, "\(w)x\(h), \(count): \(l.head)")
                if let title = l.outsideTitle { #expect(title.maxX <= l.head.minX && title.maxY <= l.big.minY && title.height >= 40) }
            }
        }
    }

    @Test func cadaNumeroDeCursosTieneSuSitio() {
        func places(_ count: Int) -> [Bool] {
            let l = CoursesLayout(width: 760, height: 600, gap: 14, count: count)
            return [l.second != nil, l.third != nil, l.list != nil]
        }
        #expect(places(0) == [false, false, false])
        #expect(places(1) == [false, false, false])
        #expect(places(2) == [true, false, false])
        #expect(places(3) == [true, true, false])
        #expect(places(7) == [false, false, true])
    }

    private func rounded(_ r: CGRect) -> CGRect { CGRect(x: r.minX.rounded(), y: r.minY.rounded(), width: r.width.rounded(), height: r.height.rounded()) }

    @Test func lasMedidasDelPrototipoEnMediana() {
        let l = CoursesLayout(width: 760, height: 600, gap: 14, count: 3)
        #expect(rounded(l.big) == CGRect(x: 14, y: 60, width: 420, height: 526))
        #expect(l.second.map(rounded) == CGRect(x: 448, y: 318, width: 298, height: 174))
        #expect(l.third.map(rounded) == CGRect(x: 448, y: 506, width: 298, height: 80))
    }

    @Test func conMasDeLosQueCabenLaUltimaFilaSeVeAMedias() {
        for (w, h) in Self.windows {
            for count in 4...12 {
                let l = CoursesLayout(width: w, height: h, gap: w.truncatingRemainder(dividingBy: 20) == 0 ? 14 : 20, count: count)
                guard let list = l.list else { Issue.record("sin lista"); continue }
                let step = l.rowHeight + l.rowGap
                let all = CGFloat(count - 1) * step - l.rowGap
                guard l.listOverflows else { #expect(all < list.height, "\(w)x\(h), \(count)"); continue }
                #expect(all > list.height, "\(w)x\(h), \(count)")
                let seen = list.height.truncatingRemainder(dividingBy: step) / l.rowHeight
                #expect(seen > 0.4 && seen < 0.7, "\(w)x\(h), \(count): \(seen)")
                #expect(l.rowHeight >= 42 && l.rowHeight < 150)
            }
        }
    }

    @Test func laPropuestaNoAplastaAlQueMandaEnLaMinima() {
        let without = CoursesLayout(width: 400, height: 520, gap: 14, count: 3).big.height
        for name in ["Fundamentos de botánica", "Introducción a la cartografía histórica de las costas y sus instrumentos"] {
            let asks = CourseProposalCard.smallHeight(CourseProposal(name: name), window: 400, theme: .color)
            let l = CoursesLayout(width: 400, height: 520, gap: 14, count: 3, asks: asks)
            #expect(without - l.big.height <= 10, "\(name): \(l.big.height) de \(without)")
            #expect(l.proposalHeight == asks, "\(name)")
        }
    }

    /// Lo que se ve de la tarjeta que sigue a la propuesta: sin la separación y sin lo que se funde.
    @Test func trasLaPropuestaAsomaLaTarjetaSiguiente() {
        for name in ["Fundamentos de botánica", "Historia de la arquitectura mediterránea", "Introducción a la cartografía histórica de las costas y sus instrumentos"] {
            for theme in [Theme.color, .light] {
                for (w, h) in Self.windows where w < 560 {
                    let asks = CourseProposalCard.smallHeight(CourseProposal(name: name), window: w, theme: theme)
                    for count in [2, 3, 7] {
                        let l = CoursesLayout(width: w, height: h, gap: theme.gap, count: count, asks: asks)
                        guard let list = l.list else { Issue.record("sin lista"); continue }
                        let seen = list.height - l.proposalHeight - l.rowGap - l.footFade(30)
                        #expect(seen >= 11.99, "\(w)x\(h), \(count), \(name): \(seen)")
                    }
                }
            }
        }
    }

    @Test func conMenosCursosElNumeroCreceEnPequena() {
        func tall(_ count: Int) -> CGFloat { CoursesLayout(width: 420, height: 600, gap: 14, count: count).bigMetrics.tall }
        #expect(tall(1) > tall(2) && tall(2) > tall(3) && tall(3) == tall(7))
    }

    @Test func enUnHiloCortoLoHechoSeVeFueraDeLaPrimeraBola() {
        // El de un nombre largo en la ventana estrecha: 34 puntos de línea y bolas de 14.
        #expect(LittleThread.filled(5.0 / 24, line: 34, dot: 14, lead: CourseText.waitingLead) > 7 + 4)
        #expect(LittleThread.filled(0, line: 34, dot: 14, lead: CourseText.waitingLead) == 0)
        // A falta de una, todavía se ve el hueco.
        #expect(LittleThread.filled(23.0 / 24, line: 34, dot: 14, lead: CourseText.waitingLead) < 34 - 7 - 2)
        #expect(LittleThread.filled(1, line: 34, dot: 14, lead: CourseText.waitingLead) == 34)
    }

    @Test func deDosQueEsperanElNombreLargoVaAlSitioMayor() {
        var cards = [card(1, .paper), card(2), card(3)]
        cards[2].name = "Cálculo en varias variables"
        #expect(CoursesLayout.order(cards, front: nil).others.map(\.id) == [cards[2].id, cards[1].id])
        cards.append(card(4))
        #expect(CoursesLayout.order(cards, front: nil).others.map(\.id) == cards.dropFirst().map(\.id))
    }

    @Test func unNombreSoloEncogeSiAsiCabeEntero() {
        #expect(CoursesLayout.nameSize(20, natural: 90, room: 100, least: 0.8) == 20)
        #expect(CoursesLayout.nameSize(20, natural: 110, room: 99, least: 0.8) == 18)
        #expect(CoursesLayout.nameSize(20, natural: 200, room: 100, least: 0.8) == 20)
    }

    @Test func elTextoSeLeeSobreCadaColor() {
        func luminance(_ color: Color) -> Double {
            let c = NSColor(color).usingColorSpace(.sRGB)!
            func linear(_ v: CGFloat) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
        }
        for theme in [Theme.color, .light] {
            for tone in [Tone.paper, .orange, .yellow, .mint, .veil] {
                let p = CoursePaint.paint(tone, theme)
                for ink in [p.ink, p.ink2] {
                    for ground in [p.top, p.middle, p.bottom] {
                        let a = luminance(ink), b = luminance(ground)
                        let contrast = (max(a, b) + 0.05) / (min(a, b) + 0.05)
                        #expect(contrast >= 4.5, "\(theme.isLight ? "claro" : "color") \(tone): \(contrast)")
                    }
                }
            }
        }
    }

    @Test func mandaElElegidoLuegoElDeLaFechaLuegoElQueSePuedaSeguir() {
        let cards = [card(1, paused: true), card(2), card(3, .paper)]
        #expect(CoursesLayout.order(cards, front: nil).big?.id == cards[2].id)
        #expect(CoursesLayout.order(cards, front: cards[0].id).big?.id == cards[0].id)
        #expect(CoursesLayout.order(cards, front: cards[0].id).others.map(\.id) == [cards[1].id, cards[2].id])
        #expect(CoursesLayout.order(Array(cards.prefix(2)), front: nil).big?.id == cards[1].id)
        // Uno que ya no existe no deja la pantalla vacía.
        #expect(CoursesLayout.order(cards, front: UUID()).big?.id == cards[2].id)
        #expect(CoursesLayout.order([], front: nil).big == nil)
    }

    @Test func loQueSeDiceDeCadaCurso() {
        #expect(CourseText.count(card(1, done: 5, total: 24)) == "5 de 24")
        #expect(CourseText.count(card(1, done: 10, total: 10)) == "Terminado")
        #expect(CourseText.count(card(1, done: 0, total: 0)) == "Sin lecciones")
        #expect(CourseText.count(card(1, done: 2, total: 24, paused: true)) == "En pausa, 2 de 24")
        #expect(CourseText.spoken(card(1, done: 2, total: 24, paused: true)) == "Curso 1, 2 de 24 lecciones hechas, en pausa")
        #expect(CourseText.button(card(1, done: 14, total: 32)) == "Lección 15 hecha")
        #expect(!CourseText.canMark(card(1, done: 10, total: 10)))
        #expect(!CourseText.canMark(card(1, done: 0, total: 0)))
    }
}

@MainActor private final class Opened {
    var tabs: [SettingsTab?] = []
}

@MainActor @Suite struct CoursesModelTests {
    private func model(_ courses: [Course]) -> (AppModel, WindowModel, Opened) {
        let app = RenderFixtures.model(courses: courses)
        let opened = Opened()
        app.onOpenSettings = { opened.tabs.append($0) }
        let model = WindowModel(app: app)
        model.go(.courses)
        return (app, model, opened)
    }

    private let courses = [
        Course(name: "Álgebra", totalLessons: 3, doneLessons: 2, suggestedDate: Date().addingTimeInterval(30 * 86400)),
        Course(name: "Cálculo", totalLessons: 10, doneLessons: 4),
    ]

    private func front(_ model: WindowModel) -> UUID? { CoursesLayout.order(model.courses, front: model.courseInFront).big?.id }

    @Test func seCambiaDeCursoAbiertoYAlIrseSeOlvida() {
        let (_, model, _) = model(courses)
        #expect(front(model) == courses[0].id)
        model.showCourse(courses[1].id)
        #expect(front(model) == courses[1].id)
        model.go(.courses)
        #expect(front(model) == courses[1].id)
        model.go(.today)
        #expect(model.courseInFront == nil)
        model.showCourse(UUID())
        #expect(model.courseInFront == nil)
        // Esc también es irse; preguntar y volver, no.
        model.go(.courses)
        model.showCourse(courses[1].id)
        model.ask()
        model.back()
        #expect(model.screen == .courses && front(model) == courses[1].id)
        model.back()
        #expect(model.screen == .today && model.courseInFront == nil)
    }

    @Test func laLeccionHechaSeApuntaSeDeshaceYNoCambiaDeCurso() {
        let (app, model, _) = model(courses)
        model.lessonDone(courses[0].id)
        #expect(app.settings.courses[0].doneLessons == 3)
        #expect(model.toast?.text == "Lección 3 hecha.")
        // Era la última: sigue delante aunque la fecha pase a otro.
        #expect(front(model) == courses[0].id)
        #expect(model.courses[0].isFinished)
        model.toast?.undo?()
        #expect(app.settings.courses[0].doneLessons == 2)
        #expect(!model.courses[0].isFinished)
    }

    @Test func loQueSeContestaEnElAsistenteAbreEseCurso() {
        let (_, model, _) = model(courses)
        model.go(.today)
        model.perform(.showCourse(courses[1].id))
        #expect(model.screen == .courses)
        #expect(front(model) == courses[1].id)
    }

    @Test func editarCursosAbreSuPestana() {
        let (_, model, opened) = model([])
        model.editCourses()
        #expect(opened.tabs == [.courses])
    }
}
