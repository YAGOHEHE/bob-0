import Foundation
import Testing
@testable import NimbusCore

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    c.locale = Locale(identifier: "es_ES")
    return c
}()
private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 1, year: Int = 2026) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}
/// Miércoles 14 de enero de 2026 a las 10:00.
private let now = at(14, 10)
private let read = SourceStatus(state: .ok, lastSuccess: now)

private func snapshot(events: [DayEvent] = [], assignments: [Assignment] = [], mails: [MailItem] = []) -> Snapshot {
    Snapshot(generatedAt: now, events: events, assignments: assignments, mails: mails, statuses: [.calendar: read, .classroom: read, .gmail: read])
}
private func event(_ id: String, _ start: Date, place: String? = "Aula 12", busy: Bool = true) -> DayEvent {
    DayEvent(id: id, title: "Física", start: start, end: start.addingTimeInterval(3600), isBusy: busy, location: place)
}
private func task(_ id: String, _ due: Date, state: Assignment.State = .pending) -> Assignment {
    Assignment(id: id, courseID: "c", courseName: "Física", title: "Problemas del tema 7", due: due, state: state)
}
private func make(_ s: Snapshot?, settings: AppSettings = AppSettings(), work: WorkBook = WorkBook(), expires: Date? = nil,
                  delivered: Set<String> = [], now moment: Date = now) -> [ScheduledNotice] {
    NoticeSchedule.make(snapshot: s, settings: settings, work: work, expires: expires, delivered: delivered, now: moment, calendar: calendar)
}

@Suite struct NoticeScheduleTests {
    @Test func saleDiezMinutosAntes() throws {
        let notice = try #require(make(snapshot(events: [event("a", at(14, 15, 30))])).first)
        #expect(notice.fireAt == at(14, 15, 20) && notice.title == "Sal en 10 minutos")
        #expect(notice.body == "Física empieza a las 15:30 en el aula 12.")
        #expect(notice.link == .today)
    }

    @Test func sinAvisoParaLoQueNoObligaASalir() {
        let events = [event("libre", at(14, 16), busy: false), event("ya", at(14, 10, 5)),
                      DayEvent(id: "no", title: "No voy", start: at(14, 17), end: at(14, 18), response: .declined),
                      DayEvent(id: "todo", title: "Festivo", start: at(15, 0), end: at(16, 0), isAllDay: true),
                      DayEvent(id: "cur", source: .coursera, title: "Semana 3", start: at(14, 18), end: at(14, 19))]
        #expect(make(snapshot(events: events)).isEmpty)
    }

    @Test func laEntregaALas8YTresHorasAntes() {
        let notices = make(snapshot(assignments: [task("t", at(15, 23, 59))]))
        #expect(notices.map(\.fireAt) == [at(15, 8), at(15, 20, 59)])
        #expect(notices.map(\.title) == ["Entrega a las 23:59", "Entrega a las 23:59"])
        #expect(notices[0].body == "Problemas del tema 7, de Física. Si ya está entregada, nada.")
    }

    @Test func entregadaOHechaAquiNada() {
        #expect(make(snapshot(assignments: [task("t", at(15, 18), state: .turnedIn), task("u", at(15, 18), state: .returned)])).isEmpty)
        var work = WorkBook()
        work.done["t"] = now
        #expect(make(snapshot(assignments: [task("t", at(15, 18))]), work: work).isEmpty)
        // «Ya está», en Alguien te espera.
        work = WorkBook()
        work.handled["assignment:t"] = now
        #expect(make(snapshot(assignments: [task("t", at(15, 18))]), work: work).isEmpty)
    }

    @Test func entregaDeMadrugadaYSilencio() {
        // Vence a las 0:30: tres horas antes son las 21:30, sin silencio; las 8:00 de ese día ya son tarde.
        #expect(make(snapshot(assignments: [task("t", at(16, 0, 30))])).map(\.fireAt) == [at(15, 21, 30)])
        // Vence a las 9:00: las 6:00 caen en silencio y se corren a las 7:30, a media hora del de las 8:00: basta uno.
        #expect(make(snapshot(assignments: [task("t", at(15, 9))])).map(\.fireAt) == [at(15, 7, 30)])
        // Vence a las 7:45: al salir del silencio ya no queda margen.
        #expect(make(snapshot(assignments: [task("t", at(15, 7, 45))])).isEmpty)
    }

    @Test func elSilencioCallaLaSalida() {
        #expect(make(snapshot(events: [event("a", at(14, 23)), event("b", at(15, 7, 30))])).isEmpty)
        var settings = AppSettings()
        settings.quietFrom = 0
        settings.quietTo = 0
        #expect(make(snapshot(events: [event("a", at(14, 23))]), settings: settings).map(\.fireAt) == [at(14, 22, 50)])
        settings.mutedUntil = at(14, 23)
        #expect(make(snapshot(events: [event("a", at(14, 23))]), settings: settings).isEmpty)
    }

