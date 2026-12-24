import Foundation

extension BoardMaker {
    public func reply(to mailID: String, _ i: BoardInput) -> ReplyDraft? {
        let f = BoardFacts(i)
        guard let m = f.mail(mailID) else { return nil }
        let person = BoardText.person(m.fromName)
        // Si la respuesta va a otro sitio, un nombre lo escondería.
        let elsewhere = (m.replyTo ?? []).map { BoardText.clean($0, empty: "") }.filter { !$0.isEmpty }
        let to = !elsewhere.isEmpty ? SpanishText.and(elsewhere) : person.isEmpty ? BoardText.clean(m.fromAddress, empty: "Sin nombre") : person
        let hello = person.isEmpty ? "Hola" : "Hola, \(person)"
        var options: [ReplyDraft.Option] = []
        // Sin haber leído ese rato entero no se sabe si choca: no se sugiere contestar nada.
        if let quote = f.quote(m), f.unknown(until: quote.end) == nil {
            let day = SpanishText.longDay(quote.date, now: f.now, f.cal)
            let hour = "a \(SpanishText.theClock(quote.date, f.cal))"
            let accept = ReplyDraft.Option(stone: Stone(top: SpanishText.clock(quote.date, f.cal), bottom: "aceptar", tone: .cream),
                                           text: "\(hello): me viene bien \(day) \(hour). Allí estaré.", at: quote.date)
            if let proposal = proposal(quote, f) {
                let what: String
                if proposal.clashing.count > 1 { what = "otra cosa" }
                else { what = SpanishText.uncapitalizedIfNoun(BoardText.clean(proposal.clashing[0].title).replacingOccurrences(of: BoardText.untitled, with: "otra cosa")) }
                let at = "a \(SpanishText.theClock(proposal.free, f.cal))"
                let first = proposal.clashing[0]
                let why = proposal.clashing.count == 1 && first.start > quote.date
                    ? "\(day) tengo \(what) de \(SpanishText.clock(first.start, f.cal)) a \(SpanishText.clock(first.end, f.cal)). ¿Te viene bien \(at)?"
                    : "\(day) \(hour) tengo \(what) y acabo \(at). ¿Te viene bien a esa hora?"
                options.append(ReplyDraft.Option(stone: Stone(top: SpanishText.clock(proposal.free, f.cal), bottom: "proponer", tone: .cream),
                                                 text: "\(hello): \(why)", at: proposal.free))
            }
            options.append(accept)
        }
        let saved = i.work.drafts[mailID].flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        let said = m.snippet.trimmingCharacters(in: .whitespacesAndNewlines)
        return ReplyDraft(mailID: m.id, to: to, subject: BoardText.clean(m.subject, empty: "Sin asunto"), said: said.isEmpty ? nil : said,
                          options: options, opening: saved ?? options.first?.text ?? "\(hello):",
                          detour: elsewhere.isEmpty ? nil : "La respuesta irá a \(SpanishText.and(elsewhere)), no a la dirección desde la que te escribe.",
                          address: elsewhere.isEmpty && !person.isEmpty && !m.fromAddress.isEmpty ? BoardText.clean(m.fromAddress, empty: "") : nil)
    }

    /// La hora en que acaba lo que choca, si ese rato está libre y aún es una hora de quedar.
    private func proposal(_ quote: MailQuote, _ f: BoardFacts) -> (free: Date, clashing: [DayEvent])? {
        let clashing = f.clashing(from: quote.date, to: quote.end)
        guard let free = clashing.map(\.end).max(), f.cal.isDate(free, inSameDayAs: quote.date),
              let late = f.cal.date(bySettingHour: 21, minute: 0, second: 0, of: quote.date), free <= late,
              f.clashing(from: free, to: free.addingTimeInterval(MailQuote.assumedDuration)).isEmpty else { return nil }
        return (free, clashing)
    }
}
