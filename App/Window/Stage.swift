import NimbusCore
import SwiftUI

// La raíz de la ventana: fondo que respira, personaje, la pantalla que toque, navegación y avisos, en ese orden.
//
// CÓMO SE AÑADE UNA PANTALLA
// 1. Una vista en `Screens/` que reciba el `WindowModel`, y su línea en `StageView.content(_:)`. Ocupa toda la ventana:
//    mide con `GeometryReader`, saca el tamaño con `StageSize(ancho)` y deja libres los 52 puntos de arriba.
// 2. Lo que deba subir al entrar y bajar al salir lleva `.piece(0)`, `.piece(1)`… según su turno.
// 3. El personaje va donde diga la pantalla, marcando vistas suyas (con `frame` ya puesto y antes de `position`):
//    `.personaSlot(.peek)` una cabeza en esa caja (alto = 0,94 × ancho; tapa su parte baja con un bloque);
//    `.personaSlot(.pill)` la cápsula de Semana; `.personaFills()` en la raíz para que llene la ventana, con
//    `.personaSlot(.eyes)` y `.personaSlot(.thread)` si hacen falta. Sin nada de eso, se esconde.
//    `.personaSlot(.rest)` a dónde mira y `.personaSlot(.interest)` qué más le interesa.
// 4. Colores de `@Environment(\.theme)`, letra con `Font.app`, y `isRendering` para dibujarse en su estado final.
//    El botón que cierra algo lleva `.makesPersonaSmile()`. Nada de `repeatForever`: lo que late va en `Pulse`.
//    Si la pantalla trae fondo propio y la navegación tiene que cambiar, `.stageChrome(…)`.

// MARK: - Dónde va el personaje

enum PersonaSlot { case peek, pill, eyes, thread, rest, interest }

struct PersonaPlacement {
    var peek: Anchor<CGRect>?
    var pill: Anchor<CGRect>?
    var eyes: Anchor<CGRect>?
    var thread: Anchor<CGRect>?
    var rest: Anchor<CGRect>?
    var interest: [Anchor<CGRect>] = []
    var fills = false
    /// De cuerpo entero: lo dice la pantalla en puntos de la ventana, no por anclas.
    var tall: TallPose?
}

struct PersonaPlacementKey: PreferenceKey {
    static var defaultValue: PersonaPlacement { PersonaPlacement() }
    static func reduce(value: inout PersonaPlacement, nextValue: () -> PersonaPlacement) {
        let next = nextValue()
        value.peek = next.peek ?? value.peek
        value.pill = next.pill ?? value.pill
        value.eyes = next.eyes ?? value.eyes
        value.thread = next.thread ?? value.thread
        value.rest = next.rest ?? value.rest
        value.interest += next.interest
        value.fills = value.fills || next.fills
        value.tall = next.tall ?? value.tall
    }
}

/// El aspecto de la navegación encima de un fondo propio (el cielo de Tiempo).
struct StageChrome: Equatable {
    /// Lo que la pantalla pinta a toda la ventana, por detrás del personaje.
    var backdrop: WeatherBackdrop?
    var ink: Color?
    var veil: Color?
    /// Una lámina de vidrio detrás de la navegación.
    var glass: Color?
    /// La lámina es clara aunque la ventana sea oscura, o al revés.
    var glassScheme: ColorScheme?
}

struct StageChromeKey: PreferenceKey {
    static var defaultValue: StageChrome { StageChrome() }
    static func reduce(value: inout StageChrome, nextValue: () -> StageChrome) {
        let next = nextValue()
        value = StageChrome(backdrop: next.backdrop ?? value.backdrop, ink: next.ink ?? value.ink, veil: next.veil ?? value.veil, glass: next.glass ?? value.glass,
                            glassScheme: next.glassScheme ?? value.glassScheme)
    }
}

extension View {
    func personaSlot(_ slot: PersonaSlot) -> some View {
        transformAnchorPreference(key: PersonaPlacementKey.self, value: .bounds) { placement, anchor in
            switch slot {
            case .peek: placement.peek = anchor
            case .pill: placement.pill = anchor
            case .eyes: placement.eyes = anchor
            case .thread: placement.thread = anchor
            case .rest: placement.rest = anchor
            case .interest: placement.interest.append(anchor)
            }
        }
    }

    /// Bob-0 de cuerpo entero (talla vertical). Las pantallas verticales ocupan la ventana: sus puntos son los del escenario.
    func personaTall(_ pose: TallPose) -> some View { transformPreference(PersonaPlacementKey.self) { $0.tall = pose } }

