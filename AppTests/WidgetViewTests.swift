import Foundation
import NimbusCore
import SwiftUI
import Testing

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    c.locale = Locale(identifier: "es_ES")
    return c
}()
/// Jueves 15 de enero de 2026 a las 13:05.
private let now = calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 13, minute: 5))!
private let longTitle = "Introducción a las ecuaciones diferenciales"

private var sample: WidgetDeck { WidgetSample.deck(now: now, calendar: calendar) }

private func only<V: WidgetValue>(_ value: V) -> Track<V> { Track([Beat(from: .distantPast, value: value)], until: now.addingTimeInterval(86_400)) }

private func state(_ kind: WidgetKind, _ deck: WidgetDeck? = sample, at date: Date = now, choice: WidgetChoice = WidgetChoice(), press: LessonPress? = nil) -> WidgetState {
    WidgetState(kind, deck: deck, now: date, calendar: calendar, choice: choice, press: press)
}

private func layout(_ state: WidgetState, _ scheme: ColorScheme = .dark, _ mode: WidgetMode = .full) -> WidgetLayout {
    WidgetLayout(state, style: WidgetStyle(look: state.look, scheme: scheme, mode: mode))
}

private func labels(_ marks: [WidgetMark]) -> [WidgetLabel] {
    marks.compactMap { if case .text(let label) = $0 { label } else { nil } }
}

private func labels(_ layout: WidgetLayout) -> [WidgetLabel] { labels(layout.marks) + layout.taps.flatMap { labels($0.marks) } }

private func text(_ layout: WidgetLayout) -> String { labels(layout).flatMap(\.lines).joined(separator: " ") }

/// El mismo deck con todos los textos cambiados.
private func renamed(_ title: String) -> WidgetDeck {
    var deck = sample
    deck.next = only(.event(HourEvent(clock: "15:30", title: title, place: "Aula 12", tone: .yellow, at: now.addingTimeInterval(8700))))
    deck.free = only(.free(until: now.addingTimeInterval(105 * 60), before: title))
    deck.day = only(.caps([DayCap(clock: "15:30", title: title, tone: .yellow, start: now.addingTimeInterval(8700), end: now.addingTimeInterval(9000)),
                           DayCap(clock: "18:00", title: title, tone: .cream, start: now.addingTimeInterval(18_000), end: now.addingTimeInterval(19_000))]))
    deck.waiting = only(.person(WaitingPerson(title: title, detail: title, button: "Responder", link: .today, more: 2)))
    deck.due = only(.task(DueTask(title: title, tone: .orange, due: now)))
    deck.mood = only(SayPiece(title: title, detail: title))
    deck.week = only(.days(title: title, [NimbusCore.WeekColumn(letter: "L", load: 1, tone: .orange, isToday: true, spoken: "lunes, 6 h")]))
    deck.courses[0].name = title
    deck.dates[0].title = title
    return deck
}

/// Todo lo que sale en las imágenes, para pasarlo por las mismas reglas.
private var everyState: [WidgetState] {
    var read = sample
    read.readAt = now.addingTimeInterval(-6 * 3600)
    var example = sample
    example.isSample = true
    var disconnected = sample
    disconnected.isConnected = false
    let decks: [WidgetDeck?] = [sample, renamed(longTitle), renamed("A"), read, example, disconnected, nil]
    return WidgetKind.allCases.flatMap { kind in
        decks.map { state(kind, $0) } + [state(kind, sample, at: now.addingTimeInterval(3 * 86_400))]
    }
}

@MainActor @Suite struct WidgetViewTests {
    /// «Cuenta atrás» con fecha propia y nada más en el deck: cambia a la primera medianoche.
    @Test func laFechaPropiaCambiaAMedianoche() {
        let deck = WidgetDeckMaker.make(snapshot: Snapshot(generatedAt: now, statuses: [:]), settings: AppSettings(), work: WorkBook(), weatherNotes: [:],
                                        weather: Track([], until: .distantFuture), isConnected: true, applied: [], now: now, calendar: calendar)
        let choice = WidgetChoice(name: "Viaje", day: calendar.date(byAdding: .day, value: 3, to: now)!)
        let midnight = calendar.startOfDay(for: now.addingTimeInterval(86_400))
        let dates = WidgetTicks.schedule(for: .countdown, deck: deck, now: now, calendar: calendar, extra: choice.dates(for: .countdown)).dates
        #expect(dates.contains(midnight))
        #expect(choice.dates(for: .course).isEmpty)
    }

