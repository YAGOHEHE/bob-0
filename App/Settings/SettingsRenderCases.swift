import NimbusCore
import SwiftUI

/// Estados de los ajustes para `--render`. Todo inventado.
enum SettingsRenderCases {
    @MainActor static func all() -> [(name: String, view: AnyView)] {
        typealias F = RenderFixtures
        var cases: [(String, AnyView)] = []
        func add(_ name: String, _ model: AppModel, _ tab: SettingsTab, course: Course.ID? = nil, both: Bool = false) {
            let view = SettingsView(model: model, tab: tab, calendar: F.calendar, selectedCourse: course)
            cases.append(("ajustes-\(name)", AnyView(view.renderAppearance(dark: false))))
            if both { cases.append(("ajustes-\(name)-oscuro", AnyView(view.renderAppearance(dark: true)))) }
        }

        var named = AppSettings()
        named.userName = "Alex"
        add("general", F.model(settings: named), .general, both: true)
        var hidden = named
        hidden.mascot = false
        add("general-sin-mascota", F.model(settings: hidden), .general, both: true)
        var muted = AppSettings()
        // Lejos en el futuro: la vista compara con el reloj de verdad.
        muted.mutedUntil = F.calendar.date(from: DateComponents(year: 2090, month: 3, day: 4, hour: 18))
        add("avisos", F.model(), .notices, both: true)
        var own = AppSettings()
        own.noticeOutlet = .own
        add("avisos-sin-atoll", F.model(settings: own), .notices)
        add("avisos-atoll-cerrado", F.model(atoll: .closed), .notices, both: true)
        add("avisos-atoll-bloqueado", F.model(atoll: .blocked), .notices)
        var hello = AppSettings()
        hello.notchNotices = false
        add("avisos-solo-saludo", F.model(settings: hello), .notices)
        add("avisos-en-silencio", F.model(settings: muted), .notices)
        add("cuentas-sin-archivo", F.model(connection: .notConnected, hasClientFile: false), .accounts)
        add("cuentas-error", F.model(connection: .notConnected, error: "No se ha completado el permiso en el navegador."), .accounts)
        add("cuentas-conectando", F.model(connection: .connecting), .accounts)
        add("cuentas-conectada", F.model(snapshot: F.snapshot(), account: "alex@example.com"), .accounts, both: true)
        add("cuentas-fuente-caida", F.model(snapshot: F.snapshot([.classroom: .init(state: .failed("Google no responde."), lastSuccess: F.at(9, 10)), .gmail: .init(state: .missingPermission)])), .accounts)
        add("cuentas-caducada", F.model(snapshot: F.snapshot(), connection: .needsReconnect), .accounts)
        add("cuentas-ejemplo", F.model(snapshot: F.snapshot(sample: true), connection: .notConnected), .accounts)
        add("cursos-vacio", F.model(), .courses)
        add("cursos-ejemplo", F.model(snapshot: F.snapshot(sample: true), courses: F.courses, connection: .notConnected), .courses, course: F.courses[0].id)
        add("cursos", F.model(courses: F.edgeCourses), .courses, course: F.courses[0].id, both: true)
        add("cursos-largo", F.model(courses: F.longCourses + F.courses), .courses, course: F.longCourses[0].id)
        add("cursos-plan", F.model(courses: [PlanRenderCases.course(PlanRenderCases.going), PlanRenderCases.covered]), .courses, course: PlanRenderCases.planID, both: true)
        add("cursos-dentro-de", F.model(courses: [PlanRenderCases.course(PlanRenderCases.going), PlanRenderCases.covered]), .courses, course: PlanRenderCases.covered.id)
        add("ia", F.model(), .ai, both: true)
        return cases
    }
}
