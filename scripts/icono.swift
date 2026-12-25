// Dibuja el icono de la app: la cabeza con sus ojos asomando sobre el verde.
//   swift scripts/icono.swift [destino.icns [muestra.png]]
//   swift scripts/icono.swift --ipad [destino.png]
// Sin argumento escribe App/Resources/AppIcon.icns. Con --ipad, el cuadrado de 1024 del catálogo del iPad.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ rgb: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(rgb >> 16 & 0xff) / 255, CGFloat(rgb >> 8 & 0xff) / 255, CGFloat(rgb & 0xff) / 255, alpha])!
}

func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
}

/// Todo se dibuja en un cuadro de 1024, con el origen arriba a la izquierda.
/// `isSquare`: el iPad recorta él las esquinas, así que el verde llega a los bordes, sin sombra.
func draw(_ c: CGContext, pixels: CGFloat, isSquare: Bool = false) {
    var scale = pixels / 1024
    c.translateBy(x: 0, y: pixels)
    c.scaleBy(x: scale, y: -scale)
    if isSquare {
        // La loseta del Mac, de 824 centrada, pasa a ocupar todo el cuadro.
        c.scaleBy(x: 1024 / 824, y: 1024 / 824)
        c.translateBy(x: -100, y: -100)
        scale *= 1024 / 824
    }

    // La rejilla de macOS: 824 centrado, con sombra propia.
    let corner: CGFloat = isSquare ? 0 : 186
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: corner, cornerHeight: corner, transform: nil)
    c.saveGState()
    // La sombra va en píxeles y con la y hacia arriba: no la toca la transformación.
    c.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 28 * scale, color: color(0x000000, 0.28))
    c.addPath(tile)
    c.setFillColor(color(0x00735d))
    c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(tile)
    c.clip()
    c.drawLinearGradient(gradient([(0, color(0x07906f)), (0.5, color(0x00735d)), (1, color(0x005a49))]),
                         start: CGPoint(x: 440, y: 100), end: CGPoint(x: 584, y: 924), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.drawRadialGradient(gradient([(0, color(0x2cba96, 0.7)), (1, color(0x2cba96, 0))]),
                         startCenter: CGPoint(x: 290, y: 170), startRadius: 0, endCenter: CGPoint(x: 290, y: 170), endRadius: 560, options: [])

    // La cabeza: las proporciones de la postura «asoma».
    let w: CGFloat = 690, top: CGFloat = 318, cx: CGFloat = 512
    let rt = 0.498 * w, rb = 0.442 * w, k: CGFloat = 0.5523
    let left = cx - w / 2, right = cx + w / 2, middle = top + rt, bottom = middle + rb
    let head = CGMutablePath()
    head.move(to: CGPoint(x: cx, y: top))
    head.addCurve(to: CGPoint(x: right, y: middle), control1: CGPoint(x: cx + k * w / 2, y: top), control2: CGPoint(x: right, y: middle - k * rt))
    head.addCurve(to: CGPoint(x: cx, y: bottom), control1: CGPoint(x: right, y: middle + k * rb), control2: CGPoint(x: cx + k * w / 2, y: bottom))
    head.addCurve(to: CGPoint(x: left, y: middle), control1: CGPoint(x: cx - k * w / 2, y: bottom), control2: CGPoint(x: left, y: middle + k * rb))
    head.addCurve(to: CGPoint(x: cx, y: top), control1: CGPoint(x: left, y: middle - k * rt), control2: CGPoint(x: cx - k * w / 2, y: top))

    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -20 * scale), blur: 66 * scale, color: color(0x003228, 0.55))
    c.addPath(head)
    c.setFillColor(color(0x1b1211))
    c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(head)
    c.clip()
    let light = CGPoint(x: left + 0.4 * w, y: top)
    c.drawRadialGradient(gradient([(0, color(0x2f4a3d)), (0.36, color(0x231f1b)), (0.66, color(0x1b1211)), (1, color(0x130c0b))]),
                         startCenter: light, startRadius: 0, endCenter: light, endRadius: 0.75 * w, options: [.drawsAfterEndLocation])
    c.restoreGState()

    // Los ojos, un poco ladeados.
    let eye = 0.231 * w, separation = eye * 1.44, tilt: CGFloat = -6 * .pi / 180
    let py = top + 0.45 * w
    for side in [CGFloat(-1), 1] {
        let center = CGPoint(x: cx + side * separation / 2 * cos(tilt) + 0.02 * w, y: py + side * separation / 2 * sin(tilt))
        let oval = CGRect(x: center.x - eye * 0.47, y: center.y - eye / 2, width: eye * 0.94, height: eye)
        c.saveGState()
        c.addEllipse(in: oval)
        c.clip()
        let shine = CGPoint(x: oval.minX + oval.width * 0.54, y: oval.minY + oval.height * 0.4)
        c.drawRadialGradient(gradient([(0, color(0xfff8ec)), (0.55, color(0xfff5e4)), (1, color(0xecdcc3))]),
                             startCenter: shine, startRadius: 0, endCenter: shine, endRadius: eye * 0.68, options: [.drawsAfterEndLocation])
        c.restoreGState()
    }
    c.restoreGState()
}

func writePNG(_ image: CGImage, to file: URL) {
    let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("No he podido escribir el PNG.") }
}

if CommandLine.arguments.dropFirst().first == "--ipad" {
    let file = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "iPad/Assets.xcassets/AppIcon.appiconset/icono.png"
    // Sin canal alfa: un icono de iPad no puede tener transparencia.
    let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    draw(context, pixels: 1024, isSquare: true)
    writePNG(context.makeImage()!, to: URL(fileURLWithPath: file))
    exit(0)
}

let target = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "App/Resources/AppIcon.icns")
let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let pixels = points * factor
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(context, pixels: CGFloat(pixels))
        let file = set.appendingPathComponent("icon_\(points)x\(points)\(factor == 2 ? "@2x" : "").png")
        writePNG(context.makeImage()!, to: file)
        if pixels == 1024, CommandLine.arguments.count > 2 {
            try? FileManager.default.removeItem(atPath: CommandLine.arguments[2])
            try FileManager.default.copyItem(at: file, to: URL(fileURLWithPath: CommandLine.arguments[2]))
        }
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", target.path]
try tool.run()
tool.waitUntilExit()
try? FileManager.default.removeItem(at: set)
exit(tool.terminationStatus)
