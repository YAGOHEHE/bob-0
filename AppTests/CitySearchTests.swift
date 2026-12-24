import Foundation
import NimbusWeather
import Testing

private let lugo = WeatherPlace(name: "Lugo", region: "Galicia", country: "España", latitude: 43.01, longitude: -7.55, timeZone: "Europe/Madrid")
private let vigo = WeatherPlace(name: "Vigo", country: "España", latitude: 42.24, longitude: -8.72, timeZone: "Europe/Madrid")

/// Cada búsqueda queda abierta hasta que la prueba contesta, se cancele o no.
@MainActor private final class Service {
    private(set) var asked: [String] = []
    private var open: [CheckedContinuation<[WeatherPlace], any Error>?] = []
    func search(_ text: String) async throws -> [WeatherPlace] {
        asked.append(text)
        return try await withCheckedThrowingContinuation { open.append($0) }
    }
    func answer(_ n: Int, _ result: Result<[WeatherPlace], any Error>) {
        open[n]?.resume(with: result)
        open[n] = nil
    }
}

@MainActor @Suite struct CitySearchTests {
    private let service = Service()

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<2_000 where !condition() { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(condition())
    }
    private func settle() async { try? await Task.sleep(for: .milliseconds(20)) }

    /// Intro llega aunque el botón esté apagado: decir «no encuentro ninguna» sin haber preguntado sería mentira.
    @Test(arguments: ["", "  ", "L", " L "]) func conMenosDeDosLetrasNoSeBuscaNiSeDiceNada(text: String) async {
        let search = CitySearch(query: text)
        search.run(service.search)
        await settle()
        #expect(!search.canSearch && !search.isSearching && service.asked.isEmpty)
        #expect(search.found == nil && search.problem == nil && search.result == nil)
    }

    @Test func seVeQueBuscaYLoAnteriorSeQuita() async {
        let search = CitySearch(query: " Lugo ", found: [vigo], problem: "Antes")
        search.run(service.search)
        #expect(search.isSearching && search.found == nil && search.problem == nil && search.result == nil)
        await waitUntil { service.asked == ["Lugo"] }
        service.answer(0, .success([lugo]))
        await waitUntil { !search.isSearching }
        #expect(search.found == [lugo] && search.result == "1 ciudad encontrada.")
    }

    @Test func repetirIntroNoRepiteLaPeticion() async {
        let search = CitySearch(query: "Lugo")
        search.run(service.search)
        await waitUntil { service.asked.count == 1 }
        search.run(service.search)
        await settle()
        #expect(service.asked == ["Lugo"])
        service.answer(0, .success([]))
        await waitUntil { !search.isSearching }
        #expect(search.result == CitySearch.nothing)
        // Acabada la primera, sí.
        search.run(service.search)
        await waitUntil { service.asked.count == 2 }
        service.answer(1, .success([]))
        await waitUntil { !search.isSearching }
    }

    /// La respuesta de la primera llega cuando ya se busca otra, y no puede taparla ni dar la segunda por acabada.
    @Test func laRespuestaTardiaDeOtraBusquedaSeTira() async {
        let search = CitySearch(query: "Vigo")
        search.run(service.search)
        await waitUntil { service.asked.count == 1 }
        search.query = "Lugo"
        search.run(service.search)
        await waitUntil { service.asked.count == 2 }
        service.answer(0, .success([vigo]))
        await settle()
        #expect(search.isSearching && search.found == nil)
        service.answer(1, .success([lugo]))
        await waitUntil { !search.isSearching }
        #expect(search.found == [lugo])
    }

    @Test func cancelarYElegirCortanLaBusqueda() async {
        for stop in [CitySearch.cancel, CitySearch.clear] {
            let service = Service(), search = CitySearch(query: "Lugo")
            search.run(service.search)
            await waitUntil { service.asked.count == 1 }
            stop(search)()
            #expect(!search.isSearching)
            service.answer(0, .failure(WeatherError.offline))
            await settle()
            #expect(search.found == nil && search.problem == nil && !search.isSearching)
        }
    }

    /// Una búsqueda no se repite sola ni «lee el tiempo».
    @Test(arguments: [WeatherError.offline, .timeout, .rateLimited(retryAfter: 60), .server(status: 500), .tooLarge, .badResponse])
    func losErroresHablanDeBuscar(error: WeatherError) async {
        let search = CitySearch(query: "Lugo")
        search.run(service.search)
        await waitUntil { service.asked.count == 1 }
        service.answer(0, .failure(error))
        await waitUntil { !search.isSearching }
        let text = search.problem ?? ""
        #expect(text.hasSuffix(".") && !text.contains("intentaré") && !text.contains("tiempo"))
        #expect(search.result == text && search.found == nil)
    }
}