    @Test func laLetraVaEnElPaquete() { #expect(AppFont.isBundled) }

    @Test func nadaSeSaleNiBajaDeDocePuntos() {
        for state in everyState {
            let layout = layout(state), bounds = CGRect(origin: .zero, size: layout.size).insetBy(dx: -4, dy: -3)
            for label in labels(layout) {
                let context = "\(state.kind) \(label.lines)"
                #expect(label.size >= 12, "\(context)")
                #expect(bounds.contains(label.frame), "\(context) \(label.frame)")
                #expect(label.width <= label.frame.width + 0.5, "\(context)")
            }
        }
    }

    @Test func losTextosNoSePisan() {
        for state in everyState {
            let all = labels(layout(state))
            for (i, a) in all.enumerated() {
                for b in all.dropFirst(i + 1) {
                    // Las cajas llevan el aire del interlineado: se comparan sin él.
                    let x = a.frame.insetBy(dx: 1, dy: a.size * 0.14), y = b.frame.insetBy(dx: 1, dy: b.size * 0.14)
                    #expect(!x.intersects(y), "\(state.kind): \(a.lines) pisa \(b.lines)")
                }
            }
        }
    }

    @Test func lasHorasYLasCifrasNuncaSeCortan() {
        for state in everyState {
            for label in labels(layout(state)) where label.isAccent {
                #expect(!label.isCut && label.lines.count == 1 && !label.lines[0].contains("…"), "\(label.lines)")
            }
        }
    }

    @Test func conLosDatosDelCatalogoNoSeCortaNada() {
        for kind in WidgetKind.allCases {
            #expect(labels(layout(state(kind))).allSatisfy { !$0.isCut }, "\(kind)")
        }
    }

    @Test func unTituloLargoVaEnDosRenglonesComoMucho() {
        for kind in WidgetKind.allCases {
            for label in labels(layout(state(kind, renamed(longTitle)))) where label.lines.joined().contains("Introdu") {
                #expect(label.lines.count <= (kind == .today ? 3 : 2), "\(kind) \(label.lines)")
            }
        }
    }

    /// macOS recuerda cada widget colocado por su identificador y le pide la medida que tenía.
    @Test func lasMedidasNoCambian() {
        let fixed: [String: WidgetShape] = [
            "NextWidget": .small, "FreeWidget": .small, "DayWidget": .medium, "AttentionWidget": .medium, "DueWidget": .small, "CountdownWidget": .small,
            "FaceWidget": .small, "WeatherWidget": .small, "AskWidget": .medium, "TodayWidget": .large, "CourseWidget": .medium, "WeekWidget": .medium,
        ]
        #expect(Dictionary(uniqueKeysWithValues: WidgetKind.allCases.map { ($0.rawValue, WidgetShape.of($0)) }) == fixed,
                """
                Cambiar la medida de un widget ya instalado exige un identificador nuevo en `WidgetKind`: macOS sigue pidiendo la medida \
                vieja y, con una sola que no conozca, falla el lote entero; ese widget no carga nunca y no tiene dibujo de espera.
                """)
    }

    @Test func elHuecoConAlgoOtroDiaCabeEnDosRenglones() {
        for detail in ["Nada hasta mañana a las 10:00.", "Nada hasta mañana a las 23:30.", "Nada hasta el miércoles.", "Nada hasta el 30 de septiembre."] {
            var deck = sample
            deck.free = only(.say(SayPiece(title: "Libre", detail: detail, face: .happy)))
            let all = labels(layout(state(.free, deck)))
            #expect(all.allSatisfy { !$0.isCut && $0.lines.count <= 2 } && all.flatMap(\.lines).joined(separator: " ").contains(detail), "\(detail): \(all.map(\.lines))")
        }
    }

    @Test func unaPreguntaQueNoCabeSeQuita() {
        var deck = sample
        deck.questions = only([QuestionPiece(key: .now, text: "¿Qué me queda hoy?"), QuestionPiece(key: .clash, text: "¿Me da tiempo a la \(longTitle)?")])
        let layout = layout(state(.ask, deck))
        #expect(layout.taps.map(\.action) == [.link(.question(.now))])
        #expect(!text(layout).contains("…"))
    }

    @Test func elContrasteBastaEnLosDosAspectos() {
        func rgba(_ color: Color) -> [Double] {
            let c = color.resolve(in: EnvironmentValues())
            return [Double(c.red), Double(c.green), Double(c.blue), Double(c.opacity)]
        }
        func over(_ top: [Double], _ bottom: [Double]) -> [Double] { (0..<3).map { top[$0] * top[3] + bottom[$0] * (1 - top[3]) } + [1] }
        func light(_ c: [Double]) -> Double {
            let l = c.prefix(3).map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
        }
        // El cielo lleva foto y velo: su tinta la decide la app (`darkInk`).
        for state in everyState where state.kind != .weather {
            for scheme in [ColorScheme.light, .dark] {
                for label in labels(layout(state, scheme)) {
                    let all = label.under.map(rgba), solid = all.filter { $0[3] > 0.99 }, veils = all.filter { $0[3] <= 0.99 }
                    #expect(!solid.isEmpty, "\(state.kind) \(label.lines) sin fondo")
                    for ground in solid {
                        let back = veils.reduce(ground) { over($1, $0) }
                        let a = light(over(rgba(label.ink), back)), b = light(back)
                        let ratio = (max(a, b) + 0.05) / (min(a, b) + 0.05)
                        #expect(ratio >= (label.size >= 24 ? 3 : 4.5), "\(state.kind) \(scheme) \(label.lines) \(ratio)")
                    }
                }
            }
        }
    }

