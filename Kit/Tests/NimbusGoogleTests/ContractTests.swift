import Testing
@testable import NimbusGoogle
@Test func alConectarSoloSePideLectura() {
    #expect(GoogleScope.reading.allSatisfy { $0.rawValue.hasSuffix(".readonly") })
    #expect(Set(GoogleScope.allCases).subtracting(GoogleScope.reading) == [.gmailCompose])
}
