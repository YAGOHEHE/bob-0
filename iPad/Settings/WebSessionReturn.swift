import AuthenticationServices
import NimbusGoogle
import UIKit

/// La vuelta de Google en el iPad: la sesión web del sistema, que comparte las cookies de Safari y entrega la
/// dirección solo a la app que la abrió.
@MainActor final class WebSessionReturn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?
    private var waiting: CheckedContinuation<URL, any Error>?

    static let open: GoogleAuth.WebSession = { url, scheme in
        try await WebSessionReturn().run(url, scheme: scheme)
    }

    private func run(_ url: URL, scheme: String) async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard !Task.isCancelled else { return continuation.resume(throwing: GoogleError.cancelled) }
                waiting = continuation
                let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { @Sendable back, error in
                    let closed = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
                    let result: Result<URL, any Error> = back.map { .success($0) } ?? .failure(closed ? GoogleError.cancelled : GoogleError.badResponse)
                    Task { @MainActor in self.finish(result) }
                }
                session.presentationContextProvider = self
                self.session = session
                if !session.start() { finish(.failure(GoogleError.badResponse)) }
            }
        } onCancel: {
            Task { @MainActor in
                self.session?.cancel()
                self.finish(.failure(GoogleError.cancelled))
            }
        }
    }

    /// Contesta una sola vez: al cancelar, o si no llega a abrirse, el sistema puede avisar además por su lado o no avisar.
    private func finish(_ result: Result<URL, any Error>) {
        waiting?.resume(with: result)
        waiting = nil
        session = nil
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first.map { ASPresentationAnchor(windowScene: $0) } ?? ASPresentationAnchor()
        }
    }
}
