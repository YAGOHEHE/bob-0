// La lógica de cielo.js en tipos puros: de la escena a los números que leen los sombreadores.
import CoreGraphics
import Foundation
import NimbusWeather
import simd

/// Los tramos del día, por altura del sol. El orden es el de la mezcla.
enum SkyHour: CaseIterable, Sendable { case dia, dorada, ocaso, alba, azul, noche }

/// Lo que cambia la luz de un estado a otro.
enum SkyKey: CaseIterable, Sendable {
    case luz, luzR, luzCol, bruma, brumaAlto, solI, disco, solR, solCol, halo, haloCol, filtro, hz, estrellas, ciudad, vel, lluvia, nieve, cortina, bancos, rayos, luzLuna, texto
    // Lo que sale de la escena y no de la tabla.
    case solPos, solVe, solBaja, lunaPos, lunaFase, lunaD, lunaVe, viento, estrecha
}

/// Un número o un color.
struct SkyValue: Equatable, Sendable, ExpressibleByFloatLiteral, ExpressibleByArrayLiteral {
    var v: SIMD3<Double>
    init(_ x: Double) { v = SIMD3(x, 0, 0) }
    init(_ x: SIMD3<Double>) { v = x }
    init(floatLiteral value: Double) { self.init(value) }
    init(arrayLiteral e: Double...) { v = SIMD3(e[0], e.count > 1 ? e[1] : 0, e.count > 2 ? e[2] : 0) }
    var x: Double { v.x }
}

typealias SkyLight = [SkyKey: SkyValue]

/// El revelado de una foto: multiplica arriba y abajo por canal; `rev` es contraste, saturación, umbral de azul y cruce.
struct SkyGrade: Equatable, Sendable {
    var photo: String
    var top: SIMD3<Double>, bottom: SIMD3<Double>
    var rev: SIMD4<Double>
    init(_ photo: String, _ top: SIMD3<Double>, _ bottom: SIMD3<Double>, _ rev: SIMD4<Double>) { self.photo = photo; self.top = top; self.bottom = bottom; self.rev = rev }
}

struct SkyClimate: Sendable {
    var hours: [SkyHour: SkyGrade]
    var common: SkyLight
    var perHour: [SkyHour: SkyLight]
    var moon: Double?
    var moonThroughCloud: Double?
}

enum SkyTable {}

/// Una foto dentro de la mezcla. `name` es el lógico; el archivo puede ser su espejo.
struct SkyLayer: Equatable, Sendable {
    var name: String
    var weight: Double
    var top: SIMD3<Double>, bottom: SIMD3<Double>
    var rev: SIMD4<Double>
    var file: String { SkyTable.mirrors[name] ?? name }
}

/// Un estado del cielo ya en números: se puede mezclar con otro.
struct SkyState: Equatable, Sendable {
    var layers: [SkyLayer]
    var num: SkyLight
    subscript(_ k: SkyKey) -> Double { num[k]?.x ?? 0 }
    subscript(vector k: SkyKey) -> SIMD3<Double> { num[k]?.v ?? .zero }
    var files: Set<String> { Set(layers.map(\.file)) }
    var usesDarkInk: Bool { self[.texto] > SkyTable.darkInkThreshold }
}

