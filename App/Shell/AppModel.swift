import Foundation
import NimbusCore
import NimbusGoogle
import NimbusWeather
import Observation
import notify

/// Estado único de la app. La ventana, los ajustes y la muesca leen de aquí y piden cambios aquí; nadie más toca disco ni red.
@MainActor @Observable final class AppModel {
    enum Connection: Equatable { case notConnected, connecting, connected, needsReconnect }
    static let keychainProblem = "No he podido usar el llavero."
    static let permissionsURL = URL(string: "https://myaccount.google.com/permissions")!
    private(set) var snapshot: Snapshot?
    private(set) var plan: DayPlan?
    private(set) var isRefreshing = false
    private(set) var connection: Connection = .notConnected
    /// Aún no se sabe si hay cuenta: el llavero no ha contestado o ha fallado. Entonces `connection` no dice nada.
    private(set) var connectionIsUnknown = true
    /// La dirección de la cuenta conectada, si se sabe.
    private(set) var accountAddress: String?
    /// Error de conexión para mostrar, en español. Nil si no hay.
    private(set) var connectionError: String?
    /// Falso hasta que la persona elige el archivo de credenciales de su proyecto de Google.
    private(set) var hasClientFile = false
    /// Ciudad, última previsión buena y por qué falló el último intento.
    private(set) var weather = WeatherState()
    /// El tiempo de los eventos de hoy que quedan, por el id del evento.
    private(set) var eventWeather: [DayEvent.ID: EventWeather] = [:]
    /// Ubicación automática o ciudad elegida: copia de lo que sabe `PlaceKeeper`.
    private(set) var placeChoice = PlaceChoice()
    private(set) var locationStatus = LocationStatus.notAsked
    private(set) var isLocating = false
    var settings = AppSettings() { didSet { if settings != oldValue { settingsChanged() } } }

    /// El curso recién añadido desde Cursos: Ajustes se abre en sus lecciones y lo olvida.
    @ObservationIgnored var courseToFill: Course.ID?
    /// Cursos con una lección apuntada en esta sesión, que aún se puede deshacer.
    var undoableCourses: Set<Course.ID> { Set(lessons.filter { $0.value > 0 }.keys) }

    /// Las ventanas las pone quien arranca la app.
    @ObservationIgnored var onOpenWindow: () -> Void = {}
    @ObservationIgnored var onOpenSettings: (SettingsTab?) -> Void = { _ in }
    @ObservationIgnored var onOpenGuide: (GuideSection) -> Void = { _ in }
    /// «Ver cómo», en el aviso de que la app caduca. Solo el iPad.
    @ObservationIgnored var onShowRenewal: () -> Void = {}
    /// Al arrancar sin cuenta: la app solo es un icono en la barra y hay que enseñar por dónde se empieza.
    @ObservationIgnored var onNeedsSetup: () -> Void = {}
    /// Se ha desconectado o es otra cuenta: lo decidido sobre la anterior se borra.
    @ObservationIgnored var onAccountForgotten: () -> Void = {}
    /// Solo con `keepsWorkWithoutAccount`: ya se sabe qué cuenta está conectada.
    @ObservationIgnored var onAccountKnown: (String) -> Void = { _ in }
    /// Con la ventana delante el saludo se da dentro, no en la muesca.
    @ObservationIgnored var isWindowInFront: () -> Bool = { false }
    @ObservationIgnored var onGreetInWindow: (Greeting) -> Void = { _ in }
    /// Quita lo que la persona ya ha resuelto en la ventana, para no avisar de ello.
    @ObservationIgnored var trimForNotices: (Snapshot) -> Snapshot = { $0 }
    /// Lo decidido en la ventana que está en uso (el del ejemplo, con el ejemplo), para los widgets.
    @ObservationIgnored var workBook: () -> WorkBook = { WorkBook() }
    /// Un widget ha sumado una sesión o una lección: la ventana cierra la que estuviera en marcha.
    @ObservationIgnored var onPressCounted: @MainActor (WidgetAction) -> Void = { _ in }
    /// Lo decidido en la ventana ha cambiado. En el iPad rehace los avisos puestos.
    @ObservationIgnored var onWorkChanged: () -> Void = {}
    /// Al acabar de arrancar, cuando ya se sabe si hay cuenta.
    @ObservationIgnored var onStarted: () -> Void = {}
    /// Con la ventana a la vista no hace falta avisar.
    @ObservationIgnored var isWindowInSight = false { didSet { if isWindowInSight { env.dismissNotice() } } }

    @ObservationIgnored private var env: AppEnvironment
    /// Para la ventana, que usa el mismo reloj y el mismo disco.
    var environment: AppEnvironment { env }
    var isStarted: Bool { isLoaded }
    /// Se crea al abrir los ajustes: hasta entonces no se toca el llavero de la IA.
    @ObservationIgnored private(set) lazy var aiSettings = AISettingsModel(store: env.aiStore, keys: env.aiKeys)
    @ObservationIgnored private let planner = DayPlanner()
    @ObservationIgnored private let decider = NoticeDecider()
    private var lessons: [Course.ID: Int] = [:]

    /// Falso hasta que se ha leído el disco y el llavero: antes no se guarda nada encima.
    @ObservationIgnored private var isLoaded = false
    /// Los ajustes recién leídos: lo que cambie antes de `isLoaded` se guarda al acabar de arrancar.
    @ObservationIgnored private var loadedSettings = AppSettings()
    /// Cambia al conectar o desconectar: lo que estuviera en marcha ya no vale.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var lastRefresh: Date?
    @ObservationIgnored private var connectTask: Task<Set<GoogleScope>, Error>?
    @ObservationIgnored private var disconnectTask: Task<Void, Never>?

