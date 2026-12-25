import NimbusCore
import SwiftUI
import UIKit

/// Lo que se ve encima del cuerpo de Bob-0 cuando llena la pantalla: la primera vez y Conectar Google.
private struct OnBody<Content: View>: View {
    var eyes: CGFloat = 224
    var eyesTop: CGFloat = 144
    var mood = PadBob.Mood.calm
    @ViewBuilder var content: (_ wide: Bool) -> Content
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let wide = w > h, narrow = w < 680
            let eye: CGFloat = wide ? min(170, h * 0.2) : narrow ? h < 800 ? 72 : 110 : eyes
            // En una ventana estrecha lo de debajo no cabe siempre: se desliza por debajo de los ojos, sin pisarlos.
            let below: CGFloat = narrow ? (h < 800 ? 44 : 80) + eye + 12 : 0
            ZStack(alignment: .topLeading) {
                StageGround(isMoving: false)
                PadBob(pose: .fill(eyes: CGRect(x: wide ? 56 : 52, y: wide ? h * 0.27 : narrow ? h < 800 ? 44 : 80 : eyesTop, width: eye, height: eye), thread: nil),
                       rest: CGPoint(x: w * 0.6, y: h * 0.8), mood: mood)
                    // En apaisado el cuerpo se hace más ancho que la pantalla: la letra de la derecha no se sale de él.
                    .frame(width: wide ? w * 1.5 : w, height: h, alignment: .topLeading)
                    .frame(width: w, height: h, alignment: .topLeading)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) { content(wide) }
                        .padding(.horizontal, narrow ? 20 : 44)
                        .frame(maxWidth: wide ? min(w - 420, 800) : 834, alignment: .leading)
                        .frame(maxWidth: .infinity, minHeight: h - below, alignment: wide ? .trailing : .bottom)
                }
                .padding(.top, below)
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .scrollIndicators(.hidden)
            }
            .frame(width: w, height: h)
            .environment(\.isPadNarrow, narrow)
        }
        // A pantalla completa el campo queda por encima del teclado: nada se mueve al abrirlo.
        .ignoresSafeArea(width == .compact ? .container : .all)
    }
}

/// Un bloque encima del cuerpo: la sombra del tema es verde y sobre el negro brilla.
private struct OnBodyBlock: View {
    var tone: Tone
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            DropShadow(color: .black.opacity(0.4), radius: 44)
            PaintFill(paint: theme.paint(tone), shape: RoundedRectangle(cornerRadius: 44, style: .circular))
        }
        .accessibilityHidden(true)
    }
}

/// Sin los cortes de renglón del dibujo, para cuando el bloque ocupa todo el ancho.
private func oneLine(_ text: String) -> String { text.replacingOccurrences(of: "\n", with: " ") }

/// El titular y la línea de debajo, en la tinta del ojo.
private struct Voice: View {
    var title: String
    var detail = ""
    var size: CGFloat = 112
    var wide: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PadText(title, wide ? size * 0.68 : size, 570, color: theme.eye, lines: title.contains("\n") ? 2 : 1)
                .accessibilityAddTraits(.isHeader)
            if !detail.isEmpty { PadText(detail, wide ? 24 : 28, color: theme.eye.opacity(0.84)) }
        }
    }
}

// MARK: - Conectar Google

