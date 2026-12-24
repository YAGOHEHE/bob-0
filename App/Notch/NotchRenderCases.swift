import NimbusCore
import SwiftUI

/// Vistas quietas de cada aviso, con la misma forma que las demás piezas: se suman en `--render`.
@MainActor enum NotchRenderCases {
    /// Los avisos salen de `NoticeDecider`, para dibujar los textos de verdad.
    private static func real() -> [(String, Notice)] {
        typealias F = RenderFixtures
        let decider = NoticeDecider(), planner = DayPlanner()
        var settings = AppSettings()
        settings.userName = "Alex"
        settings.courses = SampleData.courses(now: F.now, calendar: F.calendar)
        func snapshot(_ now: Date, events: Bool = true, assignments: Bool = true, mails: Bool = true) -> Snapshot {
            var s = SampleData.snapshot(now: now, calendar: F.calendar)
            s.isSample = false
            if !events { s.events = [] }
            if !assignments { s.assignments = [] }
            if !mails { s.mails = [] }
            return s
        }
        func plan(_ s: Snapshot, _ now: Date) -> DayPlan { planner.plan(s, settings: settings, now: now, calendar: F.calendar) }
        func next(_ name: String, _ s: Snapshot, _ now: Date) -> [(String, Notice)] {
            decider.next(plan: plan(s, now), snapshot: s, settings: settings, shown: [], lastShown: nil, now: now, calendar: F.calendar).map { [(name, $0)] } ?? []
        }
        func hello(_ name: String, _ s: Snapshot, _ now: Date) -> (String, Notice) {
            (name, decider.greeting(.newDay(hour: 9), plan: plan(s, now), settings: settings, now: now, calendar: F.calendar))
        }
        var down = snapshot(F.at(9))
        for source in [Source.calendar, .classroom, .gmail] { down.statuses[source] = SourceStatus(state: .offline) }
        var expired = snapshot(F.at(9), events: false, assignments: false, mails: false)
        for source in [Source.calendar, .classroom, .gmail] { expired.statuses[source] = SourceStatus(state: .needsReconnect) }
        var out = [hello("saludo", snapshot(F.at(9)), F.at(9))]
        out += next("salir", snapshot(F.at(15, 20)), F.at(15, 20))
        out += next("entrega", snapshot(F.at(9), events: false, mails: false), F.at(9))
        out += next("correo", snapshot(F.at(13), events: false, assignments: false), F.at(13))
        out += next("curso", snapshot(F.at(10), events: false, assignments: false, mails: false), F.at(10))
        out += next("problema", expired, F.at(9))
        out.append(hello("saludo-sin-red", down, F.at(9)))
        return out
    }

    static func all() -> [(name: String, view: AnyView)] {
        let later = Date.distantFuture
        let notices = real()
        let withNotch = CGSize(width: 185, height: 32)
        var cases = notices.map { name, n in
            make("muesca-\(name)", n, notch: withNotch) { s in
                let g = NotchPresenter.gaze(n.kind)
                s.eyes = EyePose.face(n.face).gazing(g.x, g.y)
            }
        }
        cases.append(make("muesca-saludo-dormido", notices[0].1, notch: withNotch) { $0.eyes = .asleep; $0.showsText = false })
        cases.append(make("muesca-puntero-encima", notices[3].1, notch: withNotch) { $0.eyes = .look; $0.isHovering = true })
        cases.append(make("muesca-pantalla-sin-muesca", notices[1].1, notch: CGSize(width: 184, height: 32)) { $0.eyes = .hurry })
        cases.append(make("muesca-alta-texto-largo", Notice(id: "r7", kind: .mail, face: .look, title: "Un asunto muy largo que no cabe en una sola línea del aviso de ninguna manera", detail: "Y un detalle igual de largo para ver cómo se corta sin empujar el botón.", side: "Correo", actionTitle: "Ver", action: .openWindow, expires: later), notch: CGSize(width: 200, height: 38)) { $0.eyes = .look })
        return cases + atoll(notices)
    }

    /// La oreja sobre una imitación del aviso de Atoll, con una portada debajo que tiene que quedar tapada.
    private static func atoll(_ notices: [(String, Notice)]) -> [(name: String, view: AnyView)] {
        let greeting = notices[0].1
        var sad = greeting
        sad.face = .down
        var out = [("atoll-mira", greeting, EyePose.look, 1.0), ("atoll-contento", greeting, .happy, 1)]
        out += [("atoll-prisa", notices[1].1, EyePose.hurry.gazing(5, -4), 1), ("atoll-abajo", sad, .down, 1)]
        out += [("atoll-a-medio-salir", notices[1].1, .hurry, 0.5)]
        var cases = out.map { name, n, pose, amount in (name: name, view: atollCase(n, pose: pose, out: amount)) }
        // La misma sin oreja: se ve lo que tapa.
        cases.append((name: "atoll-sin-oreja", view: atollCase(notices[1].1, pose: .dots, out: 0)))
        return cases
    }

    private static func atollCase(_ n: Notice, pose: EyePose, out: Double) -> AnyView {
        let geo = NotchGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), topInset: 32, leftArea: 663.5, rightArea: 663.5)
        let a = AtollText.activity(n, icon: AtollEar.icon(n.face), notch: geo.notch.width)
        let layout = AtollLayout(geometry: geo, side: a.side, now: n.expires.addingTimeInterval(-479))
        let w = layout.width, canvas = CGSize(width: 420, height: 100)
        let s = AtollEarState()
        s.out = out
        s.eyes = pose
        let side = switch a.side {
        case .text(let text): text
        case .countdown: "07:59"
        }
        let black = ZStack(alignment: .topLeading) {
            NotchShape(width: w, height: AtollLayout.height, radius: 14).fill(.black)
                .frame(width: w + 12, height: AtollLayout.height).offset(x: -6)
            LinearGradient(colors: [.orange, .pink, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)
                .frame(width: 20, height: 20).clipShape(RoundedRectangle(cornerRadius: 4)).offset(x: 8, y: 6)
            if let image = NSImage(data: a.icon) {
                Image(nsImage: image).resizable().frame(width: 14, height: 11).background(.black).offset(x: 19, y: 18)
            }
            Text(side).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
                .frame(width: w - 16, height: geo.notch.height, alignment: .trailing).padding(.leading, 8)
            Text([a.title, a.detail].compactMap { $0 }.joined(separator: " • ")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
                .lineLimit(1).fixedSize().frame(width: w - 30, alignment: .leading).clipped().offset(x: 15, y: geo.notch.height + 8)
        }
        .frame(width: w, height: AtollLayout.height, alignment: .topLeading)
        let view = ZStack(alignment: .top) {
            Color(red: 0.47, green: 0.55, blue: 0.67)
            black
            AtollEarView(state: s, layout: layout)
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .top)
        return AnyView(view)
    }

    private static func make(_ name: String, _ n: Notice, notch: CGSize, _ setUp: (NoticeViewState) -> Void) -> (name: String, view: AnyView) {
        let s = NoticeViewState(notice: n)
        s.isOut = true
        s.showsText = true
        setUp(s)
        let size = CGSize(width: NotchGeometry.width + 24, height: notch.height + NotchGeometry.bodyHeight + 30)
        let view = NoticeView(state: s, notch: notch)
            .frame(width: size.width, height: size.height)
            .background(Color(white: 0.55))
        return (name, AnyView(view))
    }
}
