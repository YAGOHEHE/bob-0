import NimbusAI
import SwiftUI

/// Estado de la pestaña «IA». La clave escrita vive aquí solo hasta que se guarda.
@MainActor @Observable final class AISettingsModel {
    enum Status: Equatable { case idle, checking, good(String), bad(String) }

    var config: AIConfig {
        didSet {
            guard config != oldValue else { return }
            store.config = config
            if config.provider != oldValue.provider { reload() }
            else if config.minimaxServer != oldValue.minimaxServer { serverChanged() }
        }
    }
    var draft: String
    private(set) var savedKey: String?
    /// La clave guardada es de una suscripción de MiniMax.
    private(set) var usesPlan = false
    /// La comprobación que se lanza sola al cambiar de web.
    @ObservationIgnored private(set) var recheck: Task<Void, Never>?
    private(set) var status: Status
    /// El llavero aún no ha contestado: no se sabe si hay clave.
    private(set) var isReadingKey = false
    /// La web que no ha reconocido la clave que se acaba de pegar.
    private(set) var rejectedServer: MiniMaxServer?
    @ObservationIgnored private var keyTurn = 0
    @ObservationIgnored private var rechecksOnServerChange = true
    /// Lo que se espera al llavero antes de seguir sin él. Contesta en milisegundos salvo que pida permiso o esté atascado.
    static let keyWait = 0.05

    /// La última operación con la clave de cada IA: lo que llegue de una anterior se ignora.
    @ObservationIgnored private var latest: [AIProvider: Int] = [:]
    @ObservationIgnored private let store: AIStore
    @ObservationIgnored private let keys: any AIKeyStoring
    @ObservationIgnored private let verify: @Sendable (AIProvider, APIKey?) async throws -> Void
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let fixedSpent: Double?

    /// `draft`, `status` y `spent` solo se pasan para dibujar estados concretos.
    init(store: AIStore, keys: any AIKeyStoring, calendar: Calendar = .current, draft: String = "", status: Status = .idle, spent: Double? = nil,
         verify: (@Sendable (AIProvider, APIKey?) async throws -> Void)? = nil) {
        self.store = store; self.keys = keys; self.calendar = calendar; self.draft = draft; self.status = status; fixedSpent = spent
        self.verify = verify ?? { try await AIClient(provider: $0, keys: keys, server: store.config.minimaxServer).check($1, model: store.config.model(for: $0).id) }
        config = store.config
        readKey()
    }

    /// La clave se ha guardado por otro lado.
    func reread() { reload() }

    var spentUSD: Double { fixedSpent ?? store.spentUSD(now: Date(), calendar: calendar) }

    private func reload() {
        draft = ""; status = .idle
        readKey()
    }

