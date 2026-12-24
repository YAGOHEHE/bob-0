import AppKit
import NimbusCore
import SwiftUI

/// Lo de fuera, para probarlo sin Atoll y sin ventanas.
@MainActor struct AtollEnvironment {
    var isRunning: () -> Bool
    var makeLink: () -> any AtollLinking
    var isOnNotch: (NotchGeometry) -> Bool
    var isFullScreen: (NotchGeometry) -> Bool
    /// Si ya se ha pedido permiso alguna vez: retirado allí, no se vuelve a pedir solo.
    var hasAsked: () -> Bool = { false }
    var markAsked: () -> Void = {}

    nonisolated static let atollID = "com.Ebullioscopic.Atoll"

    static var live: AtollEnvironment {
        AtollEnvironment(
            isRunning: { pid() != nil },
            makeLink: { AtollLink(bundleID: Bundle.main.bundleIdentifier ?? "local.nimbus.app") },
            isOnNotch: { geo in
                // Sin muesca física no hay dónde ponerse.
                guard NSScreen.screens.contains(where: { $0.frame == geo.screenFrame && $0.safeAreaInsets.top > 0 }), let pid = pid() else { return false }
                return isOnNotch(windows(), pid: pid, geometry: geo, primaryHeight: primaryHeight())
            },
            isFullScreen: { isFullScreen(windows(), geometry: $0, primaryHeight: primaryHeight()) },
            hasAsked: { UserDefaults.standard.bool(forKey: "atollAsked") },
            markAsked: { UserDefaults.standard.set(true, forKey: "atollAsked") })
    }

    private static func pid() -> pid_t? { NSRunningApplication.runningApplications(withBundleIdentifier: atollID).first?.processIdentifier }
    private static func primaryHeight() -> CGFloat { NSScreen.screens.first?.frame.height ?? 0 }
    private static func windows() -> [[String: Any]] { CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] }

    private static func bounds(_ window: [String: Any]) -> CGRect? {
        (window[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
    }

    /// Los límites vienen con el origen arriba a la izquierda de la pantalla principal.
    static func isOnNotch(_ windows: [[String: Any]], pid: pid_t, geometry: NotchGeometry, primaryHeight: CGFloat) -> Bool {
        let top = primaryHeight - geometry.screenFrame.maxY
        return windows.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? Int).map({ pid_t($0) }) == pid, let b = bounds(w) else { return false }
            // Según la versión la pega al borde o la sube unos puntos.
            return b.width > 300 && abs(b.midX - geometry.midX) < 40 && b.minY < top + 2 && b.minY > top - 24 && b.maxY > top + geometry.notch.height
        }
    }

    /// A pantalla completa Atoll puede esconderse sin decirlo. Con muesca, la tira negra de arriba sigue contando como barra
    /// de menús: lo que falta son los iconos, y una ventana llega hasta abajo del todo.
    static func isFullScreen(_ windows: [[String: Any]], geometry: NotchGeometry, primaryHeight: CGFloat) -> Bool {
        let screen = geometry.screenFrame, top = primaryHeight - screen.maxY
        var hasBar = false, hasIcons = false, isFilled = false
        for w in windows {
            guard let layer = w[kCGWindowLayer as String] as? Int, let b = bounds(w), b.midX > screen.minX, b.midX < screen.maxX else { continue }
            let isWide = b.width >= screen.width * 0.9
            switch layer {
            case Int(CGWindowLevelForKey(.mainMenuWindow)): if isWide, abs(b.minY - top) < 2 { hasBar = true }
            case Int(CGWindowLevelForKey(.statusWindow)): if abs(b.minY - top) < 12, b.height < 60 { hasIcons = true }
            case 0: if isWide, b.minY >= top - 2, b.minY < top + 60, abs(b.maxY - top - screen.height) < 2 { isFilled = true }
            default: break
            }
        }
        return !hasBar || isFilled && !hasIcons
    }
}

/// Enseña un aviso en Atoll y le pone los ojos al lado mientras se ve la frase.
@MainActor final class AtollPresenter {
    private let env: NotchEnvironment
    private let atoll: AtollEnvironment
    /// Por qué el último aviso no salió por Atoll. Nil si salió bien o no se ha intentado.
    private(set) var trouble: AtollError?
    private(set) var window: NSPanel?
    private(set) var state: AtollEarState?
    /// El aviso ya se está viendo en Atoll.
    var onPresented: () -> Void = {}

