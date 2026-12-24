import AppKit
import NimbusCore
import NimbusGoogle
import SwiftUI
import Testing

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    return c
}()
private let now = calendar.date(from: DateComponents(year: 2027, month: 1, day: 12, hour: 13))!
private let due = now.addingTimeInterval(5 * 86400)

@MainActor private func app(sample: Bool = false, settings: AppSettings = AppSettings(), courses: [String] = ["Botánica"]) -> AppModel {
    // El primero es el más cercano.
    let events = courses.enumerated().map { i, name in
        let start = due.addingTimeInterval(Double(i) * 3600)
        return DayEvent(id: name, source: .coursera, title: "Assignment due -- \(name)", start: start, end: start.addingTimeInterval(3600))
    }
    var env = AppEnvironment.inert
    env.now = { now }
    env.calendar = { calendar }
    return AppModel(testing: Snapshot(generatedAt: now, isSample: sample, events: events), plan: nil, settings: settings, connection: .connected,
                    connectionError: nil, hasClientFile: true, isRefreshing: false, environment: env)
}

private func fields(in view: NSView) -> [NSTextField] {
    (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap(fields)
}

@MainActor @Suite struct CourseProposalAppTests {
    @Test func addingNotesTheCourseAndOpensItsLessons() {
        let app = app()
        var opened: [SettingsTab?] = []
        app.onOpenSettings = { opened.append($0) }
        let window = WindowModel(app: app)
        #expect(window.courseProposal == CourseProposal(name: "Botánica"))
        window.addProposedCourse(CourseProposal(name: "Botánica"))
        let course = app.settings.courses.first
        #expect(app.settings.courses.count == 1 && course?.name == "Botánica" && course?.totalLessons == 0 && course?.suggestedDate == nil)
        #expect(app.courseToFill == course?.id && opened == [.courses])
        #expect(window.courseProposal == nil && window.courses.map(\.name) == ["Botánica"] && window.courses.first?.isFinished == false)
        #expect(app.settings.isProposable(app.settings.courses[0]) == false)
        // Con otro nombre en Ajustes sigue siendo el mismo.
        app.settings.courses[0].name = "Plantas"
        #expect(WindowModel(app: app).courseProposal == nil)
    }

    @Test func elCursoSinLeccionesLlevaASuCampo() {
        let app = app()
        var opened: [SettingsTab?] = []
        app.onOpenSettings = { opened.append($0) }
        let id = UUID()
        WindowModel(app: app).fillLessons(id)
        #expect(app.courseToFill == id && opened == [.courses])
    }

    @Test func noIsRememberedAndCanBeUndone() {
        let app = app()
        let window = WindowModel(app: app)
        window.declineProposedCourse(CourseProposal(name: "Botánica"))
        #expect(app.settings.settledCourses == ["Botánica"] && app.settings.courses.isEmpty && window.courseProposal == nil)
        window.toast?.undo?()
        #expect(app.settings.settledCourses.isEmpty && window.courseProposal?.name == "Botánica")
    }

    @Test func theSampleNeitherProposesNorWrites() {
        let app = app(sample: true)
        let window = WindowModel(app: app)
        #expect(window.courseProposal == nil)
        window.addProposedCourse(CourseProposal(name: "Botánica"))
        window.declineProposedCourse(CourseProposal(name: "Botánica"))
        #expect(app.settings == AppSettings() && app.courseToFill == nil)
    }

    @Test func aDoubleClickAnswersOnlyOneProposal() throws {
        for adds in [false, true] {
            let app = app(courses: ["Botánica", "Óptica"])
            let window = WindowModel(app: app)
            let answer = adds ? window.addProposedCourse : window.declineProposedCourse
            let first = try #require(window.courseProposal)
            answer(first)
            let second = try #require(window.courseProposal)
            #expect(second.name == "Óptica")
            // La tarjeta de antes ya no vale, y la nueva no admite el segundo clic.
            window.lastProposalAnswer = .distantPast
            answer(first)
            window.lastProposalAnswer = Date()
            answer(second)
            #expect(app.settings.settledCourses == ["Botánica"] && app.settings.courses.count == (adds ? 1 : 0))
        }
    }

    @Test func settingsOpenReadyToTypeTheLessons() async {
        let course = Course(name: "Botánica", totalLessons: 0)
        var settings = AppSettings()
        settings.courses = [Course(name: "Óptica", totalLessons: 8), course]
        let app = app(settings: settings)
        app.courseToFill = course.id
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: SettingsView.size.width, height: SettingsView.size.height),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentViewController = NSHostingController(rootView: SettingsView(model: app, tab: .courses, calendar: calendar))
        // Sin ordenarla no hay a quién dar el teclado. Transparente y fuera de la pantalla: no se ve.
        window.alphaValue = 0
        window.orderBack(nil)
        for _ in 0..<60 where (window.firstResponder as? NSTextView) == nil { try? await Task.sleep(for: .milliseconds(50)) }
        let editor = window.firstResponder as? NSTextView
        let field = editor?.delegate as? NSTextField
        #expect(app.courseToFill == nil)
        #expect(field != nil && field?.stringValue == "0")
        // Lo que se escriba sustituye al cero.
        #expect(editor?.selectedRange() == NSRange(location: 0, length: 1))
        editor?.insertText("24", replacementRange: editor?.selectedRange() ?? NSRange())
        window.makeFirstResponder(nil)
        for _ in 0..<20 where app.settings.courses[1].totalLessons != 24 { try? await Task.sleep(for: .milliseconds(50)) }
        #expect(app.settings.courses[1].totalLessons == 24 && app.settings.courses[0].totalLessons == 8)
    }
}
