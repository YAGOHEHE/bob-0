import AppKit
import NimbusCore
import NimbusGoogle
import SwiftUI
import Testing

private typealias Cases = WeekRenderCases

/// El reparto de Semana y lo que dice y hace su barra. El día es el de las capturas del prototipo.
@MainActor @Suite struct WeekTests {
    private let sizes: [(width: CGFloat, height: CGFloat)] = [(400, 520), (420, 600), (760, 520), (760, 600), (1240, 650), (1240, 780)]

    private func layout(_ board: WeekBoard, width: CGFloat = 760, height: CGFloat = 600, day: Int? = nil, preview: WeekPreview? = nil) -> WeekLayout {
        var days = WeekDays(today: 2)
        if let day { days.choose(day, today: 2) }
        return WeekLayout(width: width, height: height, gap: 14, days: board.days, selection: days, preview: preview)
    }

    private var normal: WeekBoard { Cases.board(Cases.input()) }
    private var crowded: WeekBoard { Cases.board(Cases.input(Cases.ugly(), work: WorkBook())) }

    @Test func losTresAnchos() {
        var days = WeekDays(today: 2)
        #expect(days.chosen == 2 && days.open == [2, 3, 4])
        days.choose(5, today: 2)
        #expect(days.chosen == 5 && days.open == [2, 5, 4])
        days.choose(0, today: 2)
        #expect(days.open.count == 3 && days.open.contains(2) && days.open.contains(0))
        days.choose(0, today: 2)
        days.choose(9, today: 2)
        #expect(days.chosen == 0)
        #expect(WeekDays(today: 6).open == [4, 5, 6])
    }

    @Test func comoElPrototipo() throws {
        let medium = layout(normal)
        #expect(medium.columns.count == 7 && medium.columns.map(\.isFine) == [true, true, false, false, false, true, true])
        #expect(medium.columns[0].frame.width == 44 && abs(medium.columns[2].frame.width - 204) < 1 && abs(medium.columns[3].frame.width - 140) < 1)
        #expect(medium.bar == CGRect(x: 14, y: 518, width: 732, height: 68))
        // Las posiciones de la referencia, con 4 puntos de margen.
        let today = medium.columns[2]
        let tops = today.capsules.map { today.frame.minY + $0.rect.minY }
        #expect(zip(tops, [136, 269, 377]).allSatisfy { abs($0 - $1) <= 4 }, "\(tops)")
        let asked = try #require(medium.columns[3].capsules.first { $0.clash == .over })
        #expect(asked.item.kind == .asked && medium.columns[3].capsules.contains { $0.clash == .under })
        #expect(medium.resolve != nil && medium.resolveItem?.id == asked.item.id)
        // En Pequeña, solo el día elegido.
        let small = layout(normal, width: 420)
        #expect(small.columns.map(\.id) == [2] && small.letters.count == 7)
        #expect(layout(normal, width: 1240, height: 780).columns.allSatisfy { !$0.isFine })
    }

    @Test func nadaSeSaleNiSeTapa() {
        for board in [normal, crowded, Cases.proposed(), Cases.board(Cases.input(Cases.empty()))] {
            for size in sizes {
                for day in 0..<7 {
                    for column in layout(board, width: size.width, height: size.height, day: day).columns {
                        let rects = column.capsules.filter { $0.clash != .over && $0.clash != .under }.map(\.rect) + [column.more].compactMap { $0 }
                        for rect in rects {
                            #expect(rect.minY >= column.track.minY - 0.5 && rect.maxY <= column.track.maxY + 0.5, "\(size) día \(column.id): \(rect) fuera de \(column.track)")
                            #expect(rect.height >= WeekLayout.minHeight - 0.5, "\(size) día \(column.id): \(rect.height)")
                        }
                        for (n, a) in rects.enumerated() {
                            for b in rects.dropFirst(n + 1) {
                                let cross = a.intersection(b)
                                #expect(cross.isNull || cross.height < 0.5, "\(size) día \(column.id): \(a) pisa \(b)")
                            }
                        }
                    }
                }
            }
        }
    }