    private var isShowing = false
    private var outcome: NoticeOutcome?
    /// Han pedido que no quede nada, tampoco la cuenta atrás.
    private var discards = false
    private var onAction: (Notice.Action) -> Void = { _ in }
    private var notice: Notice?
    /// Lo que puede haber puesto en Atoll. `link` es nil cuando ya no hay conexión abierta.
    private var posted: (activity: AtollActivity, link: (any AtollLinking)?)?
    private var phraseEnds = Date.distantPast
    private var expiry: Task<Void, Never>?
    /// Las retiradas van en fila: una atrasada no puede llevarse el aviso siguiente, que usa el mismo id.
    private var cleanup: Task<Void, Never>?
    private var removals = 0
    /// En Atoll puede quedar algo nuestro: solo lo desmiente una retirada que conteste.
    private var stale = true
    private var cutAt = Date.distantPast
    /// Atoll se ha cerrado con la frase puesta.
    private var vanished = false
    private var nextLook = 0.0

    init(environment: NotchEnvironment? = nil, atoll: AtollEnvironment? = nil) {
        env = environment ?? NotchEnvironment()
        self.atoll = atoll ?? .live
    }

    /// Nil: Atoll no puede enseñarlo ahora; que salga en la ventana propia. El motivo queda en `trouble`.
    func show(_ n: Notice, onAction: @escaping (Notice.Action) -> Void) async -> NoticeOutcome? {
        guard !isShowing, !env.isScreenLocked(), n.expires > env.now(), let geo = env.geometry() else { return .notShown }
        isShowing = true
        defer { isShowing = false; notice = nil }
        self.onAction = onAction
        notice = n
        outcome = nil
        discards = false
        trouble = nil
        vanished = false
        nextLook = 0

        // Otro aviso se lleva la cuenta atrás que quedara.
        retire()
        await cleanup?.value
        posted = nil
        if let outcome { return outcome }
        guard atoll.isRunning() else { trouble = .notRunning; return nil }
        guard !atoll.isFullScreen(geo) else { return nil }

        // Atoll programa esconder la frase cortada: si la siguiente llega pegada, se la puede llevar.
        let rest = cutAt.addingTimeInterval(0.2).timeIntervalSince(env.now())
        if rest > 0 {
            await env.sleep(min(rest, 0.2))
            if let outcome { return outcome }
        }

        let link = atoll.makeLink()
        let activity = AtollText.activity(n, icon: AtollEar.icon(n.face), notch: geo.notch.width)
        let duration = activity.phrase ?? 5
        // El de prueba lo pide la persona: ese sí puede volver a pedir permiso.
        let mayAsk = !atoll.hasAsked() || n.id == AppModel.tryNoticeID
        var sent = env.now()
        /// Mientras se esperaba han podido recogerlo, bloquear la pantalla o pasarse la hora.
        func isDropped() -> Bool {
            if outcome == nil, env.isScreenLocked() || n.expires <= env.now() { outcome = .notShown }
            return outcome != nil
        }
        func present() async throws {
            sent = env.now()
            phraseEnds = sent.addingTimeInterval(duration)
            posted = (activity, link)
            stale = true
            try await link.present(activity)
        }
        do {
            try await link.open(asking: false)
            if isDropped() { link.close(); return outcome }
            do { try await present() }
            catch AtollError.notAllowed where mayAsk {
                atoll.markAsked()
                try await link.open(asking: true)
                if isDropped() { link.close(); posted = nil; return outcome }
                try await present()
            }
            atoll.markAsked()
        } catch {
            link.close()
            // Puede haber llegado a ponerse aunque no haya contestado.
            retire()
            if let outcome { return outcome }
            trouble = error as? AtollError ?? .lost
            return nil
        }

        var elapsed = max(0, env.now().timeIntervalSince(sent))
        if outcome == nil {
            onPresented()
            env.announce(NotchPresenter.spoken(Self.shown(n, activity)))
            await accompany(n, activity, geo, sent: sent, duration: duration, elapsed: &elapsed)
            await wait(until: duration, sent: sent, elapsed: &elapsed)
        }
        // Casi no se ha visto: que salga en la ventana propia.
        if vanished, elapsed < duration / 2 {
            link.close()
            posted = nil
            trouble = .notRunning
            return nil
        }
        let result = outcome ?? .expired
        outcome = result

        // La frase no se va al quitar la actividad: se corta repitiéndola con casi nada de tiempo.
        if posted != nil, !vanished, elapsed < duration - 0.05, env.now() < phraseEnds {
            try? await link.present(Self.cut(activity))
            cutAt = env.now()
        }
        // `leave()` puede habérselo llevado.
        guard posted != nil else { link.close(); return result }

        let opensWindow = result == .activated && (n.action ?? .openWindow) == .openWindow
        if case .countdown = activity.side, result == .expired || result == .activated, !opensWindow, !discards, n.expires > env.now() {
            link.close()
            posted = (activity, nil)
            expire(at: n.expires)
        } else {
            if await link.remove(activity.id) { stale = false }
            link.close()
            posted = nil
        }
        return result
    }