    func personaFills() -> some View { transformPreference(PersonaPlacementKey.self) { $0.fills = true } }

    func stageChrome(_ chrome: StageChrome) -> some View { preference(key: StageChromeKey.self, value: chrome) }
}

extension EnvironmentValues {
    /// Cuánto ha bajado la pantalla para dejar sitio a la cápsula de estado. Lo que va a toda la ventana lo descuenta.
    @Entry var stageShift: CGFloat = 0
    /// En la talla vertical del iPad, lo que se multiplica el dibujo de 834×1194.
    @Entry var tallScale: CGFloat?
}

private extension Theme {
    func over(_ chrome: StageChrome) -> Theme {
        var theme = self
        if let ink = chrome.ink { theme.over = ink }
        if let glass = chrome.glass { theme.veil = glass }
        return theme
    }
}

// MARK: - El escenario

struct StageView: View {
    var model: WindowModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isRendering) var isRendering
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    /// Solo lo pone el iPad (y `--render alto-…`): barra abajo, talla vertical y gestos. Ver `Stage+Pad.swift`.
    @Environment(\.isPad) private var isPad
    /// La ventana entera, teclado incluido. Solo se mide en el iPad.
    @State private var full = CGSize.zero
    @Environment(\.renderFullSize) private var renderFullSize
    /// Las pantallas que aún se ven: la de ahora y, 210 ms, la que se va.
    @State var stack: [Visit] = []
    @State var chrome = StageChrome()
    /// Lo de Hoy vertical que comparten la pantalla y lo que va detrás de Bob-0.
    @State var padToday = TallTodayState()
    @State var padWeek = WeekHand()
    @State var padSwipe = PadSwipeTrack()
    /// El ancho en que se ha quedado la ventana: mientras no es el de ahora, está girando.
    @State var padSettled: CGFloat = 0
    @Namespace var marker

    /// Cada vez que se entra en una pantalla. Volver antes de que acabe de irse es entrar otra vez: la que se ha despedido
    /// ya ha soltado al personaje, y se quedaba sin él.
    struct Visit: Hashable {
        var screen: Screen
        var turn: Int
    }
    var visits: [Visit] {
        stack.last?.screen == model.screen ? stack : stack + [Visit(screen: model.screen, turn: (stack.last?.turn ?? 0) + 1)]
    }

    /// Lo que ocupan los tres botones del sistema.
    static let buttonsWidth: CGFloat = 88
    /// El espacio de coordenadas de la ventana entera, que es el del personaje.
    static let space = "stage"
    private static let secondRow: CGFloat = 38
    /// En Pequeña el aviso va abajo y la pantalla le deja su alto y un aire. En Hoy sin tarea en marcha no: debajo solo
    /// está la píldora de preguntar, como en el prototipo.
    static func toastRoom(isSmall: Bool, hasToast: Bool, screen: Screen, isRunning: Bool) -> CGFloat {
        isSmall && hasToast && !(screen == .today && !isRunning) ? 62 : 0
    }

    var body: some View {
        // La apariencia de la ventana (automática, Color o Claro) llega como claro u oscuro.
        let theme = scheme == .dark ? Theme.color : Theme.light
        GeometryReader { proxy in
            if isPad {
                // Si la medida entera es de antes de girar, vale la de ahora.
                padStage(proxy.size, full: renderFullSize ?? (full.width == proxy.size.width && full.height >= proxy.size.height ? full : proxy.size), theme: theme)
            } else {
                stage(proxy.size, theme)
            }
        }
        #if !os(macOS)
        .background { Color.clear.onGeometryChange(for: CGSize.self) { $0.size } action: { full = $0 }.ignoresSafeArea() }
        #endif
        .environment(\.theme, theme)
        .environment(\.persona, model.persona)
        .environment(\.isInSight, model.isInSight)
        // Todos los enlaces de la ventana pasan por la misma puerta: solo páginas web.
        .environment(\.openURL, OpenURLAction { model.app.perform(.openURL($0)); return .handled })
        #if os(macOS)
        .ignoresSafeArea()
        #else
        // El teclado no se ignora: taparía lo que se escribe.
        .ignoresSafeArea(.container)
        #endif
    }

    private func stage(_ size: CGSize, _ theme: Theme) -> some View {
        let small = StageSize(size.width) == .small
        // En el arranque lo dice todo el personaje: la cápsula lo repetiría.
        let status = model.screen == .start ? nil : model.status
        let navShown = model.screen != .start
        let room = (navShown ? size.width - 16 - navWidth : size.width - 12) - Self.buttonsWidth - 8
        // En pequeño la navegación llega casi hasta los botones: la cápsula de estado baja un renglón.
        let onSecondRow = status.map { StatusPillView.width($0) > room } ?? false
        let shift = onSecondRow ? Self.secondRow : 0
        let toastRoom = Self.toastRoom(isSmall: small, hasToast: model.toast != nil, screen: model.screen, isRunning: model.today.task?.isRunning == true)

        return ZStack(alignment: .topLeading) {
            // Tapado por el cielo no se mueve: nadie lo ve.
            StageGround(isMoving: !isRendering && !reduceMotion && chrome.backdrop == nil, isUnderSmallText: model.screen == .week)

            if let backdrop = chrome.backdrop { WeatherBackdropView(backdrop: backdrop).transition(.opacity) }

            PersonaView(persona: model.persona)
                .compositingGroup()
                .mask { OutsideSheet(sheet: chrome.backdrop?.sheet ?? .zero, radius: chrome.backdrop?.sheetRadius ?? 0) }

            ZStack(alignment: .topLeading) {
                let all = visits
                ForEach(all, id: \.self) { visit in
                    ScreenLayer(isLeaving: visit != all.last) { content(visit.screen).environment(\.stageShift, shift) }
                }
            }
            .padding(.top, shift)
            .padding(.bottom, toastRoom)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .backgroundPreferenceValue(PersonaPlacementKey.self) { placement in
                GeometryReader { PersonaDriver(persona: model.persona, placement: placement, proxy: $0) }
            }
            .onPreferenceChange(StageChromeKey.self) { chrome = $0 }

            if isRendering { TrafficLights() }

            if navShown { navigation(theme).frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 10).padding(.trailing, 16) }

            // Con un aviso a la vista se queda: «Ejemplo» tiene que verse siempre.
            if let status {
                // En Claro, en el segundo renglón la cápsula cae sobre el cuerpo y la tinta no se lee.
                StatusPillView(pill: status, onBody: onSecondRow && theme.isLight && (model.screen == .assistant || model.screen == .start)) { model.act(on: status) }
                    // Sobre un fondo propio, la cápsula va con su letra y su cristal.
                    .environment(\.theme, theme.over(chrome))
                    .frame(maxWidth: onSecondRow ? size.width - 24 : room, alignment: .leading)
                    .padding(.leading, onSecondRow ? 12 : Self.buttonsWidth)
                    .padding(.top, onSecondRow ? 46 : 10)
            }

            if let toast = model.toast {
                // Junto a los botones de la ventana si ese sitio está libre y cabe; si no, un renglón más abajo y a la derecha, que a la izquierda taparía la hora.
                let below = !small && (status != nil ? !onSecondRow : ToastView.width(toast) > room)
                StageToast(model: model, toast: toast, isSmall: small, onBody: model.screen == .assistant || model.screen == .start)
                    .frame(maxWidth: small ? size.width - 24 : below ? size.width - Self.buttonsWidth - 12 : room, alignment: small ? .center : below ? .trailing : .leading)
                    .padding(.leading, small ? 12 : Self.buttonsWidth)
                    .padding(small ? .bottom : .top, small ? 12 : below ? 46 : 10)
                    .frame(width: size.width, height: size.height, alignment: small ? .bottomLeading : .topLeading)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: small ? 8 : -8)))
                    .id(toast.id)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        .animation(isRendering ? nil : .stage(0.3), value: model.toast?.id)
        .animation(isRendering ? nil : .easeOut(duration: 0.4), value: chrome.backdrop != nil)
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): model.persona.pointer(point)
            case .ended: model.persona.pointer(nil)
            }
        }
        // Tres que se van como mucho, por si se cambia sin parar.
        .onChange(of: model.screen, initial: true) { stack = visits.suffix(4) }
        .task(id: model.screen) {
            try? await Task.sleep(for: .milliseconds(210))
            guard !Task.isCancelled else { return }
            stack = visits.suffix(1)
            // Cruzando Tiempo deprisa, su tarea puede empezar cuando ya se ha despedido y teñir al personaje de otra pantalla.
            if model.screen != .weather, model.persona.tint != nil { model.persona.tint = nil }
        }
    }

    /// Una línea por pantalla.
    @ViewBuilder func content(_ screen: Screen) -> some View {
        switch screen {
        case .today: TodayView(model: model)
        case .week: WeekView(model: model)
        case .courses: CoursesView(model: model)
        case .weather: WeatherView(model: model)
        case .assistant: AssistantView(model: model)
        case .start: StartView(model: model)
        }
    }

    // MARK: Navegación

    private static let navSize: CGFloat = 15

    private var navWidth: CGFloat {
        Screen.tabs.reduce(0) { $0 + TextFit.width($1.title, font: AppFont.ctFont(Self.navSize, model.screen == $1 ? 640 : 560)) + 26 }
    }

    private func navigation(_ theme: Theme) -> some View {
        let ink = chrome.ink ?? theme.over, veil = chrome.veil ?? theme.veil
        return HStack(spacing: 0) {
            ForEach(Screen.tabs, id: \.self) { tab in
                NavButton(title: tab.title, isCurrent: model.screen == tab, ink: ink, veil: veil, marker: marker) { model.go(tab) }
            }
        }
        .background { if let glass = chrome.glass { Capsule(style: .circular).fill(.ultraThinMaterial).environment(\.colorScheme, chrome.glassScheme ?? scheme).overlay(Capsule(style: .circular).fill(glass)) } }
        .animation(isRendering || reduceMotion ? nil : .stage(0.32), value: model.screen)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Secciones")
    }
}

