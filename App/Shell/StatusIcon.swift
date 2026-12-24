import AppKit
import NimbusCore

/// Los dos puntos de la barra de menús: monocromos, para que el sistema los tiña.
enum StatusIcon {
    /// Con la barra de menús llena, macOS esconde los iconos que no caben a la derecha de la muesca y no avisa.
    static func isHidden(_ icon: CGRect, rightOfNotch: CGRect?) -> Bool {
        guard let rightOfNotch, icon.width > 0 else { return false }
        return icon.minX < rightOfNotch.minX
    }

    /// La postura que toca según lo que está pasando, no solo según el plan.
    static func pose(plan: DayPlan?, connection: AppModel.Connection, isRefreshing: Bool, isSample: Bool, mutedUntil: Date?, now: Date) -> DotsPose {
        if connection == .connecting || (plan == nil && isRefreshing) { return .working }
        // Sin conectar no es un fallo.
        if connection == .notConnected && !isSample { return .calm }
        let pose = plan?.pose ?? .offline
        if pose == .calm, let mutedUntil, mutedUntil > now { return .asleep }
        return pose
    }

    /// Texto junto al icono solo si algo que ocupa empieza en los próximos 10 min.
    static func countdown(_ snapshot: Snapshot?, now: Date) -> String? {
        guard let snapshot, !snapshot.isSample else { return nil }
        let soon = snapshot.events.filter { !$0.isAllDay && $0.isBusy && $0.response != .declined && $0.source != .coursera }
            .map { $0.start.timeIntervalSince(now) }.filter { $0 > 0 && $0 <= 600 }.min()
        return soon.map { "\(Int(($0 / 60).rounded(.up))) min" }
    }

    /// Lo mismo, dicho entero para VoiceOver.
    static func spokenCountdown(_ snapshot: Snapshot?, now: Date) -> String? {
        countdown(snapshot, now: now).map { $0 == "1 min" ? "falta 1 minuto" : "faltan \($0.dropLast(4)) minutos" }
    }

    static func image(_ pose: DotsPose) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let dot: CGFloat = 6
            // Te necesita: uno al lado del otro. Lo demás, uno sobre otro.
            var rects = pose == .needsYou
                ? [NSRect(x: 1.5, y: 6, width: dot, height: dot), NSRect(x: 10.5, y: 6, width: dot, height: dot)]
                : [NSRect(x: 6, y: 10.5, width: dot, height: dot), NSRect(x: 6, y: 1.5, width: dot, height: dot)]
            switch pose {
            case .asleep:
                rects = [1.0, 10.0].map { NSRect(x: $0, y: 7.75, width: 7, height: 2.5) }
                for r in rects { NSBezierPath(roundedRect: r, xRadius: 1.25, yRadius: 1.25).fill() }
            case .offline:
                NSBezierPath(ovalIn: rects[0]).fill()
                let ring = NSBezierPath(ovalIn: rects[1].insetBy(dx: 0.75, dy: 0.75))
                ring.lineWidth = 1.5
                ring.stroke()
            case .working:
                NSBezierPath(ovalIn: rects[0]).fill()
                NSBezierPath(ovalIn: rects[1].insetBy(dx: 1.25, dy: 1.25)).fill()
            case .calm, .needsYou:
                for r in rects { NSBezierPath(ovalIn: r).fill() }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
