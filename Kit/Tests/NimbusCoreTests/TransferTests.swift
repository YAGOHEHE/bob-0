import CryptoKit
import Foundation
import Testing
@testable import NimbusCore

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private func t(_ minutes: Double) -> Date { start + minutes * 60 }
private let courseID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
private func course(_ done: Int = 12, total: Int = 40, name: String = "Lógica", id: UUID = courseID) -> Course {
    Course(id: id, name: name, totalLessons: total, doneLessons: done)
}

/// Un aparato: su carpeta y su reloj.
private final class Device {
    final class Clock: @unchecked Sendable { var now = start }
    let clock = Clock()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bob-\(UUID().uuidString)")
    lazy var store = FileStore(directory: folder) { [clock] in clock.now }
    deinit { try? FileManager.default.removeItem(at: folder) }

    var settings: AppSettings { store.loadSettings() }
    var work: WorkBook { store.loadWork() }
    var done: Int? { settings.courses.first?.doneLessons }
    var state: SharedState { store.sharedState() }
    func at(_ minutes: Double) -> Device { clock.now = t(minutes); return self }
    func edit(_ change: (inout AppSettings) -> Void) throws { var s = settings; change(&s); try store.save(s) }
    func write(_ change: (inout WorkBook) -> Void) throws { var w = work; change(&w); try store.save(w) }
    func count(_ done: Int) throws { try edit { $0.courses[0].setDone(done, at: clock.now) } }
    func package(key: Bool = false) -> TransferPackage {
        store.transferPackage(commonKey: TransferPackage.newCommonKey(), includesAIKey: key) { "clave-inventada-1234" }
    }
    func take(from other: Device) throws { try store.receive(other.package()) }
}

/// Mac e iPad con el mismo curso en 12, ya igualados.
private func pair() throws -> (mac: Device, pad: Device) {
    let mac = Device(), pad = Device()
    try mac.at(0).edit { $0.courses = [course()] }
    try pad.at(1).take(from: mac)
    return (mac, pad)
}

private func expectSame(_ a: SharedState, _ b: SharedState, now: Date, sourceLocation: SourceLocation = #_sourceLocation) {
    let ab = a.joined(with: b, now: now), ba = b.joined(with: a, now: now)
    #expect(ab == ba, "conmutativo", sourceLocation: sourceLocation)
    #expect(ab.joined(with: a, now: now) == ab && ab.joined(with: b, now: now) == ab && ab.joined(with: ab, now: now) == ab,
            "repetir no cambia nada", sourceLocation: sourceLocation)
}

@Suite struct ProgressTests {
    @Test func oldCounterConvertsByItself() throws {
        let old = #"{"id":"00000000-0000-0000-0000-000000000001","name":"Lógica","totalLessons":40,"doneLessons":14,"minutesPerLesson":35,"isPaused":false}"#
        let c = try JSONDecoder().decode(Course.self, from: Data(old.utf8))
        #expect(c.doneLessons == 14 && c.doneAt == nil && c.correctedAt == nil)
        var new = c
        new.setDone(13, at: t(1))
        #expect(try JSONDecoder().decode(Course.self, from: JSONEncoder().encode(new)) == new)
    }

