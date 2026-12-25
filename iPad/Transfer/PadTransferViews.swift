import NimbusCore
import SwiftUI

// Los dibujos 07, 14 y 28, y los fallos con la plantilla de 27. Cada uno en vertical (834 × 1194) y en apaisado.

private let upright = CGSize(width: 834, height: 1194)
private let lying = CGSize(width: 1194, height: 834)

private struct Oriented<Content: View>: View {
    @ViewBuilder var content: (_ wide: Bool) -> Content
    var body: some View {
        GeometryReader { proxy in content(proxy.size.width > proxy.size.height) }.ignoresSafeArea()
    }
}

/// La primera vez (dibujo 07).
struct TransferWelcome: View {
    var withoutMac: () -> Void
    var sample: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Oriented { wide in
            TransferScreen(design: wide ? lying : upright,
                           bob: wide ? .full(eyes: 150, x: 64, y: 80, cx: 300, top: 40, left: 640, right: 860, radius: 900, look: CGPoint(x: 0.15, y: -0.1), smile: 0.62, lid: -6)
                               : .full(eyes: 244, x: 52, y: 164, cx: 250, top: 64, left: 550, right: 684, radius: 1015, look: CGPoint(x: 0.15, y: -0.1), smile: 0.62, lid: -6)) {
                TransferTitle(text: "Trae tus cosas\ndel Mac.", size: wide ? 92 : 112, line: 0.99).at(wide ? 58 : 42, wide ? 286 : 500)
                step(1, "En el Mac, pulsa\n«Llevar a mi iPad»", .orange, wide)
                step(2, "Acepta aquí\nel archivo", .yellow, wide)
                step(3, "Enséñame\nel código", .mint, wide)
                TransferButton(title: "Empezar sin el Mac", kind: .glass, width: 290, height: 76, size: 26, action: withoutMac).at(wide ? 60 : 44, wide ? 730 : 1056)
                Button(action: sample) {
                    TransferVoice(text: "Ver con un ejemplo", size: 24).frame(height: 76).padding(.horizontal, 14).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .at(wide ? 378 : 362, wide ? 730 : 1056)
            }
        }
    }

    private func step(_ number: Int, _ text: String, _ tone: Tone, _ wide: Bool) -> some View {
        let width: CGFloat = wide ? 346 : 239.3, gap: CGFloat = wide ? 18 : 14
        return TransferStep(number: number, text: text, tone: tone, width: width, height: wide ? 210 : 244, radius: 44,
                            numberSize: wide ? 88 : 112, textSize: 22.5, textLine: 29.0 / 22.5, inset: 24)
            .at((wide ? 60 : 44) + CGFloat(number - 1) * (width + gap), wide ? 496 : 768)
    }
}

