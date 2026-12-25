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
        /// El identificador pegado en el iPad.
        case emptyID, secretPasted, notClientID

        public var errorDescription: String? {
            switch self {
            case .emptyID: "No has pegado nada."
            case .secretPasted: "Eso es la clave secreta. Copia el «Client ID», que es el otro."
            case .notClientID: "El identificador acaba en .apps.googleusercontent.com. Cópialo entero."
            case .unreadable: "No he podido leer el archivo."
            case .notClientFile: "Este archivo no es el de un cliente de Google. Descarga el JSON de un cliente «Desktop app»."
            case .webClient: "Este archivo es de un cliente de tipo «Web application». Crea uno de tipo «Desktop app» y descarga su JSON."
            case .serviceAccount: "Este archivo es de una cuenta de servicio. Crea un cliente OAuth de tipo «Desktop app» y descarga su JSON."
            }
        }
    }

    private static let idSuffix = ".apps.googleusercontent.com"
    private static let schemePrefix = "com.googleusercontent.apps."

    /// El cliente de tipo iOS es solo su identificador, sin clave secreta. Admite también la forma del revés,
    /// que Google enseña como «iOS URL scheme».
    public static func iOS(pasted text: String) throws -> ClientFile {
        var id = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'«»")))
        guard !id.isEmpty else { throw Failure.emptyID }
        if id.hasPrefix("GOCSPX-") { throw Failure.secretPasted }
        if id.hasPrefix(schemePrefix) { id = id.dropFirst(schemePrefix.count) + idSuffix }
        guard id.hasSuffix(idSuffix), id.utf8.count <= 200 else { throw Failure.notClientID }
        let name = id.dropLast(idSuffix.count)
        // Solo lo que admite un esquema de dirección, que es por donde vuelve Google.
        guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { throw Failure.notClientID }
        return ClientFile(clientID: id, clientSecret: nil)
    }

    /// El esquema por el que Google devuelve a la app. Nil si el identificador no tiene la forma de Google.
    var callbackScheme: String? {
        clientID.hasSuffix(Self.idSuffix) ? Self.schemePrefix + clientID.dropLast(Self.idSuffix.count) : nil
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
