import SwiftUI

/// Los colores del personaje, sacados del cuerpo y del ojo del tema como en el prototipo (mezclas en oklab).
struct PersonaPalette: Equatable {
    struct RGB: Equatable {
        var r, g, b: Double
        var a = 1.0
        init(_ hex: UInt32, alpha: Double = 1) {
            r = Double(hex >> 16 & 255) / 255; g = Double(hex >> 8 & 255) / 255; b = Double(hex & 255) / 255; a = alpha
        }
        init(r: Double, g: Double, b: Double, a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }
        var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
        func opacity(_ alpha: Double) -> RGB { RGB(r: r, g: g, b: b, a: alpha) }

        /// `color-mix(in oklab, self, other k)`, para colores opacos.
        func mixed(_ other: RGB, _ k: Double) -> RGB {
            let p = oklab, q = other.oklab
            return RGB(oklab: (p.0 + (q.0 - p.0) * k, p.1 + (q.1 - p.1) * k, p.2 + (q.2 - p.2) * k), alpha: a + (other.a - a) * k)
        }

        private var oklab: (Double, Double, Double) {
            func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            let lr = linear(r), lg = linear(g), lb = linear(b)
            let l = cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb)
            let m = cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb)
            let s = cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb)
            return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                    1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                    0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
        }

        private init(oklab c: (Double, Double, Double), alpha: Double) {
            let l = pow(c.0 + 0.3963377774 * c.1 + 0.2158037573 * c.2, 3)
            let m = pow(c.0 - 0.1055613458 * c.1 - 0.0638541728 * c.2, 3)
            let s = pow(c.0 - 0.0894841775 * c.1 - 1.2914855480 * c.2, 3)
            func gamma(_ v: Double) -> Double {
                let x = min(1, max(0, v))
                return x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055
            }
            r = gamma(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s)
            g = gamma(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s)
            b = gamma(-0.0041960863 * l - 0.7034186168 * m + 1.6996226761 * s)
            a = alpha
        }
    }

    var body, light, deep, rim, shadow, lidTop, lidMiddle, lidBottom, eye, eyeEdge: RGB
    /// Los párpados ya van apagados: que no se apaguen otra vez.
    private(set) var isSoft = false

    /// `tint`: el reflejo del cielo en el Tiempo.
    init(body: RGB, eye: RGB, isLight: Bool, tint: RGB? = nil) {
        let glow = RGB(isLight ? 0xaebeff : 0x10b08c)
        // En el Tiempo los párpados reflejan el cielo, como el resto del cuerpo.
        let lidGlow = tint ?? RGB(isLight ? 0xaebeff : 0x35c3a1)
        self.body = body
        self.eye = eye
        light = body.mixed(tint ?? glow, 0.27)
        deep = body.mixed(RGB(0x000000), isLight ? 0.12 : 0.16)
        rim = tint.map { body.mixed($0, 0.52) } ?? body.mixed(RGB(isLight ? 0xd5deff : 0x8fe6cd), isLight ? 0.28 : 0.34)
        shadow = tint != nil ? RGB(0x06101e, alpha: 0.38) : isLight ? RGB(0x34468c, alpha: 0.42) : RGB(0x003228, alpha: 0.42)
        lidTop = body.mixed(lidGlow, 0.34)
        lidMiddle = body.mixed(lidGlow, 0.2)
        lidBottom = body.mixed(body.mixed(lidGlow, 0.2), 0.45)
        eyeEdge = RGB(isLight ? 0xdbe4fa : 0xecdcc3)
    }

    /// Los párpados más apagados: con los ojos muy grandes y a media asta pesarían demasiado (dibujo 24 del iPad).
    func softLids() -> PersonaPalette {
        var soft = self
        soft.lidTop = body.mixed(lidTop, 0.5)
        soft.lidMiddle = body.mixed(lidMiddle, 0.45)
        soft.lidBottom = body.mixed(soft.lidMiddle, 0.45)
        soft.isSoft = true
        return soft
    }

    init(theme: Theme, tint: Color?, environment: EnvironmentValues) {
        func rgb(_ color: Color) -> RGB {
            let c = color.resolve(in: environment)
            return RGB(r: Double(c.red), g: Double(c.green), b: Double(c.blue))
        }
        self.init(body: rgb(theme.body), eye: rgb(theme.eye), isLight: theme.isLight, tint: tint.map(rgb))
    }
}