    @Test func sinDatosLosOjosVanDentroDelCuerpo() {
        for kind in WidgetKind.allCases {
            for scheme in [ColorScheme.light, .dark] {
                let layout = layout(state(kind, nil), scheme)
                guard case .fill(let fill) = layout.backdrop else { Issue.record("\(kind) sin cuerpo"); continue }
                #expect(fill.colors.allSatisfy { $0.resolve(in: EnvironmentValues()).blue < 0.5 }, "\(kind)")
                let heads = layout.marks.compactMap { if case .head(let head) = $0 { head } else { nil } }
                #expect(heads.map(\.hasBody) == [false], "\(kind)")
            }
        }
    }

    @Test func unaLecturaAntiguaNoQuitaElCuando() {
        var deck = sample
        deck.readAt = now.addingTimeInterval(-5 * 3600)
        for (event, when) in [(HourEvent(clock: "9:00", title: longTitle, place: "Aula 3", tone: .mint, at: now.addingTimeInterval(72_000), day: "Mañana"), "añana"),
                              (HourEvent(clock: "14:00", title: longTitle, place: "Aula 3", tone: .yellow, at: now.addingTimeInterval(2400), isNow: true), "caba en 40 min")] {
            deck.next = only(.event(event))
            for kind in [WidgetKind.next, .today] {
                let shown = text(layout(state(kind, deck)))
                #expect(shown.contains(when) && shown.contains("Leído a las 8:05"), "\(kind) \(shown)")
            }
        }
    }