    @Test func unDiaLleno() throws {
        let column = layout(crowded).columns[2]
        // De doce, ninguna se pierde: a la vista o contadas.
        #expect(column.capsules.filter { !$0.item.isAllDay }.count == 12 && column.capsules.filter(\.isStrip).map(\.extra) == [2] && column.hidden.isEmpty)
        func gap(_ first: String, _ second: String) throws -> CGFloat {
            let a = try #require(column.capsules.first { $0.item.id == first }), b = try #require(column.capsules.first { $0.item.id == second })
            return b.rect.minY - a.rect.maxY
        }
        // Lo libre se nota: de 12 a 14 frente a lo seguido.
        #expect(try gap("u6", "u7") >= 12)
        #expect(try gap("u5", "u6") <= 4)
        // Lo que se pisa sin que nadie pregunte va alternando de lado.
        #expect(column.capsules.first { $0.item.id == "g" } == nil)
        #expect(column.capsules.first { $0.item.id == "u2" }?.clash == .left && column.capsules.first { $0.item.id == "u3" }?.clash == .right)
        // Ni con lo mínimo caben: se cuentan.
        let tiny = layout(crowded, width: 400, height: 440).columns[0]
        #expect(!tiny.hidden.isEmpty && tiny.more != nil)
        #expect(tiny.capsules.filter { !$0.item.isAllDay }.count + tiny.hidden.filter { !$0.isAllDay }.count == 12)
    }

    @Test func loQueCruzaLaMedianoche() throws {
        let week = layout(crowded)
        // La guardia del jueves a las 22:00 acaba el viernes a las 2:00: el viernes no «empieza» a las 0:00.
        #expect(week.columns[3].capsules.first { $0.item.id == "g" }?.continues == false)
        #expect(week.columns[4].capsules.first { $0.item.id == "g" }?.continues == true)
        var snapshot = Cases.sample()
        snapshot.events = [DayEvent(id: "m", title: "Tren", start: Cases.at(1, 0), end: Cases.at(1, 1), response: .accepted)]
        #expect(layout(Cases.board(Cases.input(snapshot))).columns[3].capsules.first { $0.item.id == "m" }?.continues == false)
    }

    @Test func muchasDeTodoElDia() throws {
        var snapshot = Cases.empty()
        snapshot.events = (0..<30).map { DayEvent(id: "t\($0)", title: "Fiesta \($0)", start: Cases.at(0, 0), end: Cases.at(1, 0), isAllDay: true, isBusy: false) }
        for size in sizes {
            let column = try #require(layout(Cases.board(Cases.input(snapshot)), width: size.width, height: size.height).columns.first { $0.id == 2 })
            #expect(column.capsules.count + column.hidden.count == 30 && column.more != nil)
            #expect(column.capsules.allSatisfy { $0.rect.height >= WeekLayout.minHeight - 0.5 && $0.rect.maxY <= column.more!.minY + 0.5 })
        }
    }

    @Test func sinLeerNuncaEsVacio() {
        let board = Cases.board(Cases.input(Cases.unread()))
        for size in sizes {
            #expect(layout(board, width: size.width, height: size.height).columns.allSatisfy { $0.note == "Sin leer" })
        }
        let empty = Cases.board(Cases.input(Cases.empty()))
        #expect(layout(empty).columns.map(\.note) == [nil, nil, "Libre", "Libre", "Libre", nil, nil])
        #expect(layout(normal, day: 6).columns.map(\.note) == [nil, nil, nil, nil, nil, nil, "Libre"])
    }

    @Test func loQueSeEscribe() {
        #expect(WeekLayout.clock(540) == "9:00" && WeekLayout.clock(1440) == "0:00")
        #expect(WeekLayout.dueWord("Vence el ensayo") == "Ensayo" && WeekLayout.dueWord("Vencen los problemas") == "Problemas")
        #expect(WeekLayout.dueWord("Vence: Práctica 3") == "Práctica 3")
        func label(_ short: String, late: Bool = false, more: Int = 0, room: Int) -> String {
            WeekLayout.dueLabel(DueMark(id: "x", short: short, phrase: late ? "X, venció el lunes a las 9:00." : "X, para hoy.", tone: .mint), more: more) { $0.count <= room }
        }
        #expect(label("Vence el informe", room: 20) == "Vence el informe" && label("Vence el informe", more: 1, room: 20) == "Vence el informe +1")
        #expect(label("Vence el informe", more: 1, room: 12) == "Vencen 2" && label("Vence la práctica 3", room: 12) == "Práctica 3")
        #expect(label("Vence el informe", late: true, room: 20) == "Venció el informe" && label("Vencen los problemas", late: true, room: 30) == "Vencieron los problemas")
        #expect(WeekLayout.the("1:00") == "la 1:00" && WeekLayout.the("13:00") == "las 13:00")
        #expect(WeekLayout.proposedDays(Cases.proposed().days) == "hoy, mañana y el viernes")
    }

