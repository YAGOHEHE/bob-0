import NimbusAI
import NimbusCore
import SwiftUI

// El asistente: la cabeza llena la ventana y habla. Las medidas, en `AssistantLayout`; qué se dice, en cada pantalla.

enum AssistantFocus: Hashable { case root, field, paper, key }

struct AssistantView: View {
    var model: WindowModel
    @Environment(\.theme) private var theme
    @Environment(\.piecePhase) private var phase
    @Environment(\.isRendering) private var isRendering
    @Environment(\.isInSight) private var isInSight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focus: AssistantFocus?
    /// La piedra señalada o pulsada: su botón está en una capa y lo que se ve, en otra.
    @State private var hovered: String?
    @State private var pressed: String?

    private var assistant: AssistantModel { model.assistantModel }

    private var scene: AssistantScene {
        switch model.assistant {
        case .ask: AskScreen.scene(assistant)
        case .reply(let mailID, _): ReplyScreen.scene(assistant, mailID: mailID)
        case .greeting(let greeting): GreetingScreen.scene(assistant, greeting: greeting)
        }
    }

    private var isGreeting: Bool { if case .greeting = model.assistant { true } else { false } }
    private var mailID: String? { if case .reply(let id, _) = model.assistant { id } else { nil } }

    var body: some View {
        let scene = scene
        GeometryReader { proxy in
            let layout = AssistantLayout(window: proxy.size, gap: theme.gap, kind: scene.kind, hasPie: !scene.links.isEmpty && !(scene.isPaper && proxy.size.width >= 680))
            stage(scene, layout)
        }
        .onChange(of: model.assistant, initial: true) { _, mode in
            guard phase != .leaving else { return }
            assistant.enter(mode)
        }
        .onChange(of: phase) { _, phase in
            guard phase == .leaving else { return }
            assistant.leave()
            model.persona.think(false)
            model.persona.thread(nil)
            model.persona.content(false)
            model.persona.worry(false)
            wake()
        }
        .onChange(of: scene.isThinking, initial: true) { _, thinking in model.persona.think(thinking) }
        .onChange(of: scene.isHappy, initial: true) { _, happy in model.persona.content(happy) }
        .onChange(of: scene.isWorried, initial: true) { _, worried in model.persona.worry(worried) }
        .onChange(of: scene.key, initial: true) { _, _ in moveFocus(scene) }
        .onChange(of: scene.spoken, initial: true) { _, _ in announce(scene) }
        .task(id: isGreeting) { await greet() }
    }