    /// Se lee fuera del hilo principal: si el llavero se atasca, la ventana no se congela. Casi siempre contesta
    /// enseguida y entonces se sabe ya, sin dibujar antes una pantalla de «no hay clave».
    private func readKey() {
        keyTurn += 1
        let turn = keyTurn, keys = keys, provider = config.provider
        let read = KeyRead()
        DispatchQueue.global(qos: .userInteractive).async {
            read.finish(Result { try keys.key(for: provider) })
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.keyTurn == turn, self.isReadingKey, let result = read.result else { return }
                    self.take(result)
                }
            }
        }
        if let result = read.wait(Self.keyWait) { return take(result) }
        savedKey = nil
        usesPlan = false
        isReadingKey = true
    }

    private func take(_ result: Result<APIKey?, any Error>) {
        switch result {
        case .success(let key): show(key)
        case .failure(let error): show(nil); status = .bad(Self.text(error))
        }
    }

    private func show(_ key: APIKey?) {
        keyTurn += 1
        isReadingKey = false
        savedKey = key?.masked
        usesPlan = config.provider == .minimax && key?.isPlanKey == true
    }

    /// Lo comprobado en la otra web ya no dice nada. Lo escrito se queda, para guardarlo sin volver a pegarlo.
    private func serverChanged() {
        _ = begin(.minimax)
        status = .idle
        rejectedServer = nil
        recheck?.cancel()
        recheck = savedKey == nil || !rechecksOnServerChange ? nil : Task { await check() }
    }

    /// Elegir la web desde el asistente. Aquí no se comprueba sola: la clave guardada solo va a una web cuando la persona
    /// pide preguntar o comprobar.
    func useServer(_ server: MiniMaxServer) {
        rechecksOnServerChange = false
        config.minimaxServer = server
        rechecksOnServerChange = true
    }

    /// Lo que se estuviera comprobando ya no guarda ni dice nada.
    func stopChecking() {
        _ = begin(config.provider)
        status = .idle
        rejectedServer = nil
    }

    private func begin(_ provider: AIProvider) -> Int {
        latest[provider, default: 0] += 1
        return latest[provider]!
    }

    /// Comprueba antes de guardar: una clave rechazada no sustituye a la que hubiera.
    func save() async {
        // Intro llega aquí aunque el botón esté apagado.
        guard !draft.isEmpty, status != .checking else { return }
        let provider = config.provider, server = config.minimaxServer, typed = draft, operation = begin(provider)
        var current: Bool { latest[provider] == operation }
        rejectedServer = nil
        do {
            let key = try APIKey(typed)
            status = .checking
            var doubt: AIError?
            do { try await verify(provider, key) }
            catch let e as AIError where [.invalidKey, .keyNotRecognized(server), .forbidden].contains(e) { throw e.naming(provider, server) }
            catch { doubt = error as? AIError ?? .serviceDown }
            guard current else { return }
            try keys.save(key, for: provider)
            guard provider == config.provider else { return }
            show(key)
            if draft == typed { draft = "" }
            status = doubt.map {
                // Sin saldo o sin cuota, la clave sí se ha comprobado: lo que falta es otra cosa.
                .bad([.noCredit, .planQuota, .noBalance, .modelNotInPlan].contains($0) ? "Guardada. \(Self.text($0))" : "Guardada, pero no he podido comprobarla. \(Self.text($0))")
            } ?? .good("Guardada. Funciona.")
        } catch {
            guard current, provider == config.provider else { return }
            let message = switch error as? AIError {
            case .invalidKey: "Esa clave no es válida. No se ha guardado."
            case .keyNotRecognized: "\(Self.text(error)) No se ha guardado."
            default: Self.text(error)
            }
            if case .keyNotRecognized(let server) = error as? AIError { rejectedServer = server }
            status = .bad(message)
        }
    }

    func check() async {
        guard status != .checking else { return }
        let provider = config.provider, server = config.minimaxServer, operation = begin(provider)
        status = .checking
        let result: Status
        do { try await verify(provider, nil); result = .good("Funciona.") }
        catch { result = .bad(Self.text((error as? AIError)?.naming(provider, server) ?? error)) }
        if latest[provider] == operation, provider == config.provider { status = result }
    }

    /// Solo para `--render`.
    func previewRejected(_ server: MiniMaxServer) { rejectedServer = server }

    func remove() {
        _ = begin(config.provider)
        do { try keys.delete(for: config.provider); show(nil); status = .idle }
        catch { status = .bad(Self.text(error)) }
    }

    private static func text(_ error: Error) -> String { (error as? AIError)?.errorDescription ?? "No he podido hacerlo." }
}

/// El resultado de una lectura del llavero, de un hilo a otro.
private final class KeyRead: @unchecked Sendable {
    private let lock = NSLock()
    private let done = DispatchSemaphore(value: 0)
    private var value: Result<APIKey?, any Error>?
    var result: Result<APIKey?, any Error>? { lock.withLock { value } }
    func finish(_ result: Result<APIKey?, any Error>) {
        lock.withLock { value = result }
        done.signal()
    }
    func wait(_ seconds: Double) -> Result<APIKey?, any Error>? {
        done.wait(timeout: .now() + seconds) == .success ? result : nil
    }
}

/// Pestaña «IA» de Ajustes.
struct AISettingsView: View {
    @Bindable var model: AISettingsModel
    @State private var confirmsDelete = false

    static let size = CGSize(width: 520, height: 500)
    /// Nil dentro de Ajustes, que ya tiene su tamaño. Un valor, para dibujar la pestaña suelta o entera.
    var height: CGFloat? = nil

    private var provider: AIProvider { model.config.provider }
    private var spec: AIProvider.Spec { model.config.spec(for: provider) }