    /// Cada uno de los 75 pasos del plan inventado, con pocas cifras y con muchas al lado, a dos anchos.
    @Test func elPasoQueTocaNoSeCorta() throws {
        var cut: [String] = []
        for index in PlanRenderCases.steps.indices {
            let done = PlanRenderCases.steps[..<index].reduce(0) { $0 + $1.sessions }
            var settings = AppSettings()
            settings.courses = [PlanRenderCases.course(done)]
            var deck = sample
            deck.courses = WidgetDeckMaker.make(snapshot: nil, settings: settings, work: WorkBook(), weatherNotes: [:], weather: deck.weather,
                                                isConnected: false, applied: [], now: now, calendar: calendar).courses
            let next = try #require(deck.courses.first?.next)
            for (count, width, height, isSample) in [(done, 329, 155, false), (done, 344, 164, false), (done, 364, 170, false), (done, 344, 164, true),
                                                     (2, 329, 155, false), (72, 329, 155, false)] {
                deck.courses[0].done = count
                deck.isSample = isSample
                let layout = WidgetLayout(state(.course, deck), style: WidgetStyle(look: deck.look, scheme: .dark, mode: .full), size: CGSize(width: width, height: height))
                let heading = try #require(labels(layout.marks).first { !$0.isAccent && $0.align == .trailing })
                if heading.isCut || heading.lines.joined().contains("…") { cut.append("\(width) \(count) \(next) -> \(heading.lines)") }
                let button = try #require(layout.taps.first).frame
                #expect(!heading.frame.insetBy(dx: 0, dy: heading.size * 0.14).intersects(button), "\(heading.lines)")
                // Con tres renglones o más, al botón le queda aire encima y no llega al hilo.
                let unit = CGFloat(height) / 170
                if heading.lines.count > 2 { #expect(button.minY - heading.frame.maxY >= 6 * unit, "\(heading.lines)") }
                #expect(button.maxY <= (170 - 16 - 18) * unit, "\(heading.lines)")
                #expect(labels(layout.marks).filter(\.isAccent).allSatisfy { !heading.frame.intersects($0.frame) }, "\(heading.lines)")
            }
        }
        #expect(cut.isEmpty, "\(cut.joined(separator: "\n"))")
    }

    @Test func seCortaPorPalabrasEnteras() {
        let words = Set(longTitle.split(separator: " ").map(String.init))
        let cut = WidgetFit.fit(longTitle, size: 24, floor: 17.4, weight: 660, width: 133, tracking: -0.022)
        #expect(cut.isCut)
        let last = cut.lines.last!.dropLast().split(separator: " ").last.map(String.init)!
        #expect(words.contains(last) && !["a", "las"].contains(last), "\(cut.lines)")
    }

    @Test func apagadoTodoEsBlancoYSinSombras() {
        for state in everyState {
            let layout = layout(state, .dark, .vibrant)
            for label in labels(layout.marks) {
                // La letra de hoy, en Semana, va en oscuro dentro de su círculo blanco, como la de los botones.
                if label.under == [WidgetStyle(look: state.look, scheme: .dark, mode: .vibrant).button] { continue }
                let c = label.ink.resolve(in: EnvironmentValues())
                #expect(c.red > 0.99 && c.green > 0.99 && c.blue > 0.99 && c.opacity >= 0.85, "\(state.kind) \(label.lines)")
            }
            for case .box(_, _, _, let shadow) in layout.marks { #expect(shadow == nil) }
        }
    }

    @Test func voiceOverDiceLaFraseEntera() {
        #expect(state(.next).spoken == "Física a las 15:30, en 2 horas y 25 minutos. Aula 12.")
        #expect(state(.free).spoken == "2 horas libres antes de Física.")
        #expect(state(.face, nil).spoken.hasPrefix("Abre Bob cero."))
        for state in everyState {
            #expect(!state.spoken.isEmpty && !state.spoken.contains(AppName.text), "\(state.kind) \(state.spoken)")
            #expect(layout(state).taps.allSatisfy { !$0.spoken.isEmpty })
        }
    }

    @Test func losBotonesVanAparte() {
        #expect(layout(state(.waiting)).taps.map(\.spoken) == ["Responder"])
        #expect(layout(state(.course)).taps.map(\.spoken) == ["Lección hecha, Álgebra lineal"])
        #expect(layout(state(.today)).taps.map(\.action) == [.link(.today)])
        #expect(layout(state(.ask)).taps.count == 2)
    }

    @Test func enUnPlanElTituloEsLoQueToca() {
        var deck = sample
        deck.courses = [CoursePiece(id: UUID(), name: "Huerto: bancales, semilleros, riego y abonos del año entero", done: 3, total: 210, tone: .paper, isPlan: true,
                                    next: "Sembrar lechugas")]
        let plan = state(.course, deck)
        #expect(text(layout(plan)).contains("Sembrar lechugas") && !text(layout(plan)).contains("Huerto"))
        #expect(layout(plan).taps.map(\.spoken) == ["Sesión hecha, \(deck.courses[0].name)"])
        #expect(plan.spoken.hasPrefix("Huerto: bancales") && plan.spoken.contains("Sembrar lechugas. 3 de 210 sesiones."))
        // Sin saber qué toca, el nombre; y si no cabe, lo de antes de los dos puntos.
        deck.courses[0].next = nil
        #expect(text(layout(state(.course, deck))).contains("Huerto") && !text(layout(state(.course, deck))).contains("bancales"))
        deck.courses[0].name = "Un nombre larguísimo sin dos puntos, con comas, muchas palabras más y todavía otras tantas"
        #expect(!text(layout(state(.course, deck))).contains(",…"))
        deck.courses[0].done = 210
        #expect(text(layout(state(.course, deck))).contains("Terminado"))
    }

    // MARK: Qué se enseña

    private func say(_ state: WidgetState) -> String? { if case .say(let s) = state.content { s.title } else { nil } }

    @Test func sinArchivoSinConectarYPasado() {
        var deck = sample
        deck.isConnected = false
        for kind in WidgetKind.allCases {
            #expect(say(state(kind, nil)) == "Abre Bob-0", "\(kind)")
            #expect((say(state(kind, deck)) == "Sin conectar") == ![.countdown, .weather, .ask, .course].contains(kind), "\(kind)")
        }
        #expect(say(state(.next, at: now.addingTimeInterval(4 * 86_400))) == "Sin leer desde el jueves")
        deck.isSample = true
        #expect(say(state(.next, deck)) == nil)
    }

    @Test func leidoHaceRatoSalvoEnTiempoYCursos() {
        var deck = sample
        deck.readAt = now.addingTimeInterval(-5 * 3600)
        for kind in WidgetKind.allCases { #expect((state(kind, deck).read == "Leído a las 8:05") == (kind != .weather && kind != .course), "\(kind)") }
    }

    @Test func laCuentaAtrasEligeExamenYMandaLaFechaPropia() {
        var deck = sample
        deck.dates.insert(DatePiece(key: "entrega", title: "Ensayo", date: now.addingTimeInterval(86_400), isExam: false, tone: .orange), at: 0)
        func countdown(_ state: WidgetState) -> WidgetState.Countdown? { if case .countdown(let c) = state.content { c } else { nil } }
        #expect(countdown(state(.countdown, deck))?.title == "Examen de Historia")
        #expect(countdown(state(.countdown, deck, choice: WidgetChoice(date: "entrega")))?.number == "Mañana")
        let own = WidgetChoice(date: "entrega", name: "  ", day: now.addingTimeInterval(-86_400))
        #expect(countdown(state(.countdown, deck, choice: own))?.number == "Ya fue" && countdown(state(.countdown, nil, choice: own))?.title == "Tu fecha")
    }

    @Test func elCursoElegidoTerminadoYDeshacer() {
        let id = sample.courses[0].id
        var deck = sample
        deck.courses.append(CoursePiece(id: UUID(), name: "Química", done: 3, total: 3, tone: .paper))
        #expect(text(layout(state(.course, deck, choice: WidgetChoice(course: deck.courses[1].id)))).contains("Terminado"))
        #expect(layout(state(.course, deck, choice: WidgetChoice(course: deck.courses[1].id))).taps.isEmpty)
        #expect(text(layout(state(.course, deck, choice: WidgetChoice(course: UUID())))).contains("Álgebra"))
        let press = LessonPress(course: id, action: UUID(), at: now)
        #expect(layout(state(.course, press: press)).taps.first?.action == .lesson(id, undo: true))
        #expect(layout(state(.course, at: now.addingTimeInterval(121), press: press)).taps.first?.action == .lesson(id, undo: false))
    }

    @Test func hoySoloAfirmaQueNoQuedaNadaSiSeSabe() {
        func empty(_ due: SayPiece, _ waiting: SayPiece) -> String? {
            var deck = sample
            deck.due = only(.say(due))
            deck.waiting = only(.say(waiting))
            if case .today(let today) = state(.today, deck).content { return today.empty?.title }
            return nil
        }
        let calm = SayPiece(title: "Nada.", face: .happy), unknown = SayPiece(title: "No he podido leer tu correo.")
        #expect(empty(calm, calm) == "No queda nada pendiente.")
        #expect(empty(calm, unknown) == unknown.title && empty(unknown, calm) == unknown.title)
    }

    @Test func conTodoPasadoElDiaLoDice() {
        // La muestra tiene una entrega y alguien esperando: sin cara contenta.
        guard case .say(let s) = state(.day, at: now.addingTimeInterval(8 * 3600)).content else { Issue.record("no es una frase"); return }
        #expect(s.title == "Nada más en la agenda." && s.face == .open)
    }

    // MARK: La carpeta compartida

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("widgets-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func unArchivoQueNoSeEntiendeEsComoSiNoHubiera() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(WidgetDeckReader.load(from: folder) == nil && WidgetDeckReader.load(from: nil) == nil)
        for junk in ["", "{", "[1,2]", "{\"next\":null}", String(repeating: "x", count: 3_000_000)] {
            try Data(junk.utf8).write(to: folder.appendingPathComponent("widget.json"))
            #expect(WidgetDeckReader.load(from: folder) == nil)
        }
        try JSONEncoder().encode(sample).write(to: folder.appendingPathComponent("widget.json"))
        #expect(WidgetDeckReader.load(from: folder) == sample)
    }

    @Test func laFotoNoSaleDeSuCarpeta() {
        for good in ["cielo-claros-dia.png", "cielo-1.png"] { #expect(WidgetDeckReader.isPhotoName(good)) }
        for bad in ["cielo-.png", "cielo-../a.png", "../cielo-a.png", "cielo-a/b.png", "cielo-a.jpg", "widget.json", "cielo-a.b.png", "cielo-ñ.png"] {
            #expect(!WidgetDeckReader.isPhotoName(bad), "\(bad)")
        }
    }

    @Test func pulsarApuntaYConElCursoTerminadoOBorradoNo() throws {
        let folder = try folder(), name = "pruebas-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer {
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: name)
        }
        var deck = sample
        deck.courses.append(CoursePiece(id: UUID(), name: "Química", done: 3, total: 3, tone: .paper))
        try JSONEncoder().encode(deck).write(to: folder.appendingPathComponent("widget.json"))
        let presses = LessonPresses(folder: folder, defaults: defaults, now: .now), id = deck.courses[0].id
        #expect(try !presses.press(course: UUID(), undo: false))
        #expect(try !presses.press(course: deck.courses[1].id, undo: false))
        #expect(try !presses.press(course: id, undo: true))
        #expect(try presses.press(course: id, undo: false))
        #expect(WidgetDeckReader.load(from: folder)?.courses[0].done == 15)
        let first = try #require(WidgetInbox(group: folder).pending().first)
        #expect(presses.last(course: id)?.action == first.id)
        #expect(try presses.press(course: id, undo: true))
        #expect(WidgetInbox(group: folder).pending().last?.kind == .lessonUndone(id, of: first.id))
        #expect(presses.last(course: id) == nil && WidgetDeckReader.load(from: folder)?.courses[0].done == 14)
    }

    // MARK: El iPad

    /// Los widgets de un iPad de 11 pulgadas, en color y apagados.
    private func pad(_ state: WidgetState, _ scheme: ColorScheme = .dark, _ mode: WidgetMode = .full) -> WidgetLayout {
        WidgetLayout(state, style: WidgetStyle(look: state.look, scheme: scheme, mode: mode), metrics: .pad)
    }

    /// Se hace a 155 y se ve a 136: lo medido aquí se divide por esto para saber lo que mide en pantalla.
    private let padScale: CGFloat = 155 / 136

    @Test func enElIPadLaLetraSeVeDeCatorceYNadaSeSale() {
        for state in everyState {
            let layout = pad(state), bounds = CGRect(origin: .zero, size: layout.size).insetBy(dx: -4, dy: -3)
            for label in labels(layout) {
                let context = "\(state.kind) \(label.lines)"
                #expect(label.size / padScale >= 13.9, "\(context) \(label.size / padScale)")
                #expect(bounds.contains(label.frame), "\(context) \(label.frame)")
                if label.isAccent { #expect(!label.isCut && label.lines.count == 1, "\(context)") }
            }
        }
    }

    @Test func enElIPadLosTextosNoSePisan() {
        for state in everyState {
            let layout = pad(state), all = labels(layout)
            for (i, a) in all.enumerated() {
                for b in all.dropFirst(i + 1) {
                    let x = a.frame.insetBy(dx: 1, dy: a.size * 0.14), y = b.frame.insetBy(dx: 1, dy: b.size * 0.14)
                    #expect(!x.intersects(y), "\(state.kind): \(a.lines) pisa \(b.lines)")
                }
            }
            for tap in layout.taps {
                for label in labels(layout.marks) {
                    #expect(!label.frame.insetBy(dx: 1, dy: label.size * 0.14).intersects(tap.frame), "\(state.kind): \(label.lines) bajo \(tap.spoken)")
                }
            }
        }
    }

    /// «Aula 12, acaba en 40 min» llegaba hasta la cabeza.
    @Test func enElIPadLaCabezaNoTapaLetra() {
        var deck = sample
        deck.next = only(.event(HourEvent(clock: "14:00", title: "Laboratorio de química", place: "Aula 12", tone: .yellow, at: now.addingTimeInterval(40 * 60), isNow: true)))
        for state in everyState + [state(.today, deck)] {
            let layout = pad(state)
            for case .head(let head) in layout.marks where head.hasBody {
                let center = CGPoint(x: head.box.midX, y: head.box.midY), rx = head.box.width / 2 + 2, ry = head.box.height / 2 + 2
                for label in labels(layout.marks) {
                    let box = label.frame.insetBy(dx: 0, dy: label.size * 0.2)
                    let x = (min(max(center.x, box.minX), box.maxX) - center.x) / rx, y = (min(max(center.y, box.minY), box.maxY) - center.y) / ry
                    #expect(x * x + y * y >= 1, "\(label.lines)")
                }
            }
        }
    }

    /// «Ejemplo» rozaba lo que tenía debajo. Se mide la tinta, no la caja del renglón.
    @Test func enElIPadEjemploTieneSuSitio() {
        var deck = sample
        deck.isSample = true
        deck.readAt = now.addingTimeInterval(-6 * 3600)
        var plan = deck, far = deck, free = deck
        plan.courses[0].next = "Límites y continuidad de funciones de varias variables"
        far.due = only(.task(DueTask(title: "Práctica de laboratorio", tone: .orange, due: now.addingTimeInterval(9 * 86_400))))
        free.free = only(.say(SayPiece(title: "Libre", detail: "Nada hasta mañana a las 10:00.", face: .happy)))
        func top(_ label: WidgetLabel) -> CGFloat {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: label.lines[0], attributes: [.font: AppFont.ctFont(label.size, label.weight, contextual: label.tracking == 0)]))
            return label.frame.minY + label.baseline - CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).maxY
        }
        for state in WidgetKind.allCases.map({ state($0, deck) }) + [state(.course, plan), state(.due, far), state(.free, free)] {
            let layout = pad(state), room = 5 * padScale
            #expect(!text(layout).contains("Leído"))
            guard let at = layout.marks.lastIndex(where: { if case .box = $0 { true } else { false } }), case .box(let badge, _, _, _) = layout.marks[at],
                  case .text(let word)? = layout.marks.last, word.lines == ["Ejemplo"] else { Issue.record("\(state.kind) sin «Ejemplo»"); continue }
            let near = badge.insetBy(dx: -room, dy: 0)
            for mark in layout.marks[..<at] + layout.taps.flatMap(\.marks) {
                switch mark {
                case .text(let label) where label.frame.maxX > near.minX && label.frame.minX < near.maxX:
                    #expect(top(label) >= badge.maxY + room, "\(state.kind) \(label.lines) \((top(label) - badge.maxY) / padScale)")
                case .box(let box, _, _, _) where box.maxX > near.minX && box.minX < near.maxX:
                    #expect(box.minY >= badge.maxY + room, "\(state.kind) \(box) \(badge)")
                case .head(let head):
                    #expect(head.box.minY >= badge.maxY + room || head.box.maxX < near.minX, "\(state.kind) \(head.box) \(badge)")
                default: break
                }
            }
        }
    }

