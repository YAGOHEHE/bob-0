import AppKit
import NimbusCore
import SwiftUI

/// La mascota en un escritorio de mentira, colocada con las mismas cuentas que en el de verdad: `mascota-<qué>-<claro|oscuro>`.
@MainActor enum MascotRenderCases {
    private static let screen = CGRect(x: 0, y: 0, width: 760, height: 460)
    private static let window = CGRect(x: 150, y: 0, width: 520, height: 250)

    private enum Spot { case desk, loose(CGPoint), peek(Double) }

    static func all() -> [(name: String, view: AnyView)] {
        let short = notice("Sal en 8 minutos", "")
        let detail = notice("Sal en 8 minutos", "Física, aula 12.")
        let long = notice("Introducción a las ecuaciones diferenciales empieza dentro de 8 minutos",
                          "Aula 12 del edificio de Ciencias, segunda planta, al fondo del pasillo de la derecha.")
        let scenes: [(String, MascotMood, Spot, Notice?)] = [
            ("despierta", .awake, .desk, nil),
            ("contenta", .happy, .desk, nil),
            ("dormida", .asleep, .desk, nil),
            ("preocupada", .worried, .desk, nil),
            ("suelta", .awake, .loose(CGPoint(x: 80, y: 280)), nil),
            ("asomada", .awake, .peek(0.75), nil),
            ("asomada-dormida", .asleep, .peek(0.75), nil),
            ("globo-corto", .awake, .desk, short),
            ("globo-detalle", .awake, .desk, detail),
            ("globo-largo", .awake, .desk, long),
            ("globo-asomada", .awake, .peek(0.75), detail),
        ]
        return scenes.flatMap { name, mood, spot, notice in
            [false, true].map { dark in ("mascota-\(name)-\(dark ? "oscuro" : "claro")", scene(mood, spot, notice, dark: dark)) }
        }
    }

    private static func notice(_ title: String, _ detail: String) -> Notice {
        Notice(id: title, kind: .leaveSoon, face: .look, title: title, detail: detail, expires: .distantFuture)
    }

    private static func scene(_ mood: MascotMood, _ spot: Spot, _ notice: Notice?, dark: Bool) -> AnyView {
        var head: CGRect, clip = screen, front: CGRect?
        switch spot {
        case .desk: head = MascotSpot.factory(screen)
        case .loose(let origin): head = MascotSpot.fit(origin, in: screen)
        case .peek(let ratio):
            front = window
            head = MascotSpot.peek(window, ratio: ratio, area: screen)!
            clip = CGRect(x: screen.minX, y: window.maxY, width: screen.width, height: screen.maxY - window.maxY)
        }
        if notice != nil { head.origin.y += MascotController.lift }
        let layout = MascotSpot.layout(head: head, clip: clip, bubble: notice.map(MascotBubble.size))!

        let persona = Persona()
        persona.move(to: .peek(layout.head), animated: false)
        persona.content(mood == .happy)
        persona.worry(mood == .worried)
        if mood == .asleep { persona.fallAsleep(over: 0) }

        let panel = layout.panel
        let mascot = ZStack(alignment: .topLeading) {
            MascotHead(persona: persona, model: MascotViewModel()).frame(width: panel.width, height: panel.height)
            if let notice, let bubble = layout.bubble {
                MascotBubble(notice: notice).offset(x: bubble.minX, y: panel.height - bubble.maxY)
            }
        }
        .frame(width: panel.width, height: panel.height, alignment: .topLeading)
        .clipped()

        let view = ZStack(alignment: .topLeading) {
            sky
            if let front { fakeWindow(dark: dark).frame(width: front.width, height: front.height).offset(x: front.minX, y: screen.height - front.maxY) }
            mascot.offset(x: panel.minX, y: screen.height - panel.maxY)
        }
        .frame(width: screen.width, height: screen.height, alignment: .topLeading)
        .clipped()
        .environment(\.isRendering, true)
        .renderAppearance(dark: dark)
        return AnyView(view)
    }

    private static var sky: some View {
        let url = Bundle(for: MascotContentView.self).url(forResource: "despejado-alba", withExtension: "webp")
        return Group {
            if let image = url.flatMap(NSImage.init(contentsOf:)) { Image(nsImage: image).resizable().scaledToFill() } else { Color.gray }
        }
        .frame(width: screen.width, height: screen.height)
        .clipped()
    }

    private static func fakeWindow(dark: Bool) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14)
            .fill(dark ? Color(white: 0.16) : .white)
            .overlay(alignment: .topLeading) {
                HStack(spacing: 8) { ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0).frame(width: 12, height: 12) } }.padding(14)
            }
    }
}
