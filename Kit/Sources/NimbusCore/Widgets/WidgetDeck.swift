import Foundation

// Lo que enseñan los widgets, decidido y escrito por la app. Los widgets solo eligen lo que vale a su hora y lo dibujan.
// Nunca lleva enlaces, direcciones, identificadores de Google ni nada sacado del cuerpo de un correo.

/// Los doce. El valor es el identificador con el que macOS recuerda los que ya están colocados: no cambia nunca, ni su medida
/// (`WidgetShape`). Para cambiar la medida de uno hace falta un identificador nuevo: macOS sigue pidiendo la vieja y, al no
/// conocerla, falla el lote entero y el widget no carga.
public enum WidgetKind: String, Codable, Sendable, CaseIterable {
    case next = "NextWidget", free = "FreeWidget", day = "DayWidget", waiting = "AttentionWidget", due = "DueWidget", countdown = "CountdownWidget"
    case face = "FaceWidget", weather = "WeatherWidget", ask = "AskWidget", today = "TodayWidget", course = "CourseWidget", week = "WeekWidget"
}

public typealias WidgetValue = Codable & Sendable & Hashable

/// Un valor y desde cuándo vale.
public struct Beat<Value: WidgetValue>: WidgetValue {
    public var from: Date
    public var value: Value
    public init(from: Date, value: Value) { self.from = from; self.value = value }
}

/// Lo que va enseñando un widget hora a hora: vale el último que ha empezado, y nada pasado `until`.
public struct Track<Value: WidgetValue>: WidgetValue {
    public var beats: [Beat<Value>]
    public var until: Date
    /// Ordena y junta los seguidos que dicen lo mismo.
    public init(_ beats: [Beat<Value>], until: Date) {
        var kept: [Beat<Value>] = []
        for b in beats.sorted(by: { $0.from < $1.from }) where kept.last?.value != b.value { kept.append(b) }
        self.beats = kept
        self.until = until
    }
    public func value(at date: Date) -> Value? { date >= until ? nil : beats.last { $0.from <= date }?.value }
}

/// Cómo están los ojos.
public enum WidgetFace: String, Codable, Sendable, CaseIterable { case open, happy, asleep }

/// Una frase, para cuando no hay nada que enseñar o no se sabe. «Nada más en la agenda.» y «Hasta mañana a las 9:00.»
public struct SayPiece: WidgetValue {
    public var title: String
    public var detail: String?
    public var face: WidgetFace
    public init(title: String, detail: String? = nil, face: WidgetFace = .open) { self.title = title; self.detail = detail; self.face = face }
}

/// 1. Lo siguiente. También es la hora grande de «Hoy».
public enum HourPiece: WidgetValue {
    case event(HourEvent), say(SayPiece)
}
public struct HourEvent: WidgetValue {
    /// «15:30». Si ya ha empezado, la hora a la que acaba.
    public var clock: String
    public var title: String
    /// «Aula 12», sin punto. Nunca un enlace.
    public var place: String?
    /// «Llueve al salir.»
    public var note: String?
    public var tone: Tone
    /// A qué se cuenta: el comienzo o, si `isNow`, el final.
    public var at: Date
    public var isNow: Bool
    /// «Mañana» o «El viernes». Nil si es hoy.
    public var day: String?
    public init(clock: String, title: String, place: String? = nil, note: String? = nil, tone: Tone, at: Date, isNow: Bool = false, day: String? = nil) {
        self.clock = clock; self.title = title; self.place = place; self.note = note; self.tone = tone; self.at = at; self.isNow = isNow; self.day = day
    }
}

/// 2. Hueco libre.
public enum FreePiece: WidgetValue {
    /// Libre hasta esa hora, en que empieza `before` («Física»).
    case free(until: Date, before: String)
    /// En algo ahora mismo: a qué hora queda libre y al acabar qué.
    case busy(until: Date, clock: String, after: String)
    case say(SayPiece)
}

