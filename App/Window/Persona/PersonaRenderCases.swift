import SwiftUI

/// Cada postura y cada gesto, en las dos apariencias, sobre un fondo liso para poder cotejarlos con el prototipo.
@MainActor enum PersonaRenderCases {
    private final class Clock { var now = 0.0 }

    static func all() -> [(name: String, view: AnyView)] {
        let medium = CGSize(width: 760, height: 600)
        let peek = Persona.Pose.peek(CGRect(x: 453, y: 107, width: 286, height: 269))
        let pill = Persona.Pose.pill(CGRect(x: 20, y: 512, width: 534, height: 68))
        let fill = Persona.Pose.fill(eyes: nil, thread: nil)
        /// `after`: cuánto se deja correr el reloj antes de la foto. Nil: en su estado final.
        let states: [(String, Persona.Pose, Double?, (Persona) -> Void)] = [
            ("peek", peek, nil, { _ in }),
            ("pill", pill, nil, { _ in }),
            ("fill", fill, nil, { _ in }),
            ("thread", fill, nil, { $0.thread(0.6) }),
            ("smile", peek, nil, { $0.smile(for: 100) }),
            ("content", peek, nil, { $0.content(true) }),
            ("asleep", peek, nil, { $0.sleep() }),
            ("think", fill, nil, { $0.think(true) }),
            ("look", peek, nil, { $0.look(at: CGPoint(x: 100, y: 520), for: 100) }),
            ("pillsmile", pill, nil, { $0.smile(for: 100) }),
            ("blink", peek, 0.12, { $0.blink() }),
            ("growing", peek, 0.14, { $0.move(to: fill) }),
        ]
        var cases: [(String, AnyView)] = []
        func add(_ name: String, _ stage: CGSize, _ light: Bool, _ pose: Persona.Pose, _ after: Double?, _ act: (Persona) -> Void) {
            let clock = Clock()
            let persona = Persona(clock: { clock.now })
            persona.stage = stage
            persona.move(to: pose, animated: false)
            act(persona)
            let theme = light ? Theme.light : Theme.color
            let ground = light ? Color(.sRGB, red: 243 / 255, green: 247 / 255, blue: 254 / 255) : Color(.sRGB, red: 2 / 255, green: 128 / 255, blue: 106 / 255)
            let view: AnyView
            if let after {
                clock.now += after
                view = AnyView(PersonaCanvas(frame: persona.frame(), palette: PersonaPalette(theme: theme, tint: nil, environment: EnvironmentValues())))
            } else {
                view = AnyView(PersonaView(persona: persona).environment(\.theme, theme).environment(\.isRendering, true))
            }
            cases.append(("persona-\(name)-\(light ? "claro" : "color")", AnyView(view.frame(width: stage.width, height: stage.height).background(ground).clipped())))
        }
        for light in [false, true] {
            for (name, pose, after, act) in states { add("\(name)-mediana", medium, light, pose, after, act) }
        }
        for (size, stage) in [("pequena", CGSize(width: 420, height: 600)), ("grande", CGSize(width: 1240, height: 780))] {
            add("fill-\(size)", stage, false, fill, nil, { _ in })
            add("thread-\(size)", stage, false, fill, nil, { $0.thread(0.6) })
        }
        return cases
    }
}
