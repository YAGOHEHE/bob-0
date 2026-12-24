import AppKit
import CoreGraphics
import Metal
import NimbusWeather
import XCTest

final class SkyTests: XCTestCase {
    private let size = CGSize(width: 1160, height: 760)

    private func scene(_ sky: Sky, altitude: Double = 39, minute: Double = 795, moon: CGPoint? = nil, wind: Double = 0.45) -> SkyScene {
        SkyScene(sky: sky, minute: minute, sunAltitude: altitude, sun: CGPoint(x: 500, y: 130), moon: moon, moonPhase: 0.3, wind: wind)
    }

    private func state(_ sky: Sky, altitude: Double = 39, minute: Double = 795) -> SkyState {
        SkyMath.state(scene(sky, altitude: altitude, minute: minute), size: size)
    }

    func testHourWeightsAlwaysAddUpToOne() {
        for altitude in stride(from: -30.0, through: 60, by: 0.5) {
            for evening in [false, true] {
                for slow in [false, true] {
                    let weights = SkyMath.hours(altitude: altitude, evening: evening, slow: slow)
                    XCTAssertEqual(weights.values.reduce(0, +), 1, accuracy: 0.001, "altura \(altitude)")
                    XCTAssertNil(weights[evening ? .alba : .ocaso])
                }
            }
        }
    }

    func testEveryClimateHasEveryHourAndItsPhotosAreInTheApp() {
        let bundle = Bundle(for: SkyGPU.self)
        for sky in Sky.allCases {
            let climate = SkyTable.climate(sky)
            XCTAssertEqual(Set(climate.hours.keys), Set(SkyHour.allCases), "\(sky)")
            for grade in climate.hours.values {
                let file = SkyTable.mirrors[grade.photo] ?? grade.photo
                XCTAssertNotNil(bundle.url(forResource: file, withExtension: "webp"), file)
            }
        }
    }

    func testNoPhotoInTheAppIsUnused() {
        let used = Set(Sky.allCases.flatMap { SkyTable.climate($0).hours.values.map { SkyTable.mirrors[$0.photo] ?? $0.photo } })
        let shipped = Bundle(for: SkyGPU.self).urls(forResourcesWithExtension: "webp", subdirectory: nil) ?? []
        XCTAssertEqual(Set(shipped.map { $0.deletingPathExtension().lastPathComponent }), used)
        let bytes = shipped.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        XCTAssertLessThan(bytes, 5_000_000)
    }

    func testDarkInkOnlyWithFogAndSnowByDay() {
        for sky in Sky.allCases {
            XCTAssertEqual(scene(sky).usesDarkInk, sky == .fog || sky == .snow, "\(sky)")
            XCTAssertFalse(scene(sky, altitude: -30, minute: 1400).usesDarkInk, "\(sky) de noche")
        }
    }

    func testMixGoesFromOneStateToTheOther() {
        let a = state(.clear), b = state(.rain)
        let half = SkyMath.mix(a, b, 0.5)
        XCTAssertEqual(half[.lluvia], 0.5, accuracy: 1e-9)
        XCTAssertEqual(half.files, a.files.union(b.files))
        XCTAssertEqual(half.layers.map(\.weight).reduce(0, +), 1, accuracy: 0.001)
        XCTAssertEqual(SkyMath.mix(a, b, 1), b)
        XCTAssertEqual(SkyMath.mix(a, b, 0.99).files, b.files, "las que ya no se ven se sueltan")
    }

