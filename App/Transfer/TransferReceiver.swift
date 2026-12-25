import Foundation
import NimbusAI
import NimbusCore
import NimbusWeather

/// Pone en este aparato lo que trae un `.bob0`: lo junta con lo que haya y hace que la app lo vuelva a leer.
@MainActor struct TransferReceiver {
    var model: AppModel
    var window: WindowModel
    var keys = TransferKeys()
    /// El identificador de Google de tipo iOS: quien lleva la entrada en Google lo guarda donde lo lee.
    var importClientID: (String) -> Void = { _ in }
    /// Trae lo pulsado en los widgets que la app aún no ha apuntado.
    var collectPresses: () -> Void = {}

    /// `keepsAIKey`: falso si la persona no quiere guardar la clave aquí.
    func apply(_ package: TransferPackage, keepsAIKey: Bool = true) async throws {
        guard let store = model.environment.store else { throw TransferError.damaged }
        // Con otra cuenta conectada, lo traído se borraría al siguiente arranque.
        // Y lo que `receive` rechazaría se dice antes de tocar nada: ni el ejemplo se quita.
        if let mine = model.accountAddress ?? store.loadWork().owner, let theirs = package.account, mine.caseInsensitiveCompare(theirs) != .orderedSame {
            throw TransferError.otherAccount
        }
        guard !store.hasReceived(package) else { throw TransferError.alreadyReceived }
        // Con el ejemplo puesto, los cursos de verdad están aparte: se vuelve a ellos antes de juntar.
        model.hideSample()
        // Apuntada después de juntar, una lección hecha en los dos aparatos contaría dos veces.
        collectPresses()
        // Sin esperar a nada entre guardar y releer: lo de memoria pisaría lo recibido. También si se ha quedado a medias.
        do {
            defer { model.reloadStored(); window.reloadBook() }
            try store.receive(package)
        }
        try? keys.keep(package.commonKey)
        if let id = package.iosClientID {
            model.settings.pad.clientID = id
            importClientID(id)
        }
        applyAI(package, keepsKey: keepsAIKey)
        // La ciudad, solo si aquí no se ha elegido ninguna.
        if let city = package.city, model.placeChoice.manual == nil, model.placeChoice.mode == .manual {
            await model.chooseCity(WeatherPlace(name: city.name, region: city.region, country: city.country, latitude: city.latitude,
                                                longitude: city.longitude, timeZone: city.timeZone))
        }
    }

    /// La IA elegida y su clave. Si aquí ya hay una clave puesta y no llega otra, no se toca nada.
    private func applyAI(_ package: TransferPackage, keepsKey: Bool) {
        guard let data = package.aiSettings, let config = try? JSONDecoder().decode(AIConfig.self, from: data) else { return }
        let env = model.environment
        let sent = keepsKey ? package.aiKey.flatMap { try? APIKey($0) } : nil
        if sent == nil, (try? env.aiKeys.key(for: env.aiStore.config.provider)) != nil { return }
        if let sent { try? env.aiKeys.save(sent, for: config.provider) }
        model.aiSettings.config = config
        model.aiSettings.reread()
    }
}
