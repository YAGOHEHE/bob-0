import Foundation

/// Una ciudad elegida antes, con lo último que se leyó de ella.
public struct SavedPlace: Codable, Sendable, Hashable {
    public var name: String
    public var region: String?
    public var country: String?
    public var latitude: Double
    public var longitude: Double
    public var timeZone: String
    public var temperature: Double?
    /// El cielo, por su nombre en el módulo del tiempo.
    public var sky: String?
    public var readAt: Date?
    public init(name: String, region: String? = nil, country: String? = nil, latitude: Double, longitude: Double, timeZone: String,
                temperature: Double? = nil, sky: String? = nil, readAt: Date? = nil) {
        self.name = name; self.region = region; self.country = country; self.latitude = latitude; self.longitude = longitude
        self.timeZone = timeZone; self.temperature = temperature; self.sky = sky; self.readAt = readAt
    }
}

/// Por dónde salen los avisos: Atoll, con la ventana propia de repuesto, o solo la ventana propia.
public enum NoticeOutlet: String, Codable, Sendable, CaseIterable { case atoll, own }

/// Qué hace la mascota cuando una ventana le tapa el sitio.
public enum MascotFront: String, Codable, Sendable, CaseIterable {
    /// Se asoma por el borde de arriba de esa ventana.
    case peek
    /// Se queda donde está, por encima de todo.
    case above
    /// Se queda en el escritorio, detrás.
    case behind
}

public struct AppSettings: Codable, Sendable, Hashable {
    /// Color (oscuro), Claro, o lo que diga el sistema.
    public enum Look: String, Codable, Sendable, CaseIterable { case automatic, color, light }
    public var look: Look = .automatic
    /// Cómo te llama. Vacío: saluda sin nombre.
    public var userName: String = ""
    /// Cómo se llama el personaje. Se lee con `characterName`.
    public var agentName: String = AppName.text
    public var greetsOnReturn: Bool = true
    public var greetingHours: Double = 4
    public var notchNotices: Bool = true
    public var noticeOutlet: NoticeOutlet = .atoll
    /// Minutos desde medianoche. Si son iguales, no hay horas de silencio.
    public var quietFrom: Int = 22 * 60 + 30
    public var quietTo: Int = 7 * 60 + 30
    public var mutedUntil: Date?
    /// Avisos programados del iPad. De fábrica apagados: el permiso se pide al activarlos.
    public var padNotices: Bool = false
    public var launchAtLogin: Bool = false
    public var courses: [Course] = []
    /// Los cursos del calendario que no se vuelven a proponer, apuntados o descartados, el último al final.
    public private(set) var settledCourses: [String] = []
    public static let maximumSettled = 100
    public mutating func settle(_ name: String) { settledCourses = Array((settledCourses.filter { $0 != name } + [name]).suffix(Self.maximumSettled)) }
    public mutating func forgetSettled(_ name: String) { settledCourses.removeAll { $0 == name } }
    public mutating func forgetAllSettled() { settledCourses = [] }
    /// Las últimas ciudades elegidas en la pantalla del tiempo, la más reciente primero.
    public var recentPlaces: [SavedPlace] = []
    /// Bob-0 suelto por el escritorio.
    public var mascot: Bool = true
    public var mascotFront: MascotFront = .peek
    /// Las últimas pulsaciones de los widgets ya sumadas a `courses`. Se guardan a la vez: si la app muere antes de
    /// publicar, no se cuentan otra vez.
    public var appliedPresses: [UUID] = []
    /// El iPad al que se han llevado las cosas.
    public var pad = PadLink()
    public static let appliedPressesLimit = 50
    /// Las pulsaciones ya sumadas que «Deshacer» no puede restar, porque después se saltó a otro punto del curso.
    public struct LockedPresses: Codable, Sendable, Hashable {
        public var course: UUID
        public var presses: [UUID]
    }
    public private(set) var lockedPresses: [LockedPresses] = []
    public static let lockedCoursesLimit = 20
    public func locked(of course: UUID) -> [UUID] { lockedPresses.first { $0.course == course }?.presses ?? [] }
    public mutating func lock(_ presses: [UUID], of course: UUID) {
        let rest = lockedPresses.filter { $0.course != course }
        lockedPresses = Array((rest + (presses.isEmpty ? [] : [.init(course: course, presses: presses)])).suffix(Self.lockedCoursesLimit))
    }
    /// El curso cambiado a mano: si cambia lo hecho, lo contado hasta ahora ya no se resta encima.
    public mutating func update(_ course: Course) {
        guard let i = courses.firstIndex(where: { $0.id == course.id }) else { return }
        if courses[i].doneLessons != course.doneLessons { lock(appliedPresses, of: course.id) }
        courses[i] = course
    }
    public init() {}

