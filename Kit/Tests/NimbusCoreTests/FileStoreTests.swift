import Foundation
import Testing
@testable import NimbusCore

@Suite struct FileStoreTests {
    func temporary() -> FileStore {
        FileStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("nimbus-\(UUID().uuidString)/datos"))
    }
    func permissions(_ url: URL) throws -> Int {
        try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as! Int
    }

    @Test func guardaYLee() throws {
        let store = temporary()
        defer { try? FileManager.default.removeItem(at: store.directory.deletingLastPathComponent()) }
        #expect(store.loadSnapshot() == nil && store.loadSettings() == AppSettings() && store.loadShownNotices().isEmpty)
        #expect(store.loadWidgetDeck() == nil && store.loadLastSeen() == nil)
        try store.eraseAccountData()

        let s = SampleData.snapshot(now: h("12:00"), calendar: madrid)
        var st = AppSettings(); st.userName = "Alex"; st.courses = SampleData.courses(now: h("12:00"), calendar: madrid); st.mutedUntil = h("13:00")
        let widget = deck(s, h("12:00"), settings: st, connected: false)
        try store.save(s); try store.save(s); try store.save(st); try store.save(widget)
        try store.saveShownNotices(["a", "b"]); try store.saveLastSeen(h("11:00"))
        var saved = s
        for i in saved.mails.indices { saved.mails[i].snippet = "" }
        #expect(store.loadSnapshot() == saved && store.loadSettings() == st && store.loadWidgetDeck() == widget)
        #expect(store.loadShownNotices() == ["a", "b"] && store.loadLastSeen() == h("11:00"))

        let files = try FileManager.default.contentsOfDirectory(atPath: store.directory.path)
        #expect(files.sorted() == ["last-seen.json", "notices.json", "settings.json", "snapshot.json", "sync.json", "widget.json"])
        for f in files { #expect(try permissions(store.directory.appendingPathComponent(f)) == 0o600) }
        #expect(try permissions(store.directory) == 0o700)

        try store.eraseAccountData()
        #expect(store.loadSnapshot() == nil && store.loadWidgetDeck() == nil && store.loadShownNotices().isEmpty)
        #expect(store.loadSettings() == st && store.loadLastSeen() == h("11:00"))
    }

    @Test func loDecididoSeGuardaYSeBorraConLaCuenta() throws {
        let store = temporary()
        defer { try? FileManager.default.removeItem(at: store.directory.deletingLastPathComponent()) }
        #expect(store.loadWork() == WorkBook())
        var w = SampleData.work
        w.done = ["a": h("10:00")]; w.drafts = ["m": "Hola"]; w.session = WorkSession(taskID: "a", startedAt: h("10:00"), seconds: 60)
        w.reserved = [WorkBlock(id: "r", taskID: "a", title: "a", start: h("11:00"), end: h("12:00"))]
        try store.save(w); try store.save(w)
        #expect(store.loadWork() == w)
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.directory.path).sorted() == ["sync.json", "work.json"])
        #expect(try permissions(store.directory.appendingPathComponent("work.json")) == 0o600)
        // A través del contrato se llega al mismo archivo.
        let storing: any Storing = store
        #expect(storing.loadWork() == w)
        try Data("{roto".utf8).write(to: store.directory.appendingPathComponent("work.json"))
        #expect(store.loadWork() == WorkBook())
        try store.save(w)
        try store.eraseAccountData()
        #expect(store.loadWork() == WorkBook())
    }

    @Test func elExtractoDeLosCorreosNoLlegaAlDisco() throws {
        let store = temporary()
        defer { try? FileManager.default.removeItem(at: store.directory.deletingLastPathComponent()) }
        var s = SampleData.snapshot(now: h("12:00"), calendar: madrid)
        for i in s.mails.indices { s.mails[i].snippet = "clave-secreta-4821" }
        #expect(!s.mails.isEmpty)
        try store.save(s)
        // Ni la foto ni lo que reciben los widgets.
        var real = s
        real.isSample = false
        try store.save(deck(real, h("12:00")))
        for f in try FileManager.default.contentsOfDirectory(atPath: store.directory.path) {
            let text = try String(contentsOf: store.directory.appendingPathComponent(f), encoding: .utf8)
            #expect(!text.contains("clave-secreta-4821"), "\(f)")
        }
        #expect(s.mails.allSatisfy { !$0.snippet.isEmpty }, "en memoria se conserva")
    }

    @Test func alBorrarLaCuentaSeVanLasPulsacionesYLasFotosDelCielo() throws {
        let store = temporary()
        defer { try? FileManager.default.removeItem(at: store.directory.deletingLastPathComponent()) }
        try store.saveShownNotices(["a"])
        let inbox = WidgetInbox(group: store.directory)
        try inbox.drop(WidgetAction(kind: .lessonDone(UUID()), at: Date()))
        for name in ["cielo-nublado-1.png", "cielo-.png", "otra.png", "cielo.json"] {
            try Data().write(to: store.directory.appendingPathComponent(name))
        }
        try store.eraseReadings()
        #expect(inbox.pending().count == 1, "solo lo leído: lo pulsado es de la persona")
        try store.eraseAccountData()
        #expect(inbox.pending().isEmpty && !FileManager.default.fileExists(atPath: inbox.directory.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.directory.path).sorted() == ["cielo.json", "otra.png"])
    }

    @Test func corruptoEsComoSiNoExistiera() throws {
        let store = temporary()
        defer { try? FileManager.default.removeItem(at: store.directory.deletingLastPathComponent()) }
        try store.saveShownNotices(["a"])
        for f in ["snapshot", "settings", "notices", "widget", "last-seen"] {
            try Data("{roto".utf8).write(to: store.directory.appendingPathComponent("\(f).json"))
        }
        #expect(store.loadSnapshot() == nil && store.loadSettings() == AppSettings() && store.loadShownNotices().isEmpty)
        #expect(store.loadWidgetDeck() == nil && store.loadLastSeen() == nil)
    }

    @Test func siNoSePuedeEscribirLanzaError() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("nimbus-\(UUID().uuidString)")
        try Data().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(throws: (any Error).self) { try FileStore(directory: file.appendingPathComponent("x")).saveShownNotices([]) }
    }
}
