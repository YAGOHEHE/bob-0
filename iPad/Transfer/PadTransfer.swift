import AVFoundation
import LocalAuthentication
import NimbusCore
import Observation
import UIKit

/// Recibir lo del Mac: llega el archivo por AirDrop, se lee el código con la cámara y se junta con lo que haya.
@MainActor @Observable final class PadTransfer {
    static let shared = PadTransfer()

    enum Step: Equatable {
        /// «Enséñame el código».
        case scanning
        /// El iPad no tiene código de desbloqueo y llega la clave de la IA: se pregunta antes de guardarla.
        case passcode
        /// «Ya lo tengo».
        case got
        case failed(Failure)
    }

    enum Failure: Equatable {
        case file(TransferError)
        case noCamera
        case notSaved
    }

    /// Se ha leído algo que no sirve: se dice sin dejar de mirar.
    enum Hint { case notOurs, noFile }

    private(set) var step: Step?
    private(set) var hint: Hint?
    /// Con el permiso dado. Antes no se enciende: iPadOS no da imagen a quien no lo tiene.
    private(set) var canLook = false
    /// Ya había cosas aquí: se juntan.
    private(set) var isJoining = false
    private(set) var progress = 0.0
    /// Tarda: se puede dejar.
    private(set) var isSlow = false
    /// El archivo, en memoria: en el disco se borra nada más leerlo.
    @ObservationIgnored private var data: Data?
    @ObservationIgnored private var package: TransferPackage?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored var receiver: TransferReceiver?
    /// Se va a ver algo de aquí: lo que haya en hoja lo taparía.
    @ObservationIgnored var onShown: () -> Void = {}
    /// Lo que se hace al acabar bien.
    @ObservationIgnored var onFinished: () -> Void = {}

    /// Falso si no es un archivo del Mac.
    func open(_ url: URL) -> Bool {
        guard url.isFileURL, url.pathExtension.lowercased() == BobFile.fileExtension else { return false }
        // A mitad de juntar otro, este espera a que se vuelva a mandar.
        if step == .got { discard(url); return true }
        reset()
        onShown()
        let read = Self.read(url)
        discard(url)
        guard let read else { step = .failed(.file(.damaged)); return true }
        // Sin la clave todavía, lo que se puede saber es si está entero y es de esta versión.
        do { _ = try BobFile.open(read, with: TransferKey()) }
        catch TransferError.wrongKey {
            data = read
            scan()
        } catch {
            step = .failed(.file(error as? TransferError ?? .damaged))
        }
        return true
    }

    /// Abre la cámara. Sin archivo todavía (desde Ajustes), el código espera a que llegue.
    func scan() {
        hint = nil
        onShown()
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        canLook = status == .authorized
        switch status {
        case .denied, .restricted: step = .failed(.noCamera)
        case .notDetermined where Self.hasCamera:
            step = .scanning
            Task {
                canLook = await AVCaptureDevice.requestAccess(for: .video)
                if !canLook, step == .scanning { step = .failed(.noCamera) }
            }
        default: step = .scanning
        }
    }

    static var hasCamera: Bool { AVCaptureDevice.default(for: .video) != nil }

    func scanned(_ code: String) {
        guard step == .scanning else { return }
        guard let key = try? TransferKey(code: code) else { return hint = .notOurs }
        guard let data else { return hint = .noFile }
        do {
            let package = try BobFile.open(data, with: key)
            self.package = package
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            if package.aiKey != nil, !LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) { step = .passcode } else { apply() }
        } catch {
            step = .failed(.file(error as? TransferError ?? .damaged))
        }
    }

    /// `keepsAIKey`: la respuesta a la pregunta del iPad sin código.
    func apply(keepsAIKey: Bool = true) {
        guard let package, let receiver else { return }
        let settings = receiver.model.settings, book = receiver.window.environmentBook
        isJoining = !settings.courses.isEmpty && receiver.model.snapshot?.isSample != true || !book.done.isEmpty || !book.reserved.isEmpty
        progress = 0.15
        isSlow = false
        step = .got
        work = Task {
            let slow = Task { try await Task.sleep(for: .seconds(5)); isSlow = true }
            defer { slow.cancel() }
            // Abierto en frío: hasta que la app no ha mirado su disco y su llavero no se toca nada.
            while !receiver.model.isStarted {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
            }
            do {
                progress = 0.6
                try await receiver.apply(package, keepsAIKey: keepsAIKey)
                progress = 1
                UserDefaults.standard.set(true, forKey: "padCameFromMac")
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--transfer-hold") { return }
                #endif
                // Un momento para leerlo.
                try? await Task.sleep(for: .seconds(2))
                if Task.isCancelled { return }
                reset()
                onFinished()
            } catch {
                step = .failed((error as? TransferError).map(Failure.file) ?? .notSaved)
            }
        }
    }

    /// «Ahora no», o el botón de un fallo sin arreglo.
    func reset() {
        work?.cancel()
        work = nil
        data = nil
        package = nil
        hint = nil
        step = nil
    }

    private static func read(_ url: URL) -> Data? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var data = Data()
        while data.count <= BobFile.maximumSize, let piece = try? handle.read(upToCount: BobFile.maximumSize + 1 - data.count), !piece.isEmpty { data += piece }
        return data
    }

    /// Borra lo que llegó y lo que quedara de otra vez en la bandeja de entrada.
    private func discard(_ url: URL) {
        let files = FileManager.default
        try? files.removeItem(at: url)
        guard let documents = files.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let inbox = documents.appendingPathComponent("Inbox", isDirectory: true)
        for old in (try? files.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)) ?? [] where old.pathExtension.lowercased() == BobFile.fileExtension {
            try? files.removeItem(at: old)
        }
    }
}