    @Test func enElIPadNoSeCortaHastaCuandoEstasLibre() {
        var deck = sample
        deck.free = only(.say(SayPiece(title: "Libre", detail: "Nada hasta mañana a las 10:00.", face: .happy)))
        #expect(text(pad(state(.free, deck))).contains("a las 10:00."))
    }

    @Test func enElIPadLosBotonesMidenCuarentaYCuatro() {
        for state in everyState {
            for tap in pad(state).taps {
                #expect(tap.frame.height / padScale >= 43.9 && tap.frame.width / padScale >= 43.9, "\(state.kind) \(tap.spoken) \(tap.frame)")
            }
        }
    }

    @Test func enElIPadConElCatalogoSaleTodo() {
        for kind in WidgetKind.allCases {
            #expect(labels(pad(state(kind))).allSatisfy { !$0.isCut }, "\(kind) \(labels(pad(state(kind))).filter(\.isCut).map(\.lines))")
        }
        #expect(pad(state(.ask)).taps.count == 2)
        #expect(text(pad(state(.today))).contains("Aula 12"))
        #expect(pad(state(.course)).taps.map(\.spoken) == ["Lección hecha, Álgebra lineal"])
    }

    @Test func enElIPadElContrasteBasta() {
        func rgba(_ color: Color) -> [Double] {
            let c = color.resolve(in: EnvironmentValues())
            return [Double(c.red), Double(c.green), Double(c.blue), Double(c.opacity)]
        }
        func over(_ top: [Double], _ bottom: [Double]) -> [Double] { (0..<3).map { top[$0] * top[3] + bottom[$0] * (1 - top[3]) } + [1] }
        func light(_ c: [Double]) -> Double {
            let l = c.prefix(3).map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
        }
        for state in everyState where state.kind != .weather {
            for scheme in [ColorScheme.light, .dark] {
                for label in labels(pad(state, scheme)) {
                    let all = label.under.map(rgba), solid = all.filter { $0[3] > 0.99 }, veils = all.filter { $0[3] <= 0.99 }
                    #expect(!solid.isEmpty, "\(state.kind) \(label.lines) sin fondo")
                    for ground in solid {
                        let back = veils.reduce(ground) { over($1, $0) }
                        let a = light(over(rgba(label.ink), back)), b = light(back)
                        #expect((max(a, b) + 0.05) / (min(a, b) + 0.05) >= (label.size >= 24 ? 3 : 4.5), "\(state.kind) \(scheme) \(label.lines)")
                    }
                }
            }
        }
    }