    func testTransitionWaitsForTheNewPhotos() {
        var mix = SkyTransition()
        let a = state(.clear), b = state(.rain)
        mix.set(a, duration: 1, loaded: a.files, now: 0)
        mix.set(b, duration: 1, loaded: a.files, now: 10)
        XCTAssertEqual(mix.files, a.files.union(b.files))
        XCTAssertEqual(mix.current(now: 11)?.files, a.files)
        mix.arrived(loaded: a.files.union(b.files), now: 12)
        XCTAssertEqual(mix.current(now: 12.5)?[.lluvia] ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(mix.current(now: 14), b)
        XCTAssertEqual(mix.files, b.files)
    }

    func testAtMostTwoFlashesAndNoneWithoutMotion() {
        XCTAssertEqual(SkyMath.lightning(seconds: 3, strength: 1, aspect: 1.5, still: true), .zero)
        var starts: [Double] = []
        var lit = false, previous = 0.0
        for step in 0..<60_000 {
            let s = Double(step) / 1000
            let now = SkyMath.lightning(seconds: s, strength: 1, aspect: 1.5, still: false).z
            if now > previous + 0.001, !lit { starts.append(s); lit = true }
            if now < previous { lit = false }
            previous = now
        }
        XCTAssertFalse(starts.isEmpty)
        for s in starts { XCTAssertLessThanOrEqual(starts.filter { $0 >= s && $0 < s + 1 }.count, 2) }
    }

    func testRendersAtTheAskedSize() throws {
        try XCTSkipIf(SkyGPU.shared == nil, "sin Metal")
        let shot = try XCTUnwrap(SkyRenderer.render(scene: scene(.clear), size: CGSize(width: 200, height: 140), scale: 2, seconds: 40))
        XCTAssertEqual(shot.image.width, 400)
        XCTAssertEqual(shot.image.height, 280)
        let again = try XCTUnwrap(SkyRenderer.render(scene: scene(.clear), size: CGSize(width: 200, height: 140), scale: 2, seconds: 40))
        XCTAssertEqual(shot.image.dataProvider?.data, again.image.dataProvider?.data, "mismo estado e instante, misma imagen")
    }

    /// La vista de verdad, en una ventana que no se enseña.
    @MainActor func testLiveViewOnlyRunsWhenItCanBeSeen() async throws {
        let gpu = try XCTUnwrap(SkyGPU.shared)
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 580, height: 380), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = SkyMetalView(gpu: gpu)
        window.contentView = view
        view.show(scene(.clear), transition: 1.2, reduceMotion: false)
        XCTAssertTrue(view.isPaused, "tapada o sin enseñar, no anda")
        view.draw()
        XCTAssertEqual(view.framesDrawn, 0)

        view.assumesVisible = true
        view.show(scene(.clear), transition: 1.2, reduceMotion: false)
        XCTAssertFalse(view.isPaused)
        try await wait { view.loadedFiles == self.state(.clear).files }
        // Ahora anda sola, con su reloj de pantalla. Con la pantalla apagada ese reloj no late: se le dan los fotogramas a mano.
        let asleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
        func step() { if asleep { view.draw() } }
        try await wait { step(); return view.framesDrawn > 2 }

        view.show(scene(.rain), transition: 0.1, reduceMotion: false)
        try await wait { step(); return view.loadedFiles.isSuperset(of: self.state(.rain).files) }
        // Al acabar la mezcla se sueltan las de antes.
        try await wait { step(); return view.loadedFiles == self.state(.rain).files }

        view.show(scene(.rain), transition: 1.2, reduceMotion: true)
        XCTAssertTrue(view.isPaused, "con Reducir movimiento, imagen fija")
        print("Memoria gráfica con un clima a la vista: \(gpu.device.currentAllocatedSize / 1_000_000) MB en total")
        view.stop()
        window.contentView = nil
    }

    @MainActor private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition())
    }

    /// El objetivo es 8 ms por fotograma a 1160×760 a doble densidad. Aquí se escribe lo medido y se vigila un margen amplio,
    /// porque el Mac puede estar ocupado.
    func testGPUTimePerFrame() throws {
        let gpu = try XCTUnwrap(SkyGPU.shared)
        let size = CGSize(width: 1160, height: 760), W = 2320, H = 1520
        let cases: [(String, SkyScene)] = Sky.allCases.map { ("\($0) día", scene($0)) }
            + Sky.allCases.map { ("\($0) noche", scene($0, altitude: -38, minute: 1330, moon: CGPoint(x: 950, y: 200))) }
        var lines: [String] = []
        for (name, scene) in cases {
            let state = SkyMath.state(scene, size: size)
            var textures: [String: MTLTexture] = [:]
            for file in state.files { textures[file] = gpu.load(file) }
            let (lw, lh) = SkyGPU.lowSize(width: W, height: H, snow: state[.nieve])
            let low = try XCTUnwrap(gpu.makeTarget(width: lw, height: lh, format: .rgba8Unorm))
            let target = try XCTUnwrap(gpu.makeTarget(width: W, height: H, format: .bgra8Unorm))
            var times: [Double] = []
            for i in 0..<30 {
                let frame = try XCTUnwrap(SkyFrame(state, loaded: Set(textures.keys), size: size, low: SIMD2(Double(lw), Double(lh)),
                                                   full: SIMD2(Double(W), Double(H)), seconds: 2 + Double(i) / 30, still: false))
                let commands = try XCTUnwrap(gpu.queue.makeCommandBuffer())
                gpu.encode(frame, textures: textures, low: low, target: target, into: commands)
                commands.commit()
                commands.waitUntilCompleted()
                times.append((commands.gpuEndTime - commands.gpuStartTime) * 1000)
            }
            times.sort()
            lines.append(String(format: "%@ %.1f ms", name, times[15]))
            XCTAssertLessThan(times[0], 16, name)
        }
        print("GPU (mediana): " + lines.joined(separator: ", "))
    }
}