    @Test func laBarra() throws {
        func bar(_ board: WeekBoard, _ pick: WeekPick? = nil, sending: SendingState = .idle, seconds: Int = 0, ask: WeekAsk? = nil, small: Bool = false) -> WeekBar {
            WeekBar.make(board, pick: pick, sending: sending, secondsLeft: seconds, ask: ask, isSmall: small) { _ in "17:30" }
        }
        #expect(bar(normal).text == nil && bar(normal).buttons.map(\.action) == [.plan])
        let proposed = Cases.proposed()
        #expect(bar(proposed).text == "Cabe todo." && bar(proposed).buttons.map(\.action) == [.discard, .reserve])
        #expect(bar(proposed, small: true).text == "Cabe todo: hoy, mañana y el viernes.")
        let reserved = Cases.reserved()
        #expect(bar(reserved).buttons.map(\.action) == [.removeAll])
        let block = try #require(reserved.days.flatMap(\.items).first { $0.kind == .reserved })
        let reference = try #require(block.reference)
        #expect(bar(reserved, .item(block.id)).buttons.map(\.action) == [.removeAll, .remove(reference)])
        let (item, ask) = try #require(Cases.ask(in: normal))
        let asking = bar(normal, .asking(item.id, later: false), ask: ask)
        #expect(asking.text == "¿Le propongo las 17:30?" && asking.buttons.map(\.action) == [.reply(ask.mailID, ask.accepted), .reply(ask.mailID, ask.proposed)])
        #expect(bar(normal, .due(3)).buttons.map(\.action) == [.start("sample-informe")])
        #expect(bar(normal, .item("no-existe")) == bar(normal))
        // Lo pulsado que ya no existe se olvida: si no, Esc se gastaría en nada.
        #expect(WeekBar.valid(.item("no-existe"), in: normal) == nil && WeekBar.valid(.due(0), in: normal) == nil && WeekBar.valid(.due(3), in: normal) == .due(3))
        #expect(WeekBar.valid(.more(["no-existe"]), in: normal) == nil)
        // Solo cuenta lo que no se ve, y sin alargarse.
        #expect(bar(crowded, .more(["d1", "d2"])).text == "Todo el día: Semana de exámenes parciales y Cumpleaños de Sam.")
        #expect(bar(crowded, .more(["u1", "u2", "u3", "u4", "u5"])).text == "Además: Repaso temprano a las 7:00, Cálculo II a las 8:30, Tutoría a las 9:30 y 2 más.")
        let group = try #require(normal.days[3].items.first { $0.title == "Grupo de estudio" })
        #expect(bar(normal, .item(group.id)).text?.hasSuffix("Se pisa con lo de García.") == true)
        // Un envío que no ha salido no impide mirar ni planificar.
        #expect(bar(normal, .item(group.id), sending: .failed(mailID: "m", reason: "")).text?.hasPrefix("Grupo") == true)
        #expect(bar(normal, sending: .unsure(mailID: "m")).buttons.map(\.action) == [.plan])
        let both = Cases.board(Cases.input(proposal: BoardMaker().plan(Cases.input()), sending: .unsure(mailID: "m")))
        #expect(bar(both, sending: .unsure(mailID: "m")).text == "¿Lo reservo?" && bar(both, sending: .unsure(mailID: "m")).buttons.map(\.action) == [.discard, .reserve])
        #expect(bar(normal, sending: .holding(mailID: "m"), seconds: 4).text == "La respuesta sale en 4 s.")
        // Un envío sin salir no quita «Planificar».
        #expect(bar(normal, sending: .failed(mailID: "m", reason: "")).buttons.map(\.action) == [.retrySend, .plan])
        #expect(bar(normal, sending: .needsPermission(mailID: "m")).buttons.map(\.action) == [.givePermission, .plan])
        #expect(bar(reserved, sending: .failed(mailID: "m", reason: "")).buttons.map(\.action) == [.retrySend])
    }

