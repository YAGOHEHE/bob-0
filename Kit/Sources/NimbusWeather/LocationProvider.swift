import Foundation
import NimbusCore

public enum LocationPermission: Sendable, Equatable {
    case notDetermined, denied, authorized
}

public enum LocationError: String, Error, Codable, Sendable, Equatable, LocalizedError {
    /// Hace falta permiso y todavía no se ha contestado.
    case notAsked
    case denied
    case servicesOff
    case timeout
    case unavailable

    private var device: String {
        #if os(iOS)
        "iPad"
        #else
        "Mac"
        #endif
    }

    public var errorDescription: String? {
        switch self {
        case .notAsked: "Falta tu permiso para usar la ubicación."
        case .denied: "\(AppName.text) no tiene permiso para usar la ubicación."
        case .servicesOff: "La localización está apagada en este \(device)."
        case .timeout: "El \(device) tarda demasiado en encontrar tu ubicación."
        case .unavailable: "No he podido encontrar tu ubicación."
        }
    }
}

public enum LocationStatus: Sendable, Equatable {
    /// Sin preguntar, o con permiso pero sin haber buscado todavía.
    case notAsked
    case searching
    case found(Coordinate)
    case denied
    case servicesOff
    /// `timeout` o `unavailable`.
    case failed(LocationError)
}

@MainActor public protocol LocationProvider: AnyObject {
    var status: LocationStatus { get }
    var isAuthorized: Bool { get }
    /// El permiso ha cambiado sin que hubiera una búsqueda: en Ajustes del Sistema, o al contestar tarde al aviso.
    var onPermissionChange: (() -> Void)? { get set }
    /// Una sola lectura. Solo con `askingPermission` puede salir el aviso del sistema.
    /// Lanza `LocationError`, o `CancellationError` si se cancela.
    func locate(askingPermission: Bool) async throws -> Coordinate
    /// Corta la búsqueda en curso, si la hay.
    func cancel()
}

public enum LocationEvent: Sendable, Equatable {
    case permissionChanged(LocationPermission)
    case located(Coordinate)
    case failed(LocationError)
}

/// Lo poco que `DeviceLocation` necesita de CoreLocation, para probarlo sin él.
@MainActor public protocol LocationSource: AnyObject {
    var onEvent: ((LocationEvent) -> Void)? { get set }
    var permission: LocationPermission { get }
    func servicesEnabled() async -> Bool
    func requestPermission()
    func requestLocation()
    func stop()
}

/// La ubicación de este Mac: una lectura puntual cuando se pide, nunca sola.
@MainActor public final class DeviceLocation: LocationProvider {
    public typealias Sleep = @Sendable (Duration) async throws -> Void

    private enum Phase { case idle, starting, asking, reading }
    private struct Waiter {
        let continuation: CheckedContinuation<Coordinate, any Error>
        let mayAsk: Bool
    }

    public var onPermissionChange: (() -> Void)?

    private let source: any LocationSource
    private let fixTimeout: Duration
    /// Más largo: hay una persona leyendo un aviso.
    private let permissionTimeout: Duration
    private let sleep: Sleep
    private var phase = Phase.idle
    private var search = 0
    private var waiters: [UUID: Waiter] = [:]
    private var watchdog: Task<Void, Never>?
    private var last: Result<Coordinate, LocationError>?
    /// CoreLocation también avisa al crear el gestor, sin que haya cambiado nada.
    private var knownPermission: LocationPermission

    public init(source: (any LocationSource)? = nil, fixTimeout: Duration = .seconds(20),
                permissionTimeout: Duration = .seconds(120),
                sleep: @escaping Sleep = { try await Task.sleep(for: $0) }) {
        self.source = source ?? CoreLocationSource()
        knownPermission = self.source.permission
        self.fixTimeout = fixTimeout
        self.permissionTimeout = permissionTimeout
        self.sleep = sleep
        self.source.onEvent = { [weak self] in self?.handle($0) }
    }

    public var isAuthorized: Bool { source.permission == .authorized }

    public var status: LocationStatus {
        if phase != .idle { return .searching }
        // Apagada, el sistema dice que no hay permiso. Si vuelve a haberlo, es que la han encendido.
        if case .failure(.servicesOff) = last, !isAuthorized { return .servicesOff }
        // El permiso se mira ahora: puede haberse quitado o dado en Ajustes del Sistema.
        switch source.permission {
        case .denied: return .denied
        case .notDetermined: return .notAsked
        case .authorized: break
        }
        switch last {
        case .success(let c): return .found(c)
        case .failure(let e) where e == .timeout || e == .unavailable: return .failed(e)
        default: return .notAsked
        }
    }

    public func locate(askingPermission: Bool) async throws -> Coordinate {
        try Task.checkCancellation()
        let id = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiters[id] = Waiter(continuation: continuation, mayAsk: askingPermission)
                if phase == .idle { start() }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.abandon(id) }
        }
    }

    public func cancel() {
        let all = waiters.values
        waiters = [:]
        reset()
        all.forEach { $0.continuation.resume(throwing: CancellationError()) }
    }

    private func abandon(_ id: UUID) {
        guard let waiter = waiters.removeValue(forKey: id) else { return }
        if waiters.isEmpty { reset() }
        waiter.continuation.resume(throwing: CancellationError())
    }

    private func start() {
        phase = .starting
        search += 1
        let current = search
        arm(fixTimeout, .timeout)
        Task {
            let on = await source.servicesEnabled()
            guard current == search, phase == .starting else { return }
            guard on else { return finish(.failure(.servicesOff)) }
            switch source.permission {
            case .authorized: read()
            case .denied: finish(.failure(.denied))
            case .notDetermined:
                // Solo cuenta quien siga esperando: si lo pidió alguien que ya ha cancelado, no sale el aviso.
                guard waiters.values.contains(where: \.mayAsk) else { return finish(.failure(.notAsked)) }
                phase = .asking
                arm(permissionTimeout, .notAsked)
                source.requestPermission()
            }
        }
    }

    private func read() {
        phase = .reading
        arm(fixTimeout, .timeout)
        source.requestLocation()
    }

    private func handle(_ event: LocationEvent) {
        if case .permissionChanged(let permission) = event {
            let changed = permission != knownPermission
            knownPermission = permission
            if changed, phase == .idle { onPermissionChange?() }
        }
        // Lo que llega sin una búsqueda que lo espere no cuenta.
        guard phase == .asking || phase == .reading else { return }
        switch event {
        case .permissionChanged(.denied): finish(.failure(.denied))
        case .permissionChanged(.authorized): if phase == .asking { read() }
        case .permissionChanged(.notDetermined): if phase == .reading { finish(.failure(.notAsked)) }
        case .located(let c): if phase == .reading { finish(.success(c)) }
        case .failed(let e): finish(.failure(e))
        }
    }

    private func arm(_ time: Duration, _ error: LocationError) {
        watchdog?.cancel()
        let current = search, sleep = sleep
        watchdog = Task { [weak self] in
            do { try await sleep(time) } catch { return }
            guard !Task.isCancelled, let self, current == self.search, self.phase != .idle else { return }
            self.finish(.failure(error))
        }
    }

    private func reset() {
        guard phase != .idle else { return }
        phase = .idle
        search += 1
        watchdog?.cancel()
        watchdog = nil
        source.stop()
    }

    private func finish(_ result: Result<Coordinate, LocationError>) {
        let all = waiters.values
        waiters = [:]
        reset()
        last = result
        all.forEach { $0.continuation.resume(with: result.mapError { $0 as any Error }) }
    }
}
