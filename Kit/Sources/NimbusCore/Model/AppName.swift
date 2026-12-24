import Foundation

/// Cómo se llama la app y, de fábrica, su personaje. El nombre se escribe solo aquí, en los Info.plist y en `project.yml`.
public enum AppName {
    public static let text = "Bob-0"
    /// Para VoiceOver.
    public static let spoken = "Bob cero"
}

public extension AppSettings {
    /// El nombre del personaje: el que haya elegido la persona. Lo que hace la app usa `AppName`.
    var characterName: String {
        let name = agentName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? AppName.text : name
    }
    var spokenCharacterName: String { characterName == AppName.text ? AppName.spoken : characterName }
}
