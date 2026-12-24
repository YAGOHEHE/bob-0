import NimbusCore
import SwiftUI
import UniformTypeIdentifiers

// El arranque: el personaje llena la ventana, se presenta y pide una sola cosa cada vez.

extension WindowModel {
    var startState: StartState {
        StartState.make(connection: app.connection, isUnknown: app.connectionIsUnknown, error: app.connectionError, hasClientFile: app.hasClientFile,
                        agentName: app.settings.agentName)
    }

    /// `chooseFile` la resuelve la vista, que tiene el selector: después llama a `importClientFile`.
    func perform(_ action: StartAction) {
        switch action {
        case .connect: Task { await app.connect() }
        case .cancel: app.cancelConnect()
        case .openGuide: app.openGuide()
        case .retry: Task { await app.tick() }
        case .openPermissions: app.perform(.openURL(AppModel.permissionsURL))
        case .chooseFile: break
        }
    }

    /// Nil si el archivo vale; si no, por qué.
    func importClientFile(_ url: URL) -> String? {
        // Con sandbox, el archivo elegido solo se puede leer entre estas dos llamadas.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            try app.importClientFile(url)
            return nil
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? "No he podido leer ese archivo."
        }
    }

    /// Conectada, sin nada leído y sin leer: la lectura se ha quedado a medias. Se vuelve a pedir en vez de decir «Leyendo» sin leer.
    var isReadingStalled: Bool { app.connection == .connected && app.snapshot == nil && !app.isRefreshing }
    func resumeReading() async { if isReadingStalled { await app.refresh() } }

    func showSample() { app.showSample() }
    func openAccountSettings() { app.onOpenSettings(.accounts) }
}

extension EnvironmentValues {
    /// Solo para `--render`: el aviso de un archivo que no vale.
    @Entry var startFileError: String?
}

