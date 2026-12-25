import AppKit
import NimbusCore
import NimbusWeather
import SwiftUI

/// Los doce widgets en cada estado, a su tamaño real, y dos láminas colocadas como en el catálogo.
@MainActor enum WidgetRenderCases {
    private enum Look: String, CaseIterable { case claro, oscuro, apagado }

    private struct Case {
        var kind: WidgetKind
        var state: String
        var deck: WidgetDeck?
        var now: Date
        var choice = WidgetChoice()
        var press: LessonPress?
        var photo = false
        /// Una foto del cielo entera, por su nombre.
        var sky: String?
    }

    static func all() -> [(name: String, view: AnyView)] {
        var out: [(String, AnyView)] = []
        for item in cases() {
            for look in Look.allCases {
                let number = WidgetKind.allCases.firstIndex(of: item.kind)! + 1
                out.append(("widget-\(number)-\(item.state)-\(look.rawValue)", AnyView(card(item, look).padding(10).background(wall(look)))))
            }
        }
        let sheet = catalogue()
        for look in Look.allCases { out.append(("widget-lamina-\(look.rawValue)", AnyView(board(sheet, look)))) }
        return out + pad()
    }

    /// Los mismos estados con las composiciones del iPad, al tamaño que se ven en uno de 11 pulgadas.
    private static func pad() -> [(name: String, view: AnyView)] {
        (cases() + skies()).flatMap { item in
            (item.sky == nil ? Look.allCases : [.claro]).map { look in
                let number = WidgetKind.allCases.firstIndex(of: item.kind)! + 1, size = WidgetShape.of(item.kind).padSize, scale: CGFloat = 136 / 155
                let view = card(item, look, .pad).scaleEffect(scale).frame(width: size.width * scale, height: size.height * scale)
                return ("ipad-widget-\(number)-\(item.state)-\(look.rawValue)", AnyView(view.padding(10).background(wall(look))))
            }
        }
    }

    /// Cada clima a cada altura del sol, con la foto sin revelar que lleva la extensión del iPad: la letra se tiene que leer en todas.
    private static func skies() -> [Case] {
        Sky.allCases.flatMap { sky in
            [("noche", -30.0, 1320.0), ("azul", -5, 1140), ("alba", 1, 490), ("ocaso", 1, 1080), ("dorada", 10, 1020), ("dia", 40, 780)].map { hour, altitude, minute in
                let scene = SkyScene(sky: sky, minute: minute, sunAltitude: altitude, sun: .zero, moonPhase: 0.5), colors = SkyFallback.colors(scene).map { [$0.x, $0.y, $0.z] }
                var deck = sample
                deck.weather = Track([Beat(from: .distantPast, value: .sky(SkyPiece(degrees: 18, line: "Llueve durante Entrenamiento", place: "Madrid", darkInk: scene.usesDarkInk,
                                                                                    top: colors[0], bottom: colors[1])))], until: .distantFuture)
                return Case(kind: .weather, state: "cielo-\(sky.rawValue)-\(hour)", deck: deck, now: now, sky: WidgetSky.photo(scene))
            }
        }
    }

    private static var calendar: Calendar { RenderFixtures.calendar }
    private static var now: Date { RenderFixtures.at(13, 5) }
    private static var sample: WidgetDeck { WidgetSample.deck(now: now, calendar: calendar) }

    private static func catalogue() -> [Case] {
        WidgetKind.allCases.map { Case(kind: $0, state: "catalogo", deck: sample, now: now, photo: $0 == .weather) }
    }

