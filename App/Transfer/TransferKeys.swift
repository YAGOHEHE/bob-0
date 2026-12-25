import Foundation
import NimbusCore
import NimbusGoogle

/// La clave común de los dos aparatos, la del futuro igualado. La del QR no se guarda: solo vale para un archivo.
struct TransferKeys: Sendable {
    static let account = "commonKey"
    var keychain: any KeychainStoring = SystemKeychain(service: "local.nimbus.app.transfer")

    /// La que hubiera, o una nueva.
    func common() throws -> Data {
        if let key = try keychain.read(Self.account), key.count == 32 { return key }
        return try renew()
    }

    /// Con el iPad perdido: la de antes deja de valer.
    @discardableResult func renew() throws -> Data {
        let key = TransferPackage.newCommonKey()
        try keychain.write(key, account: Self.account)
        return key
    }

    func forget() throws { try keychain.delete(Self.account) }

    /// La que llega del Mac.
    func keep(_ key: Data) throws { try keychain.write(key, account: Self.account) }
}
