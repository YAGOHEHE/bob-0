import Foundation

/// Guarda en disco la foto, los ajustes y lo ya avisado. Escritura atómica y permisos 0600.
public protocol Storing: Sendable {
    func loadSnapshot() -> Snapshot?
    func save(_ s: Snapshot) throws
    func loadSettings() -> AppSettings
    func save(_ s: AppSettings) throws
    func loadShownNotices() -> Set<String>
    func saveShownNotices(_ ids: Set<String>) throws
    /// Lo decidido en la app. Vacío si no hay nada guardado.
    func loadWork() -> WorkBook
    func save(_ w: WorkBook) throws
    /// Borra lo leído de las cuentas. Conserva los ajustes.
    func eraseAccountData() throws
}

// Para que un almacén de pruebas que no guarda el trabajo siga valiendo.
public extension Storing {
    func loadWork() -> WorkBook { WorkBook() }
    func save(_ w: WorkBook) throws {}
}
