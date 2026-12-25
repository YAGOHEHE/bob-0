import NimbusCore
import SwiftUI

@main struct BobApp: App {
    @State private var shell = PadShell()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            PadRoot(shell: shell)
                .onOpenURL { if !PadTransfer.shared.open($0) { shell.open($0) } }
                .modifier(TransferCover(model: shell.model, window: shell.window))
                .onChange(of: phase, initial: true) { _, phase in shell.moved(to: phase) }
        }
        // iPadOS decide cuándo, si es que lo hace: solo sirve para corregir avisos y widgets.
        .backgroundTask(.appRefresh(PadRefresh.identifier)) { await PadRefresh.run(shell.model) }
    }
}

/// El escenario de la app a toda la pantalla, y lo que se abre encima.
private struct PadRoot: View {
    @Bindable var shell: PadShell
    /// La tapa lo del traspaso: lo dice `TransferCover`.
    @Environment(\.isCovered) private var isCovered

    var body: some View {
        ZStack {
            StageView(model: shell.window)
                // La barra abajo, la talla vertical y los gestos (`Stage+Pad.swift`). La barra de estado del sistema se ve: solo la quita el reloj.
                .environment(\.isPad, true)
                .environment(\.padExpiry, PadSettingsHooks.expiry)
                // Con algo encima, lo de debajo no se mueve. El reloj va por fuera: él sí.
                .environment(\.isCovered, isCovered || shell.sheet != nil || shell.clock.isOn || shell.panel != nil || isStarting)
                .modifier(ClockCover(clock: shell.clock))
                // Ni VoiceOver ni las teclas llegan a lo tapado: ahí puede haber una respuesta a medias, y Comando e Intro la envía.
                .accessibilityHidden(shell.panel != nil || isStarting)
                .disabled(shell.panel != nil || isStarting)
            PadCover(shell: shell, isStarting: isStarting)
        }
        .sheet(item: $shell.sheet) { sheet in
            NavigationStack {
                Group {
                    switch sheet {
                    case .courses: SettingsView(model: shell.model, tab: .courses).navigationTitle("Cursos")
                    // Solo ese paso: el resto de la guía es del Mac.
                    case .guide(let section): GuideView(section: section, blocks: GuideView.Block.only(section)).navigationTitle("Guía")
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Hecho") { shell.sheet = nil } } }
            }
            // Más alta que la de serie: la lista y el curso elegido caben a la vez.
            .presentationSizing(.page)
        }
        .preferredColorScheme(scheme)
    }

    /// Sin cuenta y sin ejemplo: en el iPad manda la primera vez de aquí, no la del Mac.
    private var isStarting: Bool {
        shell.window.screen == .start && !shell.model.connectionIsUnknown && shell.model.connection != .connected
    }

    /// El ajuste «Aspecto»: en automático manda el iPad.
    private var scheme: ColorScheme? {
        switch shell.model.settings.look {
        case .automatic: nil
        case .color: .dark
        case .light: .light
        }
    }
}

extension GuideView.Block {
    /// El apartado de una sección, sin los demás.
    static func only(_ section: GuideSection, in all: [Self] = parse(GuideView.bundled)) -> [Self] {
        guard let first = target(section, in: all) else { return all }
        let start = all.drop { $0.id != first }
        return Array(start.prefix(1) + start.dropFirst().prefix { $0.kind != .heading })
    }
}

/// Lo que va encima del escenario: la primera vez y, por delante, los Ajustes.
private struct PadCover: View {
    var shell: PadShell
    var isStarting: Bool
    /// Lo pone el traspaso al acabar.
    @AppStorage("padCameFromMac") private var cameFromMac = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            if isStarting {
                Group {
                    if cameFromMac {
                        // Con lo del Mac ya aquí solo falta Google: dibujo 22, sin volver a pedir que se traiga.
                        PadConnectView(model: shell.model, isBase: true, done: {}, later: { shell.model.showSample() },
                                       steps: { shell.panel = .googleSteps }, transfer: { shell.panel = .transfer }, changeID: { shell.panel = .changeID },
                                       thisPad: { shell.panel = .thisPad })
                    } else {
                        TransferWelcome(withoutMac: { shell.panel = .connect }, sample: { shell.model.showSample() })
                    }
                }
                .accessibilityHidden(shell.panel != nil)
                .disabled(shell.panel != nil)
            }
            if let panel = shell.panel {
                PadSettingsView(model: shell.model, start: panel, close: { shell.panel = nil }, go: { shell.leave(to: $0) }, ask: { shell.leave(to: nil) })
                    .id(panel)
            }
        }
        .environment(\.theme, scheme == .dark ? Theme.color : Theme.light)
    }
}
