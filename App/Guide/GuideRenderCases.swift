import SwiftUI

@MainActor enum GuideRenderCases {
    static func all() -> [(name: String, view: AnyView)] {
        [("guia", false, GuideSection.start), ("guia-apis", true, .apis), ("guia-oscuro", false, .start)].map { name, jumps, section in
            let view = GuideView(section: section, startsAtSection: jumps).frame(width: GuideView.size.width, height: GuideView.size.height)
            return (name, AnyView(view.renderAppearance(dark: name.hasSuffix("-oscuro"))))
        }
    }
}
