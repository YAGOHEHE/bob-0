import NimbusCore
import SwiftUI

// El escenario del iPad: las mismas piezas que el del Mac (fondo, personaje, pantalla), con la barra abajo, la talla vertical,
// los gestos y el giro. El del Mac está en `Stage.swift` y no pasa por aquí.

extension EnvironmentValues {
    /// Solo lo pone el iPad (y `--render alto-…`).
    @Entry var isPad = false
    /// Solo para `--render`: la ventana entera cuando lo dibujado es lo que deja libre el teclado.
    @Entry var renderFullSize: CGSize?
    /// En apaisado, el trozo de la fila de la barra que Semana usa para la suya, en puntos de la pantalla. Nil: no hay.
    @Entry var padBarSlot: CGRect?
    /// La hora arrastrada de Tiempo, compartida entre la talla vertical y la apaisada. Nil en el Mac.
    @Entry var sharedWeatherHand: WeatherHand?
    /// Lo pulsado en Semana, compartido igual. Nil en el Mac.
    @Entry var sharedWeekHand: WeekHand?
    /// A quién se mira en Hoy y el cálculo abierto, compartidos entre la talla vertical y la apaisada. Nil en el Mac.
    @Entry var sharedToday: TallTodayState?
    /// La ventana está cambiando de forma.
    @Entry var isTurning = false
}

/// Lo pulsado en Semana. Aguanta el giro; al irse a otra pantalla se olvida.
@MainActor @Observable final class WeekHand {
    var pick: WeekPick?
    var ask: WeekAsk?
    /// Un día pasado que se ha tocado: se dice lo que tuvo.
    var past: Int?
    /// El aviso de arriba, abierto para ver sus botones.
    var isNoticeOpen = false

    func clear() {
        if pick != nil { pick = nil }
        if ask != nil { ask = nil }
        if past != nil { past = nil }
        if isNoticeOpen { isNoticeOpen = false }
    }
}

extension StageView {
    /// Lo que la cápsula de estado baja a las pantallas cuando no son de la talla vertical.
    private static let padShift: CGFloat = 50