    // MARK: El llavero compartido

    private final class MemoryShelf: ShelfStoring {
        var items: [String: Data] = [:]
        var isLocked = false
        struct Locked: Error {}
        func read(_ account: String) throws -> Data? { if isLocked { throw Locked() }; return items[account] }
        func write(_ account: String, _ data: Data) throws { if isLocked { throw Locked() }; items[account] = data }
        func delete(_ account: String) { items[account] = nil }
        func accounts() throws -> [String] { if isLocked { throw Locked() }; return Array(items.keys) }
    }

    @Test func elMazoVaATrozosYNoDejaViejos() throws {
        let memory = MemoryShelf(), shelf = WidgetShelf(store: memory)
        #expect(try shelf.deck() == nil)
        let big = Data((0..<250_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        try shelf.publish(big)
        #expect(try shelf.deck() == big && memory.items.count == 4)
        #expect(memory.items.values.allSatisfy { $0.count <= WidgetShelf.chunk })
        let small = Data("hola".utf8)
        try shelf.publish(small)
        #expect(try shelf.deck() == small && memory.items.count == 2)
    }

    @Test func loPulsadoVaYVuelveUnaSolaVez() throws {
        let memory = MemoryShelf(), shelf = WidgetShelf(store: memory)
        let app = try folder(), widget = try folder(), name = "pruebas-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer {
            try? FileManager.default.removeItem(at: app)
            try? FileManager.default.removeItem(at: widget)
            defaults.removePersistentDomain(forName: name)
        }
        var deck = sample
        let id = deck.courses[0].id
        try JSONEncoder().encode(deck).write(to: app.appendingPathComponent("widget.json"))
        let courier = WidgetCourier(shelf: shelf, folder: app)
        courier.publish()
        shelf.mirror(into: widget)
        #expect(WidgetDeckReader.load(from: widget) == deck)

        // Se pulsa en el widget y se manda por el llavero.
        #expect(try LessonPresses(folder: widget, defaults: defaults, now: .now).press(course: id, undo: false, send: shelf.send))
        shelf.mirror(into: widget)
        #expect(WidgetDeckReader.load(from: widget)?.courses[0].done == 15)

        #expect(courier.collect() && !courier.collect())
        let action = try #require(WidgetInbox(group: app).pending().first)
        courier.publish()
        #expect(try shelf.presses().count == 1, "con su archivo sin apuntar, se queda")

        // La app la apunta: deck guardado con su id y archivo fuera.
        deck.courses[0].done = 15
        deck.applied = [action.id]
        try JSONEncoder().encode(deck).write(to: app.appendingPathComponent("widget.json"))
        WidgetInbox(group: app).remove([action.id])
        courier.publish()
        #expect(try shelf.presses().isEmpty)
        shelf.mirror(into: widget)
        #expect(WidgetInbox(group: widget).pending().isEmpty && WidgetDeckReader.load(from: widget)?.courses[0].done == 15)
        #expect(!courier.collect())
    }

    @Test func unaYaSumadaQueSigueEnElLlaveroNoSeRepite() throws {
        let memory = MemoryShelf(), shelf = WidgetShelf(store: memory), app = try folder()
        defer { try? FileManager.default.removeItem(at: app) }
        let action = WidgetAction(kind: .lessonDone(sample.courses[0].id), at: .now)
        var deck = sample
        deck.applied = [action.id]
        try JSONEncoder().encode(deck).write(to: app.appendingPathComponent("widget.json"))
        try shelf.send(action)
        #expect(!WidgetCourier(shelf: shelf, folder: app).collect())
        #expect(try shelf.presses().isEmpty && WidgetInbox(group: app).pending().isEmpty)
    }

    /// Doce widgets se recargan cuando quieren: lo recién pulsado no se puede perder.
    @Test func loPulsadoMientrasOtroWidgetSeRecargaNoSePierde() throws {
        final class Slow: ShelfStoring {
            let memory = MemoryShelf()
            var whileListing: (() -> Void)?
            func read(_ account: String) throws -> Data? { try memory.read(account) }
            func write(_ account: String, _ data: Data) throws { try memory.write(account, data) }
            func delete(_ account: String) { memory.delete(account) }
            func accounts() throws -> [String] {
                let found = try memory.accounts(), press = whileListing
                whileListing = nil
                press?()
                return found
            }
        }
        let slow = Slow(), shelf = WidgetShelf(store: slow), widget = try folder(), name = "pruebas-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer {
            try? FileManager.default.removeItem(at: widget)
            defaults.removePersistentDomain(forName: name)
        }
        try shelf.publish(try JSONEncoder().encode(sample))
        shelf.mirror(into: widget)
        let id = sample.courses[0].id
        slow.whileListing = { _ = try? LessonPresses(folder: widget, defaults: defaults, now: .now).press(course: id, undo: false, send: shelf.send) }
        shelf.mirror(into: widget)
        shelf.mirror(into: widget)
        #expect(try shelf.presses().count == 1 && WidgetDeckReader.load(from: widget)?.courses[0].done == 15)

        // Si no se puede mandar, no se da por pulsado.
        slow.memory.isLocked = true
        #expect(throws: (any Error).self) { try LessonPresses(folder: widget, defaults: defaults, now: .now).press(course: id, undo: false, send: shelf.send) }
        #expect(WidgetInbox(group: widget).pending().count == 1)
    }