private struct NavButton: View {
    var title: String
    var isCurrent: Bool
    var ink: Color
    var veil: Color
    var marker: Namespace.ID
    var action: () -> Void
    @State private var isHovering = false
    private var weight: Double { isCurrent ? 640 : 560 }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.app(15, weight))
                .foregroundStyle(ink)
                .fixedSize()
                .offset(y: AppFont.baselineShift(15, weight))
                // Su ancho exacto: SwiftUI redondea hacia arriba el de cada texto.
                .frame(width: TextFit.width(title, font: AppFont.ctFont(15, weight)))
                .padding(.horizontal, 13)
                .frame(height: 32)
                .background {
                    if isCurrent {
                        Capsule(style: .circular).fill(veil).matchedGeometryEffect(id: "marker", in: marker)
                    } else if isHovering {
                        Capsule(style: .circular).fill(veil)
                    }
                }
                .contentShape(Capsule(style: .circular))
                .focusShape(Capsule(style: .circular))
                .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// Cómo entra y sale una pantalla: sus piezas leen la fase.
struct ScreenLayer<Content: View>: View {
    var isLeaving: Bool
    @ViewBuilder var content: Content
    @Environment(\.isRendering) private var isRendering
    @State private var hasAppeared = false

    var body: some View {
        content
            .environment(\.piecePhase, isLeaving ? .leaving : hasAppeared || isRendering ? .shown : .waiting)
            .onAppear { hasAppeared = true }
            // La que se va ya no manda sobre el personaje.
            .transformPreference(PersonaPlacementKey.self) { if isLeaving { $0 = PersonaPlacement() } }
            .transformPreference(StageChromeKey.self) { if isLeaving { $0 = StageChrome() } }
            .allowsHitTesting(!isLeaving)
            .accessibilityHidden(isLeaving)
    }
}

