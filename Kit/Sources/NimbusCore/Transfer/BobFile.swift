import CryptoKit
import Foundation

/// La clave de un traspaso. Es nueva cada vez y solo va en el QR, nunca dentro del archivo.
public struct TransferKey: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let bytes: Data
    static let size = 32
    public static let prefix = "BOB0:"

    public init() { bytes = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) } }

    /// Lo leído en el QR.
    public init(code: String) throws {
        let text = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard text.hasPrefix(Self.prefix), let data = Base32.decode(text.dropFirst(Self.prefix.count)), data.count == Self.size else {
            throw TransferError.badCode
        }
        bytes = data
    }

    /// Lo que se dibuja en el QR.
    public var code: String { Self.prefix + Base32.encode(bytes) }
    public var description: String { Self.prefix + "••••" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// Lo que va dentro de un `.bob0`. Es una lista cerrada: lo que no está aquí no viaja. Ni permisos de Google,
/// ni el archivo «Desktop», ni lo leído, ni borradores, ni el gasto de la IA.
public struct TransferPackage: Codable, Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// Distingue un traspaso de otro, para no abrir dos veces el mismo.
    public var id: UUID
    public var created: Date
    /// La clave común de los dos aparatos, para el futuro igualado. No es la del QR.
    public var commonKey: Data
    /// La dirección de la cuenta: de quién es lo que viaja.
    public var account: String?
    /// El identificador del cliente de Google de tipo iOS.
    public var iosClientID: String?
    public var city: SavedPlace?
    /// El proveedor de IA elegido y lo que se le deja ver, tal como los guarda la app.
    public var aiSettings: Data?
    /// Solo si la persona marca «Llevar también la clave de la IA».
    public var aiKey: String?
    public var shared: SharedState

    // Lleva dos claves dentro: ni una prueba que falle puede enseñarlas.
    public var description: String { "Traspaso \(id)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }

    public static func newCommonKey() -> Data { SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) } }
}

public enum TransferError: Error, Equatable, LocalizedError {
    case notBobFile, truncated, wrongKey, futureVersion, alreadyReceived, otherAccount, tooBig, damaged, badCode

    public var errorDescription: String? {
        switch self {
        case .notBobFile: "Ese archivo no es de Bob-0."
        case .truncated: "El archivo ha llegado a medias. Mándalo otra vez."
        case .wrongKey: "Ese código no abre este archivo. Usa el que sale ahora en el otro aparato."
        case .futureVersion: "El archivo viene de una versión más nueva de Bob-0. Actualiza esta."
        case .alreadyReceived: "Este archivo ya está abierto aquí."
        case .otherAccount: "Este archivo es de otra cuenta de Google. Aquí no lo abro."
        case .tooBig: "El archivo es demasiado grande para ser de Bob-0."
        case .damaged: "No he entendido lo que trae el archivo."
        case .badCode: "Ese código no es de Bob-0."
        }
    }
}

/// El archivo: «BOB0», la versión, el largo de lo cifrado y lo cifrado con AES-256 GCM. La cabecera va firmada.
public enum BobFile {
    public static let fileExtension = "bob0"
    static let magic = Data("BOB0".utf8)
    static let version: UInt8 = 1
    static let headerSize = 9
    /// Un plan grande ocupa unos kilobytes: con esto sobra.
    public static let maximumSize = 4 * 1024 * 1024

    public static func seal(_ package: TransferPackage, with key: TransferKey) throws -> Data {
        let plain = try JSONEncoder().encode(package)
        // Nonce y sello de GCM: 12 y 16 bytes.
        let length = plain.count + 28
        guard headerSize + length <= maximumSize else { throw TransferError.tooBig }
        var header = magic
        header.append(version)
        withUnsafeBytes(of: UInt32(length).bigEndian) { header.append(contentsOf: $0) }
        let box = try AES.GCM.seal(plain, using: SymmetricKey(data: key.bytes), authenticating: header)
        guard let sealed = box.combined else { throw TransferError.damaged }
        return header + sealed
    }

