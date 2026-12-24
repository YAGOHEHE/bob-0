import CoreLocation
import Foundation

public struct PlaceName: Sendable, Equatable {
    public var name: String?
    public var region: String?
    public var country: String?
    public var timeZone: String?
    public init(name: String? = nil, region: String? = nil, country: String? = nil, timeZone: String? = nil) {
        self.name = name; self.region = region; self.country = country; self.timeZone = timeZone
    }
}

public protocol PlaceNaming: Sendable {
    func name(for coordinate: Coordinate) async throws -> PlaceName
}

/// El buscador de direcciones de Apple: recibe las coordenadas redondeadas.
public struct SystemPlaceNaming: PlaceNaming {
    public init() {}

    public func name(for coordinate: Coordinate) async throws -> PlaceName {
        // Uno por consulta: cancelar uno no corta las demás.
        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return try await withTaskCancellationHandler {
            let marks = try await geocoder.reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "es_ES"))
            guard let mark = marks.first else { throw LocationError.unavailable }
            return PlaceName(name: mark.locality ?? mark.subAdministrativeArea, region: mark.administrativeArea,
                             country: mark.country, timeZone: mark.timeZone?.identifier)
        } onCancel: {
            geocoder.cancelGeocode()
        }
    }
}

/// Espera al nombre un tiempo como mucho, atienda o no a la cancelación quien lo busca.
@MainActor final class NameLookup {
    private var continuation: CheckedContinuation<PlaceName?, Never>?
    private var result: PlaceName??
    private var tasks: [Task<Void, Never>] = []

    static func run(_ coordinate: Coordinate, naming: any PlaceNaming, timeout: Duration,
                    sleep: @escaping DeviceLocation.Sleep) async -> PlaceName? {
        let lookup = NameLookup()
        lookup.tasks = [
            Task { lookup.finish(try? await naming.name(for: coordinate)) },
            Task {
                do { try await sleep(timeout) } catch { return }
                lookup.finish(nil)
            },
        ]
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                if let done = lookup.result { c.resume(returning: done) } else { lookup.continuation = c }
            }
        } onCancel: {
            Task { @MainActor in lookup.finish(nil) }
        }
    }

    private func finish(_ name: PlaceName?) {
        guard result == nil else { return }
        result = .some(name)
        tasks.forEach { $0.cancel() }
        tasks = []
        continuation?.resume(returning: name)
        continuation = nil
    }
}