    // Mientras se ve el ejemplo, lo de verdad queda aparte y no se pisa.
    @ObservationIgnored private var isSampling = false
    @ObservationIgnored private var realSnapshot: Snapshot?
    @ObservationIgnored private var realCourses: [Course] = []

    @ObservationIgnored private var shownNotices: Set<String> = []
    @ObservationIgnored private var lastNotice: Date?
    @ObservationIgnored private(set) var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var isGreeting = false
    /// El aviso de salir que acabó solo: su cuenta atrás puede seguir puesta.
    @ObservationIgnored private var countdown: String?
    /// Hay uno de prueba saliendo: el botón espera.
    private(set) var isTryingNotice = false
    static let tryNoticeID = "try"
    /// De qué tipo es el aviso que está saliendo, mientras `noticeTask` no es nil.
    @ObservationIgnored private var showingKind: Notice.Kind?
    /// La última lectura del tiempo pedida: lo que llegue de una anterior ya no pinta nada.
    @ObservationIgnored private var weatherTurn = 0
    @ObservationIgnored private var keeper: PlaceKeeper?
    @ObservationIgnored private var locatingTurn = 0
    /// El Mac ha vuelto del reposo y aún no se ha ubicado desde entonces.
    @ObservationIgnored private var pendingWake = false

    /// Nil sin carpeta compartida.
    @ObservationIgnored private(set) var widgets: WidgetPublisher?
    @ObservationIgnored private var appliedLaunchAtLogin = false

    // Los pone `watchSystem()`, que cada sistema escribe en su archivo (`AppModel+Mac`, `AppModel+iPad`).
    @ObservationIgnored var timer: Timer?
    #if os(macOS)
    @ObservationIgnored var watcher: ReturnWatcher?
    #endif
    @ObservationIgnored var observers: [NSObjectProtocol] = []

    init(environment: AppEnvironment) { env = environment }

    /// Solo para dibujar estados sin disco ni red.
    init(testing snapshot: Snapshot?, plan: DayPlan?, settings: AppSettings, connection: Connection, connectionError: String?, hasClientFile: Bool, isRefreshing: Bool,
         connectionIsUnknown: Bool = false, accountAddress: String? = nil, weather: WeatherState = WeatherState(),
         placeChoice: PlaceChoice? = nil, locationStatus: LocationStatus = .notAsked, isLocating: Bool = false, environment: AppEnvironment? = nil) {
        env = environment ?? .inert
        self.weather = weather
        self.placeChoice = placeChoice ?? PlaceChoice(manual: weather.place)
        self.locationStatus = locationStatus; self.isLocating = isLocating
        self.connectionIsUnknown = connectionIsUnknown; self.accountAddress = accountAddress
        self.snapshot = snapshot; self.plan = plan; self.settings = settings; self.connection = connection
        self.connectionError = connectionError; self.hasClientFile = hasClientFile; self.isRefreshing = isRefreshing
        matchWeather()
    }

    // MARK: Arranque

    func start() {
        guard !isLoaded, load() else { return }
        Task { await finishStarting() }
    }

    /// Lo que se lee del disco, sin esperar: la ventana tiene algo que enseñar desde el primer momento.
    private func load() -> Bool {
        if let store = env.store {
            settings = store.loadSettings()
            env.setNoticeOutlet(settings.noticeOutlet)
            shownNotices = store.loadShownNotices()
            let saved = store.loadSnapshot()
            snapshot = saved?.isSample == true ? nil : saved
        }
        widgets = env.widgetStore.map { WidgetPublisher(store: $0, delay: env.widgetDelay, now: env.now(), reload: env.reloadWidgets) }
        if let enabled = env.loginItemEnabled() {
            appliedLaunchAtLogin = enabled
            settings.launchAtLogin = enabled
        } else {
            appliedLaunchAtLogin = settings.launchAtLogin
        }
        hasClientFile = env.auth.hasClientFile
        loadedSettings = settings
        return true
    }

    /// Lo que necesita esperar al llavero. Separado para que las pruebas puedan aguardarlo.
    func finishStarting() async {
        // Antes de poder avisar: si no, la limpieza podría llevarse un aviso nuevo.
        let sweeping = Task { await env.sweepNotices() }
        await syncConnection()
        await sweeping.value
        isLoaded = true
        if settings != loadedSettings { settingsChanged() }
        applyWidgetPresses()
        recompute()
        onStarted()
        if env.watchesSystem { watchSystem() }
        if !connectionIsUnknown && connection == .notConnected && !isSampling { onNeedsSetup() }
        // A la vez que Google: ninguna de las dos lecturas espera a la otra.
        async let weather: Void = refreshWeather()
        await refresh()
        await weather
    }

    /// Para las pruebas: lee y arranca de una vez.
    func startAndWait() async {
        guard !isLoaded, load() else { return }
        await finishStarting()
    }

    /// Cada minuto, mientras la app esté en marcha.
    func startClock() {
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { _ = Task { await self?.tick() } } }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Lo que se pulsa en un widget con la app en marcha.
    func watchWidgetPresses() {
        var token: Int32 = 0
        // Dura lo que la app. No lleva nada dentro: solo dice que mire la carpeta.
        notify_register_dispatch(WidgetInbox.notification, &token, .main) { [weak self] _ in MainActor.assumeIsolated { self?.applyWidgetPresses() } }
    }