    @Test func elCursoAlEmpezarElHuecoYUnoAlDia() {
        var settings = AppSettings()
        settings.courses = [Course(name: "Álgebra lineal", totalLessons: 30, doneLessons: 12)]
        let s = snapshot(events: [event("a", at(15, 8), place: nil)])
        let notices = make(s, settings: settings).filter { $0.kind == .course }
        // Hoy el primer hueco era a las 8:00 y ya ha pasado; mañana, al acabar la clase de las 8.
        #expect(notices.first?.fireAt == at(15, 9))
        #expect(notices.count == 7 && Set(notices.map { calendar.startOfDay(for: $0.fireAt) }).count == 7)
        #expect(notices.first?.title == "Te cabe la lección 13" && notices.first?.link == .course(settings.courses[0].id))
        // Para los demás días no se sabe si la 13 estará hecha.
        #expect(Set(notices.dropFirst().map(\.title)) == ["Te cabe una lección"])
        #expect(notices.last?.body == "Álgebra lineal, unos \(settings.courses[0].minutesPerLesson) min.")
        // El ya sonado no vuelve a ponerse, aunque el hueco se mueva.
        let again = make(s, settings: settings, delivered: ["course:2026-1-15"])
        #expect(!again.contains { $0.kind == .course && calendar.isDate($0.fireAt, inSameDayAs: at(15, 0)) })
    }

    @Test func elCursoNoSeProponeElDiaQueVenceAlgoNiSinClassroom() {
        var settings = AppSettings()
        settings.courses = [Course(name: "Química", totalLessons: 10)]
        let notices = make(snapshot(assignments: [task("t", at(15, 18))]), settings: settings)
        #expect(!notices.contains { $0.kind == .course && calendar.isDate($0.fireAt, inSameDayAs: at(15, 0)) })
        var blind = snapshot()
        blind.statuses[.classroom] = SourceStatus(state: .offline)
        #expect(make(blind, settings: settings).isEmpty)
    }

    @Test func caducidadDosDiasYUnDiaAntes() {
        let expires = at(17, 16, 4)
        let notices = make(nil, expires: expires)
        #expect(notices.map(\.fireAt) == [at(15, 19), at(16, 19)])
        #expect(notices.map(\.title) == ["Bob-0 caduca pasado mañana", "Bob-0 caduca mañana"])
        #expect(make(nil, expires: expires, now: at(16, 20)).isEmpty)
    }

    @Test func laCaducidadCorridaPorElSilencioDiceElDiaQueEs() {
        var settings = AppSettings()
        settings.quietFrom = 18 * 60
        settings.quietTo = 8 * 60
        let notices = make(nil, settings: settings, expires: at(17, 16, 4))
        #expect(notices.map(\.fireAt) == [at(16, 8), at(17, 8)])
        #expect(notices.map(\.title) == ["Bob-0 caduca mañana", "Bob-0 caduca hoy"])
        // Los dos al acabar el mismo silencio: uno.
        settings.mutedUntil = at(17, 9)
        #expect(make(nil, settings: settings, expires: at(17, 16, 4)).map(\.title) == ["Bob-0 caduca hoy"])
    }

    @Test func laCaducidadNoSeQuedaFueraPorMuchosQueHaya() {
        var settings = AppSettings()
        settings.quietFrom = 0
        settings.quietTo = 0
        let events = (0..<200).map { event("e\($0)", now.addingTimeInterval(Double(1200 + $0 * 600))) }
        let notices = make(snapshot(events: events), settings: settings, expires: at(17, 16, 4))
        #expect(notices.count == 60 && notices.filter { $0.kind == .expiry }.count == 2)
        #expect(notices.map(\.fireAt) == notices.map(\.fireAt).sorted())
    }