/// Dibujos 22 y 22b, y los fallos con la plantilla de 27.
struct PadConnectView: View {
    var model: AppModel
    /// Pide otro identificador aunque ya haya uno.
    var changesID = false
    /// Es el fondo, con lo del Mac ya aquí: no hay a dónde volver, y en vez de «Ahora no» se ofrece el ejemplo.
    var isBase = false
    /// Ya está conectado, o ya está cambiado el identificador.
    var done: () -> Void
    var later: () -> Void
    var steps: () -> Void
    var transfer: () -> Void
    var changeID: () -> Void = {}
    /// «Este iPad», con «Desconectar»: desde el fondo no hay otro camino a los Ajustes.
    var thisPad: () -> Void = {}
    @State private var problem: GoogleProblem?
    @State private var pasted = ""
    @State private var badID: String?
    /// Se ha cerrado la web sin acabar. Con un identificador que no es, el fallo lo enseña Google allí y aquí no llega nada.
    @State private var hasClosed = false
    @Environment(\.theme) private var theme
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        Group {
            if let problem {
                PadTemplate(tone: problem.isYours ? .yellow : .paper, title: problem.title, detail: problem.detail, mood: problem.isYours ? .calm : .worried,
                            primary: problem.button, secondary: goesToThisPad ? "Este iPad" : laterTitle,
                            onPrimary: {
                                self.problem = nil
                                if problem.asksForID { changeID() } else { connect() }
                            },
                            onSecondary: goesToThisPad ? thisPad : later) { EmptyView() }
            } else if !model.hasClientFile || changesID {
                paste
            } else {
                ready
            }
        }
        // Al dar el permiso, no al acabar la primera lectura, que tarda: de esa se ocupa la pantalla de debajo.
        .onChange(of: model.connection) { _, connection in if connection == .connected { done() } }
        .onAppear {
            if model.connection == .needsReconnect, !changesID { problem = .expired }
            #if DEBUG
            if let text = PadFakes.value("--paste") { pasted = text; save() }
            if PadFakes.value("--connect") != nil { connect() }
            #endif
        }
    }

    private var goesToThisPad: Bool { isBase && problem?.leadsToThisPad == true }
    private var laterTitle: String { isBase ? "Ver con un ejemplo" : "Ahora no" }
    private var isConnecting: Bool { model.connection == .connecting }

    private var ready: some View {
        OnBody { wide in
            let fromMac = PadSettingsHooks.cameFromMac
            Voice(title: isConnecting ? "Esperando\na Google." : "Conecta\ntu Google.",
                  detail: isConnecting ? "Da el permiso en la ventana de Google y deja todas las casillas marcadas."
                    : hasClosed ? "Has cerrado Google sin acabar. Si te ha dado un error, puede que el identificador no sea el del iPad."
                    : fromMac ? "Lo demás ya ha venido del Mac.\nElige la misma cuenta. Solo pido permiso para leer."
                    : "Elige tu cuenta. Solo pido permiso para leer.", wide: wide)
            PadRow(spacing: 14) {
                reads("Correo", "Quién espera\ntu respuesta", .pink, wide)
                reads("Calendario", "Dónde tienes\nque estar", .yellow, wide)
                reads("Clases", "Qué hay\nque entregar", .mint, wide)
            }
            .padding(.top, wide ? 28 : 40)
            PadRow {
                if isConnecting {
                    PadButton(title: "Cancelar", kind: .glass, height: 92, size: 31, isCancel: true) { model.cancelConnect() }
                } else {
                    PadButton(title: "Conectar Google", kind: .eye, height: 92, size: 31) { connect() }
                    PadButton(title: laterTitle, kind: .glass, height: 92, size: 27, width: 260, isCancel: !isBase, action: later)
                }
            }
            .padding(.top, wide ? 28 : 44)
            // El sitio de debajo de los botones, con enlace o sin él: no se mueve nada.
            Group {
                if hasClosed, !isConnecting {
                    Button(action: changeID) {
                        PadText("Cambiar el identificador", 23, 560, color: theme.eye.opacity(0.84), lines: 1).underline()
                            .frame(height: 46).padding(.horizontal, 8).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    Color.clear.frame(height: 46)
                }
            }
            .padding(.bottom, 16)
        }
    }

    private func reads(_ title: String, _ detail: String, _ tone: Tone, _ wide: Bool) -> some View {
        let narrow = width == .compact
        return VStack(alignment: .leading, spacing: narrow ? 2 : 8) {
            PadText(title, 37, theme.titleWeight, lines: 1)
            if !narrow { Spacer(minLength: 0) }
            PadText(narrow ? oneLine(detail) : detail, 23, 560)
        }
        .padding(.vertical, narrow ? 14 : 25).padding(.horizontal, 25)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: narrow ? nil : wide ? 180 : 212)
        .foregroundStyle(theme.paint(tone).ink)
        .background(OnBodyBlock(tone: tone))
        .accessibilityElement(children: .combine)
        // Sin esto cuenta también la sombra y pisa al de al lado.
        .contentShape(.accessibility, Rectangle())
    }

    private var paste: some View {
        OnBody { wide in
            Voice(title: badID == nil ? "Pega aquí tu\nidentificador." : "Ese no es.", detail: badID ?? "", size: 108, wide: wide)
            HStack(spacing: 10) {
                // Lo pegado se queda a la vista aunque no valga.
                TextField("", text: $pasted, prompt: Text("Acaba en googleusercontent.com").foregroundStyle(theme.eye.opacity(0.7)))
                    .font(.app(25)).foregroundStyle(theme.eye).tint(theme.eye)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    .submitLabel(.done).onSubmit(save)
                    .accessibilityLabel("Identificador de Google")
                PadButton(title: "Pegar", kind: .eye, height: 66, size: 25, width: 146) {
                    // iPadOS pregunta antes de dejar leer lo copiado.
                    pasted = UIPasteboard.general.string ?? ""
                    save()
                }
                .frame(maxWidth: 146)
            }
            .padding(.leading, width == .compact ? 22 : 34).padding(.trailing, 13)
            .frame(height: 92)
            .background(theme.eye.opacity(0.1), in: Capsule(style: .circular))
            .padding(.top, 40)
            PadRow {
                VStack(alignment: .leading, spacing: 8) {
                    PadText("¿No lo tienes?", 52, theme.titleWeight, lines: 1)
                    PadText("Se crea una vez, en la web de Google.", 25)
                }
                if width != .compact { Spacer(minLength: 8) }
                PadButton(title: "Ver cómo", height: 80, size: 27, width: 190, action: steps)
            }
            .padding(width == .compact ? 24 : 34)
            .foregroundStyle(theme.paint(.yellow).ink)
            .background(OnBodyBlock(tone: .yellow))
            .padding(.top, 30)
            PadRow {
                PadButton(title: "Traerlo del Mac", kind: .glass, height: 92, size: 29, action: transfer)
                PadButton(title: laterTitle, kind: .glass, height: 92, size: 27, width: 260, isCancel: !isBase, action: later)
            }
            .padding(.top, 30)
            .padding(.bottom, wide ? 30 : 62)
        }
    }

    /// Pegado uno bueno, se pasa a «Conectar Google».
    private func save() {
        do {
            try model.importClientID(pasted)
            badID = nil
            pasted = ""
            if changesID { done() }
        } catch {
            badID = (error as? LocalizedError)?.errorDescription ?? "No he podido guardarlo."
            AccessibilityNotification.Announcement("Ese no es. \(badID ?? "")").post()
        }
    }

    private func connect() {
        Task {
            await model.connect()
            guard model.connection != .connected else { return }
            if let message = model.connectionError { problem = .make(message) } else { hasClosed = true }
        }
    }
}