    var body: some View {
        Form {
            Section {
                Picker("IA", selection: $model.config.provider) {
                    ForEach(AIProvider.allCases, id: \.self) { Text($0.spec.name).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Modelo", selection: Binding(get: { model.config.model(for: provider).id },
                                                    set: { model.config.setModel($0, for: provider) })) {
                    ForEach(provider.spec.models) { Text("\($0.id) · \($0.hint)").tag($0.id) }
                }
                if provider == .minimax {
                    Picker("Web donde creaste la clave", selection: $model.config.minimaxServer) {
                        ForEach(MiniMaxServer.allCases, id: \.self) {
                            Text($0 == .china ? "\($0.domain) (China)" : $0.domain).tag($0)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            Section {
                key
                statusLine
                if model.savedKey != nil, provider == .minimax, !model.usesPlan {
                    HStack(alignment: .firstTextBaseline) {
                        // Si el aviso de arriba ya lo explica, aquí solo queda el enlace.
                        if model.status != .bad(AIError.noBalance.errorDescription ?? "") {
                            Text("Esta clave gasta el saldo de tu cuenta, aunque tengas un plan. La de un plan empieza por «sk-cp-».")
                                .font(.callout).foregroundStyle(Palette.secondary)
                        }
                        if let page = spec.planPage { Spacer(minLength: 8); Link("Clave del plan", destination: page).font(.callout) }
                    }
                }
            } header: {
                HStack {
                    Text("Clave de \(spec.name)")
                    Spacer()
                    Link("Conseguir una clave", destination: spec.keyPage).font(.callout)
                }
            }
            Section {
                ForEach(AIData.allCases, id: \.self) { data in
                    Toggle(label(data), isOn: Binding(get: { model.config.allowed(for: provider).contains(data) },
                                                      set: { model.config.allow(data, $0, for: provider) }))
                        .accessibilityLabel(label(data))
                }
            } header: {
                Text("Qué se puede enviar")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Los ratos que reservas aquí van con «Calendario», y con el nombre de la tarea solo si marcas «Tareas de clase». Lo que marcas como hecho, los borradores y los envíos sin confirmar no se envían nunca.")
                        .foregroundStyle(Palette.secondary)
                    Text(privacy).foregroundStyle(Palette.secondary)
                    HStack(spacing: 12) {
                        if let terms = spec.termsPage {
                            link("Condiciones de uso", terms)
                            link("Privacidad", spec.privacyPage)
                        } else {
                            link("Leer sus condiciones", spec.privacyPage)
                        }
                    }
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                LabeledContent("Este mes, aproximado") {
                    Text("\(money(model.spentUSD)) USD").monospacedDigit()
                }
                if model.usesPlan {
                    Text("Con la clave de tu plan es una cifra orientativa: cada pregunta gasta la cuota del plan, no se cobra aparte. El tope se sigue aplicando a esa cifra.")
                        .font(.callout).foregroundStyle(Palette.secondary)
                }
                Stepper(value: $model.config.monthlyCapUSD, in: 0...100, step: 1) {
                    LabeledContent("Tope al mes", value: "\(model.config.monthlyCapUSD.formatted(.number.locale(Self.spanish))) USD")
                }
                if model.spentUSD >= model.config.monthlyCapUSD {
                    problem("Has llegado al tope: no se hacen más preguntas este mes.")
                }
            } header: {
                Text("Gasto")
            }
        }
        .formStyle(.grouped)
        .frame(width: height == nil ? nil : Self.size.width, height: height)
        // VoiceOver no se entera solo de que ha cambiado el resultado.
        .onChange(of: model.status) { _, status in
            switch status {
            case .good(let text), .bad(let text): AccessibilityNotification.Announcement(text).post()
            case .idle, .checking: break
            }
        }
        .confirmationDialog("¿Quitar la clave de \(provider.spec.name)?", isPresented: $confirmsDelete) {
            Button("Quitar", role: .destructive) { model.remove() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se borra de este Mac. En la web de \(provider.spec.name) sigue activa hasta que la quites allí.")
        }
    }

    @ViewBuilder private var key: some View {
        if let saved = model.savedKey {
            LabeledContent("Guardada en el llavero") {
                HStack {
                    Text(saved).monospaced().foregroundStyle(.secondary)
                    Button("Comprobar") { Task { await model.check() } }.disabled(model.status == .checking)
                    Button("Quitar…", role: .destructive) { confirmsDelete = true }
                }
            }
        }
        HStack {
            SecureField(model.savedKey == nil ? "Clave" : "Otra clave", text: $model.draft, prompt: Text("Pégala aquí"))
                .onSubmit { Task { await model.save() } }
            Button("Guardar") { Task { await model.save() } }.disabled(model.draft.isEmpty || model.status == .checking)
        }
    }

    @ViewBuilder private var statusLine: some View {
        switch model.status {
        case .idle: EmptyView()
        case .checking:
            HStack {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text("Comprobando").foregroundStyle(.secondary)
            }
        case .good(let text): Label(text, systemImage: "checkmark.circle").font(.callout)
        case .bad(let text): problem(text)
        }
    }

    private func link(_ title: String, _ url: URL) -> some View {
        Link(destination: url) { Text(title).underline().foregroundStyle(Palette.link) }
    }

    private func problem(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(Palette.warning)
    }

    private func label(_ data: AIData) -> String {
        switch data {
        case .calendar: "Calendario"
        case .tasks: "Tareas de clase"
        case .courses: "Tus cursos"
        case .mail: "Correos: nombre, asunto y un fragmento"
        }
    }

    private var privacy: String {
        switch provider {
        case .claude: "Por defecto, Anthropic no entrena con lo que envías y lo borra a los 30 días, con excepciones."
        case .minimax:
            switch model.config.minimaxServer {
            case .international:
                "Se envía a minimax.io. MiniMax puede usarlo para mejorar sus servicios. Lo guarda en Estados Unidos, sin plazo fijo de borrado."
            case .china:
                "Se envía a minimax.cn. Sus condiciones piden usarlo dentro de China continental, y su política dice que guarda los datos allí y que puede usarlos para mejorar o entrenar sus modelos."
                    + (model.config.model(for: provider).id == "DeepSeek-Flash" ? " DeepSeek-Flash es un modelo de DeepSeek que sirve MiniMax, y MiniMax no aclara dónde se procesa." : "")
            }
        }
    }

    private static let spanish = Locale(identifier: "es_ES")
    private func money(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(2)).locale(Self.spanish)) }
}