    @Test func laPreguntaDeLaHora() throws {
        let (item, ask) = try #require(Cases.ask(in: normal))
        let parts = Cases.F.calendar.dateComponents([.hour, .minute], from: ask.proposed)
        let minutes = parts.hour! * 60 + parts.minute!
        // Mientras se pregunta, la cápsula se ve en la hora propuesta, punteada, sin pisar.
        let moved = layout(normal, preview: WeekPreview(itemID: item.id, from: minutes)).columns[3]
        let capsule = try #require(moved.capsules.first { $0.item.id == item.id })
        #expect(capsule.item.from == minutes && capsule.isLoose && capsule.clash == .none)
        #expect(layout(normal, preview: WeekPreview(itemID: item.id, from: minutes)).resolve == nil)
        let stays = layout(normal, preview: WeekPreview(itemID: item.id, from: nil)).columns[3]
        #expect(stays.capsules.contains { $0.isCeded && $0.item.id != item.id })
    }

    // MARK: Los botones, a través del modelo

    private final class Clock: @unchecked Sendable {
        var now: Date
        @MainActor init() { now = Cases.now }
    }

    private func start(_ given: Clock? = nil) async -> (AppModel, WindowModel) {
        let clock = given ?? Clock()
        var environment = AppEnvironment.inert
        environment.now = { clock.now }
        environment.calendar = { Cases.F.calendar }
        environment.toastDuration = .seconds(30)
        let app = AppModel(environment: environment)
        let model = WindowModel(app: app)
        await app.startAndWait()
        app.showSample()
        model.go(.week)
        for _ in 0..<200 where model.screen != .week || model.week.days.isEmpty {
            try? await Task.sleep(for: .milliseconds(5))
            model.go(.week)
        }
        return (app, model)
    }

    private func items(_ model: WindowModel, _ kind: WeekItem.Kind) -> [WeekItem] { model.week.days.flatMap(\.items).filter { $0.kind == kind } }

    @Test(.timeLimit(.minutes(1))) func planificarReservarYQuitar() async throws {
        let (_, model) = await start()
        #expect(model.week.canPlan)
        model.perform(.plan)
        #expect(model.week.isProposing && !items(model, .proposed).isEmpty)
        model.perform(.discard)
        #expect(!model.week.isProposing && items(model, .proposed).isEmpty)
        model.perform(.plan)
        model.perform(.reserve)
        let reserved = items(model, .reserved)
        #expect(reserved.count > 1 && !model.week.isProposing && model.week.hasReservations)
        model.perform(.remove(try #require(reserved.first?.reference)))
        #expect(items(model, .reserved).count == reserved.count - 1)
        model.perform(.removeAll)
        #expect(items(model, .reserved).isEmpty)
        model.toast?.undo?()
        #expect(items(model, .reserved).count == reserved.count - 1)
    }

    @Test(.timeLimit(.minutes(1))) func unaPropuestaViejaNoSeReserva() async throws {
        let clock = Clock()
        let (_, model) = await start(clock)
        model.perform(.plan)
        let first = try #require(items(model, .proposed).first)
        clock.now = clock.now.addingTimeInterval(4 * 3600)
        model.tick()
        model.perform(.reserve)
        // Lo de las 13:15 ya no vale: se propone otra vez, o se dice que no hay hueco.
        #expect(items(model, .reserved).isEmpty && model.toast?.text == "Ha cambiado algo. Mira el plan otra vez.")
        #expect(!items(model, .proposed).contains(where: \.isPast) && first.to < 17 * 60)
        // Ya se ha visto: la segunda vez se reserva justo lo que está a la vista.
        let shown = items(model, .proposed).map { [$0.from, $0.to] }
        model.perform(.reserve)
        #expect(!shown.isEmpty && items(model, .reserved).map { [$0.from, $0.to] } == shown)
    }

    @Test(.timeLimit(.minutes(1))) func elDiaElegidoSeRecuerda() async throws {
        let (_, model) = await start()
        // «Ver el jueves» abre el jueves, también en Pequeña.
        model.go(.today)
        model.perform(LocalAnswer.Action.showWeek(Cases.at(1, 16)))
        #expect(model.screen == .week && model.weekDay == Cases.at(1, 16))
        model.ask()
        #expect(model.weekDay != nil)
        model.back()
        #expect(model.screen == .week && model.weekDay != nil)
        model.go(.today)
        #expect(model.weekDay == nil)
    }

    // MARK: En una ventana de verdad que nunca se enseña

    private func window(_ model: WindowModel, width: CGFloat = 760) async -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: width, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: StageView(model: model))
        host.safeAreaRegions = []
        host.sizingOptions = []
        window.contentView = host
        // Sin ordenarla no reparte clics. Transparente y fuera de la pantalla: no se ve.
        window.alphaValue = 0
        window.orderBack(nil)
        await settle(window)
        return window
    }