    private static func cases() -> [Case] {
        let long = "Introducción a las ecuaciones diferenciales"
        var all = catalogue()

        func add(_ kind: WidgetKind, _ state: String, choice: WidgetChoice = WidgetChoice(), press: LessonPress? = nil, photo: Bool = false,
                 at date: Date? = nil, deck: WidgetDeck?? = .none, _ change: (inout WidgetDeck) -> Void = { _ in }) {
            var changed = deck ?? sample
            if changed != nil { change(&changed!) }
            all.append(Case(kind: kind, state: state, deck: changed, now: date ?? now, choice: choice, press: press, photo: photo))
        }
        func only<V: WidgetValue>(_ value: V) -> Track<V> { Track([Beat(from: .distantPast, value: value)], until: now.addingTimeInterval(86_400)) }

        let past = now.addingTimeInterval(3 * 86_400)
        for kind in WidgetKind.allCases {
            add(kind, "sin-conectar") { $0.isConnected = false }
            add(kind, "sin-archivo", deck: .some(nil))
            add(kind, "leido") { $0.readAt = RenderFixtures.at(8, 10) }
            add(kind, "ejemplo", photo: kind == .weather) { $0.isSample = true }
            add(kind, "pasado", at: past)
        }

        for (state, text) in [("largo", long), ("letra", "A")] {
            func hour(_ d: inout WidgetDeck) {
                if case .event(var e)? = d.next.value(at: now) { e.title = text; d.next = only(.event(e)) }
            }
            func task(_ d: inout WidgetDeck) {
                if case .task(var t)? = d.due.value(at: now) { t.title = text; d.due = only(.task(t)) }
            }
            func person(_ d: inout WidgetDeck) {
                if case .person(var p)? = d.waiting.value(at: now) {
                    p.title = state == "largo" ? "¿Tutoría sobre ecuaciones diferenciales con García el jueves a las 16:00?" : text
                    p.detail = state == "largo" ? "Maximiliana Fernández espera tu respuesta." : text
                    p.short = state == "largo" ? "Responder a Maximiliana Fernández" : text
                    d.waiting = only(.person(p))
                }
            }
            add(.next, state) { hour(&$0) }
            add(.free, state) { $0.free = only(.free(until: now.addingTimeInterval(105 * 60), before: text)) }
            add(.day, state) { d in
                if case .caps(var caps)? = d.day.value(at: now) { for i in caps.indices { caps[i].title = text }; d.day = only(.caps(caps)) }
            }
            add(.waiting, state) { person(&$0) }
            add(.due, state) { task(&$0) }
            add(.countdown, state) { $0.dates[0].title = text }
            add(.face, state) { $0.mood = only(SayPiece(title: text, detail: state == "largo" ? nil : text)) }
            add(.weather, state) { $0.weather = only(.sky(SkyPiece(degrees: -8, line: text, place: "Madrid", top: [0.3, 0.4, 0.55], bottom: [0.55, 0.62, 0.72]))) }
            add(.ask, state) { $0.questions = only([QuestionPiece(key: .now, text: state == "largo" ? "¿Qué me queda por hacer esta tarde?" : "¿A?"),
                                                    QuestionPiece(key: .clash, text: state == "largo" ? "¿Me da tiempo a la \(long)?" : "¿B?")]) }
            add(.today, state) { hour(&$0); task(&$0); person(&$0) }
            add(.course, state) { $0.courses[0].name = text }
            add(.week, state) { d in
                if case .days(_, let columns)? = d.week.value(at: now) { d.week = only(.days(title: text, columns)) }
            }
        }

        add(.next, "en-curso") { $0.next = only(.event(HourEvent(clock: "14:00", title: "Física", tone: .yellow, at: now.addingTimeInterval(40 * 60), isNow: true))) }
        add(.next, "manana") { $0.next = only(.event(HourEvent(clock: "9:00", title: "Laboratorio", tone: .mint, at: now.addingTimeInterval(72_000), day: "Mañana"))) }
        for kind in [WidgetKind.next, .today] {
            add(kind, "manana-leido") {
                $0.readAt = RenderFixtures.at(8, 10)
                $0.next = only(.event(HourEvent(clock: "9:00", title: "Laboratorio", place: "Aula 3", tone: .mint, at: now.addingTimeInterval(72_000), day: "Mañana")))
            }
            add(kind, "en-curso-leido") {
                $0.readAt = RenderFixtures.at(8, 10)
                $0.next = only(.event(HourEvent(clock: "14:00", title: "Física", place: "Aula 12", tone: .yellow, at: now.addingTimeInterval(40 * 60), isNow: true)))
            }
        }
        add(.free, "minutos") { $0.free = only(.free(until: now.addingTimeInterval(45 * 60), before: "Física")) }
        add(.free, "horas-y-minutos") { $0.free = only(.free(until: now.addingTimeInterval(145 * 60), before: "Física")) }
        for (state, detail) in [("hasta-manana", "Nada hasta mañana a las 10:00."), ("hasta-dia", "Nada hasta el miércoles."),
                                ("hasta-fecha", "Nada hasta el 30 de septiembre.")] {
            add(.free, state) { $0.free = only(.say(SayPiece(title: "Libre", detail: detail, face: .happy))) }
        }
        add(.free, "ocupado") { $0.free = only(.busy(until: now.addingTimeInterval(3600), clock: "17:00", after: "Física")) }
        add(.day, "un-bloque") { d in
            if case .caps(let caps)? = d.day.value(at: now) { d.day = only(.caps([caps[1]])) }
        }
        add(.day, "en-curso-dos-pasadas") { d in
            if case .caps(var caps)? = d.day.value(at: now) {
                var earlier = caps[0]
                earlier.start = now.addingTimeInterval(-9000); earlier.end = now.addingTimeInterval(-7200)
                caps[1].start = now.addingTimeInterval(-600)
                d.day = only(.caps([earlier] + caps))
            }
        }
        add(.day, "terminado") { $0.day = only(.say(SayPiece(title: "Nada más en la agenda.", detail: "Hasta mañana a las 9:00.", face: .happy))) }
        add(.waiting, "mas") { d in
            if case .person(var p)? = d.waiting.value(at: now) { p.more = 2; d.waiting = only(.person(p)) }
        }
        add(.waiting, "mas-leido") { d in
            d.readAt = RenderFixtures.at(8, 10)
            if case .person(var p)? = d.waiting.value(at: now) { p.more = 2; d.waiting = only(.person(p)) }
        }
        add(.waiting, "nadie") { $0.waiting = only(.say(SayPiece(title: "Nadie te espera.", face: .happy))) }
        for (state, due) in [("manana", Optional(now.addingTimeInterval(86_400))), ("dias", now.addingTimeInterval(3 * 86_400)), ("vencida", now.addingTimeInterval(-3600)), ("sin-fecha", nil)] {
            add(.due, state) { $0.due = only(.task(DueTask(title: "Problemas del tema 7", tone: .orange, due: due))) }
        }
        add(.countdown, "hoy") { $0.dates[0].date = now }
        add(.countdown, "un-dia") { $0.dates[0].date = now.addingTimeInterval(86_400) }
        add(.countdown, "propia", choice: WidgetChoice(name: "Viaje a Lisboa", day: now.addingTimeInterval(104 * 86_400)), deck: .some(nil))
        add(.countdown, "ya-fue", choice: WidgetChoice(name: "Entrega del trabajo", day: now.addingTimeInterval(-86_400)))
        add(.countdown, "sin-fechas") { $0.dates = [] }
        add(.face, "contento") { $0.mood = only(SayPiece(title: "Nada", detail: "pendiente", face: .happy)) }
        add(.face, "dormido") { $0.mood = only(SayPiece(title: "Hasta", detail: "mañana", face: .asleep)) }
        add(.weather, "sin-foto")
        add(.weather, "tinta-oscura") { $0.weather = only(.sky(SkyPiece(degrees: 27, line: "Sol todo el día", place: "Madrid", darkInk: true, top: [0.62, 0.78, 0.96], bottom: [0.86, 0.92, 0.99]))) }
        add(.ask, "una-pregunta") { $0.questions = only([QuestionPiece(key: .now, text: "¿Qué me queda hoy?")]) }
        add(.today, "solo-entrega") { $0.waiting = only(.say(SayPiece(title: "Nadie te espera.", face: .happy))) }
        add(.today, "solo-persona") { $0.due = only(.say(SayPiece(title: "Sin entregas.", face: .happy))) }
        add(.today, "sin-nada") {
            $0.waiting = only(.say(SayPiece(title: "Nadie te espera.", face: .happy)))
            $0.due = only(.say(SayPiece(title: "Sin entregas.", face: .happy)))
        }
        add(.today, "sin-hora") {
            $0.next = only(.say(SayPiece(title: "Nada más en la agenda.", detail: "Hasta mañana a las 9:00.", face: .happy)))
        }
        let course = sample.courses[0]
        add(.course, "deshacer", press: LessonPress(course: course.id, action: UUID(), at: now.addingTimeInterval(-20)))
        add(.course, "terminado") { $0.courses[0].done = 32 }
        add(.course, "pausa") { $0.courses[0].isPaused = true; $0.courses[0].done = 0; $0.courses[0].total = 200 }
        add(.course, "sin-cursos") { $0.courses = [] }
        add(.course, "sin-lecciones") { $0.courses[0].done = 0; $0.courses[0].total = 0 }
        // Un plan de estudio inventado.
        func plan(_ d: inout WidgetDeck, done: Int = 72, next: String? = "Preparar el bancal (medir y limpiar)", name: String = "Huerto en un año") {
            d.courses = [CoursePiece(id: course.id, name: name, done: done, total: 210, tone: .paper, isPlan: true, next: next,
                                     following: next == nil ? nil : "Sembrar lechugas en semillero")]
        }
        let pressed = LessonPress(course: course.id, action: UUID(), at: now.addingTimeInterval(-20))
        add(.course, "plan") { plan(&$0) }
        add(.course, "plan-pulsado", press: pressed) { plan(&$0, done: 73, next: "Sembrar lechugas en semillero") }
        add(.course, "plan-sin-apuntar", press: pressed) { d in
            plan(&d)
            d = d.counting([WidgetAction(id: pressed.action, kind: .lessonDone(course.id), at: pressed.at)])
        }
        add(.course, "plan-nombre-largo") { plan(&$0, next: nil, name: "Formación: Huertos, Frutales, Compostaje y Riego") }
        add(.course, "plan-nombre-sin-dos-puntos") { plan(&$0, next: nil, name: "Huertos, frutales, semilleros, compostaje y riego del año") }
        add(.course, "plan-paso-largo") { plan(&$0, next: "Lectura guiada 4.1 a 4.6 del manual de cartografía") }
        add(.course, "plan-terminado") { plan(&$0, done: 210, next: nil) }
        add(.week, "leido-hoy-marcado") { d in
            d.readAt = RenderFixtures.at(8, 10)
            if case .days(let title, var columns)? = d.week.value(at: now) { columns[2].isToday = true; d.week = only(.days(title: title, columns)) }
        }
        add(.week, "hoy") { d in
            if case .days(let title, var columns)? = d.week.value(at: now) { columns[2].isToday = true; d.week = only(.days(title: title, columns)) }
        }
        return all
    }