    public static func open(_ data: Data, with key: TransferKey) throws -> TransferPackage {
        guard data.count <= maximumSize else { throw TransferError.tooBig }
        let data = Data(data)
        guard !data.isEmpty, data.prefix(magic.count) == magic.prefix(data.count) else { throw TransferError.notBobFile }
        // La versión se mira antes que nada más: otra puede ordenar el resto a su manera.
        guard data.count > magic.count else { throw TransferError.truncated }
        let found = data[magic.count]
        if found > version { throw TransferError.futureVersion }
        guard found == version else { throw TransferError.notBobFile }
        guard data.count >= headerSize else { throw TransferError.truncated }
        let length = data[5..<headerSize].reduce(0) { $0 << 8 | Int($1) }
        guard length <= maximumSize - headerSize else { throw TransferError.tooBig }
        let body = data.dropFirst(headerSize)
        if body.count < length { throw TransferError.truncated }
        guard body.count == length else { throw TransferError.damaged }
        let plain: Data
        do {
            plain = try AES.GCM.open(AES.GCM.SealedBox(combined: body), using: SymmetricKey(data: key.bytes),
                                     authenticating: data.prefix(headerSize))
        } catch { throw TransferError.wrongKey }
        guard let package = try? JSONDecoder().decode(TransferPackage.self, from: plain) else { throw TransferError.damaged }
        return package
    }

    /// Nunca lee más que el tope, mida lo que mida el archivo.
    public static func read(_ url: URL, with key: TransferKey) throws -> TransferPackage {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= maximumSize, let piece = try handle.read(upToCount: maximumSize + 1 - data.count), !piece.isEmpty { data += piece }
        return try open(data, with: key)
    }
}

extension FileStore {
    /// Lo de este aparato, listo para mandar. `aiKey` solo se llama, y la clave solo viaja, si `includesAIKey`.
    public func transferPackage(commonKey: Data, account: String? = nil, iosClientID: String? = nil, city: SavedPlace? = nil,
                                aiSettings: Data? = nil, includesAIKey: Bool = false,
                                aiKey: () throws -> String? = { nil }) rethrows -> TransferPackage {
        TransferPackage(id: UUID(), created: now(), commonKey: commonKey, account: account ?? loadWork().owner, iosClientID: iosClientID, city: city,
                        aiSettings: aiSettings, aiKey: includesAIKey ? try aiKey() : nil, shared: sharedState())
    }

    func sharedState() -> SharedState { SharedState(settings: loadSettings(), work: loadWork(), ledger: loadLedger()) }

    public func hasReceived(_ package: TransferPackage) -> Bool { loadLedger().received.contains(package.id) }

    /// Junta lo que llega con lo de aquí y lo guarda. Quien tenga ajustes o cuaderno en memoria tiene que volver a leerlos.
    public func receive(_ package: TransferPackage) throws {
        var ledger = loadLedger()
        guard !ledger.received.contains(package.id) else { throw TransferError.alreadyReceived }
        var settings = loadSettings(), work = loadWork()
        // Lo de una cuenta no se mezcla con lo de otra. Sin dueño todavía, se queda el que viene.
        if let account = package.account {
            if let owner = work.owner, owner.caseInsensitiveCompare(account) != .orderedSame { throw TransferError.otherAccount }
            work.owner = account
        }
        let joined = SharedState(settings: settings, work: work, ledger: ledger).joined(with: package.shared, now: now())
        joined.apply(to: &settings, work: &work)
        ledger.stamps = joined.stamps()
        ledger.received = Array((ledger.received + [package.id]).suffix(SyncLedger.maximumReceived))
        try replace(settings: settings, work: work, ledger: ledger)
    }
}

/// Base32 sin relleno (RFC 4648): solo mayúsculas y cifras, que el QR guarda apretadas.
enum Base32 {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)

    static func encode(_ data: Data) -> String {
        var out: [UInt8] = [], buffer = 0, bits = 0
        for byte in data {
            buffer = buffer << 8 | Int(byte)
            bits += 8
            while bits >= 5 { bits -= 5; out.append(alphabet[buffer >> bits & 31]) }
            buffer &= (1 << bits) - 1
        }
        if bits > 0 { out.append(alphabet[buffer << (5 - bits) & 31]) }
        return String(decoding: out, as: UTF8.self)
    }

    static func decode(_ text: Substring) -> Data? {
        var out = Data(), buffer = 0, bits = 0
        for character in text.utf8 {
            guard let value = alphabet.firstIndex(of: character) else { return nil }
            buffer = buffer << 5 | value
            bits += 5
            if bits >= 8 { bits -= 8; out.append(UInt8(buffer >> bits & 255)) }
            buffer &= (1 << bits) - 1
        }
        return out
    }
}
