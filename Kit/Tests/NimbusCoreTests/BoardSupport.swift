import Foundation
@testable import NimbusCore

/// 2026-12-23 es miércoles.
let maker = BoardMaker()

func input(_ s: Snapshot, _ now: Date, work: WorkBook = WorkBook(), courses: [Course] = [], proposal: WeekPlan? = nil,
           sending: SendingState = .idle, notes: [String: String] = [:], calendar: Calendar = madrid) -> BoardInput {
    var settings = AppSettings()
    settings.courses = courses
    // Leído ahora mismo: que los datos sean viejos se prueba aparte.
    var s = s
    for source in s.statuses.keys { s.statuses[source]?.lastSuccess = now }
    let plan = DayPlanner().plan(s, settings: settings, now: now, calendar: calendar)
    return BoardInput(snapshot: s, plan: plan, settings: settings, work: work, proposal: proposal, sending: sending, weatherNotes: notes, now: now, calendar: calendar)
}
func task(_ id: String, _ due: Date?, course: String = "c1", name: String = "Cálculo", title: String? = nil, state: Assignment.State = .pending) -> Assignment {
    Assignment(id: id, courseID: course, courseName: name, title: title ?? id, due: due, state: state)
}
func letter(_ id: String, _ subject: String, _ date: Date, text: String = "", from: String = "García") -> MailItem {
    MailItem(id: id, threadID: id, fromName: from, fromAddress: "\(id)@example.com", subject: subject, snippet: text, date: date)
}
func minutes(_ n: [String: Int]) -> WorkBook { var w = WorkBook(); w.minutes = n; return w }
/// Sin los espacios que no parten renglón.
func flat(_ s: String?) -> String { (s ?? "").replacingOccurrences(of: "\u{00A0}", with: " ") }

/// El día del prototipo: miércoles a las 13:05.
func sample(_ now: Date = h("13:05")) -> BoardInput {
    let s = SampleData.snapshot(now: now, calendar: madrid)
    return input(s, now, work: SampleData.work, courses: SampleData.courses(now: now, calendar: madrid))
}
