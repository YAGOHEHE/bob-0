import Foundation
import NimbusCore
import Testing
@testable import NimbusGoogle

private func agents(_ requests: [URLRequest]) -> Set<String?> { Set(requests.map { $0.value(forHTTPHeaderField: "User-Agent") }) }

/// Sin cabecera propia, el sistema pondría el nombre de la app.
@Suite(.timeLimit(.minutes(1))) struct IdentityTests {
    private let generic: Set<String?> = ["assistant-client/1.0"]

    @Test func alConectarYRenovar() async throws {
        let google = FakeGoogle()
        let auth = GoogleAuth(keychain: keychainWithClient(), transport: google.transport, timeout: .seconds(20)) { url in
            let request = AuthRequest(url)
            Task { _ = await get(request.port, "/?state=\(request.state)&code=abc") }
            return true
        }
        _ = try await auth.connect()
        #expect(try await auth.disconnect())
        let renewing = GoogleAuth(keychain: keychainConnected(), transport: google.transport) { _ in false }
        _ = try await renewing.accessToken()
        let requests = await google.requests
        // Canje, quién es, retirada y renovación.
        #expect(requests.count >= 4)
        #expect(agents(requests) == generic)
    }

    @Test func alLeer() async throws {
        let server = ReaderServer()
        _ = await server.reader.refresh(previous: nil, now: Date(timeIntervalSince1970: 1_800_000_000), calendar: Calendar(identifier: .gregorian))
        #expect(server.requests.count > 5)
        #expect(agents(server.requests) == generic)
    }
}