    /// Lo que en el Mac deja la app: la foto del cielo, recortada como en el catálogo (`290% auto` desde arriba a la izquierda).
    private static let photo: NSImage? = {
        guard let url = Bundle.main.url(forResource: "claros-dia", withExtension: "webp") ?? Bundle.main.url(forResource: "claros-dia", withExtension: "webp", subdirectory: "Cielo"),
              let image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = Int(Double(image.width) / 2.9)
        return image.cropping(to: CGRect(x: 0, y: 0, width: side, height: min(side, image.height))).map { NSImage(cgImage: $0, size: CGSize(width: 164, height: 164)) }
    }()

    private static func whole(_ name: String) -> NSImage? {
        (Bundle.main.url(forResource: name, withExtension: "webp") ?? Bundle.main.url(forResource: name, withExtension: "webp", subdirectory: "Cielo")).flatMap(NSImage.init)
    }

    private static func card(_ item: Case, _ look: Look, _ metrics: WidgetMetrics = .mac) -> some View {
        let scheme: ColorScheme = look == .oscuro ? .dark : .light
        let state = WidgetState(item.kind, deck: item.deck, now: item.now, calendar: calendar, choice: item.choice, press: item.press)
        let style = WidgetStyle(look: state.look, scheme: scheme, mode: look == .apagado ? .vibrant : .full)
        let layout = WidgetLayout(state, style: style, metrics: metrics)
        let shape = RoundedRectangle(cornerRadius: 24 * layout.size.height / (WidgetShape.of(item.kind) == .large ? 364 : 170))
        return ZStack {
            if look == .apagado {
                // El material que pone macOS en lugar del fondo.
                shape.fill(Color(.sRGB, red: 70 / 255, green: 84 / 255, blue: 104 / 255, opacity: 0.36))
            } else {
                WidgetBackdropView(backdrop: layout.backdrop, style: style, photo: item.sky.flatMap(whole) ?? (item.photo ? photo : nil), metrics: metrics)
            }
            WidgetContentView(layout: layout)
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .clipShape(shape)
        .environment(\.colorScheme, scheme)
    }

    private static func wall(_ look: Look) -> some View {
        LinearGradient(colors: look == .apagado ? [WidgetStyle.rgb(0x86a2bf), WidgetStyle.rgb(0xc9d3dc), WidgetStyle.rgb(0xf2ddb0)]
                       : look == .oscuro ? [WidgetStyle.rgb(0x2a2a2c), WidgetStyle.rgb(0x2a2a2c)] : [WidgetStyle.rgb(0xd9dbe0), WidgetStyle.rgb(0xd9dbe0)], startPoint: .top, endPoint: .bottom)
    }

    /// Como la cuadrícula del catálogo: dos columnas estrechas y una ancha.
    private static func board(_ items: [Case], _ look: Look) -> some View {
        func at(_ n: Int) -> some View { card(items[n - 1], look) }
        return VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) { at(1); at(2); at(3) }
            HStack(spacing: 16) { at(4); at(5); at(6) }
            HStack(spacing: 16) { at(7); at(8); at(9) }
            HStack(alignment: .top, spacing: 16) {
                at(10)
                VStack(spacing: 16) { at(11); at(12) }
            }
        }
        .padding(20)
        .background(wall(look))
    }
}
