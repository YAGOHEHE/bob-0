import NimbusCore
import SwiftUI

/// El saludo: dormido, se despierta, dice una frase y enseña lo que ha cambiado. Tocar lleva a Hoy.
@MainActor enum GreetingScreen {
    static func scene(_ a: AssistantModel, greeting: Greeting) -> AssistantScene {
        guard a.isAwake else { return AssistantScene(key: "asleep", kind: .sleep) }
        let model = a.window
        var scene = AssistantScene(key: "greeting", kind: .sleep, phrase: AssistantText.tiedPhrase(AssistantText.greeting(greeting, name: model.app.settings.userName)),
                                   detail: AssistantText.tied(GreetingNews.important(today: model.today, assignments: model.app.snapshot?.assignments ?? [], events: model.app.snapshot?.events ?? [],
                                                                                             now: model.now, calendar: model.calendar)), isHappy: true)
        let slots = AssistantLayout.shoulderSlots
        scene.stones = a.news.enumerated().map { i, item in
            let isCount = item.top.contains(where: \.isNumber)
            return AssistantScene.Stone(id: item.id, top: isCount ? item.top : nil, bottom: isCount ? item.bottom : "\(item.top)\n\(item.bottom)", tone: item.tone,
                                 place: .shoulder(angle: slots[i].angle, scale: slots[i].scale, low: i == 1, inside: i == 2),
                                 label: "\(item.top) \(item.bottom)", textScale: isCount ? nil : 0.145) { model.go(.today) }
        }
        return scene
    }
}
