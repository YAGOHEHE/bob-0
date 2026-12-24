import CoreLocation
import Foundation
import Testing
@testable import NimbusWeather

/// Lo que CoreLocation entregaría, dado a mano: ni se pide permiso ni se ubica este Mac.
@MainActor @Suite struct CoreLocationSourceTests {
    private func events(_ body: (CoreLocationSource, CLLocationManager) -> Void) -> [LocationEvent] {
        let source = CoreLocationSource()
        var got: [LocationEvent] = []
        source.onEvent = { got.append($0) }
        body(source, CLLocationManager())
        source.onEvent = nil
        return got
    }
    private func fix(_ latitude: Double, _ longitude: Double, accuracy: Double = 50) -> CLLocation {
        CLLocation(coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude), altitude: 0,
                   horizontalAccuracy: accuracy, verticalAccuracy: -1, timestamp: Date())
    }

    @Test func onlyTheLastFixAndRounded() {
        let got = events { $0.locationManager($1, didUpdateLocations: [fix(10, 10), fix(40.416775, -3.703790)]) }
        #expect(got == [.located(point(40.42, -3.7))])
        guard case .located(let c) = got.first else { return }
        #expect(c.latitude == 40.42 && c.longitude == -3.7)
    }

    @Test func aFixWithoutPositionIsAFailure() {
        #expect(events { $0.locationManager($1, didUpdateLocations: [fix(40, -3, accuracy: -1)]) } == [.failed(.unavailable)])
        #expect(events { $0.locationManager($1, didUpdateLocations: []) } == [.failed(.unavailable)])
    }

    @Test func errors() {
        #expect(events { $0.locationManager($1, didFailWithError: CLError(.denied)) } == [.failed(.denied)])
        #expect(events { $0.locationManager($1, didFailWithError: CLError(.locationUnknown)) } == [.failed(.unavailable)])
    }

    @Test func permissions() {
        #expect(CoreLocationSource.permission(.notDetermined) == .notDetermined)
        #expect(CoreLocationSource.permission(.denied) == .denied && CoreLocationSource.permission(.restricted) == .denied)
        #expect(CoreLocationSource.permission(.authorizedAlways) == .authorized)
    }
}
