import AppKit
import NimbusCore
import SwiftUI

/// Dibuja cada estado desde una ventana que nunca se muestra.
@MainActor enum Render {
    static func all(into folder: URL, only prefix: String = "") throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var cases = GuideRenderCases.all() + SettingsRenderCases.all() + AISettingsRenderCases.all()
        cases += NotchRenderCases.all() + WidgetRenderCases.all() + StatusRenderCases.all() + WeatherRenderCases.all()
        cases += WindowRenderCases.all() + PersonaRenderCases.all() + SkyRenderCases.all() + WeekRenderCases.all()
        cases += CoursesRenderCases.all() + PlanRenderCases.all() + StartRenderCases.all() + AssistantRenderCases.all()
        cases += WeatherScreenRenderCases.all() + ToastRenderCases.all() + TransferRenderCases.all()
        cases += MascotRenderCases.all() + TallRenderCases.all()
        cases = cases.filter { $0.name.hasPrefix(prefix) }
        for item in cases { try draw(item.view, name: item.name, into: folder) }
        print("\(cases.count) imágenes en \(folder.path)")
    }

    private static func draw(_ view: AnyView, name: String, into folder: URL) throws {
        let dark = name.hasSuffix("-oscuro")
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        NSApp.appearance = appearance
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 100, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = host
        // Varias pasadas: hay vistas que miden su contenido antes de fijar el alto.
        for _ in 0..<4 {
            host.layoutSubtreeIfNeeded()
            window.setContentSize(host.fittingSize)
            RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        }
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
        // El fondo de ventana, que en la app lo pone el sistema.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            NSRect(origin: .zero, size: rep.size).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        host.cacheDisplay(in: host.bounds, to: rep)
        // En sRGB: la pantalla dibuja en su propio espacio y los colores saldrían apagados al comparar.
        let flat = rep.converting(to: .sRGB, renderingIntent: .default) ?? rep
        guard let png = flat.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: folder.appendingPathComponent("\(name).png"))
        window.contentView = nil
    }
}

/// El icono de la barra en cada postura, ampliado.
@MainActor enum StatusRenderCases {
    static func all() -> [(name: String, view: AnyView)] {
        let poses: [DotsPose] = [.calm, .working, .needsYou, .asleep, .offline]
        let view = HStack(spacing: 24) {
            ForEach(poses, id: \.self) { pose in
                VStack(spacing: 6) {
                    Image(nsImage: StatusIcon.image(pose)).renderingMode(.template).resizable().frame(width: 72, height: 72)
                    Text(pose.rawValue).font(.caption)
                }
            }
        }
        .padding(20)
        .foregroundStyle(.black)
        .background(.white)
        return [("barra-posturas", AnyView(view))]
    }
}
