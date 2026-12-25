import NimbusCore
import SwiftUI

/// La ventana de 900 × 640 con sus pantallas (dibujos del Mac 03, 04, 05 y 07).
struct MacTransferView: View {
    @Bindable var transfer: MacTransfer
    static let size = CGSize(width: 900, height: 640)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isRendering) private var isRendering

    var body: some View {
        ZStack(alignment: .topLeading) {
            screen.id(kind).transition(.opacity)
            // En la ventana de verdad los pone el sistema.
            if isRendering { lights }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .animation(reduceMotion || isRendering ? nil : .easeOut(duration: 0.25), value: kind)
    }

    private var kind: Int {
        switch transfer.step {
        case .intro: 0
        case .code: 1
        case .removed: 2
        case .failed: 3
        case .guide: 4
        case .lost: 5
        case .lostDone: 6
        case .lostFailed: 7
        }
    }

    private var lights: some View {
        HStack(spacing: 8) {
            ForEach(Array([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color.white.opacity(0.26)].enumerated()), id: \.offset) {
                Circle().fill($0.element).frame(width: 12, height: 12)
            }
        }
        .at(19, 19.5)
        .accessibilityHidden(true)
    }

    private func bob(eyes: Double, y: Double, look: CGPoint) -> TransferBob {
        .full(eyes: eyes, x: 44, y: y, cx: 260, top: 48, left: 560, right: 820, radius: 620, look: look)
    }

    @ViewBuilder private var screen: some View {
        switch transfer.step {
        case .intro: intro
        case .code(let code): codeScreen(code)
        case .removed:
            message(bob: bob(eyes: 172, y: 86, look: CGPoint(x: 0.15, y: 0.7)), title: "He quitado el código.",
                    detail: "Han pasado 5 minutos. Si tus cosas ya están\nen el iPad, puedes cerrar.", primary: ("Enviar otra vez", { transfer.send() }))
        case .failed(let why):
            message(bob: bob(eyes: 172, y: 86, look: CGPoint(x: 0.15, y: 0.7)), title: "No se ha enviado.",
                    detail: wrapped(why), primary: ("Enviar otra vez", { transfer.send() }))
        case .guide: guide
        case .lost: lost
        case .lostDone:
            message(bob: bob(eyes: 172, y: 86, look: CGPoint(x: 0.2, y: 0.3)), title: "El iPad queda fuera.",
                    detail: "En el Mac no se ha borrado nada.\nConecta Google otra vez cuando quieras.",
                    primary: ("Conectar Google", { Task { await transfer.model.connect() }; transfer.close() }))
        case .lostFailed(let why):
            message(bob: bob(eyes: 172, y: 86, look: CGPoint(x: 0.15, y: 0.7)), title: "No he podido.",
                    detail: wrapped(why), primary: ("Probar otra vez", { Task { await transfer.loseIPad() } }))
        }
    }

    /// Un motivo largo, en renglones que quepan.
    private func wrapped(_ text: String) -> String {
        var rows = [""]
        for word in text.split(separator: " ") {
            if !rows[rows.count - 1].isEmpty, rows[rows.count - 1].count + word.count > 58 { rows.append("") }
            rows[rows.count - 1] += (rows[rows.count - 1].isEmpty ? "" : " ") + word
        }
        return rows.joined(separator: "\n")
    }

    private var intro: some View {
        TransferScreen(design: Self.size, bob: bob(eyes: 158, y: 72, look: CGPoint(x: 0.2, y: 0.5))) {
            TransferTitle(text: "Lleva tus cosas al iPad.", size: 80).at(41, 272)
            TransferVoice(text: "Van tus cursos, el plan y lo que llevas hecho.", size: 25).at(44, 362)
            if transfer.hasAIKey { AIKeyChoice(isOn: $transfer.includesAIKey).at(44, 420) }
            TransferButton(title: "Enviar por AirDrop", width: 300, height: 66, size: 25) { transfer.send() }.at(44, 540).keyboardShortcut(.defaultAction)
            TransferButton(title: "Ahora no", kind: .glass, width: 166, height: 66, size: 23) { transfer.close() }.at(358, 540).keyboardShortcut(.cancelAction)
            TransferVoice(text: "Después te enseño un código.", size: 21).frame(height: 66).at(552, 540)
        }
    }

    private func codeScreen(_ code: String) -> some View {
        TransferScreen(design: Self.size, bob: bob(eyes: 114, y: 80, look: CGPoint(x: 0.8, y: 0.35))) {
            TransferTitle(text: "Apunta\ncon el\niPad.", size: 74).at(42, 226)
            TransferVoice(text: "Acepta el archivo y\nla cámara se abre sola.", size: 21, line: 28.0 / 21).at(44, 460)
            TransferButton(title: "Ya está", width: 122, height: 66, size: 23) { transfer.done() }.at(44, 540).keyboardShortcut(.defaultAction)
            TransferVoice(text: "Se quita solo\nen 5 minutos.", size: 19, line: 26.0 / 19).at(184, 547)
            QRCard(text: code, side: 556).background(CardShadow(radius: 44)).at(320, 42)
        }
    }

    private func message(bob: TransferBob, title: String, detail: String, primary: (String, () -> Void)) -> some View {
        TransferScreen(design: Self.size, bob: bob) {
            TransferTitle(text: title, size: 80).at(41, 312)
            TransferVoice(text: detail, size: 26, line: 36.0 / 26).at(44, 412)
            TransferButton(title: primary.0, width: 250, height: 66, size: 25, action: primary.1).at(44, 536).keyboardShortcut(.defaultAction)
            TransferButton(title: "Cerrar", kind: .glass, width: 140, height: 66, size: 23) { transfer.close() }.at(308, 536).keyboardShortcut(.cancelAction)
        }
    }

    private func steps(_ items: [(Tone, String)], size: CGFloat) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
            TransferStep(number: index + 1, text: item.1, tone: item.0, width: 260, height: 190, radius: 38, numberSize: 76,
                         textSize: size, textLine: 27.0 / 21, inset: 20)
                .at(44 + CGFloat(index) * 276, 326)
        }
    }

    private var guide: some View {
        TransferScreen(design: Self.size, bob: bob(eyes: 134, y: 68, look: CGPoint(x: 0.3, y: 0.4))) {
            TransferTitle(text: "Tu identificador.", size: 80).at(41, 228)
            steps([(.orange, "En Google Cloud,\nClients, crea uno\nde tipo «iOS»"),
                   (.yellow, "Pon el Bundle ID\nde tu app de iPad,\nsin Team ID"),
                   (.mint, "Copia el ID que sale\ny pégalo en Ajustes,\nCuentas, iPad")], size: 19)
            TransferButton(title: "Abrir Google Cloud", width: 290, height: 66, size: 25) {
                transfer.openURL(URL(string: "https://console.cloud.google.com/auth/clients")!)
            }.at(44, 540).keyboardShortcut(.defaultAction)
            TransferButton(title: "Cerrar", kind: .glass, width: 140, height: 66, size: 23) { transfer.close() }.at(348, 540).keyboardShortcut(.cancelAction)
        }
    }

    private var lost: some View {
        TransferScreen(design: Self.size, bob: bob(eyes: 134, y: 68, look: CGPoint(x: 0.3, y: 0.4))) {
            TransferTitle(text: "¿Dejo fuera al iPad?", size: 80).at(41, 228)
            steps([(.orange, "Desconecto Google,\ntambién en el Mac")]
                  + (!transfer.model.settings.pad.sentKeys.isEmpty ? [(.yellow, "Te llevo a anular\nla clave de la IA")] : [])
                  + [(.mint, "Bórralo tú desde\nBuscar, de Apple")], size: 21)
            TransferButton(title: transfer.isLosing ? "Un momento…" : "Dejarlo fuera", width: 216, height: 66, size: 25) { Task { await transfer.loseIPad() } }
                .disabled(transfer.isLosing).at(44, 540)
            TransferButton(title: "Cancelar", kind: .glass, width: 160, height: 66, size: 23) { transfer.close() }.at(274, 540).keyboardShortcut(.cancelAction)
            TransferVoice(text: "En el Mac no se borra nada. Te pedirá\nconectar Google otra vez.", size: 20, line: 26.0 / 20).at(462, 547)
        }
    }
}