    // MARK: Reloj

    /// Cada minuto: se recalcula el día y, si toca, se vuelve a leer.
    func tick() async {
        let now = env.now()
        if isSampling, let s = snapshot, !env.calendar().isDate(s.generatedAt, inSameDayAs: now) {
            snapshot = SampleData.snapshot(now: now, calendar: env.calendar())
        }
        if connectionIsUnknown { await syncConnection() }
        applyWidgetPresses()
        let hasMoved = followTimeZone()
        recompute()
        // Sin red se prueba antes, para no tardar 5 min en enterarse de que ha vuelto.
        let offline = snapshot?.statuses.values.contains { $0.state == .offline } == true
        // Sin nadie delante basta con leer cada media hora.
        let away = env.idleSeconds() >= 600
        if !env.isScreenLocked(), hasMoved || isDue(after: offline ? 55 : away ? 1795 : 295) { await refresh() }
        // Lo que no se pudo quitar de Atoll se vuelve a intentar.
        await env.sweepNotices()
        considerNotice()
        await refreshWeather()
    }

    /// Verdadero si el Mac ha cambiado de zona desde la última lectura.
    @discardableResult private func followTimeZone() -> Bool {
        let calendar = env.calendar(), before = snapshot?.timeZone
        if let moved = snapshot?.moved(to: calendar), moved != snapshot { snapshot = moved }
        if let moved = realSnapshot?.moved(to: calendar) { realSnapshot = moved }
        return before != nil && before != calendar.timeZone.identifier
    }

    /// Una diferencia negativa es un reloj corregido hacia atrás: toca leer.
    private func isDue(after interval: TimeInterval) -> Bool {
        guard let lastRefresh else { return true }
        let passed = env.now().timeIntervalSince(lastRefresh)
        return passed < 0 || passed >= interval
    }

    /// Al despertar o desbloquear.
    func cameBack(woke: Bool = false) async {
        // Si la pantalla sigue bloqueada, la marca espera al desbloqueo.
        if woke { pendingWake = true }
        if connectionIsUnknown { await syncConnection() }
        let hasMoved = followTimeZone()
        recompute()
        if !env.isScreenLocked(), hasMoved || isDue(after: 60) { await refresh() }
        await refreshWeather()
    }

    // MARK: Tiempo

    func searchCities(_ text: String) async throws -> [WeatherPlace] { try await env.weatherReader.search(text) }

    /// Elegir apaga la ubicación automática. Nil quita la ciudad y borra lo leído de ella.
    func chooseCity(_ place: WeatherPlace?) async {
        let keeper = await placeKeeper()
        if let place {
            keeper.choose(place)
        } else {
            keeper.clear()
            // Quitar la ciudad es no dejar rastro de ninguna.
            if !settings.recentPlaces.isEmpty { settings.recentPlaces = [] }
        }
        stopLocating()
        await syncWeather()
    }

    /// Solo desde un botón: es lo único que puede sacar el aviso de permiso.
    func useMyLocation() async {
        let keeper = await placeKeeper()
        env.bringToFront()
        // El interruptor y «buscando» se ven ya, sin esperar a la respuesta.
        var next = keeper.choice
        next.useAutomatic()
        placeChoice = next
        await locate { await keeper.useAutomatic(now: env.now()) }
        await syncWeather()
    }

    func stopUsingLocation() async {
        let keeper = await placeKeeper()
        keeper.useManual()
        stopLocating()
        await syncWeather()
    }

    /// Se queda en automática: el temporizador lo reintentará a la media hora, sin pedir permiso.
    func cancelLocating() {
        guard let keeper else { return }
        keeper.cancel(now: env.now())
        stopLocating()
        publish(keeper)
    }

    /// Cómo ha acabado la última búsqueda, para VoiceOver. Nil mientras se busca o si no hay nada que decir.
    var locationNews: String? {
        guard placeChoice.mode == .automatic, !isLocating else { return nil }
        return placeChoice.notice ?? placeChoice.automatic.map { $0.name == PlaceChoice.unknownName ? "Ubicación encontrada." : "Ubicación encontrada: \($0.name)." }
    }

    func openLocationSettings() { env.openURL(Self.locationSettingsURL) }

    /// Se puede llamar cada minuto: `PlaceKeeper` ubica y `WeatherStore` pregunta como mucho cada 30. Con la pantalla bloqueada, nada.
    func refreshWeather() async {
        guard !env.isScreenLocked() else { return }
        let keeper = await placeKeeper()
        let woke = pendingWake
        pendingWake = false
        if keeper.isDue(now: env.now(), afterWake: woke) {
            // Lo guardado, a la vista mientras se busca.
            await syncWeather(reading: false)
            // Sin permiso se comprueba cada minuto: decir «buscando» haría parpadear la pantalla.
            await locate(visibly: keeper.isAuthorized) {
                if woke { await keeper.wake(now: env.now()) } else { await keeper.refresh(now: env.now()) }
            }
        }
        await syncWeather()
    }

    private func placeKeeper() async -> PlaceKeeper {
        if let keeper { return keeper }
        let previous = await env.weatherStore.state.place
        // Otra llamada puede haberlo creado mientras tanto.
        if let keeper { return keeper }
        let new = env.makePlaceKeeper(previous)
        keeper = new
        new.onPermissionChange = { [weak self] in Task { await self?.permissionChanged() } }
        publish(new)
        return new
    }