    private func stage(_ scene: AssistantScene, _ layout: AssistantLayout) -> some View {
        let ink = BodyInk(theme)
        let stones = scene.stones.map { layout.stone($0.place) }
        return ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
                .onTapGesture { focus = .root }
                .accessibilityHidden(true)

            slots(scene, layout, stones)

            stoneLayer(scene, layout, ink)
                .accessibilitySortPriority(2)

            AssistantContent(model: model, scene: scene, layout: layout, ink: ink, stones: stones, focus: $focus)
                .id(scene.key)
                .transition(isRendering || reduceMotion ? .opacity : .asymmetric(
                    insertion: .offset(y: 38).combined(with: .opacity), removal: .offset(y: 14).combined(with: .opacity)))
                .piece(0)
                .accessibilitySortPriority(3)

            ThreadDriver(model: model, mode: thread(scene))

            if isGreeting {
                Button("Ir a Hoy") { model.go(.today) }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .accessibilitySortPriority(1)
                // Tocar en cualquier sitio, también en el texto, lleva a Hoy.
                Color.clear.contentShape(Rectangle()).onTapGesture { model.go(.today) }.accessibilityHidden(true)
            }
        }
        .frame(width: layout.window.width, height: layout.window.height, alignment: .topLeading)
        .personaFills()
        .animation(isRendering ? nil : reduceMotion ? .easeOut(duration: 0.2) : .stage(0.42), value: scene.key)
        .focusable()
        .focusEffectDisabled()
        .focused($focus, equals: .root)
        // Escribir sin pulsar antes el campo.
        .onKeyPress(phases: .down) { press in
            guard scene.field != nil, focus != .field, focus != .paper, focus != .key, press.modifiers.isDisjoint(with: [.command, .control, .option]),
                  let c = press.characters.first, c.isLetter || c.isNumber || c == "¿" else { return .ignored }
            // Con un método de entrada la tecla empieza una palabra a medias: va al campo cuando ya tiene el foco.
            if InputMethod.isActive(), let event = NSApp.currentEvent, event.type == .keyDown {
                focus = .field
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    if focus == .field { event.window?.sendEvent(event) }
                }
                return .handled
            }
            assistant.question += press.characters
            focus = .field
            return .handled
        }
        .onKeyPress(.return, phases: .down) { press in
            guard scene.takesReturn, focus == .root, press.modifiers.isEmpty, let main = scene.buttons.first(where: { $0.isPrimary && !$0.isDisabled }) else { return .ignored }
            main.action()
            return .handled
        }
        .onExitCommand { model.back() }
    }

    private func thread(_ scene: AssistantScene) -> ThreadDriver.Mode {
        guard let progress = scene.thread else { return .none }
        guard let mailID else { return .answer(progress) }
        if case .holding(mailID) = model.sending { return .countdown }
        return .full
    }

    /// Dónde van los ojos, la línea, a dónde miran y qué les interesa.
    private func slots(_ scene: AssistantScene, _ layout: AssistantLayout, _ stones: [CGRect]) -> some View {
        let w = layout.window.width, h = layout.window.height
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(width: layout.eyes.width, height: layout.eyes.height).personaSlot(.eyes).position(x: layout.eyes.midX, y: layout.eyes.midY)
            Color.clear.frame(width: layout.thread.width, height: layout.thread.height).personaSlot(.thread).position(x: layout.thread.midX, y: layout.thread.midY)
            Color.clear.frame(width: 2, height: 2).personaSlot(.rest).position(layout.restPoint)
            ForEach(Array(stones.enumerated()), id: \.offset) { _, box in
                Color.clear.frame(width: 2, height: 2).personaSlot(.interest).position(x: box.midX, y: box.midY)
            }
        }
        .frame(width: w, height: h)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Las piedras, en dos capas iguales: la que se ve, que se balancea, y la de los botones, quieta.
    private func stoneLayer(_ scene: AssistantScene, _ layout: AssistantLayout, _ ink: BodyInk) -> some View {
        let faces = stones(scene, layout) { stone, diameter in
            StoneFace(stone: stone, diameter: diameter, ink: ink, isHovering: hovered == stone.id, isPressing: pressed == stone.id)
        }
        return ZStack(alignment: .topLeading) {
            Group {
                if isRendering {
                    faces
                } else {
                    // Se para al salir de la pantalla y con «Reducir movimiento»; al cerrar la ventana la escena se quita entera.
                    Drift(isOn: isInSight && !reduceMotion && phase != .leaving) { faces }
                }
            }
            .frame(width: layout.window.width, height: layout.window.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            stones(scene, layout) { stone, diameter in
                StoneButton(stone: stone, diameter: diameter, hovered: $hovered, pressed: $pressed)
            }
            .accessibilityElement(children: .contain)
        }
    }

    private func stones<Piece: View>(_ scene: AssistantScene, _ layout: AssistantLayout,
                                     @ViewBuilder piece: @escaping (AssistantScene.Stone, CGFloat) -> Piece) -> some View {
        let pivot = UnitPoint(x: layout.shoulderCenter.x / layout.window.width, y: layout.shoulderCenter.y / layout.window.height)
        return ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            ForEach(Array(scene.stones.enumerated()), id: \.element.id) { i, stone in
                let box = layout.stone(stone.place)
                // Ruedan hacia su sitio por el hombro; las del montón se posan desde arriba.
                let isPiled = if case .pile = stone.place { true } else { false }
                let enter: AnyTransition = reduceMotion ? .opacity
                    : isPiled ? .offset(y: -46).combined(with: .scale(scale: 0.9)).combined(with: .opacity)
                    : .modifier(active: Roll(degrees: -24, anchor: pivot), identity: Roll(degrees: 0, anchor: pivot))
                let leave: AnyTransition = reduceMotion ? .opacity : .offset(x: 26, y: 60).combined(with: .opacity)
                ZStack(alignment: .topLeading) {
                    Color.clear.allowsHitTesting(false)
                    // Con `position` el botón ocuparía la capa entera para VoiceOver y Control por voz.
                    piece(stone, box.width)
                        .piece(i + 2)
                        .frame(width: box.width, height: box.width)
                        .offset(x: box.midX - box.width / 2, y: box.midY - box.width / 2)
                }
                .transition(.asymmetric(insertion: enter, removal: leave))
                .accessibilitySortPriority(Double(-i))
            }
        }
        .frame(width: layout.window.width, height: layout.window.height)
        .animation(isRendering ? nil : reduceMotion ? .easeOut(duration: 0.2) : .stage(0.55).delay(0.12), value: scene.stones.map(\.id))
    }

    // MARK: Foco, voz y saludo

    private func moveFocus(_ scene: AssistantScene) {
        guard !isRendering else { return }
        Task { @MainActor in
            // Un turno después: el campo aún no está puesto.
            try? await Task.sleep(for: .milliseconds(60))
            switch scene.extra {
            case .key: focus = .key
            // Con la hoja casi en blanco, a escribir. Con una respuesta ya puesta, primero se lee.
            case .paper(let draft): focus = draft.options.isEmpty ? .paper : .root
            // Tras una respuesta de aquí manda su botón; las letras van igual al campo.
            default: focus = scene.field != nil && !scene.takesReturn ? .field : .root
            }
        }
    }

    private func announce(_ scene: AssistantScene) {
        guard !isRendering, !scene.spoken.isEmpty, scene.kind != .sending || scene.buttons.isEmpty || model.outbox.secondsLeft == Int(ReplyOutbox.hold) else { return }
        var words = scene.spoken
        if scene.kind == .sending, !scene.buttons.isEmpty { words += " Puedes deshacerlo. Si cierras la ventana, se envía igual." }
        AccessibilityNotification.Announcement(words).post()
    }

    private func wake() {
        Task { await model.persona.wake() }
    }

    private func greet() async {
        guard !isRendering else { return }
        let persona = model.persona
        // Si se pasa a preguntar con el saludo a medias, no se queda durmiendo.
        guard isGreeting else { return await persona.wake() }
        assistant.isAwake = false
        persona.fallAsleep(over: 0)
        try? await Task.sleep(for: .milliseconds(reduceMotion ? 500 : 1300))
        guard !Task.isCancelled, isGreeting else { return }
        await persona.wake()
        guard !Task.isCancelled, isGreeting else { return }
        assistant.isAwake = true
        // Con VoiceOver no se cambia de pantalla solo.
        guard !NSWorkspace.shared.isVoiceOverEnabled else { return }
        try? await Task.sleep(for: .seconds(assistant.news.isEmpty ? 3 : 5))
        guard !Task.isCancelled, isGreeting, model.screen == .assistant else { return }
        model.go(.today)
    }
}