// MARK: - Pasos y traspaso

/// «Ver cómo»: crear el identificador en Google Cloud.
struct PadGoogleSteps: View {
    var model: AppModel
    var done: () -> Void
    private let console = URL(string: "https://console.cloud.google.com/auth/clients")!
    private var bundle: String { Bundle.main.bundleIdentifier ?? "" }

    var body: some View {
        PadTemplate(tone: .paper, title: "Tres pasos", titleSize: 76, primary: "Ya lo tengo", secondary: "Abrir Google", onPrimary: done,
                    onSecondary: { model.perform(.openURL(console)) }) {
            PadSteps(steps: ["En Google Cloud, en tu proyecto: Clients, Create client, tipo iOS.",
                             "En Bundle ID pon \(bundle) y deja vacío Team ID.",
                             "Copia el Client ID, que acaba en googleusercontent.com, y pégalo aquí."])
            PadButton(title: "Copiar el Bundle ID", kind: .paper, height: 62, size: 23) { UIPasteboard.general.string = bundle }
        }
    }
}

/// «Traer del Mac»: los pasos y la cámara. Al aceptar el archivo se abre sola; el botón es para quien ya lo aceptó o la cerró.
struct PadTransferView: View {
    var done: () -> Void

    var body: some View {
        PadTemplate(tone: .paper, title: "Desde el Mac", titleSize: 76, primary: "Leer el código", secondary: "Ahora no",
                    onPrimary: { PadTransfer.shared.scan() }, onSecondary: done) {
            PadSteps(steps: ["En el Mac, abre Ajustes > Cuentas > iPad y pulsa «Llevar a mi iPad».",
                             "Acepta aquí el archivo que llega por AirDrop.",
                             "Enséñame el código que sale en el Mac."])
        }
    }
}
