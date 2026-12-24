import Foundation
import NimbusCore

/// Los datos del catálogo, para la galería de widgets cuando no hay nada leído.
enum WidgetSample {
    static func deck(now: Date, calendar: Calendar) -> WidgetDeck {
        let today = calendar.startOfDay(for: now), end = now.addingTimeInterval(86_400)
        func at(_ hour: Int, _ minute: Int = 0) -> Date { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: today) ?? now }
        func track<V: WidgetValue>(_ value: V) -> Track<V> { Track([Beat(from: .distantPast, value: value)], until: end) }
        // Siempre «en 2 h 25 min», se mire a la hora que se mire.
        let physics = now.addingTimeInterval(145 * 60)
        let hour = HourEvent(clock: "15:30", title: "Física", place: "Aula 12", tone: .yellow, at: physics)
        let caps = [DayCap(clock: "9:00", title: "Álgebra", tone: .orange, start: now.addingTimeInterval(-7200), end: now.addingTimeInterval(-3600)),
                    DayCap(clock: "15:30", title: "Física", tone: .yellow, start: physics, end: physics.addingTimeInterval(3600)),
                    DayCap(clock: "18:00", title: "Entreno", tone: .cream, start: physics.addingTimeInterval(9000), end: physics.addingTimeInterval(12600))]
        let person = WaitingPerson(title: "¿Tutoría el jueves a las 16:00?", detail: "García espera tu respuesta.", button: "Responder", link: .today, short: "Responder a García")
        let letters = ["L", "M", "X", "J", "V", "S", "D"], names = ["lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"]
        let loads = [0.07, 0.31, 0.34, 1.0, 0.48, 0, 0], tones: [Tone] = [.veil, .veil, .orange, .yellow, .mint, .veil, .veil]
        let columns = letters.indices.map { NimbusCore.WeekColumn(letter: letters[$0], load: loads[$0], tone: tones[$0], isPast: $0 < 2, spoken: names[$0]) }
        let sky = SkyPiece(degrees: 19, line: "Llueve al salir de Física", place: "Madrid", top: [0.24, 0.32, 0.5], bottom: [0.5, 0.58, 0.72])
        let exam = calendar.date(byAdding: .day, value: 12, to: at(9)) ?? end
        return WidgetDeck(isSample: false, isConnected: true, readAt: now, next: track(.event(hour)), free: track(.free(until: now.addingTimeInterval(120 * 60), before: "Física")),
                          day: track(.caps(caps)), waiting: track(.person(person)), due: track(.task(DueTask(title: "Problemas del tema 7", tone: .orange, due: at(23, 59)))),
                          mood: track(SayPiece(title: "Te esperan", detail: "2 cosas")), weather: track(.sky(sky)),
                          questions: track([QuestionPiece(key: .now, text: "¿Qué me queda hoy?"), QuestionPiece(key: .clash, text: "¿Me da tiempo?")]),
                          week: track(.days(title: "El jueves viene cargado", columns)),
                          courses: [CoursePiece(id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, name: "Álgebra lineal", done: 14, total: 32, tone: .paper)],
                          dates: [DatePiece(key: "examen", title: "Examen de Historia", date: exam, isExam: true, tone: .mint)])
    }
}
