import Foundation

extension BoardMaker {
    /// «Examen, el lunes a las 9:00.», para el saludo.
    public static func eventSentence(_ e: DayEvent, title: String, now: Date, calendar: Calendar) -> String {
        if e.start <= now { return "\(title), ahora." }
        let hour = "a \(SpanishText.theClock(e.start, calendar))"
        return calendar.isDate(e.start, inSameDayAs: now) ? "\(title), \(hour)." : "\(title), \(SpanishText.longDay(e.start, now: now, calendar)) \(hour)."
    }

    /// «El tema 7 se entrega hoy.», para el saludo.
    public static func dueSentence(_ a: Assignment, now: Date, calendar: Calendar) -> String {
        let short = BoardText.shortWork(a.title), title = BoardText.named(a.title)
        // Un nombre recortado a medias no se entiende: solo «Tema 7», «Informe» o «Ensayo», que se dicen con artículo.
        let known = short.hasPrefix("Tema ") || ["Informe", "Ensayo"].contains(short)
        let subject = SpanishText.capitalized(BoardText.spoken(known ? short : title))
        let many = ["Los ", "Las "].contains { subject.hasPrefix($0) }
        guard let due = a.due else { return "\(subject) no \(many ? "tienen" : "tiene") fecha." }
        let day = SpanishText.longDay(due, now: now, calendar)
        return due >= now ? "\(subject) se \(many ? "entregan" : "entrega") \(day)." : "\(subject) \(many ? "vencieron" : "venció") \(day)."
    }
}