/// Convierte las anclas en posturas y se las pasa al personaje.
struct PersonaDriver: View {
    var persona: Persona
    var placement: PersonaPlacement
    var proxy: GeometryProxy
    /// En la talla vertical del iPad el cuerpo se mide con la ventana entera y no cambia al salir el teclado.
    var whole: CGFloat?

    private struct Target: Equatable {
        var pose: Persona.Pose
        var rest: CGPoint?
        var others: [CGPoint]
        var size: CGSize
    }

    private var target: Target {
        func rect(_ anchor: Anchor<CGRect>?) -> CGRect? { anchor.map { proxy[$0] } }
        func center(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }
        let pose: Persona.Pose = if let tall = placement.tall {
            .tall(tall)
        } else if placement.fills {
            .fill(eyes: rect(placement.eyes), thread: rect(placement.thread))
        } else if let pill = rect(placement.pill) {
            .pill(pill)
        } else if let peek = rect(placement.peek) {
            .peek(peek)
        } else {
            .away
        }
        return Target(pose: pose, rest: rect(placement.rest).map(center), others: placement.interest.map { center(proxy[$0]) },
                      size: CGSize(width: proxy.size.width, height: whole ?? proxy.size.height))
    }

    var body: some View {
        Color.clear
        .allowsHitTesting(false)
        .onChange(of: target, initial: true) { _, new in
            persona.stage = new.size
            persona.move(to: new.pose)
            persona.rest(on: new.rest, others: new.others)
        }
    }
}

