import Foundation
import Testing
@testable import NimbusCore

@Suite struct CourseProposalTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func event(_ title: String, days: Double = 2, source: Source = .coursera) -> DayEvent {
        let start = now.addingTimeInterval(days * 86400)
        return DayEvent(id: "\(title)-\(days)", source: source, title: title, start: start, end: start.addingTimeInterval(3600))
    }
    func proposal(_ events: [DayEvent], courses: [String] = [], settled: [String] = []) -> CourseProposal? {
        CourseProposal.from(events, courses: courses.map { Course(name: $0, totalLessons: 10) }, settled: settled, now: now)
    }

    @Test func takesWhatFollowsTheLastSeparator() {
        #expect(proposal([event("Assignment due -- Botánica")])?.name == "Botánica")
        #expect(proposal([event("Entrega — Botánica")])?.name == "Botánica")
        #expect(proposal([event("Entrega – Botánica")])?.name == "Botánica")
        #expect(proposal([event("Quiz -- Semana 2 — Botánica")])?.name == "Botánica")
        #expect(proposal([event("Quiz — Semana 2 -- Botánica")])?.name == "Botánica")
        #expect(proposal([event("Assignment due --  Botánica\u{00A0} de\ncampo ")])?.name == "Botánica de campo")
    }

    @Test func saysNothingWithoutAUsableName() {
        for title in ["Assignment due", "Botánica--campo", "Assignment due -- ", "Assignment due -- !!", "Due -- " + String(repeating: "a", count: 121)] {
            #expect(proposal([event(title)]) == nil, "\(title)")
        }
        #expect(proposal([event("Due -- " + String(repeating: "a", count: 120))]) != nil)
    }

    @Test func onlyCourseraSinceAWeekAgo() {
        #expect(proposal([event("Due -- Botánica", source: .calendar)]) == nil)
        #expect(proposal([event("Due -- Botánica", days: -8)]) == nil)
        #expect(proposal([event("Due -- Botánica", days: -6)])?.name == "Botánica")
    }

    @Test func aNotedCourseIsNotProposed() {
        let events = [event("Due -- Álgebra: lineal")]
        #expect(proposal(events, courses: ["algebra LINEAL"]) == nil)
        #expect(proposal(events, courses: ["Álgebra"]) == nil)
        #expect(proposal(events, courses: ["Álgebra lineal II"]) == nil)
        #expect(proposal(events, courses: ["Álgeb", "", "?"])?.name == "Álgebra: lineal")
    }

    @Test func aDeclinedCourseDoesNotComeBack() {
        #expect(proposal([event("Due -- Botánica")], settled: ["BOTANICA."]) == nil)
        #expect(proposal([event("Due -- Botánica"), event("Due -- Óptica", days: 9)], settled: ["Botánica"])?.name == "Óptica")
    }

    @Test func theNearestCourse() {
        let found = proposal([event("Due -- Óptica", days: 4), event("Due -- Botánica", days: -1), event("Quiz -- Botánica", days: 12)])
        #expect(found == CourseProposal(name: "Botánica"))
    }

    @Test func theSampleProposesNothing() {
        var snapshot = Snapshot(generatedAt: now, events: [event("Due -- Botánica")])
        func ask() -> CourseProposal? {
            let settings = AppSettings()
            let calendar = Calendar(identifier: .gregorian)
            let plan = DayPlanner().plan(snapshot, settings: settings, now: now, calendar: calendar)
            return BoardMaker().courseProposal(BoardInput(snapshot: snapshot, plan: plan, settings: settings, now: now, calendar: calendar))
        }
        #expect(ask()?.name == "Botánica")
        snapshot.isSample = true
        #expect(ask() == nil)
    }

    @Test func settledCoursesAreReadLeniently() throws {
        func read(_ json: String) throws -> [String] { try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)).settledCourses }
        #expect(try read("{}") == [])
        #expect(try read(#"{"settledCourses": 3}"#) == [])
        #expect(try read(#"{"settledCourses": ["a", 2, "b"]}"#) == ["a", "b"])
        var settings = AppSettings()
        for n in 0..<130 { settings.settle("Curso \(n)") }
        #expect(settings.settledCourses.count == 100 && settings.settledCourses.first == "Curso 30")
        let many = try JSONEncoder().encode((0..<130).map { "Curso \($0)" })
        #expect(try read(#"{"settledCourses": \#(String(decoding: many, as: UTF8.self))}"#) == settings.settledCourses)
        settings.forgetAllSettled()
        #expect(settings.settledCourses.isEmpty)
    }
}