    /// Una versión de antes: lee lo que conoce del curso y, al guardar, escribe solo eso.
    private func withOldVersion(_ device: Device, at minutes: Double, done: Int? = nil) throws {
        let url = device.folder.appendingPathComponent("settings.json")
        var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        json["pad"] = nil
        json["courses"] = try #require(json["courses"] as? [[String: Any]]).map { course in
            var course = course
            #expect(course["doneLessons"] is Int, "el contador de siempre sigue en su sitio")
            course["doneAt"] = nil; course["correctedAt"] = nil
            if let done { course["doneLessons"] = done }
            return course
        }
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: t(minutes)], ofItemAtPath: url.path)
    }

    /// Volver a una versión anterior y otra vez a esta: ni se pierde lo hecho allí ni las horas de lo que no se tocó.
    @Test func goingBackToAnOldVersionLosesNothing() throws {
        let (mac, pad) = try pair()
        try mac.at(5).count(13)
        try pad.at(10).count(11)
        // Allí se sigue estudiando después de la corrección del iPad.
        try withOldVersion(mac, at: 30, done: 16)
        #expect(mac.done == 16 && mac.settings.courses[0].doneAt == t(30) && mac.settings.courses[0].correctedAt == nil)
        // Guardar otra cosa ya con esta versión no cambia la hora.
        try mac.at(40).edit { $0.userName = "Alex" }
        try withOldVersion(mac, at: 45)
        expectSame(mac.state, pad.state, now: t(50))
        try pad.at(50).take(from: mac)
        #expect(pad.done == 16)
    }

    @Test func theOldVersionKeepsTheTimesOfWhatItDidNotTouch() throws {
        let (mac, pad) = try pair()
        try mac.at(5).count(13)
        try pad.at(10).count(11)
        try withOldVersion(mac, at: 30)
        #expect(mac.settings.courses[0].doneAt == t(5))
        try pad.at(50).take(from: mac)
        #expect(pad.done == 11, "el 13 es de antes de la corrección, aunque el archivo se guardara después")
        // Y bajar el número allí también es corregirlo.
        try withOldVersion(mac, at: 60, done: 8)
        #expect(mac.settings.courses[0].correctedAt == t(60))
    }

    /// El reloj del otro aparato va adelantado: lo que se dice después de recibirlo sigue siendo posterior.
    @Test func aClockAheadDoesNotUndoACorrection() throws {
        let (mac, pad) = try pair()
        try mac.at(20).count(15)
        try pad.at(10).take(from: mac)
        try pad.at(11).count(14)
        expectSame(mac.state, pad.state, now: t(30))
        try mac.at(30).take(from: pad)
        #expect(mac.done == 14)
        try mac.at(12).count(15)
        try pad.at(31).take(from: mac)
        #expect(pad.done == 15)
    }

    @Test func onlyLoweringByHandIsACorrection() {
        var c = course()
        c.setDone(13, at: t(1))
        #expect(c.doneAt == t(1) && c.correctedAt == nil)
        c.setDone(13, at: t(2))
        #expect(c.doneAt == t(1))
        c.setDone(12, at: t(3))
        #expect(c.correctedAt == t(3))
        c.setDone(14, at: t(4))
        #expect(c.doneAt == t(4) && c.correctedAt == t(3))
        c.setDone(10, at: t(5), byHand: false)
        #expect(c.correctedAt == t(3))
    }

    @Test func undoingALoweringForgetsTheCorrection() {
        var c = course()
        let before = c
        c.setDone(3, at: t(1))
        c.setDone(12, at: t(2), undoing: before)
        #expect(c.doneLessons == 12 && c.correctedAt == nil)
    }

    @Test func theSameLessonOnBothCountsOnce() throws {
        let (mac, pad) = try pair()
        try mac.at(10).count(13)
        try pad.at(11).count(13)
        expectSame(mac.state, pad.state, now: t(20))
        try mac.at(20).take(from: pad)
        #expect(mac.done == 13)
    }

    /// El iPad marca la 13 y la 14, y el Mac marca la 13 y la deshace. Sin huecos.
    @Test(arguments: [(30.0, 12), (5.0, 14)]) func correctionExample(undoAt: Double, expected: Int) throws {
        let (mac, pad) = try pair()
        try pad.at(10).count(13)
        try pad.at(11).count(14)
        try mac.at(undoAt - 1).count(13)
        try mac.at(undoAt).count(12)
        expectSame(mac.state, pad.state, now: t(60))
        try mac.at(60).take(from: pad)
        try pad.at(61).take(from: mac)
        #expect(mac.done == expected && pad.done == expected)
    }

    @Test func aCorrectionSurvivesLaterLessons() throws {
        let (mac, pad) = try pair()
        try mac.at(10).count(9)
        try mac.at(11).count(10)
        try pad.at(20).take(from: mac)
        #expect(pad.done == 10)
        // Y lo que se avance después en cualquiera gana.
        try pad.at(30).count(14)
        try mac.at(40).count(11)
        try mac.at(50).take(from: pad)
        #expect(mac.done == 14)
    }

    /// Historias al azar: el orden no importa, repetir no cambia y el número siempre es uno de los dos.
    @Test func randomHistories() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<2000 {
            var a = course(Int.random(in: 0...20, using: &random)), b = a, minute = 0.0
            for _ in 0..<Int.random(in: 1...12) {
                minute += Double(Int.random(in: 0...2))
                let n = Int.random(in: 0...25)
                if Bool.random() { a.setDone(n, at: t(minute)) } else { b.setDone(n, at: t(minute)) }
            }
            var ab = a, ba = b
            ab.joinProgress(of: b)
            ba.joinProgress(of: a)
            #expect(ab == ba && (ab.doneLessons == a.doneLessons || ab.doneLessons == b.doneLessons))
            var again = ab
            again.joinProgress(of: a)
            again.joinProgress(of: b)
            #expect(again == ab)
        }
    }
}

