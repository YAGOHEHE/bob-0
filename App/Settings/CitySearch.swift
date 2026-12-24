import NimbusWeather
import Observation

/// El buscador de ciudades de Ajustes. Solo pregunta cuando se le pide: el servicio no quiere una petición por tecla.
@MainActor @Observable final class CitySearch {
    var query: String
    private(set) var found: [WeatherPlace]?
    private(set) var problem: String?
    private(set) var isSearching: Bool
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var asked: String?

    /// Los valores solo se dan para dibujar estados.
    init(query: String = "", found: [WeatherPlace]? = nil, problem: String? = nil, isSearching: Bool = false) {
        self.query = query; self.found = found; self.problem = problem; self.isSearching = isSearching
    }

    private var text: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Con menos de 2 letras el servicio no devuelve nada.
    var canSearch: Bool { text.count >= 2 }

    /// Intro también llega con el botón apagado: por eso se mira aquí.
    func run(_ ask: @escaping (String) async throws -> [WeatherPlace]) {
        let text = text
        guard canSearch, !(isSearching && text == asked) else { return }
        cancel()
        found = nil; problem = nil; asked = text
        isSearching = true
        task = Task {
            do {
                let places = try await ask(text)
                guard !Task.isCancelled else { return }
                found = places
            } catch {
                guard !Task.isCancelled else { return }
                if !(error is CancellationError) { problem = Self.message(for: error) }
            }
            isSearching = false
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        isSearching = false
    }

    /// Tras elegir, el buscador se queda en blanco.
    func clear() {
        cancel()
        query = ""; found = nil; problem = nil
    }

    /// Lo que dice VoiceOver cuando acaba. Nil mientras no haya nada nuevo.
    var result: String? {
        if let problem { return problem }
        guard let found else { return nil }
        return switch found.count {
        case 0: Self.nothing
        case 1: "1 ciudad encontrada."
        default: "\(found.count) ciudades encontradas."
        }
    }

    static let nothing = "No encuentro ninguna ciudad con ese nombre."

    /// Los mensajes de `WeatherError` hablan de leer el tiempo y de volver a intentarlo solos. Una búsqueda no se repite sola.
    static func message(for error: any Error) -> String {
        switch error as? WeatherError {
        case .offline: "No hay conexión. Prueba otra vez."
        case .timeout: "El buscador de ciudades tarda demasiado en responder. Prueba otra vez."
        case .rateLimited: "El buscador de ciudades pide esperar. Prueba más tarde."
        case .server: "El buscador de ciudades ha fallado. Prueba más tarde."
        case .tooLarge, .badResponse, nil: "No entiendo la respuesta del buscador de ciudades."
        }
    }
}
