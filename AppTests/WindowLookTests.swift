import CoreText
import NimbusCore
import XCTest

/// La letra, el texto que cabe y el reparto de Hoy.
final class WindowLookTests: XCTestCase {
    func testBundledFontChangesWeightAndWidth() {
        XCTAssertTrue(AppFont.isBundled)
        let text = "Problemas del tema 7"
        let regular = TextFit.width(text, font: AppFont.ctFont(40, 400))
        XCTAssertGreaterThan(TextFit.width(text, font: AppFont.ctFont(40, 800)), regular)
        XCTAssertLessThan(TextFit.width(text, font: AppFont.ctFont(40, 400, width: 85)), regular)
    }

    func testTitleBreaksIntoEvenLines() {
        let fit = TextFit.fit("Problemas del tema 7", size: 52, min: 30, weight: 660, width: 372, tracking: -0.026, lineHeight: 1)
        XCTAssertEqual(fit, TextFit.Result(size: 52, lines: ["Problemas", "del tema 7"]))
    }

    func testShortTitleFillsItsBlockWithTwoLines() {
        func lines(_ text: String, prefersTwo: Bool) -> [String] {
            TextFit.fit(text, size: 30, min: 20, weight: 660, width: 600, lineHeight: 1, prefersTwo: prefersTwo).lines
        }
        XCTAssertEqual(lines("Problemas del tema 7", prefersTwo: true), ["Problemas", "del tema 7"])
        XCTAssertEqual(lines("Problemas del tema 7", prefersTwo: false), ["Problemas del tema 7"])
        XCTAssertEqual(lines("Leer dos", prefersTwo: true), ["Leer dos"])
    }

    /// Lo que hace el navegador del prototipo con `text-wrap: balance`.
    func testLastWordIsNotLeftAloneUnlessTheLinesGetTooUneven() {
        func lines(_ text: String, _ size: CGFloat, _ width: CGFloat) -> [String] {
            TextFit.fit(text, size: size, min: size, weight: 660, width: width, tracking: -0.026, lineHeight: 1.02).lines
        }
        XCTAssertEqual(lines("No queda nada pendiente.", 50, 392), ["No queda", "nada pendiente."])
        XCTAssertEqual(lines("No queda nada pendiente.", 50, 360), ["No queda nada", "pendiente."])
        XCTAssertEqual(lines("No queda nada pendiente.", 84, 660), ["No queda nada", "pendiente."])
        XCTAssertEqual(lines("No queda nada para ahora.", 50, 392), ["No queda nada", "para ahora."])
        XCTAssertEqual(lines("Ensayo de historia", 50, 392), ["Ensayo de", "historia"])
        XCTAssertEqual(lines("Informe de laboratorio", 50, 392), ["Informe de", "laboratorio"])
    }

    func testLongTitleShrinksBeforeItIsCut() {
        let title = "Informe final del laboratorio de termodinámica estadística con anexos"
        let fit = TextFit.fit(title, size: 52, min: 32, extraLines: 4, weight: 660, extraMin: 18, width: 372, height: 130, tracking: -0.026, lineHeight: 1)
        XCTAssertLessThan(fit.size, 52)
        XCTAssertEqual(fit.lines.joined(separator: " "), title)
        XCTAssertLessThanOrEqual(CGFloat(fit.lines.count) * fit.size, 130)
    }

    func testWhatDoesNotFitEndsWithAnEllipsis() {
        let fit = TextFit.fit(String(repeating: "supercalifragilístico ", count: 20), size: 30, min: 20, weight: 660, width: 120, height: 45, lineHeight: 1)
        XCTAssertEqual(fit.lines.count, 2)
        XCTAssertTrue(fit.lines.last?.hasSuffix("…") == true)
    }

    func testTodayMatchesThePrototypeAtMediumSize() {
        let layout = TodayLayout(width: 760, height: 600, gap: 14, hasTask: true, hasWaiting: true, isRunning: false, hasTwoLines: true)
        // Las cajas del prototipo a 760×600, al punto.
        XCTAssertEqual(layout.task.map(rounded), CGRect(x: 14, y: 316, width: 420, height: 270))
        XCTAssertEqual(layout.waiting.map(rounded), CGRect(x: 448, y: 316, width: 298, height: 198))
        XCTAssertEqual(layout.ask.map(rounded), CGRect(x: 448, y: 528, width: 298, height: 58))
    }

    private func rounded(_ r: CGRect) -> CGRect { CGRect(x: r.minX.rounded(), y: r.minY.rounded(), width: r.width.rounded(), height: r.height.rounded()) }

    func testTodayNeverOverlapsItsBlocks() {
        for width in stride(from: CGFloat(400), through: 1600, by: 60) {
            for height in stride(from: CGFloat(520), through: 1100, by: 58) {
                for (task, waiting, running) in [(true, true, false), (true, false, false), (false, true, false), (false, false, false), (true, true, true)] {
                    for gap in [CGFloat(14), 20] {
                        let layout = TodayLayout(width: width, height: height, gap: gap, hasTask: task, hasWaiting: waiting, isRunning: running, hasTwoLines: true)
                        let blocks = [layout.task, running ? nil : layout.waiting, running ? nil : layout.ask].compactMap { $0 }
                        let window = CGRect(x: 0, y: 0, width: width, height: height)
                        let context = "\(width)×\(height) \(task) \(waiting) \(running)"
                        for (i, a) in blocks.enumerated() {
                            XCTAssertTrue(window.contains(a), context)
                            XCTAssertGreaterThan(a.minY, 150, context)
                            for b in blocks.dropFirst(i + 1) { XCTAssertFalse(a.intersects(b), context) }
                        }
                        XCTAssertGreaterThan(layout.hour.height, 100, context)
                    }
                }
            }
        }
    }
}
