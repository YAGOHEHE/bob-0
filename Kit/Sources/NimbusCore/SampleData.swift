import Foundation

/// Un día inventado para ver la app sin conectar nada. La interfaz tiene que ponerle la etiqueta «Ejemplo».
public enum SampleData {
    public static func courses(now: Date, calendar: Calendar) -> [Course] {
        // A mes y medio: salen tres a la semana.
        let date = calendar.date(byAdding: .day, value: 47, to: calendar.startOfDay(for: now))
        return [
            Course(id: id(1), name: "Álgebra lineal", totalLessons: 32, doneLessons: 14, minutesPerLesson: 35, suggestedDate: date),
            Course(id: id(2), name: "Cálculo en varias variables", totalLessons: 24, doneLessons: 5, minutesPerLesson: 40),
            Course(id: id(3), name: "Probabilidad", totalLessons: 40, minutesPerLesson: 30),
        ]
    }

    /// Lo que la persona del ejemplo calcula para cada entrega.
    public static var work: WorkBook {
        var w = WorkBook()
        w.minutes = ["sample-hoja": 90, "sample-informe": 120, "sample-ensayo": 180]
        return w
    }

    /// Lo que dice el tiempo inventado, por el id del evento.
    public static let weatherNotes = ["sample-fisica-0": "Llueve al salir"]

    public static func snapshot(now: Date, calendar: Calendar) -> Snapshot {
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }
        func at(_ offset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            let d = day(offset)
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: d) ?? d
        }

        var events: [DayEvent] = []
        func add(_ key: String, _ offset: Int, _ from: (Int, Int), _ to: (Int, Int), response: DayEvent.Response = .accepted) {
            let (title, place, color): (String, String?, String) = switch key {
            case "calculo": ("Cálculo", "Aula 204", "#13794C")
            case "fisica": ("Física", "Aula 12", "#1C5FD6")
            case "historia": ("Historia", "Aula 7", "#4B525B")
            case "entreno": ("Entrenamiento", nil, "#FF7A3C")
            case "laboratorio": ("Laboratorio de Física", "Lab 3", "#1C5FD6")
            default: ("Grupo de estudio", "Biblioteca", "#A3266B")
            }
            events.append(DayEvent(id: "sample-\(key)-\(offset)", title: title, start: at(offset, from.0, from.1), end: at(offset, to.0, to.1),
                                   response: response, location: place, calendarID: "sample", calendarName: "Ejemplo", colorHex: color))
        }
        func calculo(_ o: Int) { add("calculo", o, (9, 0), (10, 30)) }
        func fisica(_ o: Int) { add("fisica", o, (15, 30), (17, 0)) }
        func historia(_ o: Int) { add("historia", o, (11, 0), (12, 30)) }
        func entreno(_ o: Int) { add("entreno", o, (18, 0), (19, 30)) }

        // Hoy y mañana son siempre el día que cuenta el ejemplo, caigan como caigan. El resto, un horario de clase:
        // así la semana entera tiene algo sea el día que sea.
        for offset in -6...6 {
            let weekday = calendar.component(.weekday, from: day(offset))
            let weekend = weekday == 1 || weekday == 7
            switch offset {
            case 0: calculo(0); fisica(0); entreno(0)
            case 1: historia(1); add("grupo", 1, (16, 0), (17, 30), response: .needsAction)
            case _ where weekend: break
            case 2: calculo(2); add("laboratorio", 2, (12, 0), (14, 0))
            case -1: historia(-1); entreno(-1)
            case -2: calculo(-2); fisica(-2)
            default:
                switch weekday {
                case 2, 4: calculo(offset); fisica(offset)
                case 3: historia(offset); entreno(offset)
                case 5: historia(offset)
                default: calculo(offset)
                }
            }
        }
        events.append(DayEvent(id: "sample-cumple", title: "Cumpleaños de Sam", start: day(3), end: day(4), isAllDay: true, isBusy: false,
                               calendarID: "sample", calendarName: "Ejemplo", colorHex: "#FF7A3C"))
        events.sort { ($0.start, $0.id) < ($1.start, $1.id) }

        func work(_ id: String, _ course: String, _ name: String, _ title: String, _ offset: Int) -> Assignment {
            Assignment(id: "sample-\(id)", courseID: "sample-\(course)", courseName: name, title: title, due: at(offset, 23, 59))
        }
        let assignments = [
            work("hoja", "calculo", "Cálculo", "Problemas del tema 7", 0),
            work("informe", "fisica", "Física", "Informe de laboratorio", 1),
            work("ensayo", "historia", "Historia", "Ensayo sobre la Ilustración", 4),
        ]

        // El nombre del día y no «mañana»: el correo puede ser de antes de medianoche.
        let weekdays = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"]
        func name(_ offset: Int) -> String { weekdays[calendar.component(.weekday, from: day(offset)) - 1] }
        func mail(_ key: String, _ from: String, _ subject: String, _ text: String, hoursAgo: Double, unread: Bool = true) -> MailItem {
            MailItem(id: "sample-\(key)", threadID: "sample-\(key)-thread", fromName: from, fromAddress: "\(key)@example.com",
                     subject: subject, snippet: text, date: now.addingTimeInterval(-hoursAgo * 3600), isUnread: unread)
        }
        let mails = [
            mail("mail", "García", "Tutoría", "¿Te viene bien el \(name(1)) a las 16:00 para la tutoría?", hoursAgo: 1.5),
            mail("secretaria", "Secretaría", "Confirma la matrícula", "Falta que confirmes la matrícula antes del \(name(2)).", hoursAgo: 20),
            mail("ruiz", "Ruiz", "Laboratorio", "El laboratorio del \(name(2)) será en el Lab 3.", hoursAgo: 4, unread: false),
        ]

        var statuses: [Source: SourceStatus] = [:]
        for source in Source.allCases { statuses[source] = SourceStatus(state: .ok, lastSuccess: now) }
        return Snapshot(generatedAt: now, isSample: true, events: events, assignments: assignments, mails: mails, statuses: statuses)
    }

    // Fijos, para que "Hecha" y deshacer encuentren el mismo curso entre arranques.
    private static func id(_ n: Int) -> UUID { UUID(uuidString: "00000000-0000-4000-8000-00000000000\(n)")! }
}
