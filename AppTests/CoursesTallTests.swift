import CoreGraphics
import Foundation
import NimbusCore
import Testing

// La colocación de Cursos en vertical: las cuentas de `cursos-gen.py` (`comprueba`).

@Test(arguments: [(6, 2, 56.0, 111.0, 190.0, 188.0), (12, 3, 56, 89, 190, 188), (24, 5, 56, 74, 96, 188),
                  (32, 6, 51, 66, 78, 176), (40, 6, 41, 54, 80, 178), (52, 6, 32, 42, 81, 180)])
func coursePathMatchesTheDrawing(total: Int, rows: Int, stone: Double, step: Double, rowGap: Double, head: Double) {
    let path = CoursePath.fitting(total)
    #expect(path.rows == rows && Double(path.stone) == stone)
    #expect(abs(Double(path.rowGap) - rowGap) <= 0.6 && abs(Double(path.headWidth) - head) <= 0.6)
    #expect(abs(Double(path.place(done: total, of: total).step) - step) <= 0.6)
}

@Test(arguments: [2, 4, 6, 8, 10, 12, 18, 24, 32, 40, 52])
func theHeadNeverHidesAStone(total: Int) {
    let path = CoursePath.fitting(total)
    let w = path.headWidth
    for done in 0...total {
        let place = path.place(done: done, of: total)
        #expect(place.done.count == min(done, total - 1))
        #expect(place.left.count == max(0, total - 1 - done))
        for p in place.done + place.left {
            #expect(hypot((p.x - place.head.x) / (w / 2), (p.y - place.head.y) / (0.47 * w)) >= 0.93, "\(done) de \(total)")
        }
    }
}

@Test func bodyAndWaterRiseWithTheCourse() {
    #expect(CoursesTall.crest(0) == 752 && CoursesTall.level(0) == 826)
    #expect(CoursesTall.crest(14.0 / 32) == 610 && CoursesTall.level(14.0 / 32) == 547)
    #expect(CoursesTall.crest(1) == -70 && CoursesTall.crest(1, isLight: true) == -190)
    #expect(CoursesTall.level(1) < CoursesTall.blockTop)
    #expect(CoursesTall.fraction(done: 40, total: 32) == 1 && CoursesTall.fraction(done: 3, total: 0) == 0)
}

@Test func waitingCardsNeverOverlap() {
    for stacked in [false, true] {
        for count in 1...9 {
            let layout = CoursesTall.waiting(count: count, width: 794, height: 248, stacked: stacked)
            #expect(layout.rects.count == count)
            #expect(layout.scrolls == (count > 4))
            for (i, a) in layout.rects.enumerated() {
                #expect(a.minX >= 0 && a.maxX <= 794.5 && a.height >= 96)
                #expect(layout.rects.dropFirst(i + 1).allSatisfy { !a.intersects($0) })
            }
        }
    }
}

@Test func waterNeverCutsTheStripText() {
    for height in [CGFloat(86), 129, 258] {
        for level in stride(from: CGFloat(-20), through: height + 20, by: 3) {
            let split = CoursesTall.split(level: level, height: height)
            #expect(level >= split.name + 50 || level <= split.name, "nombre, nivel \(level)")
            if let note = split.note { #expect(level >= note + 31 || level <= note, "frase, nivel \(level)") }
        }
    }
}

@Test func paceSentenceBreaksLikeTheDrawing() {
    let phrase = "Con tres a la semana llegas al 2 de marzo."
    #expect(CoursesTall.paceLines(phrase, .four) == ["Con tres", "a la semana", "llegas al", "2 de marzo."])
    #expect(CoursesTall.paceLines(phrase, .two) == ["Con tres a la semana", "llegas al 2 de marzo."])
    #expect(CoursesTall.paceLines("Terminado.", .four) == nil)
}

@Test func longCoursesGroupTheirStones() {
    #expect(CoursesTall.stones(done: 14, total: 32, weeks: nil) == (14, 32))
    #expect(CoursesTall.stones(done: 2, total: 260, weeks: (0, 52)) == (0, 52))
    for total in [53, 100, 118, 260, 1000] {
        for done in [0, 1, total - 1, total] {
            let s = CoursesTall.stones(done: done, total: total, weeks: nil)
            #expect(s.total <= 52 && (s.done == s.total) == (done == total))
        }
    }
    let steps = [StudyStep(section: "1", title: "a", sessions: 2), StudyStep(section: "1", title: "b"), StudyStep(section: "2", title: "c")]
    #expect(CoursesTall.weeks(steps: steps, done: 2) == (0, 2) && CoursesTall.weeks(steps: steps, done: 3) == (1, 2))
    for count in [1, 2, 12, 52, 120] { #expect(PlanStones.points(count).points.count == count) }
}

@Test func finishingACourseDoesNotRepaintTheOthers() {
    var courses = [Course(name: "Álgebra lineal", totalLessons: 32, doneLessons: 31, suggestedDate: Date(timeIntervalSince1970: 1_772_000_000)),
                   Course(name: "Cálculo", totalLessons: 24, doneLessons: 5), Course(name: "Cartografía", totalLessons: 260, doneLessons: 2),
                   Course(name: "Probabilidad", totalLessons: 40), Course(name: "Dibujo a lápiz", totalLessons: 12, doneLessons: 9)]
    let before = CoursesTall.tones(courses)
    #expect(courses.map { before[$0.id] } == [.paper, .orange, .yellow, .veil, .mint])
    courses[0].setDone(32, at: .now)
    #expect(CoursesTall.tones(courses) == before)
}

@Test func waitingCoursesKeepTheOrderOfSettings() {
    func card(_ name: String) -> CourseCard { CourseCard(id: UUID(), name: name, done: 1, total: 3, progress: 0.3, tone: .orange, phrase: "") }
    let cards = [card("Álgebra lineal"), card("Física"), card("Un nombre larguísimo de curso")]
    let order = CoursesTall.order(cards, front: cards[0].id)
    #expect(order.big?.id == cards[0].id && order.others.map(\.id) == cards.dropFirst().map(\.id))
}