@Suite struct JoinTests {
    private func block(_ id: String, _ hour: Double) -> WorkBlock {
        WorkBlock(id: id, taskID: "tarea", title: "Ensayo", start: t(hour * 60), end: t(hour * 60 + 30))
    }

    @Test func theLastThingWinsElementByElement() throws {
        let (mac, pad) = try pair()
        try mac.at(10).write { $0.done = ["a": t(10)]; $0.snoozed = ["correo": t(200)]; $0.reserved = [self.block("r1", 20)] }
        try pad.at(20).take(from: mac)
        try pad.at(30).write { $0.done["a"] = nil; $0.reserved = [self.block("r2", 30)] }
        try mac.at(40).write { $0.done["b"] = t(40); $0.snoozed["correo"] = t(400) }
        expectSame(mac.state, pad.state, now: t(50))
        try mac.at(50).take(from: pad)
        try pad.at(51).take(from: mac)
        for device in [mac, pad] {
            #expect(Set(device.work.done.keys) == ["b"])
            #expect(device.work.reserved.map(\.id) == ["r2"])
            #expect(device.work.snoozed == ["correo": t(400)])
        }
        // Deshacer «hecha» después vuelve a ganar.
        try mac.at(60).write { $0.done["a"] = t(60) }
        try pad.at(70).take(from: mac)
        #expect(pad.work.done["a"] == t(60))
    }

    /// Dos aparatos haciendo de todo al azar: el orden no importa y repetir no cambia nada.
    @Test func randomDevices() throws {
        for _ in 0..<40 {
            let (mac, pad) = try pair()
            var minute = 2.0
            for _ in 0..<12 {
                minute += Double(Int.random(in: 0...2))
                let device = (Bool.random() ? mac : pad).at(minute), id = ["a", "b"].randomElement()!
                switch Int.random(in: 0...6) {
                case 0: try device.write { $0.done[id] = t(minute) }
                case 1: try device.write { $0.done[id] = nil; $0.snoozed[id] = nil }
                case 2: try device.write { $0.snoozed[id] = t(minute + 180) }
                case 3: try device.write { $0.reserved = [self.block(id, 100)] }
                case 4: try device.edit { if !$0.courses.isEmpty { $0.courses[0].setDone(Int.random(in: 0...40), at: t(minute)) } }
                case 5: try device.edit { $0.courses = Bool.random() ? [] : [course(12, name: id)] }
                default: try device.edit { $0.userName = id }
                }
            }
            expectSame(mac.state, pad.state, now: t(minute))
            try mac.at(minute + 1).take(from: pad)
            try pad.at(minute + 2).take(from: mac)
            #expect(mac.work.done == pad.work.done && mac.work.snoozed == pad.work.snoozed && mac.work.reserved == pad.work.reserved)
            #expect(mac.settings.courses == pad.settings.courses && mac.settings.userName == pad.settings.userName)
        }
    }

    @Test func whatIsDeletedIsRememberedThirtyDays() throws {
        let (mac, pad) = try pair()
        try mac.at(10).write { $0.done = ["a": t(10)] }
        try pad.at(20).take(from: mac)
        try mac.at(30).write { $0.done = [:] }
        let day = 24.0 * 60
        #expect(mac.state.joined(with: pad.state, now: t(29 * day)).done["a"] == .init(at: t(30), value: nil))
        #expect(mac.state.joined(with: SharedState(), now: t(31 * day)).done["a"] == nil)
    }

    @Test func cleaningOldThingsIsNotDeleting() throws {
        let mac = Device()
        try mac.at(0).write { $0.done = ["vieja": t(0)]; $0.reserved = [self.block("pasada", 1)] }
        try mac.at(40 * 24 * 60).write { $0.done = [:]; $0.reserved = [] }
        #expect(mac.state.done.isEmpty && mac.state.reserved.isEmpty)
    }

    @Test func forgettingTheAccountIsNotDeleting() throws {
        let (mac, pad) = try pair()
        try mac.at(10).write { $0.done = ["a": t(10)] }
        try pad.at(20).take(from: mac)
        try mac.at(30).store.forgetWork()
        try mac.store.save(WorkBook())
        try pad.at(40).take(from: mac)
        #expect(pad.work.done["a"] == t(10))
        try pad.at(50).store.eraseAccountData()
        #expect(pad.state.done.isEmpty)
    }

