import Foundation
import NimbusCore

struct CalendarReader: Sendable {
    let http: GoogleHTTP
    private static let host = "www.googleapis.com"

    func read(previous: [DayEvent], now: Date, calendar: Calendar) async throws -> Reading<DayEvent> {
        let today = calendar.startOfDay(for: now)
        // Desde el lunes: la ventana enseña la semana entera, también lo que ya ha pasado.
        let sinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
        guard let from = calendar.date(byAdding: .day, value: -sinceMonday, to: today),
              let to = calendar.date(byAdding: .day, value: Snapshot.calendarDays, to: today) else { throw GoogleError.badResponse }

        let list = try await http.pages(CalendarPage.self, host: Self.host, path: ["calendar", "v3", "users", "me", "calendarList"],
                                        query: [("maxResults", "250")], source: .calendar)
        // Google omite `selected` y `hidden` cuando son falsos. El principal va primero para quedarse con su copia.
        let visible = list.filter { $0.selected == true && $0.hidden != true && $0.deleted != true }
            .sorted { ($0.primary == true ? 0 : 1, $0.id) < ($1.primary == true ? 0 : 1, $1.id) }
        // Sin ningún calendario marcado no se lee nada: decir «libre» sería inventarlo.
        guard !visible.isEmpty else { return Reading(items: [], problem: SourceStatus.noCalendars, isPartial: false) }

        let format = ISO8601DateFormatter.string(from:timeZone:formatOptions:)
        let query = [("singleEvents", "true"), ("orderBy", "startTime"), ("maxResults", "250"),
                     ("timeMin", format(from, calendar.timeZone, .withInternetDateTime)),
                     ("timeMax", format(to, calendar.timeZone, .withInternetDateTime))]

        let results: [(entries: [(key: String, event: DayEvent)], broken: String?)] = try await concurrentMap(visible) { entry in
            do {
                let raw = try await http.pages(EventPage.self, host: Self.host, path: ["calendar", "v3", "calendars", entry.id, "events"],
                                               query: query, source: .calendar)
                return (raw.compactMap { Self.event($0, in: entry, calendar: calendar) }, nil)
            } catch {
                switch try PartFailure(error) {
                case .gone: return ([], nil)
                case .broken: return ([], entry.id)
                }
            }
        }

        var seen = Set<String>()
        var events = results.flatMap(\.entries).filter { seen.insert($0.key).inserted }.map(\.event)
        let broken = Set(results.compactMap(\.broken))
        if !broken.isEmpty {
            let fresh = Set(events.map(\.id))
            events += previous.filter { broken.contains($0.calendarID) && !fresh.contains($0.id) && $0.end > from }
        }
        events.sort { ($0.start, $0.id) < ($1.start, $1.id) }
        guard !broken.isEmpty else { return Reading(items: events) }
        // Sin el principal no se ha leído lo tuyo: eso no es «en parte».
        let primaryBroken = visible.contains { $0.primary == true && broken.contains($0.id) }
        let problem = primaryBroken ? "No he podido leer tu calendario principal."
            : broken.count == 1 ? "No he podido leer uno de tus calendarios." : "No he podido leer algunos de tus calendarios."
        return Reading(items: events, problem: problem, isPartial: !primaryBroken && broken.count < visible.count)
    }

    /// La clave identifica el mismo acto repetido en varios calendarios.
    private static func event(_ raw: RawEvent, in entry: CalendarEntry, calendar: Calendar) -> (key: String, event: DayEvent)? {
        guard raw.status != "cancelled", raw.eventType != "workingLocation",
              let id = raw.id, let start = raw.start?.moment(calendar), let end = raw.end?.moment(calendar) else { return nil }
        // `self` marca al dueño del calendario donde está la copia: solo en el principal eres tú.
        let mine = entry.primary == true ? raw.attendees?.first(where: { $0.isSelf == true }) : nil
        let response: DayEvent.Response = switch mine?.responseStatus {
        case "accepted": .accepted
        case "tentative": .tentative
        case "needsAction": .needsAction
        case "declined": .declined
        default: .none
        }
        let isCoursera = [entry.id, entry.summary, entry.summaryOverride, entry.description,
                          raw.source?.url, raw.description, raw.location].contains { $0.map(pointsToCoursera) == true }
        let title = raw.summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let event = DayEvent(id: "\(entry.id)/\(id)", source: isCoursera ? .coursera : .calendar,
                             title: title.isEmpty ? "Sin título" : title,
                             start: start.date, end: end.date, isAllDay: start.isAllDay,
                             isBusy: raw.transparency != "transparent", response: response,
                             location: [raw.location, raw.hangoutLink].first { $0?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false } ?? nil, url: .web(raw.htmlLink),
                             calendarID: entry.id, calendarName: entry.summaryOverride ?? entry.summary ?? "",
                             colorHex: entry.backgroundColor)
        return ("\(raw.iCalUID ?? id)|\(start.date.timeIntervalSince1970)", event)
    }

    /// El dominio o un subdominio suyo, no cualquier texto que lo contenga.
    static func pointsToCoursera(_ text: String) -> Bool {
        text.range(of: #"(?<![A-Za-z0-9-])coursera\.org(?![A-Za-z0-9-]|\.[A-Za-z0-9])"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

private struct CalendarPage: Page {
    var items: [CalendarEntry]?
    var nextPageToken: String?
    var elements: [CalendarEntry] { items ?? [] }
}

private struct CalendarEntry: Decodable, Sendable {
    var id: String
    var summary: String?
    var summaryOverride: String?
    var description: String?
    var backgroundColor: String?
    var selected: Bool?
    var hidden: Bool?
    var deleted: Bool?
    var primary: Bool?
}

private struct EventPage: Page {
    var items: [RawEvent]?
    var nextPageToken: String?
    var elements: [RawEvent] { items ?? [] }
}

private struct RawEvent: Decodable, Sendable {
    struct Attendee: Decodable, Sendable {
        var isSelf: Bool?
        var responseStatus: String?
        enum CodingKeys: String, CodingKey { case isSelf = "self", responseStatus }
    }
    struct Origin: Decodable, Sendable { var url: String? }
    struct Time: Decodable, Sendable {
        var date: String?
        var dateTime: String?

        /// `date` es un día suelto, sin zona: medianoche de quien mira. El fin ya viene exclusivo.
        func moment(_ calendar: Calendar) -> (date: Date, isAllDay: Bool)? {
            if let dateTime {
                let f = ISO8601DateFormatter()
                if let d = f.date(from: dateTime) { return (d, false) }
                f.formatOptions.insert(.withFractionalSeconds)
                return f.date(from: dateTime).map { ($0, false) }
            }
            let parts = (date ?? "").split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = calendar.timeZone
            return gregorian.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])).map { ($0, true) }
        }
    }
    var id: String?
    var iCalUID: String?
    var status: String?
    var eventType: String?
    var summary: String?
    var description: String?
    var location: String?
    /// La videollamada que Google pone aparte.
    var hangoutLink: String?
    var htmlLink: String?
    var transparency: String?
    var start: Time?
    var end: Time?
    var attendees: [Attendee]?
    var source: Origin?
}
