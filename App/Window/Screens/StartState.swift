import Foundation

/// Lo que se puede hacer desde el arranque.
enum StartAction: Equatable {
    case connect, cancel, openGuide, chooseFile, retry, openPermissions

    var title: String {
        switch self {
        case .connect: "Conectar Google"
        case .cancel: "Cancelar"
        case .openGuide: "Cómo conseguirlo"
        case .chooseFile: "Elegir archivo"
        case .retry: "Reintentar"
        case .openPermissions: "Abrir permisos de Google"
        }
    }
}

/// Lo que el personaje dice al empezar, y la única cosa que pide cada vez.
struct StartState: Equatable {
    enum Kind: Equatable { case checking, keychain, noFile, ready, connecting, reading, error, revoke }
    var kind: Kind
    var title: String
    var detail: String
    var primary: StartAction?
    var secondary: StartAction?

    #if os(macOS)
    private static let device = "Mac"
    #else
    private static let device = "iPad"
    #endif

    /// El personaje piensa mientras se espera algo.
    var isWaiting: Bool { kind == .checking || kind == .connecting || kind == .reading }

    /// - Parameters:
    ///   - isUnknown: el llavero aún no ha dicho si hay cuenta.
    ///   - fileError: por qué no ha valido el último archivo elegido.
    @MainActor static func make(connection: AppModel.Connection, isUnknown: Bool, error: String?,
                     hasClientFile: Bool, agentName: String, fileError: String? = nil) -> StartState {
        let trimmed = agentName.trimmingCharacters(in: .whitespacesAndNewlines)
        let hello = "Hola, soy \(trimmed.isEmpty ? "Bob-0" : trimmed)."

        if connection == .connecting {
            return StartState(kind: .connecting, title: "Da el permiso en el navegador.",
                              detail: "Marca todas las casillas para que pueda leer Calendar, Classroom y Gmail.", primary: .cancel)
        }
        if connection == .connected {
            return StartState(kind: .reading, title: "Leyendo.", detail: "La primera vez tarda un poco. En cuanto termine te enseño tu día.")
        }
        if isUnknown {
            if error == AppModel.keychainProblem {
                return StartState(kind: .keychain, title: "No sé si hay una cuenta.", detail: "\(AppModel.keychainProblem) Lo vuelvo a intentar en un minuto.", primary: .retry)
            }
            return StartState(kind: .checking, title: "Un momento.", detail: "Estoy mirando si hay una cuenta conectada.")
        }
        let next: StartAction = hasClientFile ? .connect : .chooseFile
        if let fileError {
            return StartState(kind: .error, title: "Ese archivo no vale.", detail: fileError, primary: .chooseFile, secondary: .openGuide)
        }
        if let error {
            if error.contains("myaccount.google.com/permissions") {
                return StartState(kind: .revoke, title: "Falta quitar un permiso.", detail: error, primary: .openPermissions, secondary: next)
            }
            return StartState(kind: .error, title: "No me he podido conectar.", detail: error, primary: next, secondary: hasClientFile ? nil : .openGuide)
        }
        if !hasClientFile {
            return StartState(kind: .noFile, title: hello,
                              detail: "Te digo qué te necesita hoy. Antes hace falta un archivo de tu proyecto de Google, que se crea una vez.",
                              primary: .openGuide, secondary: .chooseFile)
        }
        // Enviar pide su permiso aparte, la primera vez que se pulsa «Enviar».
        return StartState(kind: .ready, title: hello,
                          detail: "Te digo qué te necesita hoy. Para eso leo tu calendario, Classroom y Gmail, y lo guardo solo en este \(device).",
                          primary: .connect)
    }
}

/// Dónde van los ojos y con qué letra, según la ventana.
struct StartLayout: Equatable {
    var padding: CGFloat
    /// Aire por debajo de lo último y entre los botones y eso.
    var bottom: CGFloat, quietGap: CGFloat
    var title: CGFloat
    var detail: CGFloat
    var button: CGFloat
    /// Lo más arriba que pueden ir los ojos, y dónde se quedan si hay sitio.
    var highest: CGFloat, eyesTop: CGFloat
    var eyes: CGFloat
    /// Arriba del todo, en Pequeña, el canto del cuerpo baja deprisa y el segundo ojo se saldría.
    var eyesWhenHigh = CGFloat.infinity
    /// Aire entre los ojos y el texto.
    var eyesGap: CGFloat

    init(width w: CGFloat, height h: CGFloat, gap: CGFloat) {
        switch StageSize(w) {
        case .small:
            padding = 26; bottom = 16; quietGap = 12; title = min(57, 0.136 * w, 0.097 * h); detail = 17; button = 50; highest = 80; eyesTop = 108
            eyes = min(130, 0.31 * w, 0.23 * h); eyesWhenHigh = 104; eyesGap = 42
        case .medium:
            padding = gap + 28; bottom = 22; quietGap = 14; title = min(70, 0.0975 * w, 0.115 * h); detail = 20; button = 58; highest = 80; eyesTop = 98
            eyes = min(196, 0.3 * h); eyesGap = 50
        case .large:
            padding = gap + 42; bottom = 34; quietGap = 18; title = min(108, 0.084 * w, 0.14 * h); detail = 26; button = 66; highest = 88; eyesTop = 116
            eyes = min(280, 0.34 * h); eyesGap = 64
        }
    }

    /// Los ojos, sabiendo dónde empieza el texto: nunca lo pisan. Antes de encoger, suben.
    func eyes(textTop: CGFloat) -> (top: CGFloat, size: CGFloat) {
        let floor = textTop - eyesGap
        func top(_ size: CGFloat) -> CGFloat { min(eyesTop, max(floor - size, highest)) }
        var size = max(min(eyes, floor - highest), 56)
        if top(size) < eyesTop - 8 { size = min(size, eyesWhenHigh) }
        return (top(size), size)
    }

    /// El aire de los botones para que quepan en una fila. Nil: ni así, van uno encima de otro.
    static func buttonPadding(texts: [CGFloat], normal: CGFloat, width: CGFloat) -> CGFloat? {
        guard texts.count > 1 else { return normal }
        let room = (width - texts.reduce(0, +) - CGFloat(texts.count - 1) * 10) / CGFloat(2 * texts.count)
        return room >= 14 ? min(normal, room.rounded(.down)) : nil
    }
}
