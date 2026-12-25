#if DEBUG
import NimbusCore
import NimbusGoogle
import NimbusWeather
import UIKit

/// Google de mentira para ver las pantallas en el simulador: `--fake-google connected|expired|none|ready|denied|offline|other`.
/// Ni red ni llavero, y con datos inventados en una carpeta temporal.
enum PadFakes {
    static func value(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let i = arguments.firstIndex(of: name), arguments.indices.contains(i + 1) else { return nil }
        return arguments[i + 1]
    }

    @MainActor static func environment() -> AppEnvironment? {
        guard let mode = value("--fake-google") else { return nil }
        let auth = Auth(mode)
        var env = AppEnvironment(auth: auth, reader: Reader())
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fake-\(mode)", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        let store = FileStore(directory: folder)
        var settings = AppSettings()
        settings.quietFrom = 23 * 60
        settings.quietTo = 8 * 60
        settings.padNotices = mode == "connected"
        try? store.save(settings)
        env.store = store
        env.workStore = store
        env.keepsWorkWithoutAccount = true
        let madrid = WeatherPlace(name: "Madrid", region: "Comunidad de Madrid", country: "España", latitude: 40.4, longitude: -3.7, timeZone: "Europe/Madrid")
        env.weatherReader = Cities(places: [madrid])
        env.weatherStore = WeatherStore(directory: nil, reader: env.weatherReader)
        env.makePlaceKeeper = { _ in
            let keeper = PlaceKeeper(directory: folder, previous: madrid)
            keeper.choose(madrid)
            return keeper
        }
        env.openURL = { UIApplication.shared.open($0) }
        return env
    }

    private final class Auth: AuthControlling, @unchecked Sendable {
        let mode: String
        private var current: GoogleAuth.State
        private var hasID: Bool
        init(_ mode: String) {
            self.mode = mode
            current = mode == "connected" ? .connected : mode == "expired" ? .needsReconnect : .notConnected
            hasID = mode != "none"
        }
        var hasClientFile: Bool { hasID }
        func importClientFile(_ url: URL) throws {}
        func importClientID(_ text: String) throws {
            _ = try ClientFile.iOS(pasted: text)
            hasID = true
        }
        func state() async throws -> GoogleAuth.State { current }
        func connect() async throws -> Set<GoogleScope> {
            switch mode {
            case "denied": throw GoogleAuth.ConnectError.denied
            case "offline": throw GoogleError.offline
            case "other": throw GoogleAuth.ConnectError.notYourAccount
            default: current = .connected; return Set(GoogleScope.reading)
            }
        }
        func disconnect() async throws -> Bool { current = .notConnected; return true }
        func accountAddress() async -> String? { current == .notConnected ? nil : "alex@example.com" }
    }

    private struct Reader: GoogleReading {
        func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot {
            let read = calendar.date(bySettingHour: 13, minute: 2, second: 0, of: now) ?? now
            let ok = SourceStatus(state: .ok, lastSuccess: read)
            return Snapshot(generatedAt: now, statuses: [.calendar: ok, .classroom: ok, .gmail: ok])
        }
    }

    private struct Cities: WeatherReading {
        var places: [WeatherPlace]
        func search(_ text: String) async throws -> [WeatherPlace] { places }
        func forecast(for place: WeatherPlace, now: Date) async throws -> Forecast { throw WeatherError.offline }
    }
}
#endif