enum SkyMath {
    static func clamp(_ x: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, x)) }
    static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = clamp((x - a) / (b - a)); return t * t * (3 - 2 * t) }

    /// Pesos por altura del sol; con nubes cerradas (`slow`) la noche entra más despacio.
    static func hours(altitude: Double, evening: Bool, slow: Bool) -> [SkyHour: Double] {
        let day = smooth(17, 27, altitude)
        let night = 1 - (slow ? smooth(-17, -9, altitude) : smooth(-15, -8, altitude))
        let blue = (slow ? smooth(-1.5, -9, altitude) : smooth(-2.5, -7.5, altitude)) * (1 - night)
        let gold = smooth(4, 12, altitude) * (1 - day)
        return [.dia: day, .dorada: gold, evening ? .ocaso : .alba: max(0, 1 - day - gold - blue - night), .azul: blue, .noche: night]
    }

    /// Sin viento medido (0) se usa el de cada clima en el prototipo, para que el cielo no se quede quieto.
    static func wind(_ wind: Double, _ sky: Sky) -> Double {
        if wind != 0 { return clamp(wind, -1, 1) }
        return switch sky {
        case .clear: 0.15
        case .partlyCloudy, .cloudy: 0.3
        case .rain: 0.4
        case .storm: 0.7
        case .fog: 0.1
        case .snow: 0.25
        }
    }

    static func state(_ scene: SkyScene, size: CGSize) -> SkyState {
        let climate = SkyTable.climate(scene.sky)
        let altitude = scene.sunAltitude, evening = scene.minute >= 770
        let weights = hours(altitude: altitude, evening: evening, slow: scene.sky != .partlyCloudy && scene.sky != .clear)
        var layers: [SkyLayer] = []
        var num: SkyLight = [:]
        for hour in SkyHour.allCases {
            guard let w = weights[hour], w > 0 else { continue }
            if w >= 0.001, let g = climate.hours[hour] {
                if let i = layers.firstIndex(where: { $0.name == g.photo }) {
                    let k = w / (layers[i].weight + w)
                    layers[i].top = simd_mix(layers[i].top, g.top, SIMD3(repeating: k))
                    layers[i].bottom = simd_mix(layers[i].bottom, g.bottom, SIMD3(repeating: k))
                    layers[i].rev = simd_mix(layers[i].rev, g.rev, SIMD4(repeating: k))
                    layers[i].weight += w
                } else {
                    layers.append(SkyLayer(name: g.photo, weight: w, top: g.top, bottom: g.bottom, rev: g.rev))
                }
            }
            var base = SkyTable.light[hour] ?? [:]
            base.merge(climate.common) { $1 }
            base.merge(climate.perHour[hour] ?? [:]) { $1 }
            for (k, x) in base { num[k, default: SkyValue(0)].v += x.v * w }
        }
        let W = max(1, Double(size.width)), H = max(1, Double(size.height))
        let low = smooth(-5, -0.5, altitude)
        num[.solPos] = SkyValue(SIMD3(Double(scene.sun.x) / H, 1 - Double(scene.sun.y) / H, 0))
        num[.solVe] = SkyValue(smooth(-2.2, 0.6, altitude))
        num[.solBaja] = SkyValue(low)
        num[.lunaPos] = SkyValue(scene.moon.map { SIMD3(Double($0.x) / H, 1 - Double($0.y) / H, 0) } ?? SIMD3(W / H * 0.85, 0.3, 0))
        num[.lunaFase] = SkyValue(scene.moonPhase)
        num[.lunaD] = SkyValue(climate.moonThroughCloud ?? 1)
        // Tras las nubes, la luna solo se nota de noche.
        let moonSeen = scene.moon == nil ? 0 : (climate.moonThroughCloud == nil ? smooth(-1, -9, altitude) : smooth(-7, -15, altitude)) * (climate.moon ?? 1)
        num[.lunaVe] = SkyValue(moonSeen)
        num[.viento] = SkyValue(wind(scene.wind, scene.sky))
        num[.estrecha] = SkyValue(scene.sky == .clear || scene.sky == .partlyCloudy ? 1 : 0)
        return SkyState(layers: layers, num: num)
    }

    static func mix(_ a: SkyState, _ b: SkyState, _ k: Double) -> SkyState {
        if k >= 1 { return b }
        var layers: [SkyLayer] = []
        for var p in a.layers {
            if let q = b.layers.first(where: { $0.name == p.name }) {
                p.weight += (q.weight - p.weight) * k
                p.top = simd_mix(p.top, q.top, SIMD3(repeating: k))
                p.bottom = simd_mix(p.bottom, q.bottom, SIMD3(repeating: k))
                p.rev = simd_mix(p.rev, q.rev, SIMD4(repeating: k))
            } else {
                p.weight *= 1 - k
                // Al arrastrar se encadenan mezclas: las que ya no se ven se sueltan.
                if p.weight < 0.02 { continue }
            }
            layers.append(p)
        }
        for var q in b.layers where !a.layers.contains(where: { $0.name == q.name }) {
            q.weight *= k
            layers.append(q)
        }
        var num: SkyLight = [:]
        for (key, y) in b.num {
            num[key] = a.num[key].map { SkyValue(simd_mix($0.v, y.v, SIMD3(repeating: k))) } ?? y
        }
        return SkyState(layers: layers, num: num)
    }

    /// Ventanas de 1,7 s con dos destellos como mucho, separados más de medio segundo. Devuelve x, y, intensidad y semilla.
    static func lightning(seconds s: Double, strength f: Double, aspect: Double, still: Bool) -> SIMD4<Double> {
        if still || f < 0.01 { return .zero }
        func ha(_ n: Double) -> Double { let x = sin(n * 127.1 + 11.7) * 43758.5453; return x - floor(x) }
        let i = floor(s / 1.7), u = s - i * 1.7
        if ha(i) > 0.5 { return .zero }
        let a = 0.05 + 0.2 * ha(i + 9), twice = ha(i + 33) > 0.45
        func pulse(_ d: Double) -> Double { d < 0 ? 0 : min(1, d / 0.035) * exp(-d / 0.16) }
        let intensity = pulse(u - a) * (0.6 + 0.6 * ha(i + 5)) + (twice ? pulse(u - a - 0.62) * 0.8 : 0)
        return SIMD4(aspect * (0.12 + 0.8 * ha(i + 3)), 0.42 + 0.35 * ha(i + 7), intensity * f, i.truncatingRemainder(dividingBy: 50))
    }
}

