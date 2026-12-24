import Foundation
@testable import NimbusCore

let noWeather = Track<WeatherPiece>([], until: .distantFuture)

/// Lo leído se da por recién leído, como en `input`.
func deck(_ s: Snapshot?, _ now: Date, settings: AppSettings = AppSettings(), work: WorkBook = WorkBook(), notes: [String: String] = [:],
          weather: Track<WeatherPiece> = noWeather, connected: Bool = true, applied: [UUID] = [], fresh: Bool = true, calendar: Calendar = madrid) -> WidgetDeck {
    var s = s
    if fresh { for source in s?.statuses.keys.map({ $0 }) ?? [] { s?.statuses[source]?.lastSuccess = now } }
    return WidgetDeckMaker.make(snapshot: s, settings: settings, work: work, weatherNotes: notes, weather: weather, isConnected: connected,
                                applied: applied, now: now, calendar: calendar)
}
func sampleDeck(_ now: Date = h("13:05")) -> WidgetDeck {
    var settings = AppSettings()
    settings.courses = SampleData.courses(now: now, calendar: madrid)
    return deck(SampleData.snapshot(now: now, calendar: madrid), now, settings: settings, work: SampleData.work, notes: SampleData.weatherNotes, connected: false)
}
func event(_ piece: HourPiece?) -> HourEvent? { if case .event(let e) = piece { e } else { nil } }
func say(_ piece: HourPiece?) -> SayPiece? { if case .say(let s) = piece { s } else { nil } }
func say(_ piece: FreePiece?) -> SayPiece? { if case .say(let s) = piece { s } else { nil } }
func say(_ piece: DayPiece?) -> SayPiece? { if case .say(let s) = piece { s } else { nil } }
func say(_ piece: WaitingPiece?) -> SayPiece? { if case .say(let s) = piece { s } else { nil } }
func say(_ piece: DuePiece?) -> SayPiece? { if case .say(let s) = piece { s } else { nil } }
func say(_ piece: WeekPiece?) -> SayPiece? { if case .say(let s) = piece { s } else { nil } }
func person(_ piece: WaitingPiece?) -> WaitingPerson? { if case .person(let p) = piece { p } else { nil } }
func task(_ piece: DuePiece?) -> DueTask? { if case .task(let t) = piece { t } else { nil } }
func caps(_ piece: DayPiece?) -> [DayCap]? { if case .caps(let c) = piece { c } else { nil } }
func columns(_ piece: WeekPiece?) -> [WeekColumn]? { if case .days(_, let c) = piece { c } else { nil } }
func title(_ piece: WeekPiece?) -> String? { if case .days(let t, _) = piece { t } else { nil } }
