import Foundation
import NimbusCore

struct ClassroomReader: Sendable {
    let http: GoogleHTTP
    private static let host = "classroom.googleapis.com"

    func read(previous: [Assignment]) async throws -> Reading<Assignment> {
        // `studentId=me`: solo las clases en las que entregas, no las que das.
        let courses = try await http.pages(CoursePage.self, host: Self.host, path: ["v1", "courses"],
                                           query: [("studentId", "me"), ("courseStates", "ACTIVE"), ("pageSize", "100")], source: .classroom)
        let results: [(items: [Assignment], broken: String?)] = try await concurrentMap(courses, width: 4) { course in
            do {
                return (try await assignments(of: course), nil)
            } catch {
                switch try PartFailure(error) {
                case .gone: return ([], nil)
                case .broken: return ([], course.id)
                }
            }
        }
        let broken = Set(results.compactMap(\.broken))
        var all = results.flatMap(\.items) + previous.filter { broken.contains($0.courseID) }
        all.sort { ($0.due ?? .distantFuture, $0.id) < ($1.due ?? .distantFuture, $1.id) }
        let problem = broken.count == 1 ? "No he podido leer una de tus clases." : "No he podido leer algunas de tus clases."
        return Reading(items: all, problem: broken.isEmpty ? nil : problem, isPartial: broken.count < courses.count)
    }

    private func assignments(of course: RawCourse) async throws -> [Assignment] {
        let work = try await http.pages(WorkPage.self, host: Self.host, path: ["v1", "courses", course.id, "courseWork"],
                                        query: [("courseWorkStates", "PUBLISHED"), ("pageSize", "100")], source: .classroom)
        guard !work.isEmpty else { return [] }
        // El guion pide las entregas de todas las tareas de la clase de una vez.
        let submissions = try await http.pages(SubmissionPage.self, host: Self.host, path: ["v1", "courses", course.id, "courseWork", "-", "studentSubmissions"],
                                               query: [("userId", "me"), ("pageSize", "100")], source: .classroom)
        let states = Dictionary(submissions.map { ($0.courseWorkId, $0.state ?? "") }, uniquingKeysWith: { a, _ in a })
        return work.map { item in
            let state: Assignment.State = switch states[item.id] {
            case "TURNED_IN", "STUDENT_EDITED_AFTER_TURN_IN": .turnedIn
            case "RETURNED": .returned
            default: .pending
            }
            let title = item.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return Assignment(id: "\(course.id)/\(item.id)", courseID: course.id, courseName: course.name ?? "Clase",
                              title: title.isEmpty ? "Sin título" : title, due: Self.due(item.dueDate, item.dueTime),
                              state: state, url: .web(item.alternateLink))
        }
    }

    /// Fecha y hora vienen en UTC, y Google omite los campos que valen 0: `dueTime: {}` es medianoche.
    /// Sin `dueTime`, vence a las 23:59 UTC.
    static func due(_ date: RawDate?, _ time: RawTime?) -> Date? {
        guard let date, let year = date.year, let month = date.month, let day = date.day, year > 0, month > 0, day > 0 else { return nil }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let hour = time.map { $0.hours ?? 0 } ?? 23
        let minute = time.map { $0.minutes ?? 0 } ?? 59
        return utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: time?.seconds ?? 0))
    }

    struct RawDate: Decodable, Sendable { var year: Int?; var month: Int?; var day: Int? }
    struct RawTime: Decodable, Sendable { var hours: Int?; var minutes: Int?; var seconds: Int? }
}

private struct RawCourse: Decodable, Sendable { var id: String; var name: String? }

private struct CoursePage: Page {
    var courses: [RawCourse]?
    var nextPageToken: String?
    var elements: [RawCourse] { courses ?? [] }
}

private struct RawWork: Decodable, Sendable {
    var id: String
    var title: String?
    var alternateLink: String?
    var dueDate: ClassroomReader.RawDate?
    var dueTime: ClassroomReader.RawTime?
}

private struct WorkPage: Page {
    var courseWork: [RawWork]?
    var nextPageToken: String?
    var elements: [RawWork] { courseWork ?? [] }
}

private struct RawSubmission: Decodable, Sendable { var courseWorkId: String; var state: String? }

private struct SubmissionPage: Page {
    var studentSubmissions: [RawSubmission]?
    var nextPageToken: String?
    var elements: [RawSubmission] { studentSubmissions ?? [] }
}