    // Un ajuste nuevo no puede romper los guardados: lo que falte o no se entienda toma su valor por defecto.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), d = AppSettings()
        // Un aspecto que esta versión no conozca no tira el resto de los ajustes.
        look = (try? c.decodeIfPresent(Look.self, forKey: .look)) ?? d.look
        userName = (try? c.decodeIfPresent(String.self, forKey: .userName)) ?? d.userName
        agentName = (try? c.decodeIfPresent(String.self, forKey: .agentName)) ?? d.agentName
        // El nombre de fábrica de antes, guardado sin que nadie lo eligiera.
        if agentName == "Nimbus" { agentName = d.agentName }
        greetsOnReturn = (try? c.decodeIfPresent(Bool.self, forKey: .greetsOnReturn)) ?? d.greetsOnReturn
        greetingHours = (try? c.decodeIfPresent(Double.self, forKey: .greetingHours)) ?? d.greetingHours
        notchNotices = (try? c.decodeIfPresent(Bool.self, forKey: .notchNotices)) ?? d.notchNotices
        noticeOutlet = (try? c.decodeIfPresent(NoticeOutlet.self, forKey: .noticeOutlet)) ?? d.noticeOutlet
        quietFrom = (try? c.decodeIfPresent(Int.self, forKey: .quietFrom)) ?? d.quietFrom
        quietTo = (try? c.decodeIfPresent(Int.self, forKey: .quietTo)) ?? d.quietTo
        mutedUntil = try? c.decodeIfPresent(Date.self, forKey: .mutedUntil)
        padNotices = (try? c.decodeIfPresent(Bool.self, forKey: .padNotices)) ?? d.padNotices
        launchAtLogin = (try? c.decodeIfPresent(Bool.self, forKey: .launchAtLogin)) ?? d.launchAtLogin
        courses = (try? c.decodeIfPresent([Loose<Course>].self, forKey: .courses))?.compactMap(\.value) ?? d.courses
        settledCourses = Array(((try? c.decodeIfPresent([Loose<String>].self, forKey: .settledCourses))?.compactMap(\.value) ?? []).suffix(Self.maximumSettled))
        mascot = (try? c.decodeIfPresent(Bool.self, forKey: .mascot)) ?? d.mascot
        mascotFront = (try? c.decodeIfPresent(MascotFront.self, forKey: .mascotFront)) ?? d.mascotFront
        recentPlaces = (try? c.decodeIfPresent([Loose<SavedPlace>].self, forKey: .recentPlaces))?.compactMap(\.value) ?? d.recentPlaces
        pad = (try? c.decodeIfPresent(PadLink.self, forKey: .pad)) ?? d.pad
        appliedPresses = (try? c.decodeIfPresent([Loose<UUID>].self, forKey: .appliedPresses))?.compactMap(\.value) ?? d.appliedPresses
        lockedPresses = Array(((try? c.decodeIfPresent([Loose<LockedPresses>].self, forKey: .lockedPresses))?.compactMap(\.value) ?? []).suffix(Self.lockedCoursesLimit))
    }
}

/// Un elemento que no se entiende se pierde solo, sin llevarse la lista.
struct Loose<T: Decodable>: Decodable {
    var value: T?
    init(from decoder: Decoder) { value = try? T(from: decoder) }
}
