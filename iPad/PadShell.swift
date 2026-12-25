import NimbusCore
import Observation
import SwiftUI
import UIKit

/// Lo que en el Mac hacen `AppDelegate` y `MainWindow`: arrancar, decir cuándo se ve la app y abrir lo que pida el modelo.
@MainActor @Observable final class PadShell {
    /// Lo que aún se enseña en hoja: los cursos de los Ajustes de siempre y la guía.
    enum Sheet: Identifiable {
        case courses
        case guide(GuideSection)

        var id: String {
            switch self {
            case .courses: "courses"
            case .guide(let section): "guide-\(section)"
            }
        }
    }

    let model: AppModel
    let window: WindowModel
    var sheet: Sheet?
    /// Ajustes o la entrada en Google, encima de la app.
    var panel: PadPanel? { didSet { if (panel == nil) != (oldValue == nil) { see(isActive) } } }
    /// El modo reloj (`iPad/Clock`).
    let clock: ClockController
    @ObservationIgnored private var isActive = false

    init() {
        #if DEBUG
        let rehearsal = PadRehearsal.model()
        let model = rehearsal ?? AppModel(environment: .live())
        #else
        let model = AppModel(environment: .live())
        #endif
        self.model = model
        window = WindowModel(app: model)
        clock = ClockController(window: window)
        model.isWindowInFront = { [weak self] in self?.isActive == true }
        model.onGreetInWindow = { [weak window] in window?.greet($0) }
        model.onOpenSettings = { [weak self] in self?.settings($0) }
        model.onOpenGuide = { [weak self] section in
            if section == .start { self?.panel = .connect } else { self?.sheet = .guide(section) }
        }
        model.onShowRenewal = { [weak self] in self?.panel = .renewal }
        clock.isCovered = { [weak self] in
            self?.sheet != nil || self?.panel != nil || PadTransfer.shared.step != nil || UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController?.presentedViewController }.isEmpty == false
        }
        clock.onChange = { [weak self] in self.map { $0.see($0.isActive) } }
        #if DEBUG
        // Un ensayo es la app sin nada de fuera: ni lectura, ni avisos, ni widgets, ni traspaso.
        if rehearsal != nil {
            PadRehearsal.opens = { [weak window] in window?.go($0) }
            PadRehearsal.prepare(window)
            clock.start()
            showRequestedScreen()
            return
        }
        #endif
        model.start()
        clock.start()
        PadNotices.shared.isClockShowing = { [weak self] in self?.clock.isOn == true }
        PadNotices.shared.start(model) { [weak self] in self?.open($0) }
        PadWidgets.watch(model)
        // Lo que llega del Mac se ve encima de la app: una hoja abierta lo taparía, y el reloj no vuelve solo al acabar.
        PadTransfer.shared.onShown = { [weak self] in
            self?.sheet = nil
            self?.panel = nil
            self?.clock.leave()
        }
        // Sin Google todavía, encima sale «Conecta tu Google» (`PadCover`).
        PadTransfer.shared.onFinished = { [weak self] in self?.window.go(.today) }
        #if DEBUG
        // Para las capturas en el simulador, el ejemplo; con `--no-sample`, lo que haya en la carpeta, y con `--fake-google`, lo que lea.
        let arguments = ProcessInfo.processInfo.arguments
        let isReal = arguments.contains("--no-sample") || arguments.contains("--fake-google")
        if arguments.contains("--sample") || !isReal && ["--screen", "--clock", "--start-task"].contains(where: arguments.contains) { model.showSample() }
        showRequestedScreen()
        #endif
    }

    private func settings(_ tab: SettingsTab?) {
        switch tab {
        case .courses: sheet = .courses
        case .notices: panel = .notices
        case .accounts: panel = .thisPad
        case .weather: panel = .city
        case .ai: panel = .ai
        case .general, nil: panel = .home
        }
    }

    /// Desde la barra de abajo de los Ajustes.
    func leave(to screen: Screen?) {
        panel = nil
        if let screen { window.go(screen) } else { window.ask() }
    }

    func open(_ url: URL) {
        guard let link = WidgetLink(url) else { return }
        sheet = nil
        panel = nil
        // Aunque aún no se vea: enchufado y en apaisado taparía lo que se acaba de pedir.
        clock.leave()
        window.open(link)
    }

    func moved(to phase: ScenePhase) {
        switch phase {
        case .active:
            let wasActive = isActive
            isActive = true
            window.windowDidOpen()
            see(true)
            PadWidgets.collect(into: model)
            if !wasActive, model.isStarted { Task { await model.cameBack(woke: true) } }
        case .background:
            isActive = false
            window.windowDidClose()
            see(false)
            PadRefresh.leaving(model)
        // De paso (centro de control, selector de apps): sigue a la vista.
        default: break
        }
    }

    private func see(_ inSight: Bool) {
        model.isWindowInSight = inSight
        // El modo reloj y los Ajustes la tapan entera.
        window.setInSight(inSight && !clock.isOn && panel == nil)
    }

    #if DEBUG
    /// `--screen week`: para sacar capturas en el simulador sin tocar la pantalla.
    private func showRequestedScreen() {
        let arguments = ProcessInfo.processInfo.arguments
        if let name = PadFakes.value("--panel") {
            let panels: [String: PadPanel] = ["home": .home, "thisPad": .thisPad, "renewal": .renewal, "notices": .notices, "noticesDenied": .noticesDenied,
                                              "city": .city, "look": .look, "ai": .ai, "connect": .connect, "changeID": .changeID, "steps": .googleSteps,
                                              "transfer": .transfer]
            Task {
                while !model.isStarted && PadRehearsal.day == nil { try? await Task.sleep(for: .milliseconds(100)) }
                panel = panels[name]
            }
        }
        guard let i = arguments.firstIndex(of: "--screen"), arguments.indices.contains(i + 1),
              let screen = Screen(rawValue: arguments[i + 1]) else { return }
        // Con la cuenta ya mirada: antes, la ventana no tiene de dónde salir.
        Task {
            while !model.isStarted && PadRehearsal.day == nil { try? await Task.sleep(for: .milliseconds(100)) }
            try? await Task.sleep(for: .milliseconds(500))
            if screen == .assistant { window.askResting() } else { window.go(screen) }
            // Para comprobar que lo de debajo se para: `--sheet` abre una hoja y `--press-clock`, el reloj (en apaisado). A los 15 s se van.
            let opensSheet = arguments.contains("--sheet")
            guard opensSheet || arguments.contains("--press-clock") else { return }
            try? await Task.sleep(for: .seconds(8))
            if opensSheet { sheet = .courses } else { clock.enter() }
            try? await Task.sleep(for: .seconds(15))
            if opensSheet { sheet = nil } else { clock.leave() }
        }
    }
    #endif
}
