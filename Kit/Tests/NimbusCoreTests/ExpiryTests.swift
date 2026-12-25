import Foundation
import Testing
@testable import NimbusCore

/// Un permiso de mentira: el plist entre bytes de firma, como el de verdad.
private func profile(_ expires: String) -> Data {
    var d = Data([0x30, 0x82, 0x2f, 0x00, 0xff])
    d.append(Data("""
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict><key>Name</key><string>Ejemplo</string><key>ExpirationDate</key><date>\(expires)</date></dict></plist>
    """.utf8))
    d.append(Data([0x00, 0xa0, 0x82]))
    return d
}
private let iso = ISO8601DateFormatter()

/// Una app de mentira en una carpeta temporal, con los permisos que se digan (nil: sin archivo).
private func app(_ own: String?, widgets: String?) throws -> (app: URL, appex: URL) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("expiry-\(UUID().uuidString)/Bob-0.app")
    let appex = root.appendingPathComponent("PlugIns/Widgets.appex")
    try FileManager.default.createDirectory(at: appex, withIntermediateDirectories: true)
    if let own { try profile(own).write(to: root.appendingPathComponent("embedded.mobileprovision")) }
    if let widgets { try profile(widgets).write(to: appex.appendingPathComponent("embedded.mobileprovision")) }
    return (root, appex)
}

@Suite struct ExpiryTests {
    @Test func readsTheDateInsideTheSignature() {
        #expect(Expiry.date(inProfile: profile("2026-12-31T15:04:40Z")) == iso.date(from: "2026-12-31T15:04:40Z"))
        #expect(Expiry.date(inProfile: Data("nada".utf8)) == nil)
        #expect(Expiry.date(inProfile: Data("<?xml <plist> sin cerrar".utf8)) == nil)
        #expect(Expiry.date(inProfile: Data()) == nil)
    }

    @Test func theEarliestWinsFromTheAppAndFromTheWidgets() throws {
        for (own, widgets) in [("2026-12-31T10:00:00Z", "2026-12-30T10:00:00Z"), ("2026-12-30T10:00:00Z", "2026-12-31T10:00:00Z")] {
            let b = try app(own, widgets: widgets)
            #expect(Expiry(bundle: b.app)?.date == iso.date(from: "2026-12-30T10:00:00Z"))
            #expect(Expiry(bundle: b.appex) == Expiry(bundle: b.app))
        }
    }

    @Test func oneProfileIsEnoughAndNoneIsNil() throws {
        #expect(Expiry(bundle: try app("2026-12-31T10:00:00Z", widgets: nil).app) != nil)
        #expect(Expiry(bundle: try app(nil, widgets: "2026-12-31T10:00:00Z").appex) != nil)
        #expect(Expiry(bundle: try app(nil, widgets: nil).app) == nil)
    }

    @Test func phrases() {
        let e = Expiry(at("2026-12-31 16:04")) // jueves
        #expect(e.validUntil(madrid) == "Vale hasta el 31 de diciembre")
        #expect(e.onDay(now: at("2026-12-29 09:00"), madrid) == "Caduca el jueves")
        #expect(e.countdown(now: at("2026-12-29 23:59"), madrid) == "Caduca en 2 días")
        #expect(e.spoken(now: at("2026-12-29 09:00"), madrid) == "Caduco en 2 días")
        #expect(e.onDay(now: at("2026-12-30 00:01"), madrid) == "Caduca mañana")
        #expect(e.countdown(now: at("2026-12-30 09:00"), madrid) == "Caduca mañana")
        #expect(e.countdown(now: at("2026-12-31 09:00"), madrid) == "Caduca hoy")
        #expect(e.spoken(now: at("2026-12-31 09:00"), madrid) == "Caduco hoy")
        #expect(e.onDay(now: at("2026-12-20 09:00"), madrid) == "Caduca el 31 de diciembre")
        #expect(e.countdown(now: at("2026-12-31 16:05"), madrid) == "Ha caducado")
        #expect(e.onDay(now: at("2027-01-02 09:00"), madrid) == "Ha caducado")
    }

    @Test func nearFromTwoDaysBefore() {
        let e = Expiry(at("2026-12-31 16:04"))
        #expect(!e.isNear(now: at("2026-12-28 23:59"), madrid))
        #expect(e.isNear(now: at("2026-12-29 00:00"), madrid))
        #expect(e.isNear(now: at("2027-01-01 00:00"), madrid))
    }
}
