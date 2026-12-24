import Foundation
import Testing
@testable import NimbusCore

@Test func ajustesAntiguosNoSeRompen() throws {
    let s = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"userName":"Alex"}"#.utf8))
    #expect(s.userName == "Alex" && s.greetingHours == 4 && s.agentName == "Bob-0")
}