/// Leer el código (14) y ya leído (28).
struct TransferCamera: View {
    var transfer: PadTransfer
    var got: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Oriented { wide in
            let look = got ? CGPoint(x: 0.15, y: 0.1) : CGPoint(x: 0.25, y: 1)
            let eyes: Double = wide ? (got ? 140 : 126) : (got ? 190 : 172)
            TransferScreen(design: wide ? lying : upright,
                           bob: .full(eyes: eyes, x: 52, y: got ? 92 : 86, cx: 250, top: wide ? 36 : 52, left: 550, right: wide ? 520 : 700, radius: 1015,
                                      look: look, smile: got ? 0.62 : 0, lid: got ? -14 : -30)) {
                if got {
                    TransferTitle(text: "Ya lo tengo.", size: wide ? 80 : 112, line: 1).at(wide ? 46 : 42, wide ? 300 : 318)
                    TransferVoice(text: detail(wide), size: wide ? 26 : 28, line: 36.0 / 28).at(wide ? 50 : 46, wide ? 402 : 446)
                } else {
                    TransferTitle(text: "Enséñame\nel código.", size: wide ? 86 : 104, line: 0.94).at(42, wide ? 290 : 318)
                }
                box(wide)
                if got {
                    TransferProgress(value: transfer.progress, width: wide ? 420 : 746).at(wide ? 48 : 44, wide ? 700 : 1080)
                    if transfer.isSlow {
                        TransferButton(title: "Ahora no", kind: .glass, width: 220, height: 76, size: 26) { transfer.reset() }.at(wide ? 48 : 44, wide ? 500 : 976)
                    }
                } else {
                    TransferButton(title: "Ahora no", kind: .glass, width: 220, height: 76, size: 26) { transfer.reset() }.at(44, wide ? 640 : 1056)
                    TransferVoice(text: hint(wide), size: 24)
                        .frame(height: 76).at(292, wide ? 640 : 1056)
                }
            }
        }
    }

    private func hint(_ wide: Bool) -> String {
        let rows = switch transfer.hint {
        case nil: "Está en la pantalla\ndel Mac."
        case .notOurs: "Ese código\nno es de Bob-0."
        case .noFile: "Acepta antes el\narchivo del Mac."
        }
        return wide ? rows : rows.replacingOccurrences(of: "\n", with: " ")
    }

    private func detail(_ wide: Bool) -> String {
        let verb = transfer.isJoining ? "Junto" : "Traigo"
        return wide ? "\(verb) tus cursos, el plan\ny lo que llevas hecho." : "\(verb) tus cursos, el plan y lo que llevas hecho."
    }

    private func box(_ wide: Bool) -> some View {
        let width: CGFloat = wide ? 640 : 746, height: CGFloat = wide ? 700 : got ? 520 : 470
        return ZStack {
            if !PadTransfer.hasCamera { CameraStandIn() } else if transfer.canLook { CodeScanner { transfer.scanned($0) } } else { Color.black }
            RadialGradient(colors: [.clear, Color(red: 0, green: 0.07, blue: 0.055).opacity(0.5)], center: .center, startRadius: height * 0.42, endRadius: width * 0.72)
            if !got { Viewfinder().frame(width: 370, height: 370) }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 52, style: .circular))
        .overlay(RoundedRectangle(cornerRadius: 52, style: .circular).strokeBorder(Color(red: 1, green: 0.96, blue: 0.89).opacity(0.18), lineWidth: 1.5))
        .overlay(alignment: .bottomTrailing) {
            if got {
                Check()
                    .stroke(Color(red: 0.106, green: 0.07, blue: 0.067), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                    .frame(width: 64, height: 64)
                    .frame(width: 104, height: 104)
                    .background {
                        Circle().fill(LinearGradient(colors: [Color(red: 0.776, green: 0.949, blue: 0.863), Color(red: 0.525, green: 0.835, blue: 0.698)],
                                                     startPoint: UnitPoint(x: 0.33, y: 0), endPoint: UnitPoint(x: 0.67, y: 1)))
                            .shadow(color: .black.opacity(0.45), radius: 12, y: 14)
                    }
                    .padding(26)
                    .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(got ? "Código leído" : "Cámara: apunta al código del Mac")
        .at(wide ? 512 : 44, wide ? 76 : got ? 510 : 556)
    }
}

/// La marca de «hecho» de los dibujos.
private struct Check: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 24
        return Path { path in
            path.move(to: CGPoint(x: 5 * k, y: 12.5 * k))
            path.addLine(to: CGPoint(x: 9.5 * k, y: 17 * k))
            path.addLine(to: CGPoint(x: 19 * k, y: 7.5 * k))
        }
    }
}

/// Las cuatro esquinas del visor.
private struct Viewfinder: View {
    var body: some View {
        Canvas { context, size in
            let s = size.width, a: CGFloat = 4, b: CGFloat = s - 4
            var path = Path()
            for (x, y, dx, dy) in [(a, a, 1.0, 1.0), (b, a, -1.0, 1.0), (b, b, -1.0, -1.0), (a, b, 1.0, -1.0)] {
                path.move(to: CGPoint(x: x, y: y + 70 * dy))
                path.addLine(to: CGPoint(x: x, y: y + 40 * dy))
                path.addArc(tangent1End: CGPoint(x: x, y: y), tangent2End: CGPoint(x: x + 40 * dx, y: y), radius: 40)
                path.addLine(to: CGPoint(x: x + 70 * dx, y: y))
            }
            context.stroke(path, with: .color(Color(red: 1, green: 0.96, blue: 0.89)), style: StrokeStyle(lineWidth: 8, lineCap: .round))
        }
    }
}

