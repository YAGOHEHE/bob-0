import ImageIO
import NimbusCore
import SwiftUI

#if os(macOS)
import AppKit
typealias WidgetPhoto = NSImage
#else
import UIKit
typealias WidgetPhoto = UIImage
#endif

extension Image {
    init(widgetPhoto photo: WidgetPhoto) {
        #if os(macOS)
        self.init(nsImage: photo)
        #else
        self.init(uiImage: photo)
        #endif
    }
}

extension WidgetPhoto {
    /// De 0 a 1, lo más claro que queda debajo de la letra: a la izquierda, en el cuadrado del centro, que es lo que se ve.
    var brightness: Double {
        #if os(macOS)
        let image = cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
        let image = cgImage
        #endif
        let side = 4
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let image, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        context.interpolationQuality = .high
        let k = Double(side) / Double(min(image.width, image.height)), w = Double(image.width) * k, h = Double(image.height) * k
        context.draw(image, in: CGRect(x: (Double(side) - w) / 2, y: (Double(side) - h) / 2, width: w, height: h))
        var most = 0.0
        for i in 0..<side * side where i % side < side - 1 {
            let r = Double(pixels[i * 4]), g = Double(pixels[i * 4 + 1]), b = Double(pixels[i * 4 + 2])
            most = max(most, (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255)
        }
        return most
    }
}

/// Lo que la app deja en la carpeta del grupo. Todo lo que no se entiende cuenta como si no estuviera.
enum WidgetDeckReader {
    static func folder() -> URL? {
        #if os(iOS)
        // La carpeta propia de la extensión, puesta al día con lo que haya en el llavero.
        guard let shelf = KeychainShelf.shared(),
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let folder = support.appendingPathComponent("Widgets", isDirectory: true)
        WidgetShelf(store: shelf).mirror(into: folder)
        return folder
        #else
        guard let group = Bundle.main.object(forInfoDictionaryKey: "NimbusGroup") as? String, !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        #endif
    }

    /// Con las pulsaciones que la app aún no ha apuntado ya contadas.
    static func load(from folder: URL?) -> WidgetDeck? {
        guard let folder, let data = data(folder.appendingPathComponent("widget.json"), limit: 2_000_000),
              let deck = try? JSONDecoder().decode(WidgetDeck.self, from: data) else { return nil }
        return deck.counting(WidgetInbox(group: folder).pending())
    }

    /// Solo `cielo-<letras, números y guiones>.png`: el nombre viene de un archivo y no puede salir de la carpeta.
    static func isPhotoName(_ name: String) -> Bool {
        guard name.hasPrefix("cielo-"), name.hasSuffix(".png"), name.count <= 80 else { return false }
        let middle = name.dropFirst(6).dropLast(4)
        return !middle.isEmpty && middle.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    /// En el iPad las fotos van dentro de la extensión: el nombre es el de la foto del cielo.
    static func isSkyName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 40 && name.allSatisfy { $0.isASCII && ($0.isLetter || $0 == "-") }
    }

    static func photo(_ name: String?, in folder: URL?) -> WidgetPhoto? {
        #if os(iOS)
        guard let name, isSkyName(name), let url = Bundle.main.url(forResource: name, withExtension: "webp") else { return nil }
        return reduced(url, pixels: 520)
        #else
        guard let folder, let name, isPhotoName(name), let data = data(folder.appendingPathComponent(name), limit: 8_000_000) else { return nil }
        return WidgetPhoto(data: data)
        #endif
    }

    #if os(iOS)
    /// Las fotos son de 1800 puntos y una extensión tiene muy poca memoria.
    private static func reduced(_ url: URL, pixels: Int) -> WidgetPhoto? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as [CFString: Any]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return WidgetPhoto(cgImage: image)
    }
    #endif

    private static func data(_ url: URL, limit: Int) -> Data? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit else { return nil }
        return try? Data(contentsOf: url)
    }
}
