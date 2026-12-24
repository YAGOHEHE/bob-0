import AppKit
import NimbusCore

// --render <carpeta> [prefijo]: dibuja la interfaz en PNG sin enseñar nada ni tocar cuentas.
// --sample: arranca con los datos de ejemplo.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let arguments = CommandLine.arguments
    if let i = arguments.firstIndex(of: "--render") {
        guard arguments.indices.contains(i + 1) else {
            FileHandle.standardError.write(Data("Uso: \(AppName.text) --render <carpeta> [prefijo]\n".utf8))
            exit(2)
        }
        app.setActivationPolicy(.prohibited)
        // Detrás de la carpeta, por dónde empiezan los nombres de los casos que se quieren.
        let prefix = arguments.indices.contains(i + 2) ? arguments[i + 2] : ""
        do { try Render.all(into: URL(fileURLWithPath: arguments[i + 1], isDirectory: true), only: prefix) }
        catch {
            FileHandle.standardError.write(Data("No he podido escribir las imágenes.\n".utf8))
            exit(1)
        }
        exit(0)
    }
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate(model: AppModel(environment: .live()), sample: arguments.contains("--sample"))
    app.delegate = delegate
    // NSApplication no retiene a su delegado.
    withExtendedLifetime(delegate) { app.run() }
}