    /// Al volver de Ajustes del Sistema, la pantalla no puede seguir diciendo lo de antes.
    private func permissionChanged() async {
        guard let keeper else { return }
        publish(keeper)
        if keeper.choice.mode == .automatic { await refreshWeather() }
    }

    private func locate(visibly: Bool = true, _ search: () async -> Void) async {
        locatingTurn += 1
        let turn = locatingTurn
        // Si ya se estaba enseñando otra búsqueda, sigue a la vista.
        if visibly { isLocating = true }
        await search()
        if turn == locatingTurn { isLocating = false }
    }

    private func stopLocating() {
        locatingTurn += 1
        isLocating = false
    }

    private func publish(_ keeper: PlaceKeeper) {
        if placeChoice != keeper.choice { placeChoice = keeper.choice }
        if locationStatus != keeper.status { locationStatus = keeper.status }
    }

    /// Lleva al `WeatherStore` el sitio que toca. Todo cambio de sitio pasa por aquí, o el temporizador lo pisaría.
    private func syncWeather(reading: Bool = true) async {
        guard let keeper else { return }
        weatherTurn += 1
        let turn = weatherTurn
        publish(keeper)
        await env.weatherStore.choose(keeper.choice.place)
        // Primero lo guardado, para que una ciudad recién elegida se vea sin esperar a la red.
        let saved = await env.weatherStore.state
        guard turn == weatherTurn else { return }
        show(saved)
        guard reading else { return }
        let read = await env.weatherStore.refresh(now: env.now())
        guard turn == weatherTurn else { return }
        show(read)
    }

    private func show(_ state: WeatherState) {
        if weather != state { weather = state }
        matchWeather()
        scheduleWidget()
    }

    private func matchWeather() {
        // Con los eventos de ejemplo, no: el tiempo de verdad no va con datos inventados.
        var matched: [DayEvent.ID: EventWeather] = [:]
        if !isSampling, let plan, let forecast = weather.forecast {
            for w in DayWeather.events(plan.events, forecast: forecast, now: env.now(), calendar: env.calendar()) { matched[w.id] = w }
        }
        if eventWeather != matched { eventWeather = matched }
    }

    // MARK: Lectura

    func refresh() async { await startRefresh()?.value }

    /// Devuelve la lectura en marcha, empezándola si hace falta. No se solapan.
    @discardableResult private func startRefresh() -> Task<Void, Never>? {
        if let refreshTask { return refreshTask }
        guard isLoaded, !isSampling, disconnectTask == nil, connection == .connected || connection == .needsReconnect else { return nil }
        let generation = generation
        lastRefresh = env.now()
        isRefreshing = true
        let task = Task { await self.read(generation) }
        refreshTask = task
        return task
    }

    private func read(_ generation: Int) async {
        followTimeZone()
        var result = await env.reader.refresh(previous: isSampling ? realSnapshot : snapshot, now: env.now(), calendar: env.calendar())
        let state = try? await env.auth.state()
        // Si mientras tanto se ha desconectado o cambiado de cuenta, esto ya no es de nadie.
        guard generation == self.generation else { return }
        refreshTask = nil
        isRefreshing = false
        result.timeZone = env.calendar().timeZone.identifier
        // Sin permiso, lo leído no se guarda.
        if state == .notConnected {
            forgetAccountData(keepingWork: env.keepsWorkWithoutAccount)
            if !env.keepsWorkWithoutAccount { onAccountForgotten() }
            await env.reader.forgetCache()
            if connection != .connecting { connection = .notConnected; accountAddress = nil }
            recompute()
            return
        }
        if isSampling { realSnapshot = result } else { snapshot = result }
        try? env.store?.save(result)
        if connection != .connecting, let state { connection = Self.connection(state); connectionIsUnknown = false }
        let states = result.statuses.values.map(\.state)
        // Un error de antes ya no viene a cuento si ahora se lee bien.
        if !states.isEmpty, states.allSatisfy({ if case .partial = $0 { true } else { $0 == .ok } }) { connectionError = nil }
        if connection == .connected, !states.contains(.needsReconnect) { forgetReconnectNotice() }
        recompute()
        considerNotice()
    }

    /// Conectada de nuevo: la próxima caducidad vuelve a avisar.
    private func forgetReconnectNotice() {
        guard shownNotices.remove(NoticeDecider.reconnectID) != nil else { return }
        try? env.store?.saveShownNotices(shownNotices)
    }

    /// Lo que estuviera leyéndose ya no se guarda.
    private func abandonReading() {
        generation += 1
        refreshTask?.cancel()
        refreshTask = nil
        isRefreshing = false
        lastRefresh = nil
    }

    // MARK: Plan y widgets

    private func recompute() {
        guard isLoaded else { return }
        followTimeZone()
        let empty = !isSampling && !connectionIsUnknown && connection == .notConnected
        plan = snapshot.map { makePlan($0) } ?? (empty ? makePlan(Snapshot(generatedAt: env.now())) : nil)
        matchWeather()
        scheduleWidget()
        dropStaleCountdown()
    }

    /// El evento se ha quitado o ha cambiado de hora: la cuenta atrás ya no es verdad.
    private func dropStaleCountdown() {
        guard let countdown, noticeTask == nil, snapshot?.events.contains(where: { NoticeDecider.leaveID($0) == countdown }) != true else { return }
        self.countdown = nil
        env.dismissNotice()
    }

    private func makePlan(_ s: Snapshot) -> DayPlan {
        planner.plan(s, settings: settings, now: env.now(), calendar: env.calendar())
    }