/// Sin cámara (el simulador): lo que se vería, dibujado.
private struct CameraStandIn: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.06, green: 0.49, blue: 0.39), Color(red: 0.0, green: 0.3, blue: 0.24)], startPoint: .top, endPoint: .bottom)
            QRCard(text: TransferSample.code, side: 300).environment(\.theme, .color).rotationEffect(.degrees(-3))
        }
    }
}

enum TransferSample {
    /// Con el largo de uno de verdad.
    static let code = "BOB0:EJEMPLO" + String(repeating: "2INVENTADO", count: 4) + "2BOB2"
}

private struct TransferProgress: View {
    var value: Double
    var width: CGFloat
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(theme.eye.opacity(0.2)).frame(height: 12).padding(.horizontal, 17)
            Capsule().fill(theme.eye).frame(width: max(12, (width - 34) * value), height: 12).padding(.leading, 17)
            Circle().fill(theme.eye).frame(width: 34, height: 34)
            Circle().fill(theme.eye).frame(width: 34, height: 34).offset(x: width - 34)
        }
        .frame(width: width, height: 34, alignment: .leading)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: value)
        .accessibilityElement()
        .accessibilityLabel("Trayendo tus cosas")
        .accessibilityValue("\(Int(value * 100)) por ciento")
    }
}

/// La plantilla de 27.
struct TransferNotice: View {
    var title: String
    var detail: String
    var primary: String
    var onPrimary: () -> Void
    var secondary: String?
    var onSecondary: () -> Void = {}

    var body: some View {
        Oriented { wide in
            TransferScreen(design: wide ? lying : upright,
                           bob: .head(x: wide ? 40 : 117, y: wide ? 190 : 78, width: wide ? 460 : 600, look: CGPoint(x: wide ? 0.7 : 0.1, y: wide ? 0.2 : 0.7), closed: 0.2)) {
                NoticeBlock(title: title, detail: detail, primary: primary, onPrimary: onPrimary, secondary: secondary, onSecondary: onSecondary,
                            width: wide ? 640 : 794, height: wide ? 660 : 536)
                    .at(wide ? 534 : 20, wide ? 87 : 548)
            }
        }
    }

    private struct NoticeBlock: View {
        var title: String
        var detail: String
        var primary: String
        var onPrimary: () -> Void
        var secondary: String?
        var onSecondary: () -> Void
        var width: CGFloat
        var height: CGFloat
        @Environment(\.theme) private var theme

        var body: some View {
            let isWide = height > width, title = isWide ? 92.0 : 118.0
            ZStack(alignment: .topLeading) {
                TransferText(text: self.title, size: title, weight: theme.titleWeight, line: 1.02, color: theme.ink, tracking: -0.026)
                    .accessibilityAddTraits(.isHeader)
                    .at(35, 42)
                TransferText(text: detail, size: isWide ? 28 : 30, line: 40.0 / 30, color: theme.paper2)
                    .at(40, isWide ? 256 : 308)
                TransferButton(title: primary, kind: .ink, width: secondary == nil ? width - 56 : width - 56 - 274, height: 88, size: 31, action: onPrimary)
                    .at(28, height - 116)
                if let secondary {
                    TransferButton(title: secondary, kind: .soft, width: 264, height: 88, size: 28, action: onSecondary).at(width - 292, height - 116)
                }
            }
            .frame(width: width, height: height, alignment: .topLeading)
            .foregroundStyle(theme.ink)
            .blockBackground(.paper, radius: theme.isLight ? 48 : 36)
        }
    }
}