/// Gira alrededor del centro del hombro.
private struct Roll: ViewModifier {
    var degrees: Double
    var anchor: UnitPoint
    func body(content: Content) -> some View { content.rotationEffect(.degrees(degrees), anchor: anchor).opacity(degrees == 0 ? 1 : 0) }
}

/// Lleva el hilo de los ojos sin redibujar la pantalla a cada fotograma. Uno solo: con varios, el que se va apagaría el del que llega.
private struct ThreadDriver: View {
    enum Mode: Equatable {
        /// Los ojos, juntos.
        case none
        /// Se llena de cero hasta donde va.
        case answer(Double)
        /// Sigue la cuenta de 5 s.
        case countdown
        case full
    }
    private struct Target: Equatable { var mode: Mode; var progress: Double? }

    var model: WindowModel
    var mode: Mode
    @Environment(\.isRendering) private var isRendering
    @Environment(\.previewProgress) private var preview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var progress: Double? {
        switch mode {
        case .none: nil
        case .answer(let p): isRendering || reduceMotion ? p : 0
        case .countdown: isRendering ? preview : model.outbox.progress
        case .full: 1
        }
    }
    private var shown: Double? { if case .answer(let p) = mode { p } else { nil } }

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityHidden(shown == nil)
            .accessibilityLabel("Avance")
            .accessibilityValue("\(Int(((shown ?? 0) * 100).rounded())) %")
            .onChange(of: Target(mode: mode, progress: progress), initial: true) { _, target in model.persona.thread(target.progress) }
            .task(id: mode) {
                guard case .answer(let goal) = mode, !isRendering, !reduceMotion else { return }
                try? await Task.sleep(for: .milliseconds(260))
                for step in 1...45 {
                    if Task.isCancelled { return }
                    model.persona.thread(goal * (1 - pow(1 - Double(step) / 45, 3)))
                    try? await Task.sleep(for: .milliseconds(20))
                }
            }
            .onDisappear { model.persona.thread(nil) }
    }
}

extension EnvironmentValues {
    /// Solo para `--render`: por dónde va la cuenta de 5 s.
    @Entry var previewProgress = 0.0
}