    /// Lo decidido en la ventana ha cambiado.
    func widgetsChanged() {
        scheduleWidget()
        onWorkChanged()
    }

    private func scheduleWidget() {
        widgets?.request { [weak self] in self?.widgetInput() }
    }

    private func widgetInput() -> WidgetPublisher.Input? {
        // Sin saber si hay cuenta, los widgets se quedan como estaban.
        guard isLoaded, isSampling || !connectionIsUnknown else { return nil }
        let now = env.now(), calendar = env.calendar()
        // El tiempo del ejemplo se hace por horas: hecho a cada instante, nunca sería igual al anterior.
        let hour = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        return WidgetPublisher.Input(snapshot: snapshot, settings: settings, work: workBook(),
                                     weatherNotes: isSampling ? SampleData.weatherNotes : eventWeather.compactMapValues(\.note),
                                     weather: isSampling ? SampleWeather.state(now: hour) : weather, events: plan?.events ?? [],
                                     isConnected: !isSampling && connection != .notConnected, calendar: calendar, now: now)
    }

    /// Sin nada de la cuenta, y en el acto.
    private func publishBlankWidgets() {
        var settings = settings
        if isSampling { settings.courses = realCourses }
        widgets?.replaceNow(WidgetPublisher.Input(snapshot: nil, settings: settings, weather: weather, isConnected: false, calendar: env.calendar(), now: env.now()))
    }

    /// «Lección hecha» y «Deshacer» pulsados en un widget. Con el ejemplo no se apunta nada.
    func applyWidgetPresses() {
        guard isLoaded, let widgets else { return }
        widgets.takePresses(now: env.now(), known: settings.appliedPresses,
                            isLocked: { settings.locked(of: $1).contains($0) },
                            // Los de verdad esperan a que se quite el ejemplo; los del ejemplo se tiran.
                            waits: { id in isSampling && !settings.courses.contains { $0.id == id } },
                            apply: { !isSampling && applyPress($0) },
                            courses: { settings.courses })
    }

    /// No toca `lessons`, que es lo que se puede deshacer en la ventana: cada pulsación ya se conoce por su id.
    private func applyPress(_ action: WidgetAction) -> Bool {
        let course: Course.ID, delta: Int
        switch action.kind {
        case .lessonDone(let id): (course, delta) = (id, 1)
        case .lessonUndone(let id, _): (course, delta) = (id, -1)
        }
        var new = settings
        guard let i = new.courses.firstIndex(where: { $0.id == course }),
              delta > 0 ? new.courses[i].doneLessons < new.courses[i].totalLessons : new.courses[i].doneLessons > 0 else { return false }
        new.courses[i].setDone(new.courses[i].doneLessons + delta, at: action.at)
        new.appliedPresses = Array((new.appliedPresses + [action.id]).suffix(AppSettings.appliedPressesLimit))
        settings = new
        onPressCounted(action)
        return true
    }

    // MARK: Cuenta

    private static func connection(_ state: GoogleAuth.State) -> Connection {
        switch state {
        case .notConnected: .notConnected
        case .connected: .connected
        case .needsReconnect: .needsReconnect
        }
    }

    private func syncConnection() async {
        do {
            let state = try await env.auth.state()
            connection = Self.connection(state)
            connectionIsUnknown = false
            hasClientFile = env.auth.hasClientFile
            if connectionError == Self.keychainProblem { connectionError = nil }
            if connection == .notConnected {
                accountAddress = nil
                // Sin permiso no se conserva lo que se leyó con él.
                if !env.keepsWorkWithoutAccount { onAccountForgotten() }
                if (isSampling ? realSnapshot : snapshot) != nil { forgetAccountData(keepingWork: env.keepsWorkWithoutAccount); await env.reader.forgetCache() }
                if await !env.auth.retireForeignSession() {
                    connectionError = env.mayRevoke ? "Google no ha confirmado la retirada del permiso anterior. Quítalo en myaccount.google.com/permissions."
                        : "No he podido borrar el permiso anterior de este iPad. Prueba otra vez."
                }
            } else {
                accountAddress = await env.auth.accountAddress()
                noteAccount()
            }
        } catch {
            // No saberlo no es lo mismo que no estar conectada: se vuelve a preguntar.
            connectionIsUnknown = true
            connectionError = Self.keychainProblem
        }
    }

    private func noteAccount() {
        if env.keepsWorkWithoutAccount, let accountAddress { onAccountKnown(accountAddress) }
    }

    /// `keepingWork`: se queda lo decidido en la app.
    private func forgetAccountData(keepingWork: Bool = false) {
        if keepingWork { try? env.store?.eraseReadings() } else { try? env.store?.eraseAccountData() }
        // Lo pulsado sin apuntar y las fotos del cielo no son de la cuenta: se quedan.
        try? env.widgetStore?.eraseReadings()
        shownNotices = []
        realSnapshot = nil
        if !isSampling { snapshot = nil; plan = nil }
        publishBlankWidgets()
    }

    /// Guarda en el llavero las credenciales del archivo que descarga la persona de Google Cloud.
    func importClientFile(_ url: URL) throws {
        try env.auth.importClientFile(url)
        clientChanged()
    }

    /// El iPad: el identificador pegado, o el que trae el traspaso.
    func importClientID(_ text: String) throws {
        try env.auth.importClientID(text)
        clientChanged()
    }

