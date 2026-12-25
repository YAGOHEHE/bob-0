#if os(macOS)
import AppKit
#endif
import CryptoKit
import NimbusCore
import NimbusWeather
import SwiftUI

/// El cielo de cada hora, revelado a archivo en la carpeta que comparten la app y los widgets.
struct WidgetSky: Sendable {
    static let limit = 48
    static let size = CGSize(width: 170, height: 170)
    let folder: URL

    /// `taking`: falso cuando ya no caben más fotos; queda el degradado.
    func look(_ today: WeatherToday, taking: Bool = true) -> WeatherDeck.Look {
        let scene = Self.scene(today)
        let colors = SkyFallback.colors(scene).map { [$0.x, $0.y, $0.z] }
        #if os(macOS)
        let image = taking ? develop(scene) : nil
        #else
        let image = Self.photo(scene)
        #endif
        return WeatherDeck.Look(image: image, darkInk: scene.usesDarkInk, top: colors[0], bottom: colors[colors.count - 1])
    }

    /// En el iPad las fotos van dentro de la extensión, sin revelar: basta con decir cuál pesa más a esa hora.
    static func photo(_ scene: SkyScene) -> String? { SkyMath.state(scene, size: size).layers.max { $0.weight < $1.weight }?.file }

    /// Todo redondeado (el sol, al cuarto de hora), para que dos horas que se ven igual compartan foto.
    static func scene(_ today: WeatherToday) -> SkyScene {
        let minute = Double(today.now / 15 * 15), rise = Double(today.sunrise), set = Double(today.sunset)
        let width = Double(size.width), height = Double(size.height)
        // El arco va por la derecha: arriba a la izquierda están los grados, en blanco.
        let horizon = height * 0.62, x0 = width * 0.66, x1 = width * 0.9
        let isDay = today.isDay(at: minute)
        let u = min(1, max(-1, (minute - (rise + set) / 2) / max((set - rise) / 2, 1)))
        var sun = CGPoint(x: x0 + (x1 - x0) * (u + 1) / 2, y: horizon - (horizon - height * 0.15) * (1 - u * u))
        if !isDay {
            // Bajo el horizonte, como en la pantalla del tiempo.
            if !today.hasSunTimes { sun.y = height * 2 }
            else if minute > set { sun = CGPoint(x: x1 + (minute - set) * 0.3, y: horizon + (minute - set) * 1.2) }
            else { sun = CGPoint(x: x0 - (rise - minute) * 0.3, y: horizon + (rise - minute) * 1.2) }
        }
        let phase = (Astronomy.moonPhase(today.date(at: minute)) * 30).rounded() / 30
        return SkyScene(sky: today.sky(at: today.now) ?? today.nowSky ?? .cloudy, minute: minute, sunAltitude: today.altitude(at: minute).rounded(),
                        sun: CGPoint(x: sun.x.rounded(), y: sun.y.rounded()),
                        moon: isDay ? nil : CGPoint(x: (width * 0.8).rounded(), y: (height * 0.22).rounded()), moonPhase: phase)
    }

    static func name(_ scene: SkyScene) -> String {
        let moon = scene.moon.map { "\($0.x),\($0.y),\(scene.moonPhase)" } ?? ""
        let text = "\(scene.sky.rawValue)|\(scene.minute)|\(scene.sunAltitude)|\(scene.sun.x),\(scene.sun.y)|\(moon)"
        return "cielo-" + SHA256.hash(data: Data(text.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() + ".png"
    }

    #if os(macOS)
    /// La misma escena no se revela dos veces. El archivo aparece entero, ya con 0600.
    private func develop(_ scene: SkyScene) -> String? {
        let name = Self.name(scene), file = folder.appendingPathComponent(name, isDirectory: false), fm = FileManager.default
        if fm.fileExists(atPath: file.path) { return name }
        let image = SkyRenderer.image(scene: scene, size: Self.size, scale: 2, seconds: SkyRenderer.stillSeconds)
        guard let data = Self.png(image) else { return nil }
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let temp = folder.appendingPathComponent(".\(UUID().uuidString).tmp", isDirectory: false)
        guard fm.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]), rename(temp.path, file.path) == 0 else {
            try? fm.removeItem(at: temp)
            return nil
        }
        return name
    }

    private static func png(_ image: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
    #endif

    /// Fuera las que ya no salen en lo guardado.
    func prune(keeping deck: WidgetDeck) {
        let kept = Set(deck.weather.beats.compactMap { if case .sky(let sky) = $0.value { sky.image } else { nil } })
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix("cielo-") && name.hasSuffix(".png") && !kept.contains(name) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name, isDirectory: false))
        }
    }
}
