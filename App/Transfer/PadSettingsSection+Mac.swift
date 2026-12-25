import NimbusCore
import SwiftUI

/// Ajustes > Cuentas > iPad (dibujos del Mac 01 y 02).
struct IPadSection: View {
    let model: AppModel
    var calendar: Calendar
    @State private var pasted = ""
    @State private var isEditing = false
    @State private var isWrong = false

    private var pad: PadLink { model.settings.pad }

    var body: some View {
        Section {
            LabeledContent("Identificador de iOS") {
                if pad.clientID == nil || isEditing {
                    TextField("Identificador de iOS", text: $pasted, prompt: Text("Pégalo aquí"))
                        .labelsHidden().multilineTextAlignment(.trailing).frame(maxWidth: 260)
                        .onChange(of: pasted) { _, text in take(text) }
                        .onSubmit { isWrong = !pasted.isEmpty && PadLink.clientID(pasted: pasted) == nil }
                        .accessibilityLabel("Identificador de iOS")
                } else {
                    HStack {
                        Text("Guardado").foregroundStyle(Palette.secondary)
                        Button("Cambiar…") { pasted = ""; isEditing = true }
                    }
                }
            }
            if isWrong {
                Label("Ese no es un identificador de Google. Termina en .apps.googleusercontent.com.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(Palette.warning)
            }
            if pad.clientID == nil {
                LabeledContent("Guía") { Button("Cómo conseguirlo") { MacTransferWindow.show(model, step: .guide) } }
            }
            LabeledContent("Tus cosas") {
                HStack {
                    if let sent = pad.sentAt { Text("Llevadas el \(TimeText(calendar: calendar).day(sent))").foregroundStyle(Palette.secondary) }
                    Button("Llevar a mi iPad") { MacTransferWindow.show(model) }.disabled(pad.clientID == nil)
                }
            }
            if pad.sentAt != nil {
                LabeledContent("Si no lo encuentras") { Button("He perdido el iPad") { MacTransferWindow.show(model, step: .lost) } }
            }
        } header: {
            Text("iPad")
        } footer: {
            if pad.clientID == nil {
                Text("Primero hace falta el identificador: es lo que deja entrar al iPad en tu cuenta de Google. Lo creas una vez, en tres pasos.")
                    .foregroundStyle(Palette.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func take(_ text: String) {
        isWrong = false
        guard let id = PadLink.clientID(pasted: text) else { return }
        model.settings.pad.clientID = id
        isEditing = false
        pasted = ""
    }
}
