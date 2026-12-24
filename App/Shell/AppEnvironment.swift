import AppKit
import NimbusAI
import NimbusCore
import NimbusGoogle
import NimbusWeather
import ServiceManagement
import WidgetKit

/// Lo que AppModel necesita del permiso de Google. Detrás de un protocolo para probarlo sin red ni llavero.
protocol AuthControlling: Sendable {
    var hasClientFile: Bool { get }
    func importClientFile(_ url: URL) throws
    func state() async throws -> GoogleAuth.State
    func connect() async throws -> Set<GoogleScope>
    func disconnect() async throws -> Bool
    /// Pide además el permiso de enviar. Si no se concede, lanza y todo sigue como estaba.
    func authorizeSending() async throws
    /// Falso si quedaba un permiso de otro archivo y Google no ha confirmado la retirada.
    func retireForeignSession() async -> Bool
    func accountAddress() async -> String?
}

extension AuthControlling {
    func authorizeSending() async throws { throw GoogleError.notConnected }
    func retireForeignSession() async -> Bool { true }
    func accountAddress() async -> String? { nil }
}

extension GoogleAuth: AuthControlling {}

/// Todo lo que AppModel toca fuera de sí mismo.
@MainActor struct AppEnvironment {
    /// Ajustes, foto y avisos ya dados. Nil: no se guarda nada.
    var store: FileStore?
    /// La carpeta que también ven los widgets. Solo se escribe lo que enseñan.
    var widgetStore: FileStore?
    var auth: any AuthControlling
    var reader: any GoogleReading
    /// Quien envía las respuestas. Nil: no se puede enviar.
    var replySender: (any ReplySending)?
    /// El reloj de los 5 s para deshacer.
    var replyClock = ReplyClock.live
    /// Qué IA se usa, qué puede leer y lo gastado. Una sola instancia, para que Ajustes y las preguntas vean lo mismo.
    var aiStore = AIStore(directory: nil)
    var aiKeys: any AIKeyStoring = MemoryAIKeys()
    /// Busca ciudades. La previsión se pide solo a través de `weatherStore`, que es quien cuenta la media hora.
    var weatherReader: any WeatherReading = InertWeather()
    var weatherStore = WeatherStore(directory: nil, reader: InertWeather())
    /// Ubicación automática o ciudad elegida. Recibe la ciudad que ya hubiera. Por defecto no toca la ubicación ni la red.
    var makePlaceKeeper: @MainActor (WeatherPlace?) -> PlaceKeeper = {
        PlaceKeeper(directory: nil, previous: $0, location: InertLocation(), naming: InertNaming())
    }
    /// El aviso de permiso de ubicación solo sale con la app delante.
    var bringToFront: () -> Void = {}
    var now: () -> Date = { Date() }
    var calendar: () -> Calendar = { .autoupdatingCurrent }
    var showNotice: (Notice, @escaping (Notice.Action) -> Void) async -> NoticeOutcome = { _, _ in .notShown }
    var dismissNotice: () -> Void = {}
    var setNoticeOutlet: (NoticeOutlet) -> Void = { _ in }
    /// La mascota también da avisos, y mira cuando salen por Atoll.
    var connectMascot: (MascotController) -> Void = { _ in }
    var atollStatus: () -> AtollStatus = { .closed }
    /// Quita de Atoll lo que dejara una vez anterior.
    var sweepNotices: () async -> Void = {}
    /// Al salir: que no se quede nada puesto en Atoll.
    var leaveNotices: () -> Void = {}
    var reloadWidgets: (Set<WidgetKind>) -> Void = { _ in }
    /// Espera antes de escribir el archivo de los widgets, para no recargarlos a cada tecla.
    var widgetDelay: Duration = .zero
    /// Lo que se espera a la lectura antes de saludar.
    var greetingPatience: Duration = .seconds(8)
    /// Nil: no se sabe, y el ajuste se deja como está.
    var loginItemEnabled: () -> Bool? = { nil }
    var setLoginItem: (Bool) throws -> Void = { _ in }
    var openURL: (URL) -> Void = { _ in }
    var isScreenLocked: () -> Bool = { false }
    /// Segundos desde la última tecla o movimiento.
    var idleSeconds: () -> TimeInterval = { 0 }
    /// Temporizadores, detector de vuelta y avisos del sistema.
    var watchesSystem = false

    // Lo que usa la ventana.
    var boards: any BoardMaking = BoardMaker()
    /// Lo decidido en la app. Nil: solo en memoria.
    var workStore: (any WorkStoring)?
    /// Cuándo se vio la ventana por última vez, para saludar al abrirla.
    var loadWindowSeen: () -> Date? = { nil }
    var saveWindowSeen: (Date) -> Void = { _ in }
    /// Ya se ha dicho que las reservas se quedan en la app.
    var reserveNoticeSaid: () -> Bool = { false }
    var markReserveNoticeSaid: () -> Void = {}
    var toastDuration: Duration = .seconds(5)
    /// Lo que tiene que pasar entre el aviso de «va a otra dirección» y la pulsación que lo confirma: dos seguidas no lo han leído.
    var confirmPause: TimeInterval = 0

