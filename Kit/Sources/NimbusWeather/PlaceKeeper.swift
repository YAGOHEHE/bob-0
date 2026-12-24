import Foundation

/// Junta la elección, la ubicación y el nombre, y guarda el resultado. No tiene reloj propio.
@MainActor public final class PlaceKeeper {
    public private(set) var choice: PlaceChoice
    private let file: URL?
    private let location: any LocationProvider
    private let naming: any PlaceNaming
    private let macTimeZone: @Sendable () -> String
    private let nameTimeout: Duration
    private let sleep: DeviceLocation.Sleep
    /// Cambia con cada decisión de la persona: lo que venga de antes ya no vale.
    private var generation = 0
    private var running: (generation: Int, task: Task<Void, Never>)?

    public var status: LocationStatus { location.status }
    /// Sin permiso, `refresh` solo comprueba si ya lo hay: no llega a buscar.
    public var isAuthorized: Bool { location.isAuthorized }
    /// Para volver a ubicar sin esperar al temporizador. No lo hace solo.
    public var onPermissionChange: (() -> Void)? {
        get { location.onPermissionChange }
        set { location.onPermissionChange = newValue }
    }

    /// `previous` es la ciudad que ya hubiera, y solo cuenta si no hay nada guardado.
    public init(directory: URL?, previous: WeatherPlace? = nil, location: (any LocationProvider)? = nil,
                naming: any PlaceNaming = SystemPlaceNaming(),
                macTimeZone: @escaping @Sendable () -> String = { TimeZone.current.identifier },
                nameTimeout: Duration = .seconds(10),
                sleep: @escaping DeviceLocation.Sleep = { try await Task.sleep(for: $0) }) {
        file = directory?.appendingPathComponent("location.json", isDirectory: false)
        self.location = location ?? DeviceLocation()
        self.naming = naming
        self.macTimeZone = macTimeZone
        self.nameTimeout = nameTimeout
        self.sleep = sleep
        if let file, let data = try? Data(contentsOf: file), let old = try? JSONDecoder().decode(PlaceChoice.self, from: data) {
            choice = old
        } else {
            choice = PlaceChoice(manual: previous)
        }
    }

    public func choose(_ place: WeatherPlace) {
        supersede()
        choice.choose(place)
        write()
    }

    public func useManual() {
        supersede()
        choice.useManual()
        write()
    }

    public func clear() {
        supersede()
        choice.clear()
        write()
    }

    /// Lo pide la persona: es lo único que puede sacar el aviso de permiso.
    public func useAutomatic(now: Date) async {
        supersede()
        choice.useAutomatic()
        write()
        await run(asking: true, now: now)
    }

    /// Además de cada media hora, en cuanto falta el permiso que había: hay que decirlo, y saber si es eso o que está apagada.
    public func isDue(now: Date, afterWake: Bool = false) -> Bool {
        choice.isDue(now: now, afterWake: afterWake) || choice.mode == .automatic && choice.problem == nil && !isAuthorized
    }

    /// Para el temporizador y el arranque: no hace nada si no toca, y nunca pide permiso.
    public func refresh(now: Date) async {
        guard isDue(now: now) else { return }
        await run(asking: false, now: now)
    }

    public func wake(now: Date) async {
        guard isDue(now: now, afterWake: true) else { return }
        await run(asking: false, now: now)
    }

    /// Corta la búsqueda sin cambiar la elección. La siguiente, a la media hora o cuando se pida.
    public func cancel(now: Date) {
        guard running != nil else { return }
        supersede()
        choice.cancelled(now: now)
        write()
    }

    private func supersede() {
        generation += 1
        running?.task.cancel()
        running = nil
        location.cancel()
    }

    private func run(asking: Bool, now: Date) async {
        if let running { return await running.task.value }
        let current = generation
        let task = Task { await attempt(asking: asking, current, now: now) }
        running = (current, task)
        await task.value
        if running?.generation == current { running = nil }
    }

    private func attempt(asking: Bool, _ current: Int, now: Date) async {
        guard current == generation else { return }
        let before = choice
        do {
            let point = try await location.locate(askingPermission: asking)
            guard current == generation else { return }
            var name: PlaceName?
            if choice.needsName(point) {
                name = await NameLookup.run(point, naming: naming, timeout: nameTimeout, sleep: sleep)
                guard current == generation else { return }
            }
            choice.located(point, name: name, macTimeZone: macTimeZone(), now: now)
        } catch {
            guard current == generation, !(error is CancellationError) else { return }
            choice.failed(error as? LocationError ?? .unavailable, now: now)
        }
        // Sin permiso se comprueba cada minuto, casi siempre con el mismo resultado.
        if choice != before { write() }
    }

    // Como en WeatherStore: el temporal nace con 0600 y se renombra encima.
    private func write() {
        guard let file, let data = try? JSONEncoder().encode(choice) else { return }
        let fm = FileManager.default, directory = file.deletingLastPathComponent()
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let temp = directory.appendingPathComponent(".\(UUID().uuidString).tmp", isDirectory: false)
        let created = fm.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600])
        if !created || rename(temp.path, file.path) != 0 { try? fm.removeItem(at: temp) }
    }
}