    @Test func loQueYaNoEsVerdadSeQuitaDeLaVista() {
        func outdated(_ shown: [ScheduledNotice], _ s: Snapshot?, settings: AppSettings = AppSettings(), work: WorkBook = WorkBook(), expires: Date? = nil,
                      now moment: Date) -> [ScheduledNotice.Kind] {
            let gone = Set(NoticeSchedule.outdated(shown.map { ($0.id, $0.title) }, snapshot: s, settings: settings, work: work, expires: expires, now: moment, calendar: calendar))
            return shown.filter { gone.contains($0.id) }.map(\.kind)
        }
        var settings = AppSettings()
        settings.courses = [Course(name: "Álgebra lineal", totalLessons: 30, doneLessons: 12)]
        let s = snapshot(events: [event("a", at(14, 15, 30)), event("m", at(14, 7), place: nil)], assignments: [task("t", at(15, 18))])
        let all = make(s, settings: settings, now: at(13, 20))
        let leave = all.filter { $0.kind == .leave && $0.body.contains("15:30") }, due = all.filter { $0.kind == .due }, course = all.filter { $0.kind == .course }.prefix(1)
        #expect(leave.count == 1 && due.count == 2 && course.first?.fireAt == at(14, 8))

        // A su hora siguen; empezada la clase, el de salir ya no.
        #expect(outdated(leave, s, now: at(14, 15, 25)).isEmpty)
        #expect(outdated(leave, s, now: at(14, 15, 30)) == [.leave])
        // Cambiada de hora o quitada.
        #expect(outdated(leave, snapshot(events: [event("a", at(14, 16))]), now: at(14, 15, 25)) == [.leave])
        // La entrega, hasta su hora o hasta marcarla.
        #expect(outdated(due, s, now: at(15, 17)).isEmpty)
        #expect(outdated(due, s, now: at(15, 18)) == [.due, .due])
        var work = WorkBook()
        work.done["t"] = now
        #expect(outdated(due, s, work: work, now: at(15, 17)) == [.due, .due])
        // El curso, si ya se ha hecho esa lección. El que no decía cuál, no.
        #expect(outdated(Array(course), s, settings: settings, now: at(14, 9)).isEmpty)
        var vague = course[course.startIndex]
        vague.title = "Te cabe una lección"
        settings.courses[0].setDone(13, at: now)
        #expect(outdated(Array(course), s, settings: settings, now: at(14, 9)) == [.course])
        #expect(outdated([vague], s, settings: settings, now: at(14, 9)).isEmpty)
        // La caducidad, si se ha renovado o ya es otro día.
        let expiry = make(nil, expires: at(17, 16, 4))
        #expect(outdated(expiry, nil, expires: at(17, 16, 4), now: at(15, 20)).isEmpty)
        #expect(outdated(expiry, nil, expires: at(17, 16, 4), now: at(16, 20)) == [.expiry])
        #expect(outdated(expiry, nil, expires: at(23, 10), now: at(15, 20)) == [.expiry, .expiry])
        // Sin cuenta, nada de lo leído.
        #expect(outdated(leave, nil, now: at(14, 15, 25)) == [.leave])
    }

    @Test func conElEjemploNoSePoneNada() {
        var s = snapshot(events: [event("a", at(14, 15))])
        s.isSample = true
        #expect(make(s).isEmpty)
    }

    @Test func comoMuchoSesentaYSonLosMasCercanos() {
        let events = (0..<200).map { event("e\($0)", now.addingTimeInterval(Double(1200 + $0 * 1800))) }
        var settings = AppSettings()
        settings.quietFrom = 0
        settings.quietTo = 0
        let notices = make(snapshot(events: events.reversed()), settings: settings)
        #expect(notices.count == 60)
        #expect(notices.first?.fireAt == now.addingTimeInterval(600))
        #expect(notices.last?.fireAt == now.addingTimeInterval(Double(600 + 59 * 1800)))
    }

    @Test func nadaMasAllaDeSieteDias() {
        #expect(make(snapshot(events: [event("a", at(22, 12))])).isEmpty)
        #expect(make(snapshot(events: [event("a", at(21, 9))])).count == 1)
    }

    @Test func losEntregadosNoSeRepiten() {
        let s = snapshot(events: [event("a", at(14, 15, 30))])
        #expect(make(s, delivered: Set(make(s).map(\.id))).isEmpty)
        // Cambiado de hora es otro aviso.
        #expect(make(snapshot(events: [event("a", at(14, 16))]), delivered: Set(make(s).map(\.id))).count == 1)
    }

    @Test func alPasarDeMedianoche() {
        let s = snapshot(events: [event("a", at(15, 0, 5), place: nil)])
        var settings = AppSettings()
        settings.quietFrom = 2 * 60
        settings.quietTo = 7 * 60
        #expect(make(s, settings: settings, now: at(14, 23)).map(\.fireAt) == [at(14, 23, 55)])
    }

    @Test func conElCambioDeHora() {
        // El 29 de marzo de 2026 a las 2:00 son las 3:00: diez minutos antes de las 3:05 son las 1:55.
        var settings = AppSettings()
        settings.quietFrom = 0
        settings.quietTo = 0
        let start = at(29, 3, 5, month: 3)
        let leave = make(snapshot(events: [event("a", start)]), settings: settings, now: at(28, 12, month: 3))
        #expect(leave.map(\.fireAt) == [start.addingTimeInterval(-600)])
        #expect(calendar.dateComponents([.hour, .minute], from: leave[0].fireAt) == DateComponents(hour: 1, minute: 55))
        // La entrega de ese día sigue avisando a las 8:00 del reloj.
        let due = make(snapshot(assignments: [task("t", at(29, 23, 0, month: 3))]), now: at(28, 12, month: 3))
        #expect(calendar.component(.hour, from: due[0].fireAt) == 8)
        // Y en octubre, con la hora repetida, el silencio acaba a las 7:30 del reloj.
        let autumn = make(snapshot(assignments: [task("t", at(25, 9, 30, month: 10))]), now: at(24, 12, month: 10))
        #expect(autumn.allSatisfy { calendar.component(.hour, from: $0.fireAt) >= 7 })
        #expect(!autumn.isEmpty)
    }

    @Test func sinNadaDelCorreo() {
        let mail = MailItem(id: "m", threadID: "t", fromName: "García", fromAddress: "garcia@example.com", subject: "Asunto reservado", snippet: "x", date: now)
        #expect(make(snapshot(mails: [mail])).isEmpty)
    }
}
