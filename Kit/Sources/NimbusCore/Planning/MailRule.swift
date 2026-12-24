import Foundation

/// Qué correo te necesita.
enum MailRule {
    static func isAutomatic(_ address: String) -> Bool {
        let local = address.lowercased().split(separator: "@").first.map(String.init) ?? ""
        let plain = local.filter { $0.isLetter }
        return ["noreply", "donotreply", "noresponder", "noresponda", "noresponse", "mailerdaemon", "postmaster", "notification", "notificacion",
                "notify", "alert", "automated", "autoconfirm", "autoreply", "automatico", "automatic", "naoresponda", "nepasrepondre", "nichtantworten"]
            .contains { plain.contains($0) }
    }
    static func needsYou(_ m: MailItem, now: Date, calendar: Calendar) -> Bool {
        guard let limit = calendar.date(byAdding: .day, value: -14, to: now) else { return false }
        return needsYou(m, since: limit)
    }
    private static func needsYou(_ m: MailItem, since limit: Date) -> Bool {
        m.isDirect && !m.isBulk && !m.isLastFromMe && (m.isUnread || m.isImportant) && m.date >= limit && !isAutomatic(m.fromAddress)
    }
    /// Uno por hilo, el más reciente primero.
    static func pending(_ mails: [MailItem], now: Date, calendar: Calendar) -> [MailItem] {
        guard let limit = calendar.date(byAdding: .day, value: -14, to: now) else { return [] }
        var threads = Set<String>()
        return mails.sorted { $0.date != $1.date ? $0.date > $1.date : $0.id < $1.id }
            .filter { threads.insert($0.threadID).inserted }
            .filter { needsYou($0, since: limit) }
    }
    static func sender(_ m: MailItem) -> String { BoardText.clean(m.fromName, empty: BoardText.clean(m.fromAddress, empty: "Alguien")) }
}