    /// El llavero sobrevive a borrar la app.
    @Test func reinstaladaNoEnsenaLoDeAntes() throws {
        let memory = MemoryShelf(), shelf = WidgetShelf(store: memory), app = try folder().appendingPathComponent("Widgets")
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        try shelf.publish(try JSONEncoder().encode(sample))
        try shelf.send(WidgetAction(kind: .lessonDone(sample.courses[0].id), at: .now))
        let courier = WidgetCourier(shelf: shelf, folder: app)
        courier.start()
        #expect(memory.items.isEmpty && WidgetInbox(group: app).pending().isEmpty)
        #expect(try app.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        // La segunda vez, lo que haya es de esta.
        try shelf.send(WidgetAction(kind: .lessonDone(sample.courses[0].id), at: .now))
        courier.start()
        #expect(WidgetInbox(group: app).pending().count == 1)
    }

    @Test func conElLlaveroCerradoLaCarpetaSeQuedaComoEstaba() throws {
        let memory = MemoryShelf(), shelf = WidgetShelf(store: memory), widget = try folder()
        defer { try? FileManager.default.removeItem(at: widget) }
        try shelf.publish(try JSONEncoder().encode(sample))
        shelf.mirror(into: widget)
        memory.isLocked = true
        shelf.mirror(into: widget)
        #expect(WidgetDeckReader.load(from: widget) == sample)
        memory.isLocked = false
        memory.items = [:]
        shelf.mirror(into: widget)
        #expect(WidgetDeckReader.load(from: widget) == nil)
    }
}