    private func clientChanged() {
        hasClientFile = env.auth.hasClientFile
        connectionError = nil
        // Con otro cliente los permisos anteriores dejan de valer.
        if connection != .connecting {
            abandonReading()
            Task { await syncConnection(); recompute() }
        }
    }

    /// Abre el navegador para dar permiso.
    func connect() async {
        // Retirar el permiso viejo mientras se da el nuevo podría anular los dos.
        await disconnectTask?.value
        guard connection != .connecting else { return }
        let previousAddress = accountAddress
        guard hasClientFile else {
            connectionError = GoogleAuth.ConnectError.noClientFile.errorDescription
            return
        }
        connectionError = nil
        connection = .connecting
        let generation = generation
        let task = Task { [auth = env.auth] in try await auth.connect() }
        connectTask = task
        do {
            _ = try await task.value
            connectTask = nil
            guard generation == self.generation else { return }
            abandonReading()
            if isSampling { leaveSample() }
            // Puede ser otra cuenta: nada de lo anterior se mezcla con lo nuevo.
            let notices = shownNotices.subtracting([NoticeDecider.reconnectID])
            forgetAccountData(keepingWork: true)
            await env.reader.forgetCache()
            shownNotices = notices
            try? env.store?.saveShownNotices(notices)
            connection = .connected
            connectionIsUnknown = false
            accountAddress = await env.auth.accountAddress()
            // Volver a dar permiso a la misma cuenta no borra lo decidido en la app.
            // Con el cuaderno traído de antes no vale mirar la dirección anterior: decide de quién es.
            if env.keepsWorkWithoutAccount { noteAccount() } else if previousAddress == nil || previousAddress != accountAddress { onAccountForgotten() }
            recompute()
            await refresh()
        } catch {
            connectTask = nil
            guard generation == self.generation else { return }
            let message = Self.message(for: error)
            await syncConnection()
            if let message { connectionError = message }
            recompute()
        }
    }

    static func message(for error: any Error) -> String? {
        if error is CancellationError { return nil }
        switch error as? GoogleError {
        case .cancelled: return nil
        case .offline: return "No hay conexión. Prueba otra vez."
        case .server, .rateLimited: return "Google no responde ahora. Prueba otra vez."
        case .badResponse: return "No he entendido la respuesta de Google."
        case .some: return "No he podido conectar con Google."
        case nil: return (error as? LocalizedError)?.errorDescription ?? "No he podido conectar con Google."
        }
    }

    // MARK: Enviar

    /// Para `ReplyOutbox`.
    var replySender: any ReplySending { SampleGuardedSender(sender: env.replySender) { [weak self] in self?.isSampling != false } }

    /// Abre el navegador para pedir el permiso de enviar. Nil si se ha concedido; si no, por qué. Leer sigue igual.
    func allowSending() async -> String? {
        let refused = "No se ha añadido el permiso de enviar."
        await disconnectTask?.value
        guard !isSampling, connection == .connected else { return refused }
        do {
            try await env.auth.authorizeSending()
            return nil
        } catch {
            return Self.message(for: error) ?? refused
        }
    }

    /// Retira el permiso en Google, borra los tokens y lo leído.
    func disconnect() async {
        if let disconnectTask { return await disconnectTask.value }
        let task = Task { await self.performDisconnect() }
        disconnectTask = task
        await task.value
    }

    private func performDisconnect() async {
        abandonReading()
        connectTask?.cancel()
        env.dismissNotice()
        // Lo leído desaparece ya: Google puede tardar en contestar.
        connection = .notConnected
        connectionIsUnknown = false
        accountAddress = nil
        connectionError = nil
        forgetAccountData()
        onAccountForgotten()
        recompute()
        await env.reader.forgetCache()
        var message: String?
        do {
            if try await !env.auth.disconnect(), env.mayRevoke {
                message = "Google no ha confirmado la retirada. Quita el permiso en myaccount.google.com/permissions."
            }
        } catch {
            message = env.mayRevoke ? "No he podido borrar el permiso del llavero. Quítalo en myaccount.google.com/permissions."
                : "No he podido borrar el permiso de este iPad. Prueba otra vez."
        }
        abandonReading()
        forgetAccountData()
        await syncConnection()
        disconnectTask = nil
        if let message { connectionError = message }
        recompute()
    }

    func cancelConnect() {
        connectTask?.cancel()
    }

    /// «He perdido el iPad»: retira el permiso de Google sin borrar nada de aquí. Nil si ha ido bien; si no, por qué.
    func loseIPad() async -> String? {
        let manual = "o quítalo en myaccount.google.com/permissions."
        abandonReading()
        connectTask?.cancel()
        do {
            guard try await env.auth.revokeKeepingAccount() else { return "Google no ha confirmado la retirada. Prueba otra vez, " + manual }
        } catch GoogleError.needsReconnect {
            // Sin cuenta no se mira otra vez: en el Mac eso olvida lo decidido.
            if connection == .connected { await syncConnection(); recompute() }
            return "Desde aquí no puedo: el Mac no está conectado a Google. Conéctalo y prueba otra vez, " + manual
        } catch {
            return "No he podido usar el llavero. Prueba otra vez, " + manual
        }
        await env.reader.forgetCache()
        await syncConnection()
        recompute()
        settings.pad.sentAt = nil
        settings.pad.sentKeys = []
        return nil
    }