/// 3. Tu día: lo que tiene hora hoy, por orden, también lo ya pasado.
public enum DayPiece: WidgetValue {
    case caps([DayCap]), say(SayPiece)
}
public struct DayCap: WidgetValue {
    public var clock: String
    /// Como cabe en una cápsula: «Laboratorio».
    public var title: String
    public var tone: Tone
    public var start: Date
    public var end: Date
    public init(clock: String, title: String, tone: Tone, start: Date, end: Date) { self.clock = clock; self.title = title; self.tone = tone; self.start = start; self.end = end }
}

/// 4. Alguien te espera.
public enum WaitingPiece: WidgetValue {
    case person(WaitingPerson), say(SayPiece)
}
public struct WaitingPerson: WidgetValue {
    /// «¿Tutoría con García el jueves a las 16:00?»
    public var title: String
    /// «No choca con tu calendario.»
    public var detail: String
    /// «Responder».
    public var button: String
    public var link: WidgetLink
    /// Cuántas esperan además de esta.
    public var more: Int
    /// Rosa si espera una persona; si es una entrega, el de su clase.
    public var tone: Tone
    /// Para el bloque de «Hoy»: «Responder a García».
    public var short: String
    public init(title: String, detail: String, button: String, link: WidgetLink, more: Int = 0, tone: Tone = .pink, short: String? = nil) {
        self.title = title; self.detail = detail; self.button = button; self.link = link; self.more = more; self.tone = tone; self.short = short ?? title
    }
}

/// 5. Entrega.
public enum DuePiece: WidgetValue {
    case task(DueTask), say(SayPiece)
}
public struct DueTask: WidgetValue {
    public var title: String
    public var tone: Tone
    /// Nil: sin fecha.
    public var due: Date?
    public init(title: String, tone: Tone, due: Date?) { self.title = title; self.tone = tone; self.due = due }
}

/// 6. Cuenta atrás: exámenes y entregas que vienen. `key` es opaca y estable, para recordar la elegida.
public struct DatePiece: WidgetValue, Identifiable {
    public var id: String { key }
    public var key: String
    public var title: String
    public var date: Date
    public var isExam: Bool
    public var tone: Tone
    public init(key: String, title: String, date: Date, isExam: Bool, tone: Tone) { self.key = key; self.title = title; self.date = date; self.isExam = isExam; self.tone = tone }
}

/// 8. Tiempo.
public enum WeatherPiece: WidgetValue {
    case sky(SkyPiece), say(SayPiece)
}
public struct SkyPiece: WidgetValue {
    public var degrees: Int
    /// «Llueve al salir de Física».
    public var line: String
    public var place: String
    /// El nombre de la foto del cielo, ya revelada y al tamaño del widget, en la carpeta que comparten. Nil: el degradado.
    public var image: String?
    /// Con qué tinta se lee encima.
    public var darkInk: Bool
    /// El degradado de reserva, arriba y abajo, en sRGB de 0 a 1.
    public var top: [Double]
    public var bottom: [Double]
    public init(degrees: Int, line: String, place: String, image: String? = nil, darkInk: Bool = false, top: [Double], bottom: [Double]) {
        self.degrees = degrees; self.line = line; self.place = place; self.image = image; self.darkInk = darkInk; self.top = top; self.bottom = bottom
    }
}

/// 9. Pregúntame: lo que se contesta en la app, sin IA.
public struct QuestionPiece: WidgetValue, Identifiable {
    public enum Key: String, Codable, Sendable, CaseIterable { case now = "ahora", clash = "choque", plan, course = "curso", study = "estudiar" }
    public var id: Key { key }
    public var key: Key
    public var text: String
    public init(key: Key, text: String) { self.key = key; self.text = text }
}

