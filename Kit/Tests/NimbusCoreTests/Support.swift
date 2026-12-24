import Foundation
@testable import NimbusCore

let madrid: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    c.locale = Locale(identifier: "en_US_POSIX")
    return c
}()

/// "2026-12-23 13:00" en Madrid.
func at(_ s: String) -> Date {
    let f = DateFormatter()
    f.calendar = madrid; f.timeZone = madrid.timeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"
    return f.date(from: s)!
}
/// Hora del día de referencia, 2026-12-23.
func h(_ s: String) -> Date { at("2026-12-23 \(s)") }

func ev(_ id: String, _ start: Date, _ end: Date, title: String? = nil, allDay: Bool = false, busy: Bool = true, response: DayEvent.Response = .accepted, source: Source = .calendar) -> DayEvent {
    DayEvent(id: id, source: source, title: title ?? id, start: start, end: end, isAllDay: allDay, isBusy: busy, response: response)
}
func work(_ id: String, _ due: Date?, state: Assignment.State = .pending) -> Assignment {
    Assignment(id: id, courseID: "c", courseName: "Cálculo", title: id, due: due, state: state)
}
func mail(_ id: String, _ date: Date, from: String = "García", address: String = "garcia@example.com", thread: String? = nil) -> MailItem {
    MailItem(id: id, threadID: thread ?? id, fromName: from, fromAddress: address, subject: "Asunto", snippet: "", date: date)
}
func ok(_ over: [Source: SourceStatus.State] = [:]) -> [Source: SourceStatus] {
    var r: [Source: SourceStatus] = [:]
    for s in [Source.calendar, .classroom, .gmail] { r[s] = SourceStatus(state: over[s] ?? .ok, lastSuccess: h("07:00")) }
    return r
}
func snap(events: [DayEvent] = [], work: [Assignment] = [], mails: [MailItem] = [], down: [Source: SourceStatus.State] = [:]) -> Snapshot {
    Snapshot(generatedAt: h("08:00"), events: events, assignments: work, mails: mails, statuses: ok(down))
}
func plan(_ s: Snapshot, _ now: Date, courses: [Course] = []) -> DayPlan {
    var settings = AppSettings()
    settings.courses = courses
    return DayPlanner().plan(s, settings: settings, now: now, calendar: madrid)
}
func clocks(_ gaps: [Gap]) -> [String] {
    gaps.map { "\(SpanishText.clock($0.start, madrid))-\(SpanishText.clock($0.end, madrid))" }
}