    /// Lo del disco ha cambiado por debajo (se ha traído lo de otro aparato).
    func reloadStored() {
        guard let store = env.store else { return }
        let stored = store.loadSettings()
        // Lo apuntado de una en una aquí ya no se puede restar encima de lo que ha llegado.
        lessons = lessons.filter { id, _ in
            stored.courses.first { $0.id == id }?.doneLessons == settings.courses.first { $0.id == id }?.doneLessons
        }
        settings = stored
        recompute()
        widgetsChanged()
    }

    func openGuide(_ section: GuideSection = .start) { onOpenGuide(section) }

    // MARK: Ejemplo

    func showSample() {
        guard !isSampling else { return }
        env.dismissNotice()
        realSnapshot = snapshot
        realCourses = settings.courses
        lessons = [:]
        isSampling = true
        settings.courses = SampleData.courses(now: env.now(), calendar: env.calendar())
        snapshot = SampleData.snapshot(now: env.now(), calendar: env.calendar())
        recompute()
    }

    func hideSample() {
        guard isSampling else { return }
        leaveSample()
        recompute()
        Task { await refresh() }
    }

    private func leaveSample() {
        lessons = [:]
        isSampling = false
        settings.courses = realCourses
        snapshot = realSnapshot
        realSnapshot = nil
        plan = nil
    }

    // MARK: Cursos y silencio

    @discardableResult func markLessonDone(_ id: Course.ID) -> Bool {
        guard let i = settings.courses.firstIndex(where: { $0.id == id }),
              settings.courses[i].doneLessons < settings.courses[i].totalLessons else { return false }
        lessons[id, default: 0] += 1
        settings.courses[i].setDone(settings.courses[i].doneLessons + 1, at: env.now())
        return true
    }

    @discardableResult func undoLesson(_ id: Course.ID) -> Bool {
        let count = lessons[id] ?? 0
        guard count > 0, let i = settings.courses.firstIndex(where: { $0.id == id }), settings.courses[i].doneLessons > 0 else { return false }
        lessons[id] = count - 1
        settings.courses[i].setDone(settings.courses[i].doneLessons - 1, at: env.now())
        return true
    }

    /// «Voy por aquí»: deja hechas las `done` primeras, hacia delante o hacia atrás. Devuelve cómo deshacerlo, o nil si no cambia nada.
    @discardableResult
    func setLessonsDone(_ id: Course.ID, _ done: Int) -> (@MainActor () -> Void)? {
        guard let i = settings.courses.firstIndex(where: { $0.id == id }) else { return nil }
        let before = settings.courses[i].doneLessons, target = min(max(0, done), max(0, settings.courses[i].totalLessons))
        guard target != before else { return nil }
        // Lo apuntado de una en una ya no se puede restar encima de un salto.
        let counted = lessons[id]
        lessons[id] = nil
        // En una sola escritura con el avance: tampoco al volver a abrir se restan desde el widget.
        var new = settings
        let wasLocked = new.locked(of: id), previous = new.courses[i]
        new.lock(new.appliedPresses, of: id)
        new.courses[i].setDone(target, at: env.now())
        settings = new
        return { [weak self] in
            // Solo si nadie ha tocado el avance desde entonces.
            guard let self, let i = settings.courses.firstIndex(where: { $0.id == id }), settings.courses[i].doneLessons == target else { return }
            lessons[id] = counted
            var new = settings
            new.lock(wasLocked, of: id)
            new.courses[i].setDone(before, at: env.now(), undoing: previous)
            settings = new
        }
    }

    /// Nil quita el silencio.
    func mute(for minutes: Int?) {
        settings.mutedUntil = minutes.map { env.now().addingTimeInterval(Double($0) * 60) }
    }

    // MARK: Avisos

    private var isSilenced: Bool { decider.isSilenced(settings: settings, now: env.now(), calendar: env.calendar()) }

    private func considerNotice() {
        guard isLoaded, noticeTask == nil, !isGreeting, !isSampling, !isWindowInFront(),
              connection == .connected || connection == .needsReconnect, let snapshot, let plan,
              let notice = decider.next(plan: plan, snapshot: pendingForNotices(snapshot), settings: settings, shown: shownNotices,
                                        lastShown: lastNotice, now: env.now(), calendar: env.calendar()),
              // Con una lectura en marcha solo pasa lo que no puede esperar.
              !isRefreshing || notice.kind == .leaveSoon,
              // Con la ventana a la vista detrás de otra app, igual: lo demás ya se ve en ella.
              !isWindowInSight || notice.kind == .leaveSoon || (notice.kind == .dueSoon && notice.face == .hurry) else { return }
        present(notice)
    }

    private func pendingForNotices(_ snapshot: Snapshot) -> Snapshot {
        var trimmed = trimForNotices(snapshot)
        // Resolver el último correo no hace que se avise de los anteriores.
        let kept = Set(trimmed.mails.map(\.id))
        if let newest = snapshot.mails.filter({ !kept.contains($0.id) }).map(\.date).max() { trimmed.mails.removeAll { $0.date < newest } }
        return trimmed
    }

