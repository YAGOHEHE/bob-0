import Foundation
import Testing
@testable import NimbusCore

@Suite struct LockedPressSettingsTests {
    @Test func seLeenConToleranciaYConTope() throws {
        let id = UUID(), press = UUID()
        let json = #"{"userName":"Alex","lockedPresses":[{"course":3},{"course":"\#(id)","presses":["\#(press)"]}]}"#
        var settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.userName == "Alex" && settings.locked(of: id) == [press])
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data(#"{"lockedPresses":"no"}"#.utf8)).lockedPresses.isEmpty)
        for _ in 0..<30 { settings.lock([press], of: UUID()) }
        #expect(settings.lockedPresses.count == AppSettings.lockedCoursesLimit && settings.locked(of: id).isEmpty)
    }
}

@Suite struct NoticeOutletSettingsTests {
    private func read(_ json: String) throws -> AppSettings { try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)) }

    @Test func unosAjustesViejosSalenPorAtoll() throws {
        let old = try read(#"{"userName":"Alex","notchNotices":false}"#)
        #expect(old.noticeOutlet == .atoll && old.userName == "Alex" && !old.notchNotices)
    }

    @Test func unValorDesconocidoNoTiraElResto() throws {
        let odd = try read(#"{"noticeOutlet":"reloj","userName":"Alex"}"#)
        #expect(odd.noticeOutlet == .atoll && odd.userName == "Alex")
    }

    @Test func seGuardaLoElegido() throws {
        var settings = AppSettings()
        settings.noticeOutlet = .own
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)) == settings)
    }
}