struct StartView: View {
    var model: WindowModel
    @State private var choosingFile = false
    @State private var fileError: String?
    @Environment(\.piecePhase) private var phase
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.startFileError) private var drawnFileError

    private var state: StartState {
        let error = fileError ?? drawnFileError
        guard error != nil else { return model.startState }
        return StartState.make(connection: model.app.connection, isUnknown: model.app.connectionIsUnknown, error: model.app.connectionError,
                               hasClientFile: model.app.hasClientFile, agentName: model.app.settings.agentName, fileError: error)
    }

    var body: some View {
        let state = state
        GeometryReader { proxy in
            content(state, size: proxy.size)
        }
        .personaFills()
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): fileError = model.importClientFile(url)
            case .failure: fileError = "No he podido abrir ese archivo."
            }
        }
        .onChange(of: state.isWaiting, initial: true) { _, waiting in if phase != .leaving { model.persona.think(waiting) } }
        .onChange(of: phase) { _, phase in model.persona.think(phase != .leaving && state.isWaiting) }
        // Al conectar pasa un instante hasta que empieza a leer: solo cuenta si sigue así.
        .task(id: model.isReadingStalled) {
            guard model.isReadingStalled, !isRendering else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await model.resumeReading()
        }
        .onChange(of: state.kind) { _, _ in
            guard !isRendering else { return }
            AccessibilityNotification.Announcement("\(spoken(state.title)) \(state.detail)").post()
        }
        // Con otra cosa a la vista, el error del archivo de antes ya no viene a cuento.
        .onChange(of: model.app.hasClientFile) { _, _ in fileError = nil }
    }

    /// «Bob-0» se dice «Bob cero».
    private func spoken(_ text: String) -> String { text.replacingOccurrences(of: "Bob-0", with: "Bob cero") }

    private var secondaryFill: Color {
        // El reflejo sobre el cuerpo: `--vidrio` del prototipo.
        theme.isLight ? Color(.sRGB, red: 60 / 255, green: 64 / 255, blue: 89 / 255) : Color(.sRGB, red: 52 / 255, green: 49 / 255, blue: 47 / 255)
    }

    private func content(_ state: StartState, size: CGSize) -> some View {
        let layout = StartLayout(width: size.width, height: size.height, gap: theme.gap)
        let width = size.width - 2 * layout.padding
        let small = StageSize(size.width) == .small

        let title = TextFit.fit(state.title, size: layout.title, min: layout.title * 0.74, lines: small ? 2 : 1, extraLines: 3, weight: 570, extraMin: 24,
                                width: width, tracking: -0.036, lineHeight: 0.98)
        let detailWidth = min(width, layout.detail * 30)
        let detail = TextFit.fit(state.detail, size: layout.detail, min: 14, lines: 3, extraLines: 6, weight: 470, width: detailWidth)
        let actions = [state.primary, state.secondary].compactMap { $0 }
        let rowPadding = StartLayout.buttonPadding(texts: actions.map { PillButtonStyle.width($0.title, height: layout.button, padding: 0) },
                                                   normal: PillButtonStyle.padding(for: layout.button), width: width)
        let stacked = rowPadding == nil

        let titleHeight = CGFloat(title.lines.count) * title.size * 0.98
        let detailHeight = CGFloat(detail.lines.count) * detail.size * 1.3
        let buttonsHeight = actions.isEmpty ? 0 : (stacked ? 2 * layout.button + 10 : layout.button) + (small ? 20 : 26)
        let textHeight = titleHeight + (small ? 14 : 18) + detailHeight + buttonsHeight + layout.quietGap + 32 + layout.bottom
        let eyes = layout.eyes(textTop: size.height - textHeight)

        return ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: eyes.size, height: eyes.size)
                .personaSlot(.eyes)
                .offset(x: layout.padding, y: eyes.top)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                FittedText(fit: title, weight: 570, tracking: -0.036, lineHeight: 0.98, isHeader: true)
                    .accessibilityLabel(spoken(state.title))
                    .piece(0)
                FittedText(fit: detail, weight: 470, lineHeight: 1.3)
                    .foregroundStyle(theme.eye.opacity(0.84))
                    .padding(.top, small ? 14 : 18)
                    .piece(1)
                if !actions.isEmpty {
                    let row = stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                    row {
                        if let primary = state.primary {
                            button(primary, height: layout.button, isPrimary: true, padding: rowPadding)
                                .keyboardShortcut(primary == .cancel ? .cancelAction : .defaultAction)
                        }
                        if let secondary = state.secondary {
                            button(secondary, height: layout.button, isPrimary: false, padding: rowPadding)
                        }
                    }
                    .padding(.top, small ? 20 : 26)
                    .piece(2)
                }
                HStack(spacing: 22) {
                    quiet("Ver con un ejemplo") { model.showSample() }
                    quiet("Ajustes") { model.openAccountSettings() }
                }
                .padding(.top, layout.quietGap)
                .piece(3)
            }
            .foregroundStyle(theme.eye)
            .padding(.horizontal, layout.padding)
            .padding(.bottom, layout.bottom)
            .frame(width: size.width, height: size.height, alignment: .bottomLeading)
        }
        .animation(isRendering || reduceMotion ? nil : .stage(0.3), value: state)
    }

    private func button(_ action: StartAction, height: CGFloat, isPrimary: Bool, padding: CGFloat?) -> some View {
        var t = theme
        t.button = isPrimary ? theme.eye : secondaryFill
        t.buttonInk = isPrimary ? theme.ink : theme.eye
        return Button(action.title) {
            if action == .chooseFile { fileError = nil; choosingFile = true } else { model.perform(action) }
        }
        .buttonStyle(.pill(height: height, padding: padding, fills: padding == nil))
        .environment(\.theme, t)
        .accessibilityHint(hint(action))
    }

    private func hint(_ action: StartAction) -> String {
        switch action {
        case .connect: "Abre el navegador para dar permiso"
        case .openGuide: "Abre la guía"
        case .chooseFile: "El archivo JSON de tu proyecto de Google"
        case .openPermissions: "Abre el navegador"
        case .cancel, .retry: ""
        }
    }

    private func quiet(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.app(15, 540))
                .foregroundStyle(theme.eye.opacity(0.84))
                .offset(y: AppFont.baselineShift(15, 540))
                .padding(.horizontal, 10)
                .frame(height: 32)
                .contentShape(Capsule(style: .circular))
                .contentShape(.focusEffect, Capsule(style: .circular))
                .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .padding(.leading, -10)
    }
}
