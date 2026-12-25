import NimbusGoogle
import Testing

/// Cada fallo al entrar en Google desde el iPad tiene su frase.
@MainActor @Suite struct GoogleProblemTests {
    private func problem(_ error: GoogleAuth.ConnectError) -> GoogleProblem { .make(error.errorDescription!) }

    @Test func cadaFalloConSuFrase() {
        let all = [problem(.denied), problem(.noPermissions), problem(.notYourAccount), problem(.rejected("invalid_client")),
                   GoogleProblem.make(AppModel.message(for: GoogleError.offline)!), problem(.badReturn), GoogleProblem.expired]
        #expect(Set(all.map { $0.title + $0.detail }).count == all.count)
        #expect(problem(.denied).title == "No me has\ndado permiso.")
        #expect(problem(.notYourAccount).title == "Esa es\notra cuenta.")
        #expect(all.filter(\.leadsToThisPad) == [problem(.notYourAccount)])
        #expect(problem(.rejected("invalid_client")).asksForID)
        #expect(problem(.badReturn).detail == GoogleAuth.ConnectError.badReturn.errorDescription)
        // En el iPad no se habla del Mac para explicar un fallo de Google.
        #expect(!all.contains { ($0.title + $0.detail).contains("Mac") })
    }
}
