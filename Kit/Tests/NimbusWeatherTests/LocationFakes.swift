import Foundation
@testable import NimbusWeather

func point(_ latitude: Double, _ longitude: Double) -> Coordinate { Coordinate(latitude: latitude, longitude: longitude)! }

/// Espera a que se cumpla, con un tope holgado para que un fallo no cuelgue las pruebas.
@MainActor func until(_ condition: () -> Bool) async {
    for _ in 0..<5_000 where !condition() { try? await Task.sleep(for: .milliseconds(1)) }
}

/// Deja correr lo que haya quedado en cola, para comprobar que algo no pasa.
@MainActor func settle() async { try? await Task.sleep(for: .milliseconds(20)) }

/// El tiempo de espera no llega hasta que la prueba lo dice.
final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [(time: Duration, id: UUID, continuation: CheckedContinuation<Void, any Error>)] = []

    var sleep: DeviceLocation.Sleep {
        { [self] time in
            let id = UUID()
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { c in
                    lock.withLock { waiting.append((time, id, c)) }
                    if Task.isCancelled { end(id, throwing: CancellationError()) }
                }
            } onCancel: { end(id, throwing: CancellationError()) }
        }
    }
    var pending: [Duration] { lock.withLock { waiting.map(\.time) } }
    func expire(_ time: Duration) {
        lock.withLock { waiting.filter { $0.time == time }.map(\.id) }.forEach { end($0, throwing: nil) }
    }
    private func end(_ id: UUID, throwing error: (any Error)?) {
        let found = lock.withLock {
            waiting.firstIndex { $0.id == id }.map { waiting.remove(at: $0).continuation }
        }
        if let error { found?.resume(throwing: error) } else { found?.resume() }
    }
}

@MainActor final class FakeSource: LocationSource {
    var onEvent: ((LocationEvent) -> Void)?
    var permission: LocationPermission
    var enabled = true
    private(set) var asked = 0
    private(set) var reads = 0
    private(set) var stops = 0
    /// Con esto, la pregunta por la localización no vuelve hasta `releaseServices`.
    var holdsServices = false
    private var held: CheckedContinuation<Void, Never>?

    init(_ permission: LocationPermission = .authorized) { self.permission = permission }
    var isHeld: Bool { held != nil }
    func servicesEnabled() async -> Bool {
        if holdsServices { await withCheckedContinuation { held = $0 } }
        return enabled
    }
    func releaseServices() { held?.resume(); held = nil }
    func requestPermission() { asked += 1 }
    func requestLocation() { reads += 1 }
    func stop() { stops += 1 }

    func grant(_ p: LocationPermission) { permission = p; onEvent?(.permissionChanged(p)) }
    func send(_ event: LocationEvent) { onEvent?(event) }
}

/// Proveedor falso: cada búsqueda queda abierta hasta que la prueba contesta.
@MainActor final class FakeLocation: LocationProvider {
    var status = LocationStatus.notAsked
    var isAuthorized = true
    var onPermissionChange: (() -> Void)?
    private(set) var calls: [Bool] = []
    private(set) var cancels = 0
    private var open: [CheckedContinuation<Coordinate, any Error>] = []

    var waiting: Int { open.count }
    func locate(askingPermission: Bool) async throws -> Coordinate {
        calls.append(askingPermission)
        return try await withCheckedThrowingContinuation { open.append($0) }
    }
    /// A propósito no contesta: así se puede probar una respuesta que llega tarde.
    func cancel() { cancels += 1 }
    func answer(_ result: Result<Coordinate, LocationError>) {
        guard !open.isEmpty else { return }
        open.removeFirst().resume(with: result.mapError { $0 as any Error })
    }
}

final class FakeNaming: PlaceNaming, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [Coordinate] = []
    private var next: Result<PlaceName, LocationError>
    private var held: CheckedContinuation<Void, Never>?
    private var holding = false

    init(_ name: PlaceName = PlaceName(name: "Cuenca", region: "Castilla-La Mancha", country: "España", timeZone: "Europe/Madrid")) {
        next = .success(name)
    }
    var asked: [Coordinate] { lock.withLock { log } }
    var isHeld: Bool { lock.withLock { held != nil } }
    func answer(_ r: Result<PlaceName, LocationError>) { lock.withLock { next = r } }
    /// La siguiente consulta no vuelve hasta `release`, se cancele o no.
    func hold() { lock.withLock { holding = true } }
    func release() {
        let c = lock.withLock { defer { held = nil; holding = false }; return held }
        c?.resume()
    }
    func name(for coordinate: Coordinate) async throws -> PlaceName {
        lock.withLock { log.append(coordinate) }
        if lock.withLock({ holding }) { await withCheckedContinuation { c in lock.withLock { held = c } } }
        return try lock.withLock { next }.get()
    }
}
