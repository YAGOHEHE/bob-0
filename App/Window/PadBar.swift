import SwiftUI

// Lo que el iPad pone encima de las pantallas: la barra de abajo, la cápsula de estado, el aviso y, en Preguntar,
// ajustes y cerrar. Lo coloca `Stage+Pad.swift`.

struct PadNavBar: View {
    var model: WindowModel
    var layout: BarLayout
    var track: PadSwipeTrack
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let colors = TallColors(theme)
        let isWeather = model.screen == .weather
        let fill = isWeather && !theme.isLight ? colors.fill : colors.bar
        let selected = isWeather && !theme.isLight ? colors.fill2 : colors.marker
        let widths = Screen.tabs.map { TextFit.width($0.title, font: AppFont.ctFont(layout.fontSize, 570), tracking: TallText.plainTracking) }
        let cells = cells(widths)

        ZStack(alignment: .leading) {
            if let mark = mark(cells) {
                Capsule(style: .circular).fill(selected)
                    // En Claro la marca es blanca y se despega.
                    .background { if theme.isLight { BoxShadow(color: BoxShadow.navy.opacity(0.4), radius: layout.markerHeight / 2, y: 8, blur: 16, inset: 8).modifier(NotWhileTurning()) } }
                    .frame(width: mark.width, height: layout.markerHeight)
                    .offset(x: mark.x)
                    // Con el dedo encima va con él; al soltar, termina de llegar.
                    .animation(isRendering || reduceMotion ? nil : track.isSwiping ? .interactiveSpring(response: 0.12) : .stage(0.32), value: mark)
                    .transition(.opacity)
            }
            HStack(spacing: 0) {
                ForEach(Array(Screen.tabs.enumerated()), id: \.element) { i, tab in
                    let isCurrent = model.screen == tab
                    Button { model.go(tab) } label: {
                        Text(tab.title)
                            .font(.app(layout.fontSize, isCurrent ? 650 : 570))
                            .tracking(TallText.plainTracking)
                            .foregroundStyle(theme.over)
                            .fixedSize()
                            .offset(y: AppFont.baselineShift(layout.fontSize, 570))
                            // Se toca en todo el alto de la barra.
                            .frame(width: cells[i], height: layout.nav.height)
                            .contentShape(Rectangle())
                            .modifier(WatchedFocus())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                }
            }
            .padding(.horizontal, layout.inset)
        }
        .frame(width: layout.nav.width, height: layout.nav.height)
        .background(fill, in: Capsule(style: .circular))
        .animation(isRendering || reduceMotion ? nil : .stage(0.32), value: model.screen)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Secciones")
    }
}

extension PadNavBar {
    private struct Mark: Equatable { var x: CGFloat, width: CGFloat }

    /// El ancho de cada palabra con lo que sobra, por igual a los dos lados. En la partida, «Hoy» no baja de 50 (dibujo 11).
    private func cells(_ widths: [CGFloat]) -> [CGFloat] {
        let room = layout.nav.width - 2 * layout.inset
        func share(_ room: CGFloat, _ widths: ArraySlice<CGFloat>) -> [CGFloat] {
            let pad = max(1, (room - widths.reduce(0, +)) / CGFloat(2 * widths.count))
            return widths.map { $0 + 2 * pad }
        }
        let all = share(room, widths[...])
        return layout.isSmall && layout.fontSize >= 17 && all[0] < 50 ? [50] + share(room - 50, widths.dropFirst()) : all
    }

    /// La marca de la pantalla en la que se está, camino de la de al lado si el dedo la lleva. En Preguntar no hay.
    private func mark(_ cells: [CGFloat]) -> Mark? {
        guard let i = Screen.tabs.firstIndex(of: model.screen) else { return nil }
        func place(_ i: Int) -> Mark { Mark(x: layout.inset + cells.prefix(i).reduce(0, +), width: cells[i]) }
        let here = place(i), k = track.progress
        guard k != 0 else { return here }
        let next = i + (k < 0 ? -1 : 1)
        guard cells.indices.contains(next) else { return Mark(x: here.x + k * here.width, width: here.width) }
        let there = place(next), t = abs(k)
        return Mark(x: here.x + (there.x - here.x) * t, width: here.width + (there.width - here.width) * t)
    }
}

/// Las sombras de la barra van en lienzos, que al girar no viajan: saltan a su sitio antes que la cápsula. Vuelven al acabar.
struct NotWhileTurning: ViewModifier {
    @Environment(\.isTurning) private var isTurning
    func body(content: Content) -> some View {
        content.opacity(isTurning ? 0 : 1).animation(isTurning ? nil : .easeOut(duration: 0.25), value: isTurning)
    }
}

/// «Pregúntame algo»: abre la conversación de siempre, con teclado.
struct PadAskPill: View {
    var model: WindowModel
    var layout: BarLayout
    /// En vertical suele ir encima de Bob-0: sombra negra. Si no, la del tema.
    var isTall = false
    /// Con un aviso en su sitio, la cápsula se queda y solo cambia lo que dice.
    var isCovered = false
    @Environment(\.theme) private var theme

