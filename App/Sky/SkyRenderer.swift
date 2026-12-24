// La parte de Metal: tuberías, fotos en la gráfica y el dibujo de un fotograma.
import AppKit
import ImageIO
import Metal
import SwiftUI

/// Lo que se crea una vez para toda la app. Nil en un Mac sin Metal o si faltan los sombreadores.
final class SkyGPU: @unchecked Sendable {
    static let shared = SkyGPU()

    let device: MTLDevice
    let queue: MTLCommandQueue
    let photos: MTLRenderPipelineState
    let finish: MTLRenderPipelineState

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeDefaultLibrary(bundle: Bundle(for: SkyGPU.self)) else { return nil }
        func pipeline(_ fragment: String, _ format: MTLPixelFormat) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "skyVertex")
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.colorAttachments[0].pixelFormat = format
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        guard let a = pipeline("skyPhotos", .rgba8Unorm), let b = pipeline("skyFinish", .bgra8Unorm) else { return nil }
        self.device = device; self.queue = queue; photos = a; finish = b
    }

    /// Descifra la WebP y la sube con sus mipmaps, con la primera fila abajo como en el original. Fuera del hilo principal en la app.
    func load(_ file: String) -> MTLTexture? {
        guard let url = Bundle(for: SkyGPU.self).url(forResource: file, withExtension: "webp"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let w = image.width, h = image.height
        // En su propio espacio de color, para que no se convierta nada.
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(h))
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead
        guard let data = context.data, let texture = device.makeTexture(descriptor: d),
              let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: data, bytesPerRow: context.bytesPerRow)
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        commands.commit()
        return texture
    }

    /// El cielo se calcula con menos puntos que la pantalla (2,3 millones como mucho); el de nieve, tan liso, con menos aún.
    static func lowSize(width: Int, height: Int, snow: Double) -> (Int, Int) {
        let k = min(1, ((snow > 0.999 ? 1.2e6 : 2.3e6) / Double(width * height)).squareRoot())
        return (max(2, Int((Double(width) * k).rounded())), max(2, Int((Double(height) * k).rounded())))
    }

    func makeTarget(width: Int, height: Int, format: MTLPixelFormat, shared: Bool = false) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = shared ? .shared : .private
        return device.makeTexture(descriptor: d)
    }

    /// Las dos pasadas: la foto en `low` y el resto en `target`.
    func encode(_ frame: SkyFrame, textures: [String: MTLTexture], low: MTLTexture, target: MTLTexture, into commands: MTLCommandBuffer) {
        func pass(_ to: MTLTexture, _ pipeline: MTLRenderPipelineState, _ uniforms: [SIMD4<Float>], _ images: [MTLTexture]) {
            let d = MTLRenderPassDescriptor()
            d.colorAttachments[0].texture = to
            d.colorAttachments[0].loadAction = .dontCare
            d.colorAttachments[0].storeAction = .store
            guard let e = commands.makeRenderCommandEncoder(descriptor: d) else { return }
            e.setRenderPipelineState(pipeline)
            uniforms.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0) }
            e.setFragmentTextures(images, range: 0..<images.count)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        var images = frame.files.compactMap { textures[$0] }
        guard let first = images.first else { return }
        while images.count < 4 { images.append(first) }
        pass(low, photos, frame.photos, images)
        pass(target, finish, frame.finish, [low])
    }
}

/// El cielo sin ventana, para `--render` y las pruebas.
enum SkyRenderer {
    /// El instante que se enseña cuando no hay movimiento.
    static let stillSeconds = 40.0

    static func image(scene: SkyScene, size: CGSize, scale: CGFloat, seconds: Double) -> CGImage {
        render(scene: scene, size: size, scale: scale, seconds: seconds)?.image ?? fallback(scene, size: size, scale: scale)
    }

    /// Con el tiempo de GPU del fotograma, en milisegundos. Nil sin Metal. Las fotos se cargan aquí mismo y se sueltan al salir.
    static func render(scene: SkyScene, size: CGSize, scale: CGFloat, seconds: Double) -> (image: CGImage, gpuMilliseconds: Double)? {
        guard let gpu = SkyGPU.shared else { return nil }
        let width = max(2, Int((size.width * scale).rounded())), height = max(2, Int((size.height * scale).rounded()))
        let state = SkyMath.state(scene, size: size)
        var textures: [String: MTLTexture] = [:]
        for file in state.files { textures[file] = gpu.load(file) }
        let (lw, lh) = SkyGPU.lowSize(width: width, height: height, snow: state[.nieve])
        guard let frame = SkyFrame(state, loaded: Set(textures.keys), size: size, low: SIMD2(Double(lw), Double(lh)),
                                   full: SIMD2(Double(width), Double(height)), seconds: seconds, still: false),
              let low = gpu.makeTarget(width: lw, height: lh, format: .rgba8Unorm),
              let target = gpu.makeTarget(width: width, height: height, format: .bgra8Unorm, shared: true),
              let commands = gpu.queue.makeCommandBuffer() else { return nil }
        gpu.encode(frame, textures: textures, low: low, target: target, into: commands)
        commands.commit()
        commands.waitUntilCompleted()
        guard commands.status == .completed else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info, provider: provider,
                                  decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return (image, (commands.gpuEndTime - commands.gpuStartTime) * 1000)
    }

    private static func fallback(_ scene: SkyScene, size: CGSize, scale: CGFloat) -> CGImage {
        let width = max(2, Int((size.width * scale).rounded())), height = max(2, Int((size.height * scale).rounded()))
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let colors = SkyFallback.colors(scene).map { CGColor(colorSpace: space, components: [$0.x, $0.y, $0.z, 1])! }
        let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height), end: .zero, options: [])
        return context.makeImage()!
    }
}