    /// Con la ventana cerrada nadie ve cómo ha acabado un envío. Sin nombres ni asuntos.
    func noticeSending(_ state: SendingState) {
        let title: String, detail: String
        switch state {
        case .failed: (title, detail) = ("No se ha enviado tu respuesta", "El texto está guardado.")
        case .unsure: (title, detail) = ("No sé si ha salido tu respuesta", "Míralo en Gmail antes de repetir.")
        case .needsPermission: (title, detail) = ("Falta tu permiso para enviar", "La respuesta está guardada.")
        case .sent: (title, detail) = ("Respuesta enviada", "Ya está en Enviados.")
        case .idle, .holding, .sending: return
        }
        guard isLoaded, !isSampling, !isSeen, settings.notchNotices, !isSilenced else { return }
        let now = env.now()
        var face = Notice.Face.down
        if case .sent = state { face = .happy }
        let notice = Notice(id: "send:\(Int(now.timeIntervalSince1970))", kind: .problem, face: face, title: title, detail: detail, side: "Correo",
                            actionTitle: "Ver", action: .openWindow, expires: now.addingTimeInterval(3600))
        Task {
            if let running = noticeTask {
                // «Sal en N minutos» no se corta, y un «enviado» detrás se llevaría su cuenta atrás: se calla.
                if face == .happy {
                    if showingKind == .leaveSoon { return }
                } else if showingKind != .leaveSoon {
                    env.dismissNotice()
                }
                await running.value
            }
            // Puede haberse abierto la ventana mientras tanto.
            if noticeTask == nil, !isSeen { present(notice) }
        }
    }

    private var isSeen: Bool { isWindowInSight && !env.isInBackground() }

    private func present(_ notice: Notice) {
        let generation = generation, shownAt = env.now()
        showingKind = notice.kind
        noticeTask = Task {
            let outcome = await env.showNotice(notice) { [weak self] in self?.perform($0) }
            noticeTask = nil
            if outcome != .notShown {
                countdown = outcome == .expired && notice.kind == .leaveSoon ? notice.id : nil
                dropStaleCountdown()
            }
            // Lo que no ha llegado a verse se puede volver a intentar.
            guard outcome != .notShown, generation == self.generation else { return }
            shownNotices.insert(notice.id)
            lastNotice = shownAt
            try? env.store?.saveShownNotices(shownNotices)
        }
    }

    /// Uno de prueba por donde toque. Lo pide la persona: sale también en silencio y no cuenta como avisado.
    func tryNotice() {
        guard isLoaded, noticeTask == nil, !isGreeting else { return }
        let notice = Notice(id: Self.tryNoticeID, kind: .greeting, face: .happy, title: "Así te avisaré", detail: "Pulsa aquí y se abre \(AppName.text).",
                            side: "Prueba", action: .openWindow, expires: env.now().addingTimeInterval(60))
        isTryingNotice = true
        showingKind = notice.kind
        noticeTask = Task {
            let outcome = await env.showNotice(notice) { [weak self] in self?.perform($0) }
            noticeTask = nil
            isTryingNotice = false
            // Ha ocupado el sitio de la cuenta atrás.
            if outcome != .notShown { countdown = nil }
        }
    }

    /// «Sal en N minutos» está saliendo, o su cuenta atrás sigue puesta.
    private var isLeaving: Bool {
        if noticeTask != nil { return showingKind == .leaveSoon }
        guard let countdown else { return false }
        return snapshot?.events.contains { NoticeDecider.leaveID($0) == countdown && $0.start > env.now() } == true
    }

    private var maySayHello: Bool {
        settings.greetsOnReturn && !isSampling && !isWindowInFront() && !isSilenced
            && (connection == .connected || connection == .needsReconnect)
    }

    /// Primero se lee, para no saludar contando lo de ayer.
    func greet(_ greeting: Greeting) async {
        guard isLoaded, !isGreeting else { return }
        if isWindowInFront() {
            guard settings.greetsOnReturn, !isSampling, connection == .connected || connection == .needsReconnect else { return }
            startRefresh()
            return onGreetInWindow(greeting)
        }
        guard maySayHello else { return }
        isGreeting = true
        defer { isGreeting = false }
        startRefresh()
        let clock = ContinuousClock(), limit = clock.now + env.greetingPatience
        while isRefreshing, clock.now < limit { try? await Task.sleep(for: .milliseconds(50)) }
        // Salir a tiempo importa más que saludar, y el saludo se llevaría la cuenta atrás.
        guard !isLeaving else { return }
        if let running = noticeTask {
            env.dismissNotice()
            await running.value
        }
        guard maySayHello else { return }
        recompute()
        var notice = decider.greeting(greeting, plan: makePlan(snapshot.map(trimForNotices) ?? Snapshot(generatedAt: env.now())), settings: settings, now: env.now(), calendar: env.calendar())
        if isRefreshing || plan == nil {
            notice.detail = "Todavía estoy leyendo tu día."
            notice.actionTitle = nil
        }
        present(notice)
    }

    func perform(_ a: Notice.Action) {
        switch a {
        case .openWindow: onOpenWindow()
        case .openURL(let url):
            // Los enlaces vienen de correos y eventos: solo se abren páginas web.
            guard ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return }
            env.openURL(url)
        case .openSettings:
            onOpenSettings(!hasClientFile || connection != .connected ? .accounts : nil)
        }
    }

    // MARK: Ajustes

    private func settingsChanged() {
        env.setNoticeOutlet(settings.noticeOutlet)
        guard isLoaded else { return }
        var saved = settings
        if isSampling { saved.courses = realCourses }
        try? env.store?.save(saved)
        #if os(macOS)
        watcher?.minimumHours = settings.greetingHours
        #endif
        if settings.launchAtLogin != appliedLaunchAtLogin {
            appliedLaunchAtLogin = settings.launchAtLogin
            do { try env.setLoginItem(settings.launchAtLogin) }
            catch {
                appliedLaunchAtLogin.toggle()
                settings.launchAtLogin = appliedLaunchAtLogin
                return
            }
        }
        if !settings.notchNotices || isSilenced { env.dismissNotice() }
        recompute()
    }
}
