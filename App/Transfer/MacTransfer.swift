import Foundation
import NimbusAI
import NimbusCore
import Observation

/// «Llevar a mi iPad» y «He perdido el iPad»: en qué punto está la ventana del Mac y qué hace cada botón.
/// El archivo dura lo que dura el código: se borra al acabar, se cancele o pasen los 5 minutos.
@MainActor @Observable final class MacTransfer {
    enum Step: Equatable {
        case intro
        case code(String)
        /// Han pasado los 5 minutos.
        case removed
        case failed(String)
        /// Cómo conseguir el identificador de iOS.
        case guide
        case lost
        case lostDone
        case lostFailed(String)
    }

    private struct Sending { var key: String? }

    private(set) var step: Step
    /// Google está contestando a «Dejarlo fuera».
    private(set) var isLosing = false
    var includesAIKey = false
    /// Hay una clave de IA que se puede llevar.
    let hasAIKey: Bool
    let model: AppModel
    @ObservationIgnored var keys = TransferKeys()
    /// Manda el archivo por AirDrop. Llama con nil si ha llegado, y con el motivo si no.
    @ObservationIgnored var share: (URL, @escaping @MainActor (String?) -> Void) -> Void = { _, done in done("AirDrop no está disponible.") }
    @ObservationIgnored var folder = MacTransfer.temporary
    nonisolated static let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("traspaso", isDirectory: true)
    /// Al salir y al arrancar: si la app se cerró con el código puesto, no queda ningún archivo.
    nonisolated static func sweep(_ folder: URL = temporary) { try? FileManager.default.removeItem(at: folder) }
    @ObservationIgnored var codeLifetime: Duration = .seconds(300)
    @ObservationIgnored var openURL: (URL) -> Void = { _ in }
    /// Cierra la ventana.
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored private var expiry: Task<Void, Never>?
    /// Cada envío tiene su número: lo que conteste uno de antes ya no pinta nada.
    @ObservationIgnored private var turn = 0
    /// Un envío del que AirDrop aún no ha dicho nada, con el proveedor de la clave si va dentro.
    @ObservationIgnored private var unanswered: Sending?

    init(model: AppModel, step: Step = .intro, hasAIKey: Bool? = nil) {
        self.model = model
        self.step = step
        let env = model.environment
        self.hasAIKey = hasAIKey ?? ((try? env.aiKeys.key(for: env.aiStore.config.provider)) != nil)
    }

    var file: URL { folder.appendingPathComponent("Bob-0.\(BobFile.fileExtension)") }

    func send() {
        finish()
        do {
            guard let store = model.environment.store else { throw TransferError.damaged }
            let env = model.environment, config = env.aiStore.config
            let key = TransferKey()
            let package = try store.transferPackage(commonKey: keys.common(), account: model.accountAddress, iosClientID: model.settings.pad.clientID,
                                                    city: city, aiSettings: try? JSONEncoder().encode(config),
                                                    includesAIKey: includesAIKey && hasAIKey) { try env.aiKeys.key(for: config.provider)?.secret }
            let data = try BobFile.seal(package, with: key)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try data.write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            step = .code(key.code)
            startClock()
            let turn = turn, sentKey = package.aiKey.map { _ in config.provider.rawValue }
            unanswered = Sending(key: sentKey)
            share(file) { [weak self] problem in
                guard let self, self.turn == turn else { return }
                // Llegado o no, el archivo ya no hace falta.
                removeFile()
                unanswered = nil
                if let problem { expiry?.cancel(); step = .failed(problem) } else { noteSent(key: sentKey) }
            }
        } catch {
            removeFile()
            step = .failed((error as? LocalizedError)?.errorDescription ?? "No he podido preparar el archivo.")
        }
    }

    /// «Ya está»: la persona dice que ha llegado, aunque AirDrop no haya contestado.
    func done() {
        if case .code = step, let unanswered { noteSent(key: unanswered.key) }
        finish()
        close()
    }

    /// Al cerrar la ventana, o antes de volver a empezar: ni archivo, ni código, ni reloj.
    func finish() {
        turn += 1
        expiry?.cancel()
        expiry = nil
        unanswered = nil
        removeFile()
    }

    func showLost() { finish(); step = .lost }

    func loseIPad() async {
        // Dos clics seguidos: el segundo ya no tendría permiso que retirar.
        guard !isLosing else { return }
        isLosing = true
        defer { isLosing = false }
        let config = model.environment.aiStore.config, sentKeys = model.settings.pad.sentKeys.compactMap(AIProvider.init)
        if let problem = await model.loseIPad() { step = .lostFailed(problem); return }
        // La de antes la tiene el iPad: si no se puede cambiar, mejor ninguna. Se hará otra en el próximo traspaso.
        do { try keys.renew() } catch { try? keys.forget() }
        step = .lostDone
        for provider in sentKeys { openURL(config.spec(for: provider).keyPage) }
    }

    private func noteSent(key: String?) {
        var pad = model.settings.pad
        pad.sentAt = model.environment.now()
        if let key, !pad.sentKeys.contains(key) { pad.sentKeys.append(key) }
        model.settings.pad = pad
    }

    private func startClock() {
        let lifetime = codeLifetime, turn = turn
        expiry = Task { [weak self] in
            try? await Task.sleep(for: lifetime)
            guard !Task.isCancelled, let self, self.turn == turn else { return }
            finish()
            step = .removed
        }
    }

    private func removeFile() { try? FileManager.default.removeItem(at: file) }

    /// La ciudad elegida a mano; con la ubicación automática, cada aparato mira la suya.
    private var city: SavedPlace? {
        guard model.placeChoice.mode == .manual else { return nil }
        return model.placeChoice.manual.map {
            SavedPlace(name: $0.name, region: $0.region, country: $0.country, latitude: $0.latitude, longitude: $0.longitude, timeZone: $0.timeZone)
        }
    }
}
