import AppKit
import NimbusCore
import SwiftUI
import Testing

private typealias Cases = WeekRenderCases

@MainActor private final class Clock: @unchecked Sendable {
    var now = Cases.now
}

/// Lo de la última vuelta fuera del asistente.
@MainActor @Suite struct RestoTests {
    private func start(_ clock: Clock) async -> (AppModel, WindowModel) {
        var environment = AppEnvironment.inert
        environment.now = { [clock] in MainActor.assumeIsolated { clock.now } }
        environment.calendar = { Cases.F.calendar }
        environment.toastDuration = .seconds(30)
        let app = AppModel(environment: environment)
        let model = WindowModel(app: app)
        await app.startAndWait()
        app.showSample()
        for _ in 0..<200 where model.screen != .today || model.today.task == nil {
            try? await Task.sleep(for: .milliseconds(5))
            model.go(.today)
        }
        return (app, model)
    }

    @Test(.timeLimit(.minutes(1))) func elRelojSoloRecalculaCuandoCambiaAlgoQueSeVe() async {
        let clock = Clock()
        let (_, model) = await start(clock)
        // La tarea empieza a mitad de un minuto: su cuenta no cambia cuando el reloj.
        clock.now = Cases.now.addingTimeInterval(20)
        model.startTask()
        let started = model.now
        for second in [1.0, 2, 30] {
            clock.now = started.addingTimeInterval(second)
            model.tick()
            #expect(model.now == started, "a los \(second) s")
        }
        // Cambia el minuto del reloj.
        clock.now = started.addingTimeInterval(40)
        model.tick()
        #expect(model.now == clock.now)
        // Y el que queda, veinte segundos después.
        clock.now = started.addingTimeInterval(60)
        model.tick()
        #expect(model.now == clock.now)
    }

    @Test(.timeLimit(.minutes(1))) func desdeElAsistenteNoSeReservaUnPlanQueNoSeContó() async {
        let clock = Clock()
        let (_, model) = await start(clock)
        _ = model.answer(.plan)
        clock.now = clock.now.addingTimeInterval(4 * 3600)
        model.perform(.reservePlan)
        #expect(!model.week.hasReservations && model.week.isProposing)
        #expect(model.toast?.text == "Ha cambiado algo. Mira el plan otra vez.")
    }

    @Test func elAvisoDePequenaNoTapaBotones() {
        #expect(StageView.toastRoom(isSmall: true, hasToast: true, screen: .courses, isRunning: false) > 54)
        #expect(StageView.toastRoom(isSmall: true, hasToast: true, screen: .week, isRunning: false) > 54)
        #expect(StageView.toastRoom(isSmall: true, hasToast: true, screen: .today, isRunning: true) > 54)
        // Debajo solo está la píldora de preguntar.
        #expect(StageView.toastRoom(isSmall: true, hasToast: true, screen: .today, isRunning: false) == 0)
        #expect(StageView.toastRoom(isSmall: false, hasToast: true, screen: .courses, isRunning: false) == 0)
        #expect(StageView.toastRoom(isSmall: true, hasToast: false, screen: .courses, isRunning: false) == 0)
    }

