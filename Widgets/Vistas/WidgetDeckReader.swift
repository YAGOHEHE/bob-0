import AppKit
import NimbusCore

/// Lo que la app deja en la carpeta del grupo. Todo lo que no se entiende cuenta como si no estuviera.
enum WidgetDeckReader {
    static func folder() -> URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "NimbusGroup") as? String, !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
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

    static func photo(_ name: String?, in folder: URL?) -> NSImage? {
        guard let folder, let name, isPhotoName(name), let data = data(folder.appendingPathComponent(name), limit: 8_000_000) else { return nil }
        return NSImage(data: data)
    }

    private static func data(_ url: URL, limit: Int) -> Data? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit else { return nil }
        return try? Data(contentsOf: url)
    }
}