    /// Al cambiar de cuenta se olvidan los cursos descartados: en el otro aparato siguen descartados.
    @Test func discardedCoursesOnlyAddUp() throws {
        let (mac, pad) = try pair()
        try mac.at(10).edit { $0.settle("Química") }
        try pad.at(20).take(from: mac)
        try mac.at(30).edit { $0.forgetAllSettled() }
        try pad.at(40).take(from: mac)
        #expect(pad.settings.settledCourses == ["Química"])
    }

    @Test func coursesAreAddedChangedAndRemoved() throws {
        let (mac, pad) = try pair()
        let other = UUID()
        try mac.at(10).edit { $0.courses.append(course(0, name: "Mapas", id: other)) }
        try pad.at(20).edit { $0.courses[0].name = "Lógica II" }
        try mac.at(30).count(15)
        expectSame(mac.state, pad.state, now: t(40))
        try mac.at(40).take(from: pad)
        try pad.at(41).take(from: mac)
        for device in [mac, pad] {
            #expect(device.settings.courses.map(\.name) == ["Lógica II", "Mapas"])
            #expect(device.done == 15)
        }
        try pad.at(50).edit { $0.courses.removeFirst() }
        try mac.at(60).take(from: pad)
        #expect(mac.settings.courses.map(\.id) == [other])
        // Y repetido desde el otro lado, no vuelve.
        try pad.at(70).take(from: mac)
        #expect(pad.settings.courses.map(\.id) == [other])
    }

    /// A la misma hora y con cosas distintas, los dos acaban con lo mismo, sea quien sea el que junta.
    @Test func atTheSameTimeBothEndUpEqual() throws {
        let (mac, pad) = try pair()
        for (device, name, hour) in [(mac, "Alex", 200.0), (pad, "Sam", 400)] {
            try device.at(10).write { $0.snoozed = ["correo": t(hour)]; $0.reserved = [self.block("r", hour)] }
            try device.edit { $0.userName = name; $0.courses[0].name = name }
        }
        expectSame(mac.state, pad.state, now: t(20))
        let sent = mac.package()
        try mac.at(20).take(from: pad)
        try pad.at(20).store.receive(sent)
        #expect(mac.work == pad.work && mac.settings.userName == pad.settings.userName && mac.settings.courses == pad.settings.courses)
    }

    @Test func aLessonAfterRemovingKeepsTheCourse() throws {
        let (mac, pad) = try pair()
        try pad.at(10).edit { $0.courses = [] }
        try mac.at(20).count(13)
        expectSame(mac.state, pad.state, now: t(30))
        try pad.at(30).take(from: mac)
        #expect(pad.done == 13)
    }

    @Test func aWidgetPressCannotBeSubtractedFromWhatArrived() throws {
        let (mac, pad) = try pair()
        let press = UUID()
        try mac.at(10).edit { $0.appliedPresses = [press] }
        try pad.at(20).count(20)
        try mac.at(30).take(from: pad)
        #expect(mac.settings.locked(of: courseID) == [press])
    }

    @Test func preferencesTravelButNotWhatBelongsToTheMac() throws {
        let mac = Device(), pad = Device()
        try mac.edit { $0.userName = "Alex"; $0.look = .light; $0.quietFrom = 60; $0.mascot = false; $0.settle("Química") }
        try pad.at(5).take(from: mac)
        #expect(pad.settings.userName == "Alex" && pad.settings.look == .light && pad.settings.quietFrom == 60)
        #expect(pad.settings.settledCourses == ["Química"] && pad.settings.mascot)
        try pad.at(10).edit { $0.userName = "Sam" }
        try mac.at(20).take(from: pad)
        #expect(mac.settings.userName == "Sam" && !mac.settings.mascot)
    }

    /// Ajustes de antes de apuntar horas: los elegidos ganan a los de fábrica, vaya en el orden que vaya.
    @Test func untimedPreferencesBeatFactoryOnes() {
        var chosen = AppSettings()
        chosen.userName = "Alex"
        let a = SharedState(settings: chosen, work: WorkBook(), ledger: SyncLedger())
        let b = SharedState(settings: AppSettings(), work: WorkBook(), ledger: SyncLedger())
        #expect(a.joined(with: b, now: start).preferences?.value?.userName == "Alex")
        expectSame(a, b, now: start)
    }
}