    private func views<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        (view as? T).map { [$0] } ?? view.subviews.flatMap { views(type, in: $0) }
    }

    private func host(_ view: some View, width: CGFloat, height: CGFloat) async -> (NSWindow, NSView) {
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: width, height: height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        window.contentView = host
        window.alphaValue = 0
        window.orderBack(nil)
        await settle(host)
        return (window, host)
    }

    private func settle(_ view: NSView) async {
        for _ in 0..<8 {
            view.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    @Test(.timeLimit(.minutes(1))) func conLaVentanaTapadaNoSeMueveNada() async throws {
        let (_, model) = await start(Clock())
        model.startTask()
        #expect(!model.isInSight)
        model.setInSight(true)
        let (window, content) = await host(StageView(model: model), width: 760, height: 600)
        defer { window.contentView = nil }
        func moving() throws -> [Bool] {
            let glow = try #require(views(BreathingGlowView.self, in: content).first?.layer?.sublayers?.first)
            let colon = try #require(views(PulseView.self, in: content).first?.layer)
            let body = try #require(views(PersonaBreathingView.self, in: content).first?.host.layer)
            return [glow.animationKeys()?.contains("breathing") == true, colon.animationKeys()?.contains("pulse") == true,
                    body.animationKeys()?.contains("breathing") == true]
        }
        #expect(try moving() == [true, true, true])
        #expect(model.persona.isOnScreen)
        model.setInSight(false)
        await settle(content)
        #expect(try moving() == [false, false, false])
        #expect(!model.persona.isOnScreen && !model.isInSight)
        model.setInSight(true)
        await settle(content)
        #expect(try moving() == [true, true, true])
        #expect(model.persona.isOnScreen)
        model.setInSight(false)
    }

    /// Contraste de CSS entre dos colores opacos.
    private func contrast(_ a: [Double], _ b: [Double]) -> Double {
        func light(_ c: [Double]) -> Double {
            let l = c.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
        }
        return (max(light(a), light(b)) + 0.05) / (min(light(a), light(b)) + 0.05)
    }

    private func rgba(_ color: Color) -> [Double] {
        let c = color.resolve(in: EnvironmentValues())
        return [Double(c.red), Double(c.green), Double(c.blue), Double(c.opacity)]
    }

    /// El peor contraste de una letra dentro de `rect` sobre el fondo, con la luz en todo su vaivén.
    private func worst(_ ink: Color, in rect: CGRect, of window: CGSize, _ theme: Theme, strength: Double = 1) -> Double {
        let glow = rgba(theme.glow), place = GlowPlace(width: window.width, isLight: theme.isLight)
        var low = Double.infinity
        for phase in stride(from: 0.0, through: 1, by: 0.25) {
            let center = CGPoint(x: window.width * (place.center.x + BreathingGlowView.drift.width * phase),
                                 y: window.height * (place.center.y + BreathingGlowView.drift.height * phase))
            let grow = 1 + (BreathingGlowView.growth - 1) * phase
            let near = CGPoint(x: min(max(center.x, rect.minX), rect.maxX), y: min(max(center.y, rect.minY), rect.maxY))
            let distance = hypot((near.x - center.x) / (window.width * place.size.width / 2 * grow), (near.y - center.y) / (window.height * place.size.height / 2 * grow))
            let alpha = glow[3] * strength * max(0, 1 - distance)
            // El degradado cae casi a plomo: a esa altura, entre su primer color y el del medio.
            let first = rgba(theme.ground[0]), middle = rgba(theme.ground[1]), k = min(1, 2 * near.y / window.height)
            let ground = (0..<3).map { first[$0] * (1 - k) + middle[$0] * k }
            low = min(low, contrast(rgba(ink), (0..<3).map { ground[$0] * (1 - alpha) + glow[$0] * alpha }))
        }
        return low
    }

    /// La luz tiene la fuerza del prototipo y no cae detrás de la letra pequeña: la navegación, los renglones de Hoy y Semana entera.
    @Test func laLetraSeLeeSobreElVerde() {
        let c = rgba(Theme.color.glow)
        #expect(abs(c[3] - 0.36) < 0.001)
        for theme in [Theme.color, Theme.light] {
            for (w, h) in [(400.0, 520.0), (420, 600), (460, 600), (520, 600), (580, 600), (640, 600), (679, 600), (760, 520), (760, 600), (900, 640), (1240, 650), (1240, 780)] {
                let window = CGSize(width: w, height: h), name = "\(theme.isLight ? "claro" : "color") \(Int(w))x\(Int(h))"
                let nav = Screen.tabs.reduce(0) { $0 + TextFit.width($1.title, font: AppFont.ctFont(15, 640)) + 26 }
                let bar = worst(theme.over, in: CGRect(x: w - 16 - nav + 13, y: 17, width: nav - 26, height: 18), of: window, theme)
                #expect(bar >= 4.5, "\(name), navegación: \(bar)")
                // Lo de debajo de lo siguiente. En Pequeña, con un título largo, empieza bastante más arriba.
                let today = TodayLayout(width: w, height: h, gap: theme.gap, hasTask: true, hasWaiting: true, isRunning: false, hasTwoLines: true)
                let lines = CGRect(x: today.hour.minX + 14, y: today.hour.maxY - 13 - 40, width: today.head.minX - 40, height: 40)
                let detail = worst(theme.over2, in: lines, of: window, theme)
                #expect(detail >= 4.5, "\(name), Hoy: \(detail)")
                let hour = worst(theme.over, in: today.hour, of: window, theme)
                #expect(hour >= 3, "\(name), la hora: \(hour)")
                let week = worst(theme.over2, in: CGRect(x: 14, y: 48, width: w - 28, height: h - 100), of: window, theme, strength: theme.glowOnSmallText)
                #expect(week >= 4.5, "\(name), Semana: \(week)")
            }
        }
    }

    /// En el mínimo, una dirección larga: nunca acaba un renglón en su punto, ni queda una palabra sola, ni se mete debajo de las piedras.
    @Test func laDireccionLargaEnElMinimo() {
        let to = "respuestas@secretaria-docente.example.edu"
        let layout = AssistantLayout(window: CGSize(width: 400, height: 520), gap: 14, kind: .letter, hasPie: true)
        for text in ["Va a \(to), no a la dirección desde la que te escribe.", "Va a \(to). Aunque cierres la ventana, saldrá.",
                     "Va a \(to), no a la dirección desde la que te escribe. Si es lo que quieres, pulsa «Sí,\u{a0}enviar»."] {
            let lines = AssistantText.addressLines(text, size: 17, weight: 470, tracking: -0.006, width: layout.width)
            #expect(lines.joined(separator: " ").replacingOccurrences(of: " .", with: ".") == text, "\(lines)")
            #expect(lines[0] == "Va a respuestas@secretaria-docente", "\(lines)")
            #expect(lines.last!.split(separator: " ").count > 1, "\(lines)")
        }
    }

    @Test func losRenglonesSeCortanPorDondeSeLee() {
        #expect(AssistantText.tiedPhrase("Buenos días, Alex.") == "Buenos\u{a0}días, Alex.")
        #expect(AssistantText.tiedPhrase("Buenas noches.") == "Buenas\u{a0}noches.")
        #expect(AssistantText.tiedPhrase("Hola de nuevo.") == "Hola de\u{a0}nuevo.")
        // Dos frases en dos renglones: una en cada uno, si caben.
        func lines(_ text: String, _ width: CGFloat) -> [String] {
            CourseText.bySentence(text, TextFit.fit(text, size: 17, min: 14, lines: 3, extraLines: 4, weight: 520, width: width), weight: 520, width: width).lines
        }
        #expect(lines("Sin fecha. Quedan 12 h 40 min.", 175) == ["Sin fecha.", "Quedan 12 h 40 min."])
        #expect(lines("Sin fecha. Quedan 12 h 40 min.", 400) == ["Sin fecha. Quedan 12 h 40 min."])
        #expect(lines("Con tres a la semana llegas al 28 de febrero.", 200).count == 2)
    }

    @Test func laCartaQueNoSeVeEnteraLoEnsena() {
        #expect(PaperView.hidesMore(lines: 3, lineHeight: 24, height: 48))
        #expect(!PaperView.hidesMore(lines: 3, lineHeight: 24, height: 72))
        #expect(!PaperView.hidesMore(lines: 1, lineHeight: 24, height: 48))
    }

    /// En Pequeña, la que pregunta asoma de su columna sin tocar el borde de la ventana.
    @Test func laQuePreguntaNoTocaElBorde() throws {
        for (w, h) in [(400.0, 520.0), (420, 600), (600, 600)] {
            var days = WeekDays(today: 2)
            days.choose(3, today: 2)
            let layout = WeekLayout(width: w, height: h, gap: 14, days: Cases.board(Cases.input()).days, selection: days, preview: nil)
            let column = try #require(layout.columns.first { $0.id == 3 })
            let asked = try #require(column.capsules.first { $0.clash == .over })
            #expect(column.frame.minX + asked.rect.maxX <= w - 10, "\(w): \(column.frame.minX + asked.rect.maxX)")
        }
    }

    /// Los nombres de lo mismo no cambian de una pantalla a otra.
    @Test func elPrecioLlevaSiempreLaMismaMoneda() {
        #expect(AskScreen.shortCost(0.004) == "0,004 USD" && AskScreen.shortCost(0) == "< 0,001 USD")
    }

    /// Cuánto ocupa a lo ancho lo que se ve, en una ventana de verdad.
    private func inkWidth(_ view: some View) async -> Int {
        let (window, content) = await host(view.foregroundStyle(.black).frame(width: 500, height: 220).background(Color.white), width: 500, height: 220)
        defer { window.contentView = nil }
        let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
        content.cacheDisplay(in: content.bounds, to: rep)
        let columns = (0..<rep.pixelsWide).filter { x in (0..<rep.pixelsHigh).contains { y in (rep.colorAt(x: x, y: y)?.redComponent ?? 1) < 0.5 } }
        return (columns.last ?? 0) - (columns.first ?? 0)
    }

    @Test(.timeLimit(.minutes(1))) func elEspaciadoNoRecortaLaUltimaLetra() async {
        let size = 150.0, tracking = -0.036
        for text in ["17", "1T"] {
            var reference = AttributedString(text)
            reference[reference.startIndex..<reference.index(beforeCharacter: reference.endIndex)].kern = tracking * size
            let good = await inkWidth(Text(reference).font(.app(size, 570)).fixedSize())
            let drawn = await inkWidth(FittedText(fit: .init(size: size, lines: [text]), weight: 570, tracking: tracking))
            #expect(abs(good - drawn) <= 1, "\(text): \(drawn) de \(good)")
        }
    }
}