/// 11. Curso. El id es de la app, no de Google.
public struct CoursePiece: WidgetValue, Identifiable {
    public var id: UUID
    public var name: String
    public var done: Int
    public var total: Int
    public var tone: Tone
    public var isPaused: Bool
    public var isPlan: Bool
    /// Lo que toca de un plan, corto, y lo que tocaría con una sesión menos o una más. Es lo único que sale de sus pasos.
    public var next: String?
    public var previous: String?
    public var following: String?
    public init(id: UUID, name: String, done: Int, total: Int, tone: Tone, isPaused: Bool = false, isPlan: Bool = false, next: String? = nil,
                previous: String? = nil, following: String? = nil) {
        self.id = id; self.name = name; self.done = done; self.total = total; self.tone = tone; self.isPaused = isPaused
        self.isPlan = isPlan; self.next = next; self.previous = previous; self.following = following
    }
    /// Con ese avance, antes de que la app rehaga el deck. A más de una sesión ya no se sabe qué toca.
    public func moved(to count: Int) -> CoursePiece {
        var c = self
        c.done = count
        switch count - done {
        case 0: break
        case 1: (c.previous, c.next, c.following) = (next, following, nil)
        case -1: (c.previous, c.next, c.following) = (nil, previous, next)
        default: (c.previous, c.next, c.following) = (nil, nil, nil)
        }
        return c
    }
    // Un deck guardado antes de haber planes no los trae.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), name: try c.decode(String.self, forKey: .name), done: try c.decode(Int.self, forKey: .done),
                  total: try c.decode(Int.self, forKey: .total), tone: try c.decode(Tone.self, forKey: .tone), isPaused: try c.decode(Bool.self, forKey: .isPaused),
                  isPlan: try c.decodeIfPresent(Bool.self, forKey: .isPlan) ?? false, next: try c.decodeIfPresent(String.self, forKey: .next),
                  previous: try c.decodeIfPresent(String.self, forKey: .previous), following: try c.decodeIfPresent(String.self, forKey: .following))
    }
}

/// 12. Semana.
public enum WeekPiece: WidgetValue {
    case days(title: String, [WeekColumn]), say(SayPiece)
}
public struct WeekColumn: WidgetValue {
    /// «L», «M», «X», «J», «V», «S», «D».
    public var letter: String
    /// De 0 a 1, respecto al día más lleno.
    public var load: Double
    public var tone: Tone
    public var isPast: Bool
    public var isToday: Bool
    /// Para VoiceOver: «jueves, 6 h».
    public var spoken: String
    public init(letter: String, load: Double, tone: Tone, isPast: Bool = false, isToday: Bool = false, spoken: String) {
        self.letter = letter; self.load = load; self.tone = tone; self.isPast = isPast; self.isToday = isToday; self.spoken = spoken
    }
}

/// Todo lo que reciben los widgets.
public struct WidgetDeck: WidgetValue {
    public var isSample: Bool
    public var isConnected: Bool
    /// El aspecto elegido en Ajustes.
    public var look: AppSettings.Look
    /// La última lectura buena de las cuentas. Nil: ninguna.
    public var readAt: Date?
    public var next: Track<HourPiece>
    public var free: Track<FreePiece>
    public var day: Track<DayPiece>
    public var waiting: Track<WaitingPiece>
    public var due: Track<DuePiece>
    /// 7. Bob-0: la cara y dos renglones cortos, «Te esperan» y «2 cosas».
    public var mood: Track<SayPiece>
    public var weather: Track<WeatherPiece>
    public var questions: Track<[QuestionPiece]>
    public var week: Track<WeekPiece>
    /// Por orden: primero el que sale si no se elige ninguno.
    public var courses: [CoursePiece]
    public var dates: [DatePiece]
    /// Las pulsaciones ya apuntadas, para no contarlas dos veces.
    public var applied: [UUID]

    public init(isSample: Bool, isConnected: Bool, look: AppSettings.Look = .automatic, readAt: Date?, next: Track<HourPiece>, free: Track<FreePiece>, day: Track<DayPiece>,
                waiting: Track<WaitingPiece>, due: Track<DuePiece>, mood: Track<SayPiece>, weather: Track<WeatherPiece>, questions: Track<[QuestionPiece]>, week: Track<WeekPiece>,
                courses: [CoursePiece] = [], dates: [DatePiece] = [], applied: [UUID] = []) {
        self.isSample = isSample; self.isConnected = isConnected; self.look = look; self.readAt = readAt; self.next = next; self.free = free; self.day = day
        self.waiting = waiting; self.due = due; self.mood = mood; self.weather = weather; self.questions = questions; self.week = week
        self.courses = courses; self.dates = dates; self.applied = applied
    }
}