@Suite struct BobFileTests {
    private let key = TransferKey()

    private func full() throws -> Device {
        let mac = Device()
        try mac.edit { $0.courses = [course()]; $0.userName = "Alex" }
        try mac.write {
            $0.done = ["a": start]; $0.answered = ["m1": start]; $0.attempts = ["m2": SendAttempt(threadID: "h2", at: start)]
            $0.reserved = [WorkBlock(id: "r", taskID: "a", title: "Ensayo", start: t(100), end: t(130))]
            $0.drafts = ["m3": "BORRADOR SECRETO"]; $0.minutes = ["a": 90]
        }
        return mac
    }

    @Test func roundTripAndQR() throws {
        let package = try full().package(key: true)
        let data = try BobFile.seal(package, with: key)
        #expect(key.code.hasPrefix("BOB0:") && key.code.count == 5 + 52)
        #expect(try TransferKey(code: " " + key.code.lowercased() + "\n") == key)
        #expect(try BobFile.open(data, with: TransferKey(code: key.code)) == package)
        #expect(TransferKey() != TransferKey())
        #expect(package.commonKey.count == 32)
        // La clave del QR no va dentro, y nada se lee sin ella.
        #expect(String(decoding: data, as: UTF8.self).contains("Lógica") == false)
        var shown = ""
        dump(key, to: &shown)
        dump(package, to: &shown)
        shown += "\(key) \(String(reflecting: key)) \(package) \(String(reflecting: package))"
        #expect(!shown.contains(key.code.dropFirst(5)) && !shown.contains("clave-inventada") && !shown.contains("commonKey"))
        #expect(!Mirror(reflecting: key).children.contains { _ in true })
    }

    @Test(arguments: ["", "BOB0:", "BOB0:ABC", "BOB0:1111111111111111111111111111111111111111111111111111", "https://example.com"])
    func badCode(_ code: String) {
        #expect(throws: TransferError.badCode) { try TransferKey(code: code) }
    }

    @Test func whatDoesNotTravel() throws {
        let plain = String(decoding: try JSONEncoder().encode(try full().package()), as: UTF8.self)
        for word in ["BORRADOR", "drafts", "mascot", "notch", "launchAtLogin", "noticeOutlet", "snippet", "usd", "clave-inventada", "\"minutes\"", "padNotices", "focus", "lastFace"] {
            #expect(!plain.contains(word), "\(word)")
        }
    }

    @Test func theAIKeyOnlyWhenAsked() throws {
        let mac = try full()
        var asked = false
        let without = mac.store.transferPackage(commonKey: Data(), aiKey: { asked = true; return "x" })
        #expect(without.aiKey == nil && !asked)
        #expect(try BobFile.open(BobFile.seal(mac.package(key: true), with: key), with: key).aiKey == "clave-inventada-1234")
    }

    @Test func eachFailureHasItsOwnError() throws {
        let data = try BobFile.seal(try full().package(), with: key)
        func fails(_ data: Data, _ error: TransferError, with other: TransferKey? = nil) {
            #expect(throws: error) { try BobFile.open(data, with: other ?? key) }
        }
        for count in [2, 4, 7, 9, 40, data.count - 1] { fails(data.prefix(count), .truncated) }
        fails(data, .wrongKey, with: TransferKey())
        var changed = data
        changed[changed.count - 1] ^= 1
        fails(changed, .wrongKey)
        var future = data
        future[4] = 2
        fails(future, .futureVersion)
        fails(Data("{\"hola\":1}".utf8), .notBobFile)
        fails(Data(), .notBobFile)
        fails(data + Data([0]), .damaged)
        fails(Data(count: BobFile.maximumSize + 1), .tooBig)
        var huge = data
        huge.replaceSubrange(5..<9, with: [0xff, 0xff, 0xff, 0xff])
        fails(huge, .tooBig)
        #expect(Set([TransferError.truncated, .wrongKey, .futureVersion, .alreadyReceived].compactMap(\.errorDescription)).count == 4)
    }