    func padStage(_ size: CGSize, full: CGSize, theme: Theme) -> some View {
        let screen = model.screen
        let status = screen == .start ? nil : model.status
        // En Preguntar no sale la cápsula, y la talla vertical no le guarda sitio.
        let tall = TallStage(full: full, free: size, hasStatus: status != nil && screen != .assistant)
        let isKeyboardUp = size.height < full.height - 100
        let isAtRest = screen == .assistant && isAskAtRest
        let isResting = isAtRest && model.isAskResting && tall != nil && !isKeyboardUp
        let bar = tall?.bar ?? BarLayout(window: size)
        // Semana trae su propio campo para preguntar; en apaisado, en la misma fila que las cuatro palabras.
        let isWeek = screen == .week && tall == nil
        let weekOwnsRow = isWeek && size.width >= 1000
        // Con teclado de verdad iPadOS deja abajo una tira baja: al buscar ciudad, la barra subía y tapaba los días.
        let isStripUp = tall != nil && screen == .weather && size.height < full.height - 30
        let isBarShown = screen != .start && (screen != .assistant || isResting) && !(isKeyboardUp && !weekOwnsRow) && !isStripUp
        let isAskShown = isBarShown && !isWeek
        let shift: CGFloat = tall == nil && status != nil && screen != .assistant ? Self.padShift : 0
        let toastInAsk = isAskShown && !bar.isRoundAsk
        // En Cursos vertical, marcar no saca el aviso común: «Deshacer» sale en el sitio de la frase.
        let isUndoInPlace = tall != nil && screen == .courses && model.plan == nil && model.isUndoInPlace
        let toast = isUndoInPlace ? nil : model.toast
        let toastRoom: CGFloat = tall == nil && !toastInAsk && model.toast != nil && bar.isSmall ? 68 : 0

        // Hasta dónde llega cada pantalla. La vertical, la ventana entera; las de siempre, hasta la barra.
        func height(_ screen: Screen) -> CGFloat {
            if tall != nil || isKeyboardUp || screen == .assistant || screen == .start || (screen == .week && size.width >= 1000) { return size.height }
            return bar.y - toastRoom
        }
        // En vertical, lo de siempre de Preguntar (conversación o teclado) empieza bajo ajustes y cerrar.
        // En la partida apaisada con el teclado, también: ahí van a la izquierda, donde los ojos.
        let underButtons: CGFloat = if let tall, !isResting, !isGreetingShown { tall.y(58) + tall.touch(64) - 16 }
            else if tall == nil, bar.isSmall, size.height <= 460, !isGreetingShown { 40 } else { 0 }
        // En apaisado con teclado no sobra alto: se les deja sitio a lo ancho.
        // Preguntar en reposo, a todo lo ancho, lleva sus piedras por debajo de los botones (dibujo 26).
        // La carta, igual, y con «Su correo» en el sitio de ajustes (dibujo 24).
        let isWriting = tall == nil && isKeyboardUp && size.width >= 1000 && size.height <= 460 && screen == .assistant && replyMail != nil
        let besideButtons: CGFloat = tall == nil && isKeyboardUp && !bar.isSmall && !isGreetingShown && !(size.width >= 1000 && isAtRest) && !isWriting ? 146 : 0
        let slot = weekOwnsRow ? bar.rest.offsetBy(dx: 0, dy: -shift) : nil

        let isTurning = padSettled != 0 && padSettled != size.width, longest = max(full.width, full.height)

        return ZStack(alignment: .topLeading) {
            StageGround(isMoving: !isRendering && !reduceMotion && chrome.backdrop == nil, isUnderSmallText: screen == .week)
                .modifier(UnderKeyboard(full: full, free: size))
                // Al girar se ve un momento más ancho o más alto de lo que ya mide la ventana.
                .background(alignment: .topLeading) { if isTurning { theme.ground.last.frame(width: longest, height: longest) } }

            // En su propia pila: lo que se va se pinta detrás de lo demás, y el cielo desaparecía de golpe tras el fondo.
            ZStack(alignment: .topLeading) {
                if let backdrop = chrome.backdrop { WeatherBackdropView(backdrop: backdrop).modifier(UnderKeyboard(full: full, free: size)).transition(.opacity) }
            }

            // Lo que Hoy pone detrás de Bob-0.
            ZStack(alignment: .topLeading) {
                if let tall, visits.contains(where: { $0.screen == .today }) {
                    // Llega y se va con la pantalla, también al girar: de golpe, la hora se quedaba un momento en tinta sobre el fondo.
                    ScreenLayer(isLeaving: screen != .today) { TallTodayBehind(model: model, stage: tall, state: padToday).tallPiece(0, still: true) }
                        .transition(.blockFace)
                }
            }
            .animation(isRendering ? nil : .easeInOut(duration: 0.3), value: tall != nil)

            PersonaView(persona: model.persona)
                .compositingGroup()
                .mask { OutsideSheet(sheet: chrome.backdrop?.sheet ?? .zero, radius: chrome.backdrop?.sheetRadius ?? 0) }
                .modifier(UnderKeyboard(full: isTurning ? CGSize(width: longest, height: longest) : CGSize(width: size.width, height: full.height), free: size))
                .task(id: size.width) {
                    guard !isRendering else { return }
                    try? await Task.sleep(for: .milliseconds(padSettled == 0 ? 0 : 800))
                    if !Task.isCancelled { padSettled = size.width }
                }

            ZStack(alignment: .topLeading) {
                let all = visits
                ForEach(all, id: \.self) { visit in
                    let isAsk = visit.screen == .assistant
                    let drop = isAsk ? underButtons : shift
                    ScreenLayer(isLeaving: visit != all.last) {
                        padContent(visit.screen, tall: tall, isResting: isResting, drop: drop,
                                   free: CGSize(width: size.width - (isAsk ? besideButtons : 0), height: max(0, height(visit.screen) - drop)))
                            .environment(\.tallScale, tall?.base)
                    }
                    .frame(width: size.width, height: height(visit.screen), alignment: .topLeading)
                }
            }
            .environment(\.padBarSlot, slot)
            .environment(\.sharedWeatherHand, model.weatherHand)
            .environment(\.sharedToday, padToday)
            .environment(\.sharedWeekHand, padWeek)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .backgroundPreferenceValue(PersonaPlacementKey.self) { placement in
                GeometryReader { PersonaDriver(persona: model.persona, placement: placement, proxy: $0, whole: tall?.full.height) }
            }
            .onPreferenceChange(StageChromeKey.self) { chrome = $0 }
            // Al girar, una se va antes de que llegue la otra: cruzadas se veían las letras dos veces.
            .animation(isRendering ? nil : .easeInOut(duration: 0.3), value: tall != nil)

            if isBarShown {
                ZStack(alignment: .topLeading) {
                    PadNavBar(model: model, layout: bar, track: padSwipe).padPlace(bar.nav)
                    if isAskShown { PadAskPill(model: model, layout: bar, isTall: tall != nil, isCovered: toastInAsk && toast != nil).padPlace(bar.ask) }
                }
                // Al salir de Preguntar, espera a que se vaya el campo de debajo; al salir el teclado, se funde.
                .transition(.blockFace)
            }

            // El reloj, en Hoy apaisado.
            if screen == .today, isBarShown, tall == nil, !bar.isSmall, size.width >= 1000 {
                PadClockSlot().padPlace(CGRect(x: bar.nav.maxX + 16, y: bar.y, width: bar.ask.minX - bar.nav.maxX - 32, height: bar.nav.height))
            }

            if screen == .assistant, !isGreetingShown {
                // En la pantalla partida, a la izquierda: a la derecha van las piedras.
                let isNarrow = tall == nil && bar.isSmall
                // Los de los dibujos 24 y 26 en la ventana ancha.
                let isWide = tall == nil && size.width >= 1000
                let side = tall?.touch(64) ?? (isNarrow ? 44 : isWide ? 58 : 56)
                PadCornerButtons(model: model, size: side, spacing: tall?.pt(16) ?? (isWide ? 12 : 14), mail: isWriting ? theirMail : nil)
                    .frame(width: size.width - 2 * (isNarrow ? 12 : TallStage.margin), alignment: isNarrow ? .leading : .trailing)
                    .offset(x: isNarrow ? 12 : TallStage.margin, y: tall?.y(58) ?? (isWide ? 40 : 32))
                    // No encima de lo que se va.
                    .transition(.blockFace)
            }

            // En Preguntar y Responder no: caería en los ojos.
            if let status, screen != .assistant {
                let rect = tall?.statusRect ?? CGRect(x: TallStage.margin, y: 28, width: size.width - 2 * TallStage.margin, height: 44)
                PadStatusPill(pill: status, chrome: chrome) { model.act(on: status) }
                    .frame(width: rect.width, alignment: .leading)
                    .offset(x: rect.minX, y: rect.minY)
            }

            // En una conversación lo pone ella (`PadToastPlace`), donde no tapa botones.
            if let toast, screen != .assistant || isResting || isGreetingShown {
                // En su sitio de la barra; si no lo hay, justo encima de ella y a todo lo ancho.
                let above = CGRect(x: 12, y: (isBarShown ? bar.y : size.height - 20) - 68, width: size.width - 24, height: 60)
                // En Semana apaisada, encima de su campo; si la fila está diciendo algo o proponiendo, sobre ella.
                let isRowBusy = padWeek.pick != nil || padWeek.ask != nil || model.week.isProposing
                let onWeek = isRowBusy ? CGRect(x: bar.ask.minX, y: bar.y - 72, width: bar.ask.width, height: 60) : bar.ask
                let rect = toastInAsk ? bar.ask : weekOwnsRow && !isKeyboardUp ? onWeek : above
                PadToast(toast: toast, height: rect.height, isInAsk: toastInAsk, isTall: tall != nil) { model.hideToast() }
                    .padPlace(rect)
                    .transition(toastInAsk ? .blockFace : .opacity)
                    .id(toast.id)
            }

            if isRendering { PadSystemMarks(size: size) }
        }
        .environment(\.isTurning, isTurning)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        .modifier(PadSwiping(stage: self))
        .animation(isRendering ? nil : .stage(0.3), value: model.toast?.id)
        .animation(isRendering ? nil : .easeOut(duration: 0.4), value: chrome.backdrop != nil)
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): model.persona.pointer(point)
            case .ended: model.persona.pointer(nil)
            }
        }
        .onChange(of: model.screen, initial: true) { stack = visits.suffix(4) }
        .task(id: model.screen) {
            try? await Task.sleep(for: .milliseconds(210))
            guard !Task.isCancelled else { return }
            stack = visits.suffix(1)
            if model.screen != .week { padWeek.clear() }
            if model.screen != .today { padToday.isAdjusting = false }
            if model.screen != .weather, model.persona.tint != nil { model.persona.tint = nil }
        }
    }

    /// Una línea por pantalla. Con talla vertical, la de `Screens/Tall/`; si no, la de siempre.
    /// Lo que baja va dentro de cada una: la que se va no se mueve al sitio de la que llega.
    @ViewBuilder private func padContent(_ screen: Screen, tall: TallStage?, isResting: Bool, drop: CGFloat, free: CGSize) -> some View {
        if let tall, screen != .start, screen != .assistant || isResting {
            Group {
                switch screen {
                case .today: TallToday(model: model, stage: tall, state: padToday)
                case .week: TallWeek(model: model, stage: tall, hand: padWeek)
                case .courses:
                    // Al abrir un plan o cerrarlo, una se va y la otra llega: a medias no se leen las dos.
                    if model.plan != nil {
                        TallPlan(model: model, stage: tall).transition(.blockFace)
                    } else {
                        TallCourses(model: model, stage: tall).transition(.blockFace)
                    }
                case .weather: TallWeather(model: model, stage: tall)
                case .assistant: TallAsk(model: model, stage: tall)
                case .start: EmptyView()
                }
            }
            .transition(.blockFace)
        } else {
            content(screen)
                .environment(\.stageShift, drop)
                .frame(width: free.width, height: free.height, alignment: .topLeading)
                .offset(y: drop)
                .transition(.blockFace)
        }
    }

    /// Preguntar sin conversación a medias: las preguntas propuestas y nada más.
    private var isAskAtRest: Bool {
        guard case .ask(let text) = model.assistant, text.isEmpty, case .suggestions = model.assistantModel.step else { return false }
        return true
    }

    private var replyMail: String? { if case .reply(let id, _) = model.assistant { id } else { nil } }

    /// El enlace que despliega el correo que se contesta, si lo hay.
    private var theirMail: AssistantScene.Link? {
        replyMail.flatMap { ReplyScreen.scene(model.assistantModel, mailID: $0).links.first { $0.isExpanded != nil } }
    }

    private var isGreetingShown: Bool { if case .greeting = model.assistant { true } else { false } }

    /// Dónde están los ojos ahora, con holgura para el dedo.
    private var eyesArea: CGRect? {
        switch model.persona.pose {
        case .tall(let pose): pose.eyesBox.insetBy(dx: -24, dy: -32)
        case .peek(let box): box
        default: nil
        }
    }

    /// Si un dedo que arranca así es del escenario. Si no, es de lo de debajo: una lista, el sol.
    func beginsSwipe(at start: CGPoint, _ t: CGSize) -> Bool {
        PadSwipe.begins(on: model.screen, translation: t, onEyes: eyesArea?.contains(start) == true, isAsking: isAsking)
    }

    func endSwipe(_ drag: (start: CGPoint, translation: CGSize)?) {
        padSwipe.end()
        guard let drag else { return }
        switch PadSwipe.action(on: model.screen, translation: drag.translation, onEyes: eyesArea?.contains(drag.start) == true, isAsking: isAsking) {
        case .screen(let screen): model.go(screen)
        case .ask: model.askResting()
        case .close: model.back()
        case .refresh: Task { await model.app.refresh() }
        case nil: break
        }
    }

    private var isAsking: Bool { model.screen == .assistant && isAskAtRest }
}

/// El fondo y el cuerpo siguen por debajo del teclado: al cerrarse baja antes de que la ventana crezca, y se veía negro.
/// Al girar, `full` es un cuadrado del lado mayor: el cuerpo se cortaba.
private struct UnderKeyboard: ViewModifier {
    var full: CGSize
    var free: CGSize

    func body(content: Content) -> some View {
        content.frame(width: max(full.width, free.width), height: max(full.height, free.height))
            .frame(width: free.width, height: free.height, alignment: .topLeading)
    }
}

private struct PadSwiping: ViewModifier {
    var stage: StageView

    func body(content: Content) -> some View {
        #if os(iOS)
        content.gesture(PadPan(begins: stage.beginsSwipe, moved: { stage.padSwipe.move($0, on: stage.model.screen) }, ended: stage.endSwipe))
        #else
        content
        #endif
    }
}