    /// No toca disco, llavero, red ni pantalla. Para `--render`.
    static var inert: AppEnvironment { AppEnvironment(auth: InertAuth(), reader: InertReader()) }

    static func live() -> AppEnvironment {
        let auth = GoogleAuth(openBrowser: { url in await MainActor.run { NSWorkspace.shared.open(url) } })
        let atoll = AtollPresenter()
        let router = NoticeRouter(atoll: atoll, own: NotchPresenter())
        var env = AppEnvironment(auth: auth, reader: GoogleReader(tokens: auth))
        env.replySender = MailSender(tokens: auth)
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let folder = support?.appendingPathComponent("Nimbus", isDirectory: true)
        env.store = folder.map { FileStore(directory: $0) }
        env.aiStore = AIStore(directory: folder)
        env.workStore = env.store
        let defaults = UserDefaults.standard
        env.loadWindowSeen = { defaults.object(forKey: "windowSeen") as? Date }
        env.saveWindowSeen = { defaults.set($0, forKey: "windowSeen") }
        env.reserveNoticeSaid = { defaults.bool(forKey: "reserveNoticeSaid") }
        env.markReserveNoticeSaid = { defaults.set(true, forKey: "reserveNoticeSaid") }
        env.aiKeys = SystemAIKeys()
        let weather = WeatherReader()
        env.weatherReader = weather
        env.weatherStore = WeatherStore(directory: folder, reader: weather)
        env.makePlaceKeeper = { PlaceKeeper(directory: folder, previous: $0) }
        env.bringToFront = { NSApp.activate() }
        // Sin firma el grupo no lleva equipo delante: no hay widgets, y abrir la carpeta haría que macOS preguntase.
        if let group = Bundle.main.object(forInfoDictionaryKey: "NimbusGroup") as? String, !group.isEmpty, group != "local.nimbus",
           let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            env.widgetStore = FileStore(directory: folder)
        }
        env.showNotice = { await router.show($0, onAction: $1) }
        env.dismissNotice = { router.dismiss() }
        env.setNoticeOutlet = { router.outlet = $0 }
        env.connectMascot = { mascot in
            router.showMascot = { await mascot.say($0, onAction: $1) }
            router.dismissMascot = { mascot.dismiss() }
            atoll.onPresented = { mascot.glance(for: 5) }
        }
        env.atollStatus = {
            AtollStatus(running: !NSRunningApplication.runningApplications(withBundleIdentifier: "com.Ebullioscopic.Atoll").isEmpty, trouble: atoll.trouble)
        }
        env.sweepNotices = { await atoll.sweep() }
        // Dura lo que la app: no hace falta guardar el observador.
        _ = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { note in
            guard (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == AtollEnvironment.atollID else { return }
            MainActor.assumeIsolated { _ = Task { await atoll.launched() } }
        }
        env.leaveNotices = { atoll.leave() }
        env.reloadWidgets = { kinds in kinds.forEach { WidgetCenter.shared.reloadTimelines(ofKind: $0.rawValue) } }
        env.widgetDelay = .seconds(2)
        env.confirmPause = 0.8
        env.loginItemEnabled = {
            let status = SMAppService.mainApp.status
            return status == .enabled || status == .requiresApproval
        }
        env.setLoginItem = { on in
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        }
        env.openURL = { NSWorkspace.shared.open($0) }
        env.isScreenLocked = { SessionState.isScreenLocked }
        env.idleSeconds = { SessionState.idleSeconds }
        env.watchesSystem = true
        return env
    }
}

private struct InertAuth: AuthControlling {
    var hasClientFile: Bool { false }
    func importClientFile(_ url: URL) throws {}
    func state() async throws -> GoogleAuth.State { .notConnected }
    func connect() async throws -> Set<GoogleScope> { throw GoogleError.cancelled }
    func disconnect() async throws -> Bool { true }
}

/// Sin red: ni encuentra ciudades ni lee nada.
struct InertWeather: WeatherReading {
    func search(_ text: String) async throws -> [WeatherPlace] { [] }
    func forecast(for place: WeatherPlace, now: Date) async throws -> Forecast { throw WeatherError.offline }
}

/// Sin CoreLocation: nunca pide permiso ni ubica.
private final class InertLocation: LocationProvider {
    let status = LocationStatus.notAsked
    let isAuthorized = false
    var onPermissionChange: (() -> Void)?
    func locate(askingPermission: Bool) async throws -> Coordinate { throw LocationError.unavailable }
    func cancel() {}
}

private struct InertNaming: PlaceNaming {
    func name(for coordinate: Coordinate) async throws -> PlaceName { throw LocationError.unavailable }
}

private struct InertReader: GoogleReading {
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot { previous ?? Snapshot(generatedAt: now) }
}
