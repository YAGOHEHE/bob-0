import SwiftUI

/// Pone el modo reloj encima de la app y le deja el controlador a `ClockButton`, el botón de Hoy que lo abre.
struct ClockCover: ViewModifier {
    var clock: ClockController
    /// Tapada del todo: ni las teclas ni VoiceOver llegan a lo de debajo.
    @State private var isCovered = false

    func body(content: Content) -> some View {
        content
            .environment(clock)
            .disabled(isCovered)
            .accessibilityHidden(isCovered)
            .overlay { ClockHost(clock: clock) }
            .task(id: clock.isOn) {
                // Al acabar de entrar: antes se vería cómo se apagan los botones.
                if clock.isOn { try? await Task.sleep(for: .milliseconds(400)) }
                isCovered = clock.isOn
            }
    }
}

/// Encima de toda la app: el modo reloj cuando toca, y nada cuando no.
private struct ClockHost: View {
    var clock: ClockController

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if showsClock { ClockView(clock: clock, size: proxy.size).fades() }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .onChange(of: proxy.size, initial: true) { _, size in clock.setSize(size) }
        }
        .ignoresSafeArea()
        // Fuera del modo no se queda con los toques.
        .allowsHitTesting(showsClock)
        .animation(.easeInOut(duration: 0.35), value: showsClock)
    }

    private var showsClock: Bool {
        #if DEBUG
        if clock.demo != nil { return true }
        #endif
        return clock.isOn
    }
}

private struct ClockView: View {
    var clock: ClockController
    var size: CGSize
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// De 0, el reloj, a 1, la concentración.
    @State private var t: Double?
    @State private var pace: ClockPace?

    var body: some View {
        let content = clock.content
        let colors = ClockColors(isLight: scheme == .light)
        // El dibujo de 1194 × 834 cabe entero; lo que sobre se llena con los fondos.
        let scale = min(size.width / ClockDesign.size.width, size.height / ClockDesign.size.height)
        let margin = CGSize(width: max(0, (size.width / scale - ClockDesign.size.width) / 2) + 8, height: max(0, (size.height / scale - ClockDesign.size.height) / 2) + 8)
        let hasFocus = content.focus != nil
        var phase = t ?? (hasFocus ? 1 : 0)
        #if DEBUG
        if let fixed = clock.demo?.t { phase = fixed }
        #endif

        func stage(_ t: Double) -> ClockStage {
            ClockStage(t: t, pace: pace, content: content, colors: colors, margin: margin, blink: clock.blink) { clock.done() }
        }

        return ZStack(alignment: .topLeading) {
            // Cada cosa se funde encima de la anterior, que sigue entera debajo: si se cruzasen, a mitad se vería el negro.
            Group {
                if reduceMotion {
                    // Sin movimiento no hay paso: la concentración aparece sobre el reloj.
                    stage(0)
                    if hasFocus { stage(1).fades() }
                } else {
                    stage(phase)
                }
            }
            .allowsHitTesting(content.alert == nil && !content.isNight)
            .accessibilityHidden(content.alert != nil || content.isNight)
            if content.isNight { ClockNight(content: content, margin: margin).fades() }
            if let alert = content.alert {
                ClockAlert(alert: alert, isBlocks: content.focus?.face == .blocks, colors: colors, margin: margin, blink: clock.blink) { clock.dismissAlert() }
                    .fades()
            }
        }
        .frame(width: ClockDesign.size.width, height: ClockDesign.size.height, alignment: .topLeading)
        .offset(x: content.shiftX / scale, y: content.shiftY / scale)
        .animation(.easeInOut(duration: 0.4), value: reduceMotion && hasFocus)
        .animation(.easeInOut(duration: 0.6), value: content.alert == nil)
        .animation(.easeInOut(duration: 0.9), value: content.isNight)
        .contentShape(Rectangle())
        .onTapGesture { clock.tap() }
        .overlay(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                if clock.isTrayUp && content.alert == nil {
                    ClockTray(title: clock.trayTitle, action: clock.trayAction, colors: content.isNight ? .night : colors, margin: margin,
                              act: { clock.trayAct() }, leave: { clock.leave() })
                        // Entera: si no, el botón recién pulsado se queda atrás mientras baja.
                        .geometryGroup()
                        // La bandeja baja hasta el borde de la pantalla, no hasta el del dibujo.
                        .offset(y: margin.height * 2 - 8)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                }
            }
            .animation(.easeOut(duration: 0.3), value: clock.isTrayUp)
        }
        .scaleEffect(scale)
        .frame(width: size.width, height: size.height)
        .clipped()
        // Deslizar no hace nada, y lo de debajo no se entera.
        .contentShape(Rectangle())
        .gesture(DragGesture())
        .background(Color.black)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            t = hasFocus ? 1 : 0
            pace = content.focus.map(ClockPace.init)
        }
        .onChange(of: content.focus) { old, new in
            guard let new else { return }
            // Al empezar, el paso ya lo lleva a su sitio; con la tarea en marcha, va despacio de un minuto al siguiente.
            let isSame = old?.title == new.title && old?.face == new.face
            withAnimation(isSame && !reduceMotion ? .easeInOut(duration: 0.8) : nil) { pace = ClockPace(new) }
        }
        .onChange(of: hasFocus) { _, focus in
            withAnimation(.linear(duration: 0.9)) { t = focus ? 1 : 0 }
        }
        // Sin contenedor, la marca caería en cada letra y cada botón, y VoiceOver solo llegaría al último.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { clock.leave() }
        .onEscape { clock.leave() }
    }
}

private extension View {
    /// Se funde de una pieza: por capas, a medias se vería lo que cada una tapa.
    func fades() -> some View { compositingGroup().transition(.opacity) }
}

/// El botón de Hoy. Solo sale en apaisado y a pantalla completa, y necesita el `ClockController` en el entorno.
struct ClockButton: View {
    @Environment(ClockController.self) private var clock: ClockController?
    @Environment(\.theme) private var theme

    var body: some View {
        if let clock, clock.fits {
            Button { clock.enter() } label: {
                Text("Modo reloj").font(.app(21, 620)).foregroundStyle(theme.over)
                    .padding(.horizontal, 24)
                    .frame(height: 68)
                    .background(Capsule().fill(theme.veil))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}