/// La casilla de la clave de la IA, sin marcar de fábrica.
private struct AIKeyChoice: View {
    @Binding var isOn: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        Button { isOn.toggle() } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(theme.eye, lineWidth: 3.5)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(isOn ? theme.eye : .clear))
                    .overlay { if isOn { Image(systemName: "checkmark").font(.system(size: 22, weight: .heavy)).foregroundStyle(theme.body) } }
                    .frame(width: 42, height: 42).at(28, 27)
                TransferText(text: "Llevar también la clave de la IA", size: 26, weight: 600, line: 32.0 / 26, color: theme.eye).at(94, 17)
                TransferVoice(text: "Si no, la pones tú en el iPad.", size: 20).at(94, 51)
            }
            .frame(width: 812, height: 96, alignment: .topLeading)
            .background(theme.stone, in: RoundedRectangle(cornerRadius: 32, style: .circular))
            .contentShape(RoundedRectangle(cornerRadius: 32, style: .circular))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "Marcada" : "Sin marcar")
    }
}

/// Antes de desconectar, con un iPad que ya tiene las cosas (dibujo del Mac 06).
struct DisconnectWarning: View {
    var disconnect: () -> Void
    var cancel: () -> Void
    static let size = CGSize(width: 456, height: 414)

    var body: some View {
        TransferScreen(design: Self.size, bob: .head(x: 275, y: 36, width: 166, look: CGPoint(x: -0.5, y: 0.7), closed: 0.17)) {
            TransferTitle(text: "También se\ndesconecta\nel iPad.", size: 42, line: 1, isOnGround: true).at(26, 30)
            WarningBody(disconnect: disconnect, cancel: cancel).at(14, 176)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private struct WarningBody: View {
        var disconnect: () -> Void
        var cancel: () -> Void
        @Environment(\.theme) private var theme

        var body: some View {
            ZStack(alignment: .topLeading) {
                TransferText(text: "El Mac borra lo leído, tareas hechas,\nreservas y borradores. El iPad no,\npero pide conectar otra vez.",
                             size: 22, line: 30.0 / 22, color: theme.paper2).at(24, 22)
                TransferButton(title: "Desconectar los dos", kind: .ink, width: 244, height: 64, size: 21, action: disconnect).at(18, 142)
                TransferButton(title: "Cancelar", kind: .soft, width: 138, height: 64, size: 20, action: cancel).at(272, 142).keyboardShortcut(.cancelAction)
            }
            .frame(width: 428, height: 224, alignment: .topLeading)
            .blockBackground(.paper, radius: theme.isLight ? 36 : 30)
        }
    }
}
