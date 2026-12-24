import SwiftUI

/// Adónde abrir la guía: el principio o el paso de activar las API.
enum GuideSection: CaseIterable { case start, apis }

/// La guía de docs/CONECTAR-GOOGLE.md, que va dentro de la app. Entiende lo justo de Markdown.
struct GuideView: View {
    var section: GuideSection = .start
    var blocks: [Block] = Block.parse(GuideView.bundled)

    static let size = CGSize(width: 560, height: 640)

    static var bundled: String {
        Bundle.main.url(forResource: "CONECTAR-GOOGLE", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            ?? "No encuentro la guía dentro de la app."
    }

    struct Block: Identifiable, Equatable {
        enum Kind: Equatable { case title, heading, item(String), paragraph }
        var id: Int
        var kind: Kind
        var text: String

        static func parse(_ markdown: String) -> [Block] {
            var out: [Block] = []
            for raw in markdown.split(separator: "\n") {
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line.isEmpty { continue }
                let kind: Kind, text: Substring
                if line.hasPrefix("## ") { (kind, text) = (.heading, line.dropFirst(3)) }
                else if line.hasPrefix("# ") { (kind, text) = (.title, line.dropFirst(2)) }
                else if line.hasPrefix("- ") { (kind, text) = (.item("•"), line.dropFirst(2)) }
                else if let mark = line.firstMatch(of: #/^(\d+\.) +/#) { (kind, text) = (.item(String(mark.1)), line[mark.range.upperBound...]) }
                else { (kind, text) = (.paragraph, line[...]) }
                out.append(Block(id: out.count, kind: kind, text: String(text)))
            }
            return out
        }

        /// El paso al que lleva cada sección: por el título, para que renombrar otra cosa no lo rompa.
        static func target(_ section: GuideSection, in blocks: [Block]) -> Int? {
            section == .start ? nil : blocks.first { $0.kind == .heading && $0.text.contains("API") }?.id
        }
    }

    /// El dibujo fuera de pantalla no desplaza: enseña desde el paso pedido.
    var startsAtSection = false

    var body: some View {
        let target = Block.target(section, in: blocks)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(blocks.filter { !startsAtSection || $0.id >= target ?? 0 }) { row($0).id($0.id) }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onAppear { if let target { proxy.scrollTo(target, anchor: .top) } }
        }
        .frame(minWidth: 420, idealWidth: Self.size.width, minHeight: 360, idealHeight: Self.size.height)
        .background(Palette.surface)
        .foregroundStyle(Palette.text)
        .tint(Palette.link)
        .textSelection(.enabled)
    }

    @ViewBuilder private func row(_ b: Block) -> some View {
        switch b.kind {
        case .title: Text(inline(b.text)).font(.title.weight(.semibold)).accessibilityAddTraits(.isHeader)
        case .heading: Text(inline(b.text)).font(.title3.weight(.semibold)).padding(.top, 10).accessibilityAddTraits(.isHeader)
        case .item(let mark):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(mark).monospacedDigit().foregroundStyle(Palette.secondary).frame(minWidth: 18, alignment: .trailing)
                Text(inline(b.text)).fixedSize(horizontal: false, vertical: true)
            }
        case .paragraph: Text(inline(b.text)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}

@MainActor enum GuideRenderCases {
    static func all() -> [(name: String, view: AnyView)] {
        [("guia", false, GuideSection.start), ("guia-apis", true, .apis), ("guia-oscuro", false, .start)].map { name, jumps, section in
            let view = GuideView(section: section, startsAtSection: jumps).frame(width: GuideView.size.width, height: GuideView.size.height)
            return (name, AnyView(view.renderAppearance(dark: name.hasSuffix("-oscuro"))))
        }
    }
}