    /// Estropeado de cualquier manera, siempre un error de los nuestros: ni se abre ni se cae.
    @Test func whateverIsBrokenNeverOpens() throws {
        var random = SystemRandomNumberGenerator()
        let good = try BobFile.seal(try full().package(), with: key)
        for _ in 0..<1500 {
            var data = good
            switch Int.random(in: 0..<4, using: &random) {
            case 0: data = data.prefix(Int.random(in: 0..<data.count, using: &random))
            case 1: data[Int.random(in: 0..<data.count, using: &random)] ^= 1 << UInt8.random(in: 0..<8, using: &random)
            case 2: data.insert(UInt8.random(in: 0...255, using: &random), at: Int.random(in: 0...data.count, using: &random))
            // La cabecera buena y detrás cualquier cosa, también con el largo cambiado.
            default: data = good.prefix(Int.random(in: 4...9, using: &random)) + Data((0..<Int.random(in: 0..<60, using: &random)).map { _ in UInt8.random(in: 0...255, using: &random) })
            }
            guard data != good else { continue }
            #expect(throws: TransferError.self) { try BobFile.open(data, with: key) }
        }
        // Bien cifrado, pero con otra cosa dentro.
        for inside in ["", "{}", "[]", "null", "{\"id\":1}"] {
            let length = inside.utf8.count + 28
            let header = Data("BOB0".utf8) + [1] + withUnsafeBytes(of: UInt32(length).bigEndian) { Data($0) }
            let box = try AES.GCM.seal(Data(inside.utf8), using: SymmetricKey(data: key.bytes), authenticating: header)
            #expect(throws: TransferError.damaged) { try BobFile.open(header + (box.combined ?? Data()), with: key) }
        }
    }

    @Test func readingStopsAtTheLimit() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).bob0")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(count: BobFile.maximumSize * 2).write(to: url)
        #expect(throws: TransferError.tooBig) { try BobFile.read(url, with: key) }
        let package = try full().package()
        try BobFile.seal(package, with: key).write(to: url)
        #expect(try BobFile.read(url, with: key) == package)
    }

    @Test func theSameFileOnlyOnce() throws {
        let package = try full().package(), pad = Device()
        #expect(!pad.store.hasReceived(package))
        try pad.store.receive(package)
        #expect(pad.store.hasReceived(package))
        #expect(throws: TransferError.alreadyReceived) { try pad.store.receive(package) }
        #expect(pad.work.done == ["a": start] && pad.work.answered == ["m1": start] && pad.work.attempts["m2"]?.threadID == "h2")
        #expect(pad.work.reserved.count == 1 && pad.work.drafts.isEmpty && pad.done == 12)
    }

    @Test func anotherAccountIsNotMixed() throws {
        let mac = try full(), pad = Device()
        try mac.write { $0.owner = "alex@example.com" }
        #expect(mac.package().account == "alex@example.com")
        try pad.write { $0.owner = "sam@example.com" }
        #expect(throws: TransferError.otherAccount) { try pad.store.receive(mac.package()) }
        #expect(pad.work.done.isEmpty && pad.settings.courses.isEmpty)
        try pad.write { $0.owner = nil }
        try pad.store.receive(mac.package())
        #expect(pad.work.owner == "alex@example.com")
    }

    @Test func whatWasSentElsewhereIsNotOfferedAgain() throws {
        let pad = Device()
        try pad.write { $0.unsent = ["m1": UnsentReply(threadID: "h1", since: start), "m9": UnsentReply(threadID: "h9", since: start)] }
        try pad.store.receive(try full().package())
        #expect(pad.work.unsent?.keys.sorted() == ["m9"])
    }

    @Test func receivingKeepsWhatDoesNotTravel() throws {
        let pad = Device()
        try pad.write { $0.drafts = ["m9": "a medias"]; $0.session = WorkSession(taskID: "a", startedAt: start, seconds: 600) }
        try pad.store.receive(try full().package())
        #expect(pad.work.drafts == ["m9": "a medias"])
        // La tarea que llega hecha ya no está en marcha.
        #expect(pad.work.session == nil)
    }

    /// Los avisos se encienden en cada aparato, y las caras del modo reloj son del que las ha enseñado.
    @Test func receivingKeepsNoticesAndClockFaces() throws {
        let mac = try full(), pad = Device()
        try pad.edit { $0.padNotices = true }
        try pad.write { $0.focus = ["z": TaskFocus(total: 1800, face: "face")]; $0.lastFace = "face"; $0.left = ["z": 600] }
        try mac.write { $0.focus = ["z": TaskFocus(total: 60, face: "blocks")]; $0.lastFace = "blocks" }
        try pad.store.receive(mac.package())
        #expect(pad.settings.padNotices)
        #expect(pad.work.focus == ["z": TaskFocus(total: 1800, face: "face")] && pad.work.lastFace == "face" && pad.work.left == ["z": 600])
    }
}
