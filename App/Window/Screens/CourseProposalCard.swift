import NimbusCore
import SwiftUI

/// «¿Añado «X»?»: el curso que sale en el calendario y no está apuntado. Sin ningún curso ocupa el sitio principal.
struct CourseProposalCard: View {
    var proposal: CourseProposal
    var layout: CoursesLayout
    var rect: CGRect
    var isMain: Bool
    var add: () -> Void
    var decline: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        let paint = CoursePaint.paint(isMain ? .paper : .veil, theme)
        let m = layout.bigMetrics
        let isSmall = layout.size == .small, isLarge = layout.size == .large
        let padX: CGFloat = isMain ? m.pad : isSmall ? Self.smallPadX : layout.secondMetrics.padX
        let padY: CGFloat = isMain ? m.pad : isSmall ? Self.smallPadY : layout.secondMetrics.padY
        let size: CGFloat = isMain ? (isLarge ? min(76, 0.062 * layout.window.width) : layout.size == .medium ? 46 : min(40, 0.096 * layout.window.width))
            : isSmall ? Self.smallTitle : min(30, layout.secondMetrics.title)
        let textSize: CGFloat = isMain ? m.phrase + 1 : isSmall ? Self.smallText : isLarge ? 19 : 16
        let button: CGFloat = isMain ? m.button : isSmall ? Self.smallButton : isLarge && !layout.isLow ? 52 : 42
        let gap: CGFloat = isMain ? 14 : isSmall ? Self.smallGap : 6
        let below: CGFloat = isMain ? 26 : isSmall ? Self.smallBelow : 12
        let width = rect.width - 2 * padX
        let fitted = isSmall && !isMain ? Self.small(proposal, width: width, theme: theme) : nil
        let text = fitted?.text ?? Self.seen(size: textSize, width: width)
        let room = rect.height - 2 * padY - button - below - gap - CGFloat(text.lines.count) * text.size * 1.25
        let title = fitted?.title ?? Self.question(proposal, size: size, min: isMain ? 28 : 16, width: width, height: room, weight: theme.titleWeight)
        let aside = fitted?.aside
        let seen = FittedText(fit: text, weight: 520, lineHeight: 1.25).foregroundStyle(paint.ink2)
        let buttonFont: CGFloat? = isMain ? m.buttonFont : isSmall ? 15 : nil

        return VStack(alignment: .leading, spacing: 0) {
            if isMain { Spacer(minLength: 0) }
            FittedText(fit: title, weight: theme.titleWeight, tracking: -0.026, lineHeight: 1.06, isHeader: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("¿Añado «\(proposal.name)»?")
                .accessibilityAddTraits(.isHeader)
                .help(proposal.name)
            if aside == nil { seen.padding(.top, gap) }
            if !isMain { Spacer(minLength: 0) }
            HStack(spacing: 8) {
                Button("Añadir", action: add)
                    .buttonStyle(.pill(height: button, fontSize: buttonFont, padding: isMain ? m.buttonPadding : aside))
                    .environment(\.theme, addTheme)
                    .accessibilityLabel("Añadir \(proposal.name)")
                Button("No", action: decline)
                    .buttonStyle(.pill(.soft, height: button, fontSize: buttonFont, padding: aside))
                    .environment(\.theme, declineTheme(paint))
                    .accessibilityLabel("No añadir \(proposal.name)")
                if aside != nil { seen }
            }
            .padding(.top, below)
        }
        .padding(.horizontal, padX)
        .padding(.vertical, padY)
        .frame(width: rect.width, height: rect.height, alignment: .bottomLeading)
        .foregroundStyle(paint.ink)
        .background(CourseBackground(paint: paint, radius: theme.radius))
        .accessibilityElement(children: .contain)
    }

    private static let smallPadX: CGFloat = 20, smallPadY: CGFloat = 10, smallTitle: CGFloat = 19, smallText: CGFloat = 14
    private static let smallButton: CGFloat = 34, smallGap: CGFloat = 3, smallBelow: CGFloat = 8

    /// En Pequeña la tarjeta mide lo que su texto, con la pregunta en dos renglones como mucho.
    static func smallHeight(_ proposal: CourseProposal, window: CGFloat, theme: Theme) -> CGFloat {
        // Los 12 de margen de la ventana, a cada lado, como en `CoursesLayout`.
        let width = window - 2 * 12 - 2 * smallPadX
        let fitted = small(proposal, width: width, theme: theme)
        let below = fitted.aside == nil ? smallGap + CGFloat(fitted.text.lines.count) * fitted.text.size * 1.25 : 0
        return 2 * smallPadY + CGFloat(fitted.title.lines.count) * fitted.title.size * 1.06 + below + smallBelow + smallButton
    }

    /// `aside`: con la pregunta en dos renglones, si el texto cabe a la derecha de los botones, el aire de estos. Nil: va debajo.
    private static func small(_ proposal: CourseProposal, width: CGFloat, theme: Theme) -> (title: TextFit.Result, text: TextFit.Result, aside: CGFloat?) {
        let title = question(proposal, size: smallTitle, min: 16, width: width, height: 2 * smallTitle * 1.06, weight: theme.titleWeight)
        let text = seen(size: smallText, width: width)
        let line = TextFit.width(text.lines.joined(separator: " "), font: AppFont.ctFont(text.size, 520))
        let paddings: [CGFloat] = [PillButtonStyle.padding(for: smallButton), 16]
        let aside = title.lines.count < 2 ? nil : paddings.first { padding in
            ["Añadir", "No"].reduce(line + 2 * 8) { $0 + PillButtonStyle.width($1, height: smallButton, fontSize: 15, padding: padding) } <= width
        }
        return (title, text, aside)
    }

    private static func seen(size: CGFloat, width: CGFloat) -> TextFit.Result {
        TextFit.fit("Lo he visto en tu calendario.", size: size, min: 13, lines: 2, extraLines: 3, weight: 520, width: width)
    }

    /// Un nombre muy largo se acorta antes de que se pierda el cierre de la pregunta.
    private static func question(_ proposal: CourseProposal, size: CGFloat, min: CGFloat, width: CGFloat, height: CGFloat, weight: Double) -> TextFit.Result {
        var fit = TextFit.Result(size: size, lines: [])
        for limit in [CourseProposal.longestName, 80, 60, 45, 32, 22, 14] {
            let name = BoardText.named(proposal.name, to: limit)
            fit = TextFit.fit("¿Añado «\(name)»?", size: size, min: Swift.max(min, size * 0.7), lines: 2, extraLines: 4, weight: weight,
                              extraMin: min, width: width, height: height, tracking: -0.026, lineHeight: 1.06)
            if fit.lines.last?.hasSuffix("?") == true { break }
        }
        return fit
    }

    /// Sobre el verde hondo, el botón oscuro se perdería.
    private var addTheme: Theme {
        var t = theme
        if !isMain && !theme.isLight { t.button = theme.paper; t.buttonInk = theme.ink }
        return t
    }

    private func declineTheme(_ paint: Theme.Paint) -> Theme {
        var t = theme
        t.soft = paint.ink.opacity(0.09)
        t.softInk = paint.ink
        return t
    }
}