/// Lo que se le pasa a la GPU en un fotograma. La disposición es la de `PhotoUniforms` y `FinishUniforms`.
struct SkyFrame: Equatable {
    var photos: [SIMD4<Float>]
    var finish: [SIMD4<Float>]
    /// Los archivos de las cuatro texturas, en orden.
    var files: [String]

    private static func f(_ x: Double, _ y: Double = 0, _ z: Double = 0, _ w: Double = 0) -> SIMD4<Float> { SIMD4(Float(x), Float(y), Float(z), Float(w)) }
    private static func f(_ v: SIMD3<Double>, _ w: Double = 0) -> SIMD4<Float> { f(v.x, v.y, v.z, w) }

    /// Nil si ninguna de sus fotos está cargada. `size` en puntos; `low` es la textura intermedia y `full` el destino, en píxeles.
    init?(_ v: SkyState, loaded: Set<String>, size: CGSize, low: SIMD2<Double>, full: SIMD2<Double>, seconds s: Double, still: Bool) {
        let asp = Double(max(1, size.width) / max(1, size.height))
        var ls = v.layers.enumerated().filter { loaded.contains($0.element.file) }
            .sorted { $0.element.weight != $1.element.weight ? $0.element.weight > $1.element.weight : $0.offset < $1.offset }
            .map(\.element)
        // Si hay más fotos de las que caben, entran y salen desde cero, sin saltos.
        let spare = ls.count > 4 ? ls[4].weight : 0
        ls = Array(ls.prefix(4))
        guard !ls.isEmpty else { return nil }
        var total = ls.reduce(0) { $0 + $1.weight - spare }
        if total == 0 { total = 1 }
        let fine = max(v[.bancos], v[.nieve])
        let exposure = 1 - (v[.bancos] * 0.34 + v[.nieve] * 0.18) * max(0, 1 - asp)
        // Cámara: horizonte al 86 % y la foto siempre cubre el ancho.
        let hz = v[.hz], scale = max((1 - hz) / 0.9, asp / 1.40)
        let sunPos = v[vector: .solPos], moonPos = v[vector: .lunaPos]
        var peso = SIMD4<Float>.zero, desX = SIMD4<Float>.zero, esp = SIMD4<Float>(repeating: 1), arb = SIMD4<Float>(repeating: 1)
        var top = [SIMD4<Float>](repeating: .zero, count: 4), bottom = top, rev = top
        for (i, l) in ls.enumerated() {
            if SkyTable.mirrors[l.name] != nil { esp[i] = -1 }
            arb[i] = Float(SkyTable.trees[l.file] ?? 1)
            peso[i] = Float((l.weight - spare) / total)
            top[i] = Self.f(l.top * exposure)
            bottom[i] = Self.f(l.bottom * exposure)
            rev[i] = Self.f(l.rev.x, l.rev.y, l.rev.z, l.rev.w)
            // Si la ventana es estrecha, encuadra hacia la luz de la foto.
            let free = max(0, 0.5 - asp / scale / 1.534 / 2 - 0.03)
            if let sx = SkyTable.sunX[l.name] { desX[i] = Float(SkyMath.clamp(sx - 0.5 - (sunPos.x - asp / 2) / scale / 1.534, -free, free)) }
        }
        let byMoon = v[.lunaVe] > 0.01 && v[.solBaja] < 0.5
        let lp = byMoon ? moonPos : sunPos
        let est = 1 - fine * 0.9 * max(0, 1 - asp)
        let wind = v[.viento]
        // En ventanas más altas que anchas el texto cae sobre lo más claro de despejado y claros: algo más de filtro, solo de día.
        let filtro = v[.filtro] * (1 - 0.52 * v[.estrecha] * max(0, 1 - asp) * SkyMath.clamp((1 - v[.filtro]) / 0.28))
        let flash = SkyMath.lightning(seconds: s, strength: v[.rayos], aspect: asp, still: still)
        photos = [peso, desX, esp, arb] + top + bottom + rev + [
            Self.f(scale, hz),
            Self.f(asp, 1, low.x, low.y),
            Self.f(s, wind * v[.vel], abs(wind) * v[.vel] * 0.35, fine),
            Self.f(lp.x, lp.y, v[.luzR] * est, byMoon ? v[.lunaVe] * v[.luzLuna] : v[.luz] * est),
            Self.f(byMoon ? SIMD3(0.75, 0.88, 1.1) : v[vector: .luzCol]),
            Self.f(v[vector: .bruma], v[.brumaAlto]),
            Self.f(flash.x, flash.y, flash.z, flash.w),
            Self.f(v[.cortina], v[.bancos]),
        ]
        finish = [
            Self.f(asp, 1, full.x, full.y),
            Self.f(s, scale, hz, v[.disco]),
            Self.f(sunPos.x, sunPos.y, v[.solR] * min(1, 0.35 + asp * 0.6), 0.024),
            Self.f(v[vector: .solCol], v[.solI] * v[.solVe]),
            Self.f(v[vector: .haloCol], v[.halo] * v[.solBaja]),
            Self.f(moonPos.x, moonPos.y, v[.lunaFase], v[.lunaVe]),
            Self.f(0.42, 0.50, filtro, 0.62),
            Self.f(v[.lunaD], v[.estrellas], v[.ciudad], v[.lluvia]),
            Self.f(v[.nieve], -wind * 0.22, 0.013),
        ]
        files = ls.map(\.file)
    }
}