/// El fondo: un degradado y una luz que va y viene.
struct StageGround: View {
    var isMoving: Bool
    /// La pantalla tiene letra pequeña donde cae la luz.
    var isUnderSmallText = false
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering

    var body: some View {
        GeometryReader { proxy in
            let w = max(proxy.size.width, 1), h = max(proxy.size.height, 1)
            let angle = 170 * Double.pi / 180
            let dx = sin(angle), dy = -cos(angle)
            let half = (abs(w * dx) + abs(h * dy)) / 2
            ZStack {
                LinearGradient(colors: theme.ground,
                               startPoint: UnitPoint(x: 0.5 - dx * half / w, y: 0.5 - dy * half / h),
                               endPoint: UnitPoint(x: 0.5 + dx * half / w, y: 0.5 + dy * half / h))
                let place = GlowPlace(width: w, isLight: theme.isLight)
                Group {
                    if isMoving {
                        BreathingGlow(color: theme.glow, place: place)
                    } else {
                        EllipticalGradient(colors: [theme.glow, theme.glow.opacity(0)], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                            .frame(width: w * place.size.width, height: h * place.size.height)
                            .position(x: w * place.center.x, y: h * place.center.y)
                    }
                }
                .opacity(isUnderSmallText ? theme.glowOnSmallText : 1)
                .animation(isRendering ? nil : .easeInOut(duration: 0.4), value: isUnderSmallText)
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

// MARK: - El personaje y los botones

extension EnvironmentValues {
    /// La pone `StageView`: para que los botones le digan cuándo mirar o sonreír.
    @Entry var persona: Persona?
    @Entry fileprivate var smilesWhenFocused = false
}

/// Va dentro de la etiqueta de un botón: al llegar a él con el teclado, el personaje lo mira.
struct WatchedFocus: ViewModifier {
    @Environment(\.isFocused) private var isFocused
    @Environment(\.persona) private var persona
    @Environment(\.smilesWhenFocused) private var smiles

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { proxy in
                Color.clear.onChange(of: isFocused) { _, focused in
                    if focused {
                        let frame = proxy.frame(in: .named(StageView.space))
                        persona?.look(at: CGPoint(x: frame.midX, y: frame.midY), for: 4)
                    }
                    if smiles { persona?.content(focused) }
                }
            }
        }
    }
}

private struct SmilingButton: ViewModifier {
    var isOn: Bool
    @Environment(\.persona) private var persona
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .environment(\.smilesWhenFocused, isOn)
            .onHover { isHovering = $0 && isOn; if isOn { persona?.content($0) } }
            // Al pulsarlo desaparece con el puntero encima, y nadie avisa de que ya no lo está.
            .onDisappear { if isHovering { persona?.content(false) } }
    }
}

extension View {
    /// Para los botones que cierran algo: el personaje sonríe un poco al señalarlos o al llegar a ellos con el teclado.
    func makesPersonaSmile(_ isOn: Bool = true) -> some View { modifier(SmilingButton(isOn: isOn)) }
}

/// El aviso en su sitio. El modelo lo quita solo; con el puntero encima espera, y VoiceOver lo lee.
private struct StageToast: View {
    var model: WindowModel
    var toast: Toast
    var isSmall: Bool
    var onBody: Bool
    @Environment(\.isRendering) private var isRendering

    var body: some View {
        ToastView(toast: toast, isSmall: isSmall, onBody: onBody) { model.hideToast() }
            .onHover { model.holdToast($0) }
            .onAppear { if !isRendering { AccessibilityNotification.Announcement(toast.text).post() } }
    }
}

/// Los tres botones los pone el sistema. Solo se pintan en `--render`, para comparar con el prototipo.
private struct TrafficLights: View {
    private static let colors = [Color(red: 1, green: 0.38, blue: 0.35), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.17, green: 0.82, blue: 0.29)]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Self.colors.indices, id: \.self) { Circle().fill(Self.colors[$0]).frame(width: 12, height: 12) }
        }
        .padding(.leading, 20)
        .padding(.top, 20)
        .accessibilityHidden(true)
    }
}
