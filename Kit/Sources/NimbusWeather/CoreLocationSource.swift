import CoreLocation

/// CoreLocation tal cual. Crear el gestor no pide permiso.
@MainActor public final class CoreLocationSource: NSObject, LocationSource, CLLocationManagerDelegate {
    public var onEvent: ((LocationEvent) -> Void)?
    private let manager = CLLocationManager()

    public override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.delegate = self
    }

    public var permission: LocationPermission { Self.permission(manager.authorizationStatus) }

    /// Fuera del hilo principal: la llamada puede bloquear.
    public func servicesEnabled() async -> Bool {
        await Task.detached { CLLocationManager.locationServicesEnabled() }.value
    }

    public func requestPermission() { manager.requestWhenInUseAuthorization() }
    public func requestLocation() { manager.requestLocation() }
    /// También anula un `requestLocation` pendiente.
    public func stop() { manager.stopUpdatingLocation() }

    nonisolated static func permission(_ status: CLAuthorizationStatus) -> LocationPermission {
        switch status {
        case .notDetermined: .notDetermined
        case .denied, .restricted: .denied
        default: .authorized
        }
    }

    // El gestor se crea en el hilo principal y avisa en él.
    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let permission = Self.permission(manager.authorizationStatus)
        MainActor.assumeIsolated { onEvent?(.permissionChanged(permission)) }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // La lectura sin redondear no sale de aquí.
        let point = locations.last.flatMap { l in
            l.horizontalAccuracy < 0 ? nil : Coordinate(latitude: l.coordinate.latitude, longitude: l.coordinate.longitude)
        }
        MainActor.assumeIsolated { onEvent?(point.map(LocationEvent.located) ?? .failed(.unavailable)) }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        let denied = (error as? CLError)?.code == .denied
        MainActor.assumeIsolated { onEvent?(.failed(denied ? .denied : .unavailable)) }
    }
}
