import Foundation

/// Un punto del Mac, ya redondeado a 2 decimales (cerca de 1 km). No hay forma de crear uno sin redondear.
public struct Coordinate: Sendable, Hashable {
    public let latitude: Double
    public let longitude: Double

    /// `nil` si no es un punto de la Tierra.
    public init?(latitude: Double, longitude: Double) {
        // También descarta NaN e infinito.
        guard abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
        self.latitude = (latitude * 100).rounded() / 100
        self.longitude = (longitude * 100).rounded() / 100
    }

    /// En línea recta sobre la esfera.
    public func kilometres(to other: Coordinate) -> Double {
        let rad = Double.pi / 180
        let dLat = (other.latitude - latitude) * rad
        let dLon = (other.longitude - longitude) * rad
        let h = pow(sin(dLat / 2), 2) + cos(latitude * rad) * cos(other.latitude * rad) * pow(sin(dLon / 2), 2)
        return 2 * 6371 * asin(min(1, h.squareRoot()))
    }
}