/// El paso de un estado a otro. Si falta una foto se sigue viendo lo de antes, con el sol ya en su sitio, y la mezcla empieza cuando llega.
struct SkyTransition {
    private var from: SkyState?
    private(set) var to: SkyState?
    private var duration = 0.0, start: Double?
    private var waiting: (state: SkyState, duration: Double)?

    var target: SkyState? { waiting?.state ?? to }
    var isMoving: Bool { from != nil }
    /// Los archivos que hacen falta para lo que se ve y para a donde se va.
    var files: Set<String> { (from?.files ?? []).union(to?.files ?? []).union(waiting?.state.files ?? []) }

    mutating func set(_ state: SkyState, duration seconds: Double, loaded: Set<String>, now: Double) {
        if state.files.isSubset(of: loaded) { waiting = nil; apply(state, seconds, now: now); return }
        to?.num[.solPos] = state.num[.solPos]
        to?.num[.lunaPos] = state.num[.lunaPos]
        waiting = (state, seconds)
    }

    /// La ventana ha cambiado de tamaño: cambian los números, no el paso que estuviera en marcha.
    mutating func resize(_ state: SkyState) {
        if waiting != nil { waiting?.state = state } else if to != nil { to = state }
    }

    /// Llamar cuando llega una foto.
    mutating func arrived(loaded: Set<String>, now: Double) {
        guard let w = waiting, w.state.files.isSubset(of: loaded) else { return }
        waiting = nil
        apply(w.state, to == nil || w.duration <= 0 ? 0 : max(w.duration, 0.35), now: now)
    }

    mutating func current(now: Double) -> SkyState? {
        guard let a = from, let b = to, duration > 0 else { return to }
        let t0 = start ?? now
        start = t0
        let k = SkyMath.clamp((now - t0) / duration)
        if k >= 1 { from = nil; return b }
        return SkyMath.mix(a, b, k * k * (3 - 2 * k))
    }

    private mutating func apply(_ state: SkyState, _ seconds: Double, now: Double) {
        if to == nil || seconds <= 0 { from = nil; duration = 0 } else { from = current(now: now); duration = seconds }
        start = from == nil ? nil : now
        to = state
    }
}