    /// Recoge lo que haya: el aviso, uno que se esté conectando y la cuenta atrás que se quedó.
    func dismiss() {
        guard isShowing else { return retire() }
        discards = true
        if outcome == nil { outcome = .dismissed }
    }

    /// Quita lo que dejara una vez anterior o una retirada que no llegó. Al arrancar y cada minuto.
    func sweep() async {
        // Una cuenta atrás que aún vale no es un resto.
        guard !isShowing, stale, expiry == nil, atoll.isRunning() else { return }
        enqueueRemoval()
        await cleanup?.value
    }

    /// Atoll acaba de abrirse: trae de su disco lo que no se le llegó a quitar, y su puerto tarda en escuchar.
    func launched() async {
        trouble = nil
        for _ in 0..<5 {
            await env.sleep(2)
            guard stale else { return }
            await sweep()
        }
    }

    /// Al salir de la app: quita lo que haya, esperando 0,5 s como mucho. Bloquea; sin nada puesto vuelve al momento.
    func leave() {
        expiry?.cancel()
        if isShowing { dismiss() }
        hideEar()
        guard let p = posted else { return }
        posted = nil
        guard atoll.isRunning() else { return }
        let link = p.link ?? atoll.makeLink()
        let opens = p.link == nil
        let cut = env.now() < phraseEnds && !opens ? Self.cut(p.activity) : nil
        let id = p.activity.id
        let done = DispatchSemaphore(value: 0)
        // Suelta del hilo principal, que se queda esperando aquí.
        Task.detached(priority: .userInitiated) {
            if opens { try? await link.open(asking: false) }
            if let cut { try? await link.present(cut) }
            await link.remove(id)
            link.close()
            done.signal()
        }
        _ = done.wait(timeout: .now() + 0.5)
    }

    private static func cut(_ a: AtollActivity) -> AtollActivity {
        var a = a
        a.phrase = 0.05
        return a
    }

    /// El aviso tal como se lee en Atoll, para VoiceOver.
    private static func shown(_ n: Notice, _ a: AtollActivity) -> Notice {
        // Solo el correo dice otra cosa; lo demás puede ir acortado en Atoll, pero se lee entero.
        guard n.kind == .mail else { return n }
        var n = n
        n.title = a.title
        n.detail = a.detail ?? ""
        return n
    }

    private func retire() {
        expiry?.cancel()
        expiry = nil
        guard posted != nil else { return }
        guard atoll.isRunning() else { posted = nil; return }
        posted?.link = nil
        enqueueRemoval()
    }

    private func enqueueRemoval() {
        let previous = cleanup, link = atoll.makeLink()
        removals += 1
        let mine = removals
        cleanup = Task { [weak self] in
            await previous?.value
            var gone = false
            if (try? await link.open(asking: false)) != nil { gone = await link.remove(AtollActivity.noticeID) }
            link.close()
            guard let self, self.removals == mine else { return }
            if gone { self.stale = false }
            // Hasta aquí seguía contando como puesto, por si se sale a medias.
            if !self.isShowing { self.posted = nil }
        }
    }

    /// Con el reloj de pared y a pasos cortos: si el Mac duerme, se quita al despertar.
    private func expire(at date: Date) {
        let sleep = env.sleep, now = env.now
        expiry = Task { [weak self] in
            while now() < date {
                await sleep(min(5, max(0.05, date.timeIntervalSince(now()))))
                await Task.yield()
                if Task.isCancelled || self == nil { return }
            }
            self?.retire()
        }
    }

