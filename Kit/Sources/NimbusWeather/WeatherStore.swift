import Foundation

public struct WeatherState: Sendable, Equatable {
    public var place: WeatherPlace?
    /// La última lectura buena, aunque el último intento haya fallado.
    public var forecast: Forecast?
    /// Por qué falló el último intento.
    public var problem: WeatherError?
    public init(place: WeatherPlace? = nil, forecast: Forecast? = nil, problem: WeatherError? = nil) {
        self.place = place; self.forecast = forecast; self.problem = problem
    }
}

/// Ciudad y última lectura, en JSON. Se pregunta como mucho cada 30 minutos, falle o no.
public actor WeatherStore {
    public static let minimumInterval: TimeInterval = 30 * 60
    /// Tope a la espera que pida el servidor.
    static let maximumWait: TimeInterval = 24 * 3600

    private struct Saved: Codable {
        var place: WeatherPlace?
        var forecast: Forecast?
        var lastAttempt: Date?
        var blockedUntil: Date?
        var problem: WeatherError?
    }

    private let file: URL?
    private let reader: any WeatherReading
    private var saved = Saved()
    /// Cambia al elegir ciudad. No basta con comparar la ciudad: se puede volver a la de antes con una lectura vieja en camino.
    private var choice = 0
    private var running: (choice: Int, task: Task<Void, Never>)?

    /// Sin carpeta no se guarda nada en disco. Un archivo que no se entiende cuenta como si no existiera.
    public init(directory: URL?, reader: any WeatherReading = WeatherReader()) {
        file = directory?.appendingPathComponent("weather.json", isDirectory: false)
        self.reader = reader
        if let file, let data = try? Data(contentsOf: file), let old = try? JSONDecoder().decode(Saved.self, from: data) {
            saved = old
            // La app se cerró con la primera lectura a medias: sin datos ni motivo, no se hace esperar.
            if old.forecast == nil && old.problem == nil { saved.lastAttempt = nil }
        }
    }

    public var state: WeatherState { WeatherState(place: saved.place, forecast: saved.forecast, problem: saved.problem) }

    /// Con `nil` se quita la ciudad y se borra lo guardado.
    public func choose(_ place: WeatherPlace?) {
        guard place != saved.place else { return }
        // Mismo punto con otro nombre («Tu ubicación» pasa a «Cuenca»): lo leído sigue valiendo.
        if let place, let old = saved.place, old.latitude == place.latitude, old.longitude == place.longitude,
           old.timeZone == place.timeZone, running == nil {
            saved.place = place
            saved.forecast?.place = place
            write()
            return
        }
        choice += 1
        running?.task.cancel()
        running = nil
        // La espera que pidió el servidor vale para cualquier ciudad, y su motivo explica por qué aún no hay datos.
        var problem: WeatherError?
        if place != nil, case .rateLimited = saved.problem { problem = saved.problem }
        saved = Saved(place: place, blockedUntil: saved.blockedUntil, problem: problem)
        write()
    }

    @discardableResult
    public func refresh(now: Date) async -> WeatherState {
        guard let place = saved.place else { return state }
        if let running {
            await running.task.value
            return state
        }
        guard isDue(now) else { return state }
        let choice = choice
        let task = Task { await read(place, choice, now: now) }
        running = (choice, task)
        await task.value
        if running?.choice == choice { running = nil }
        return state
    }

    private func isDue(_ now: Date) -> Bool {
        if let until = saved.blockedUntil, now < until, until.timeIntervalSince(now) <= Self.maximumWait { return false }
        guard let last = saved.lastAttempt else { return true }
        // Si el reloj ha ido hacia atrás, no se espera a que alcance la marca.
        return now < last || now.timeIntervalSince(last) >= Self.minimumInterval
    }

    private func read(_ place: WeatherPlace, _ choice: Int, now: Date) async {
        let previous = saved.lastAttempt
        saved.lastAttempt = now
        write()
        do {
            let forecast = try await reader.forecast(for: place, now: now)
            guard choice == self.choice else { return }
            saved.forecast = forecast
            saved.blockedUntil = nil
            saved.problem = nil
        } catch {
            if case .rateLimited(let wait) = error as? WeatherError {
                // No siempre dice cuánto: entonces, lo de siempre.
                saved.blockedUntil = now.addingTimeInterval(min(wait ?? Self.minimumInterval, Self.maximumWait))
                if choice != self.choice { write() }
            }
            guard choice == self.choice else { return }
            if error is CancellationError || error as? WeatherError == .offline {
                // Sin red, o cortada a medias: en cuanto vuelva se puede probar otra vez.
                saved.lastAttempt = previous
                if error is CancellationError { write(); return }
            }
            saved.problem = error as? WeatherError ?? .badResponse
        }
        write()
    }

    // Si no se puede escribir, lo leído sigue valiendo mientras la app esté abierta.
    private func write() {
        guard let file, let data = try? JSONEncoder().encode(saved) else { return }
        let fm = FileManager.default, directory = file.deletingLastPathComponent()
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Como en FileStore: el temporal nace ya con 0600 y se renombra encima.
        let temp = directory.appendingPathComponent(".\(UUID().uuidString).tmp", isDirectory: false)
        let created = fm.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600])
        if !created || rename(temp.path, file.path) != 0 { try? fm.removeItem(at: temp) }
    }
}
