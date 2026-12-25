import NimbusCore
import SwiftUI

// Preguntar sin teclado (`MEDIDAS.md`, apartado 3): lo abren los ojos. Cuatro piedras redondas; al elegir una,
// `model.assistantModel.show(_:)` deja de estar en reposo y entra la conversación de siempre.
// Ajustes y cerrar los pone el escenario.

/// El sitio de cada piedra en el dibujo de 834×1194.
struct TallAskStone: Equatable {
    var x, y, d, font: CGFloat
    /// El ancho del texto, en veces el diámetro: parte los renglones como la foto.
    var text: CGFloat

    /// Ahora, curso (o estudiar), lo que choca y plan.
    static let all = [TallAskStone(x: 30, y: 720, d: 300, font: 47, text: 0.82), TallAskStone(x: 543, y: 605, d: 250, font: 31, text: 0.66),
                      TallAskStone(x: 328, y: 824, d: 256, font: 35, text: 0.70), TallAskStone(x: 596, y: 864, d: 218, font: 29, text: 0.78)]

    /// A qué sitio va cada sugerencia. Con tres se quita el de arriba a la derecha.
    static func places(_ kinds: [Suggestion.Kind]) -> [Int] {
        let kinds = kinds.prefix(all.count)
        var free = switch kinds.count {
        case 4: [0, 1, 2, 3]
        case 3: [0, 2, 3]
        case 2: [0, 2]
        default: [0]
        }
        // Primero cada una a su sitio; las que no lo tengan libre, a los que queden.
        let wanted = kinds.map { kind in
            switch kind {
            case .now: 0
            case .course, .study: 1
            case .clash: 2
            case .plan: 3
            }
        }
        var places = [Int?](repeating: nil, count: kinds.count)
        for (i, slot) in wanted.enumerated() where free.contains(slot) {
            places[i] = slot
            free.removeAll { $0 == slot }
        }
        return places.map { $0 ?? (free.isEmpty ? 0 : free.removeFirst()) }
    }
}

struct TallAsk: View {
    var model: WindowModel
    var stage: TallStage
    @State private var hasRisen = false
    @Environment(\.theme) private var theme
    @Environment(\.piecePhase) private var phase
    @Environment(\.isRendering) private var isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let suggestions = Array(model.suggestions.prefix(TallAskStone.all.count))
        let places = TallAskStone.places(suggestions.map(\.kind))

        ZStack(alignment: .topLeading) {
            TallText("¿Qué", "necesitas?", size: stage.pt(150), weight: theme.titleWeight, tracking: -0.026, lineHeight: 142.0 / 150)
                .foregroundStyle(theme.over)
                .offset(x: stage.x(44), y: stage.y(42))
                .accessibilityAddTraits(.isHeader)
                .tallPiece(0, still: true)

            ForEach(Array(suggestions.enumerated()), id: \.element.id) { i, suggestion in
                stone(suggestion, TallAskStone.all[places[i]], order: i)
            }
        }
        .personaGaze(TallStage.target(CGVector(dx: 0, dy: 0.75), of: pose))
        .personaTall(pose)
        .onAppear {
            model.assistantModel.enter(model.assistant)
            hasRisen = true
        }
        .onChange(of: phase) { _, phase in if phase == .leaving { model.assistantModel.leave() } }
        .onEscape { model.back() }
    }

    private var pose: TallPose { stage.bob(top: TallStage.bodyTop, cx: 392, left: 640, curve: 470, eyes: CGPoint(x: 214, y: 412), eye: 176) }

    private func stone(_ suggestion: Suggestion, _ place: TallAskStone, order: Int) -> some View {
        let d = stage.pt(place.d)
        // Colgadas de la barra; a lo ancho, centradas.
        let rect = CGRect(x: stage.mid(place.x), y: stage.up(place.y), width: d, height: d)
        func wrapped(_ width: CGFloat, _ min: CGFloat) -> TextFit.Result {
            TextFit.fit(suggestion.text, size: stage.font(place.font), min: min, lines: 4, extraLines: 4, weight: 570,
                        width: d * width, height: d * 0.72, tracking: -0.012, lineHeight: 1.13)
        }
        var fit = wrapped(place.text, stage.font(22))
        // Un nombre muy largo: se ensancha antes que cortarlo.
        if fit.lines.last?.hasSuffix("…") == true { fit = wrapped(0.84, TallStage.smallestText) }
        let isUp = hasRisen || isRendering
        return ZStack {
            Drift(isOn: !isRendering && !reduceMotion && phase == .shown, rise: 4, period: 7 + Double(order)) {
                // La de un curso es de papel, no del crema de los bloques.
                TallStoneFace(tone: suggestion.tone == .cream ? .paper : suggestion.tone, fit: fit, stage: stage)
            }
            Button { model.assistantModel.show(suggestion.kind) } label: { Color.clear.contentShape(Circle()).modifier(WatchedFocus()) }
                .buttonStyle(.plain)
                .focusShape(Circle())
                .contentShape(Circle())
                .accessibilityLabel(suggestion.text)
        }
        .padPlace(rect)
        .opacity(isUp ? 1 : 0)
        .offset(y: isUp || reduceMotion ? 0 : stage.pt(60))
        // Suben de una en una.
        .animation(reduceMotion ? .easeOut(duration: 0.25) : .stage(0.45).delay(0.08 * Double(order)), value: isUp)
    }
}

/// La piedra: su sombra, su color y la pregunta.
private struct TallStoneFace: View {
    var tone: Tone
    var fit: TextFit.Result
    var stage: TallStage
    @Environment(\.theme) private var theme

    var body: some View {
        // La del plan no es un color: es el cuerpo de Bob-0 aclarado.
        let isVeil = tone == .veil
        let paint = theme.paint(tone)
        ZStack {
            BoxShadow(color: .black.opacity(0.6), radius: 1000, y: stage.pt(26), blur: stage.pt(34), inset: stage.pt(18))
            if isVeil {
                Circle().fill(TallColors(theme).stone)
            } else {
                PaintFill(paint: paint, shape: Circle())
            }
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(isVeil ? 0.16 : 0.4), .clear], startPoint: .top, endPoint: .center), lineWidth: 1.5)
            TallLines(lines: fit.lines, size: fit.size, weight: 570, tracking: -0.012, lineHeight: 1.13, alignment: .center)
                .foregroundStyle(isVeil ? theme.eye : paint.ink)
        }
        .accessibilityHidden(true)
    }
}