    /// La oreja: sale, mira, parpadea y ya se ha ido 0,35 s antes de que Atoll quite la frase.
    private func accompany(_ n: Notice, _ a: AtollActivity, _ geo: NotchGeometry, sent: Date, duration: Double, elapsed: inout Double) async {
        let travel = 0.3, leaving = duration - 0.35 - travel
        // Con Atoll desplegado (se abre con el puntero en la muesca) la oreja y la zona le taparían su panel.
        let unfolded = CGRect(x: geo.midX - 320, y: geo.screenFrame.maxY - 212, width: 640, height: 213)
        guard atoll.isOnNotch(geo), !unfolded.contains(env.pointer()), elapsed < leaving - travel else { return }
        let reduce = env.reduceMotion()
        let layout = AtollLayout(geometry: geo, side: a.side, now: env.now())
        let s = AtollEarState()
        s.onActivate = { [weak self] in self?.activate() }
        let panel = AtollEar.panel(layout, state: s, label: NotchPresenter.spoken(Self.shown(n, a))) { [weak self] in self?.dismiss() }
        state = s
        window = panel
        env.orderFront(panel)

        let face = n.kind == .greeting ? EyePose.look : EyePose.face(n.face)
        let gaze = NotchPresenter.gaze(n.kind)
        let happy = n.kind == .greeting && n.face == .happy
        let start = elapsed
        func until(_ t: Double) -> Double { min(start + t, leaving) }
        func eyes(_ pose: EyePose) {
            guard outcome == nil else { return }
            NoticeMotion.animate(NoticeMotion.eyes, reduce: reduce) { s.eyes = pose }
        }
        func blink() async {
            guard !reduce, outcome == nil, elapsed + 0.15 < leaving else { return }
            await NoticeMotion.blink(sleep: env.sleep) { s.eyesClosed = $0 }
        }

        await wait(until: until(0.03), sent: sent, elapsed: &elapsed)
        if outcome == nil { withAnimation(.easeOut(duration: reduce ? 0.15 : travel)) { s.out = 1 } }
        await wait(until: until(0.2), sent: sent, elapsed: &elapsed)
        eyes(face)
        await wait(until: until(0.75), sent: sent, elapsed: &elapsed)
        await blink()
        eyes(happy ? .happy : face.gazing(gaze.x, gaze.y))
        await wait(until: until(2.4), sent: sent, elapsed: &elapsed)
        eyes(face)
        await wait(until: until(2.8), sent: sent, elapsed: &elapsed)
        await blink()
        await wait(until: leaving, sent: sent, elapsed: &elapsed)

        // La oreja se va antes que la frase, también al pulsar o al descartar.
        guard window === panel else { return }
        // Sin Atoll debajo no hay nada que recoger despacio.
        if vanished { return hideEar() }
        if outcome == .activated, !discards, elapsed + 0.25 <= leaving {
            NoticeMotion.animate(NoticeMotion.eyes, reduce: reduce) { s.eyes = .happy }
            await env.sleep(0.25)
        }
        NoticeMotion.animate(NoticeMotion.eyes, reduce: reduce) { s.eyes = .dots }
        withAnimation(.easeIn(duration: reduce ? 0.15 : travel)) { s.out = 0 }
        await env.sleep(travel)
        elapsed = max(elapsed + travel, env.now().timeIntervalSince(sent))
        hideEar()
    }

    private func hideEar() {
        guard let panel = window else { return }
        env.orderOut(panel)
        panel.contentView = nil
        window = nil
        state = nil
    }

    private func activate() {
        guard isShowing, outcome == nil, let n = notice else { return }
        outcome = .activated
        onAction(n.action ?? .openWindow)
    }

    /// Espera a que hayan pasado `t` segundos desde que se mandó, y se corta en cuanto hay resultado.
    private func wait(until t: Double, sent: Date, elapsed: inout Double) async {
        while elapsed < t - 0.001, outcome == nil {
            let step = min(0.05, t - elapsed)
            await env.sleep(step)
            // Por el reloj, que los sueños se alargan; y contando, por si el reloj no avanza.
            elapsed = max(elapsed + step, env.now().timeIntervalSince(sent))
            if outcome != nil { return }
            if Task.isCancelled { outcome = .dismissed; discards = true }
            else if env.isScreenLocked() { outcome = .notShown }
            else if let n = notice, env.now() >= n.expires { outcome = .expired }
            else if elapsed >= nextLook {
                nextLook = elapsed + 0.25
                if !atoll.isRunning() { vanished = true; outcome = .expired }
            }
        }
    }
}