    var body: some View {
        let height = layout.ask.height, circle = layout.isRoundAsk ? height - 16 : height * 48 / 68
        Button { model.ask() } label: {
            HStack(spacing: 0) {
                if !layout.isRoundAsk {
                    Text("Pregúntame algo")
                        .font(.app(layout.fontSize, 520))
                        .tracking(TallText.plainTracking)
                        .foregroundStyle(theme.paper2)
                        .offset(y: AppFont.baselineShift(layout.fontSize))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.leading, 28)
                    Spacer(minLength: 8)
                }
                UpArrowGlyph(size: circle / 2)
                    .foregroundStyle(theme.accentInk)
                    .frame(width: circle, height: circle)
                    .background(theme.accent, in: Circle())
                    .padding(.trailing, layout.isRoundAsk ? 0 : 10)
            }
            .opacity(isCovered ? 0 : 1)
            .animation(.easeOut(duration: isCovered ? 0.1 : 0.22).delay(isCovered ? 0 : 0.1), value: isCovered)
            .frame(width: layout.ask.width, height: height)
            .background {
                ZStack {
                    Group {
                        if isTall { BoxShadow(radius: height / 2) }
                        else { DropShadow(color: theme.shadowTone, radius: height / 2) }
                    }
                    .modifier(NotWhileTurning())
                    Capsule(style: .circular).fill(theme.paper)
                }
            }
            .contentShape(Capsule(style: .circular))
            .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pregúntame algo")
        .allowsHitTesting(!isCovered)
        .accessibilityHidden(isCovered)
    }
}

/// El aviso de cinco segundos, en el sitio exacto de «Pregúntame algo»: dos renglones como mucho y «Deshacer».
struct PadToast: View {
    var toast: Toast
    var height: CGFloat
    /// En la cápsula de «Pregúntame algo», que ya pone el papel y la sombra.
    var isInAsk = false
    var isTall = false
    var close: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering

    var body: some View {
        HStack(spacing: 4) {
            Text(toast.text).font(.app(17, 560)).tracking(-0.2).lineLimit(2).minimumScaleFactor(0.85).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let undo = toast.undo {
                Button { undo(); close() } label: {
                    Text("Deshacer").font(.app(17, 660)).tracking(-0.2).underline().padding(.horizontal, 10).frame(height: height).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
        }
        .foregroundStyle(theme.ink)
        .padding(.leading, 24)
        .padding(.trailing, toast.undo == nil ? 24 : 12)
        .frame(height: height)
        .background {
            if !isInAsk {
                ZStack {
                    if isTall { BoxShadow(radius: height / 2) } else { DropShadow(color: theme.shadowTone, radius: height / 2) }
                    Capsule(style: .circular).fill(theme.paper)
                }
            }
        }
        .onAppear { if !isRendering { AccessibilityNotification.Announcement(toast.text).post() } }
    }
}

/// La cápsula de estado: arriba a la izquierda, 44 de alto y letra 17; si no cabe, dos renglones.
struct PadStatusPill: View {
    var pill: StatusPill
    /// En Tiempo, el cristal de la pantalla.
    var chrome: StageChrome
    var act: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 2) {
            Text(pill.text).font(.app(17, 560)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            if let title = pill.actionTitle {
                Button(action: act) {
                    Text(title).font(.app(17, 680)).underline().padding(.horizontal, 12).frame(height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
        }
        .foregroundStyle(chrome.ink ?? theme.over)
        .padding(.leading, 20)
        .padding(.trailing, pill.actionTitle == nil ? 20 : 8)
        .frame(minHeight: 44)
        .background {
            if let glass = chrome.glass {
                Capsule(style: .circular).fill(.ultraThinMaterial).overlay(Capsule(style: .circular).fill(glass))
            } else {
                Capsule(style: .circular).fill(TallColors(theme).veil)
            }
        }
    }
}

/// Ajustes y cerrar, arriba a la derecha de Preguntar.
struct PadCornerButtons: View {
    var model: WindowModel
    var size: CGFloat
    var spacing: CGFloat
    /// Escribiendo una carta en apaisado, en vez de ajustes.
    var mail: AssistantScene.Link?
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: spacing) {
            if let mail {
                Button(action: mail.action) {
                    HStack(spacing: size * 0.18) {
                        Text(mail.title).font(.app(size * 0.38, 600)).lineLimit(1).fixedSize()
                        Image(systemName: mail.isExpanded == true ? "chevron.up" : "chevron.down").font(.system(size: size * 0.25, weight: .bold)).accessibilityHidden(true)
                    }
                    .foregroundStyle(theme.over)
                    .padding(.horizontal, size * 0.42)
                    .frame(height: size)
                    .background(TallColors(theme).veil, in: Capsule(style: .circular))
                    .contentShape(Capsule(style: .circular))
                    .modifier(WatchedFocus())
                }
                .buttonStyle(.plain)
                .accessibilityValue(mail.isExpanded == true ? "Abierto" : "Cerrado")
            } else {
                button("slider.horizontal.3", "Ajustes") { model.app.onOpenSettings(nil) }
            }
            button("xmark", "Cerrar") { model.back() }
        }
    }

    private func button(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
                .foregroundStyle(theme.over)
                .frame(width: size, height: size)
                .background(TallColors(theme).veil, in: Circle())
                .contentShape(Circle())
                .modifier(WatchedFocus())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// La barra de estado y la rayita de inicio las pone el sistema. Solo se pintan en `--render`, para comparar con las fotos.
struct PadSystemMarks: View {
    var size: CGSize
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 8) {
                Text("13:05")
                Text("mié 14 ene")
                Spacer()
                Image(systemName: "wifi")
                Text("82 %")
                Image(systemName: "battery.75percent").font(.system(size: 19))
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 18)
            .frame(width: size.width, height: 25)
            Capsule().frame(width: 290, height: 5).position(x: size.width / 2, y: size.height - 11)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .foregroundStyle(theme.over)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