    private func settle(_ window: NSWindow, _ turns: Int = 12) async {
        for _ in 0..<turns {
            window.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private func click(_ window: NSWindow, _ point: CGPoint) async {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: point.x, y: 600 - point.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        await settle(window)
    }

    private func type(_ window: NSWindow, _ text: String, code: UInt16 = 0) async {
        for kind in [NSEvent.EventType.keyDown, .keyUp] {
            window.sendEvent(NSEvent.keyEvent(with: kind, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
        }
        await settle(window, 3)
    }

    private func escape(_ window: NSWindow) async -> Bool {
        let handled = window.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!)
        await settle(window)
        return handled
    }

    @Test(.timeLimit(.minutes(1))) func losClicsDeVerdad() async throws {
        let (_, model) = await start()
        let window = await window(model)
        let week = layout(model.week)
        // Con nada pulsado, Esc es de la ventana.
        #expect(await !escape(window))
        // «Planificar», abajo a la derecha.
        await click(window, CGPoint(x: week.bar.maxX - 40, y: week.bar.midY))
        #expect(model.week.isProposing)
        // «Reservar» queda en el mismo sitio.
        await click(window, CGPoint(x: week.bar.maxX - 40, y: week.bar.midY))
        #expect(!model.week.isProposing && model.week.hasReservations)
        // Una cápsula, y Esc para soltarla.
        let physics = try #require(layout(model.week).columns[2].capsules.first { $0.item.title == "Física" })
        await click(window, CGPoint(x: week.columns[2].frame.minX + physics.rect.midX, y: week.columns[2].frame.minY + physics.rect.midY))
        #expect(await escape(window))
        #expect(await !escape(window))
        // Una columna estrecha se abre pulsando en cualquier altura, también encima de una cápsula.
        await click(window, CGPoint(x: week.columns[0].frame.midX, y: week.columns[0].frame.minY + 140))
        #expect(model.weekDay == model.week.days[0].date)
        window.orderOut(nil)
        window.contentView = nil
    }

    @Test(.timeLimit(.minutes(1))) func resolverYLaMedianoche() async throws {
        let clock = Clock()
        let (_, model) = await start(clock)
        let window = await window(model)
        let resolve = try #require(layout(model.week).resolve)
        await click(window, CGPoint(x: resolve.midX, y: resolve.midY))
        // Pregunta la hora: nada ha salido todavía, y Esc lo deja como estaba.
        #expect(model.screen == .week && model.sending == .idle)
        #expect(await escape(window))
        await click(window, CGPoint(x: resolve.midX, y: resolve.midY))
        let bar = layout(model.week).bar
        await click(window, CGPoint(x: bar.maxX - 40, y: bar.midY))
        guard case .reply(_, let at) = model.assistant else { Issue.record("No abre la respuesta"); return }
        #expect(model.screen == .assistant && at == Cases.at(1, 17, 30) && model.sending == .idle)
        model.back()
        await settle(window)
        // Con otro día elegido y la ventana abierta, a medianoche vuelve a mandar hoy.
        let first = layout(model.week).columns[0].frame
        await click(window, CGPoint(x: first.midX, y: first.minY + 140))
        #expect(model.weekDay != nil)
        clock.now = Cases.at(1, 0, 1)
        model.tick()
        await settle(window)
        #expect(model.week.days[3].isToday && model.weekDay == nil)
        window.orderOut(nil)
        window.contentView = nil
    }

    @Test(.timeLimit(.minutes(1))) func elTecladoDeVerdad() async throws {
        let (_, model) = await start()
        let window = await window(model)
        let week = layout(model.week)
        // Se escribe en la barra y se pregunta.
        func fields(_ view: NSView) -> [NSTextField] { (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap(fields) }
        let field = try #require(window.contentView.map(fields)?.first)
        #expect(week.bar.contains(field.convert(field.bounds, to: window.contentView)))
        window.makeFirstResponder(field)
        await settle(window, 3)
        await type(window, "q")
        await type(window, "\r", code: 36)
        #expect(model.screen == .assistant && model.assistant == .ask("q"))
        // Sin IA, la pregunta lleva a conectar una: el primer Esc vuelve a las sugerencias y el segundo sale.
        model.back()
        await settle(window)
        #expect(model.screen == .assistant)
        model.back()
        await settle(window)
        #expect(model.screen == .week)
        window.makeFirstResponder(window.contentView.map(fields)?.first)
        await type(window, "\u{f703}", code: 124)
        #expect(model.weekDay == model.week.days[3].date)
        await type(window, "\u{f702}", code: 123)
        #expect(model.weekDay == model.week.days[2].date)
        window.orderOut(nil)
        window.contentView = nil
    }

    /// Lo que recorre VoiceOver, en su orden.
    private func spoken(_ element: AnyObject) -> [AnyObject] {
        let children = (element.accessibilityChildren?() ?? nil) ?? []
        return children.isEmpty ? [element] : children.flatMap { spoken($0 as AnyObject) }
    }

    @Test(.timeLimit(.minutes(1))) func loQueRecorreVoiceOver() async throws {
        let (_, model) = await start()
        for width in [CGFloat(420), 760] {
            let window = await window(model, width: width)
            let content = try #require(window.contentView)
            // Como si hubiera un lector de pantalla: SwiftUI no monta el árbol hasta entonces.
            _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true as NSNumber, with: "AXEnhancedUserInterface" as NSString)
            _ = spoken(content)
            await settle(window)
            let all = spoken(content)
            let names = all.compactMap { $0.accessibilityLabel?() ?? nil }
            func place(_ name: String) throws -> Int { try #require(names.firstIndex { $0.hasPrefix(name) }, "\(name) en \(names)") }
            // Los días, lo de cada día por su hora, y al final la barra.
            #expect(try place("Cálculo, hoy") < place("Física, hoy") && place("Física, hoy") < place("Entrenamiento, hoy") && place("Entrenamiento, hoy") < place("Problemas del tema 7"))
            #expect(try place("Problemas del tema 7") < place("Hablar con") && place("Hablar con") < place("Planificar"))
            if width == 760 {
                #expect(try place("Abrir martes 13") < place("miércoles 14") && place("miércoles 14") < place("jueves 15"))
                // Pulsar el nombre de otro día lo elige.
                _ = all.first { ($0.accessibilityLabel?() ?? nil)?.hasPrefix("jueves 15") == true }?.accessibilityPerformPress?()
                await settle(window)
                #expect(model.weekDay == model.week.days[3].date)
            } else {
                #expect(try place("lunes 12") < place("domingo 18") && place("domingo 18") < place("Cálculo, hoy"))
            }
            window.orderOut(nil)
            window.contentView = nil
        }
    }

    @Test(.timeLimit(.minutes(1))) func responderYEmpezar() async throws {
        let (_, model) = await start()
        let asked = try #require(items(model, .asked).first)
        let choice = try #require(model.weekAsk(for: asked))
        #expect(choice.proposed > choice.accepted)
        model.perform(.reply(choice.mailID, choice.proposed))
        #expect(model.screen == .assistant && model.assistant == .reply(mailID: choice.mailID, at: choice.proposed))
        model.go(.week)
        let due = try #require(model.week.days.flatMap(\.dues).first)
        model.perform(.start(due.id))
        #expect(model.screen == .today && model.today.task?.id == due.id && model.today.task?.isRunning == true)
    }
}
