import Foundation

/// Credenciales del cliente «Desktop app» que la persona descarga de Google Cloud.
public struct ClientFile: Codable, Sendable, Equatable {
    public let clientID: String
    public let clientSecret: String?

    public init(clientID: String, clientSecret: String?) {
        self.clientID = clientID
        self.clientSecret = clientSecret
    }

    public enum Failure: Error, Equatable, LocalizedError {
        case unreadable, notClientFile, webClient, serviceAccount

        public var errorDescription: String? {
            switch self {
            case .unreadable: "No he podido leer el archivo."
            case .notClientFile: "Este archivo no es el de un cliente de Google. Descarga el JSON de un cliente «Desktop app»."
            case .webClient: "Este archivo es de un cliente de tipo «Web application». Crea uno de tipo «Desktop app» y descarga su JSON."
            case .serviceAccount: "Este archivo es de una cuenta de servicio. Crea un cliente OAuth de tipo «Desktop app» y descarga su JSON."
            }
        }
    }

    /// Las direcciones de Google que trae el archivo se ignoran a propósito: un archivo manipulado no puede desviar los tokens.
    public init(data: Data) throws {
        struct Keys: Decodable { let client_id: String?; let client_secret: String? }
        struct File: Decodable { let installed: Keys?; let web: Keys?; let type: String? }
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { throw Failure.notClientFile }
        if file.installed == nil, file.web != nil { throw Failure.webClient }
        if file.type == "service_account" { throw Failure.serviceAccount }
        guard let id = file.installed?.client_id, !id.isEmpty else { throw Failure.notClientFile }
        let secret = file.installed?.client_secret
        self.init(clientID: id, clientSecret: secret?.isEmpty == false ? secret : nil)
    }

    public init(contentsOf url: URL) throws {
        // Con sandbox, un archivo elegido por la persona puede necesitar abrir el acceso.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let handle = try? FileHandle(forReadingFrom: url) else { throw Failure.unreadable }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 64 * 1024 + 1) else { throw Failure.unreadable }
        guard data.count <= 64 * 1024 else { throw Failure.notClientFile }
        try self.init(data: data)
    }
}
