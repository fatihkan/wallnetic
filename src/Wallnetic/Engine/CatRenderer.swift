import CoreGraphics
import Foundation
import Metal
import os

/// Where the companions get the cat's pictures from. The layers ask for
/// pictures and never draw: tests give them a source that needs no GPU.
protocol CatFrameSource: AnyObject {
    /// A picture that was drawn before and is still kept.
    func picture(_ frame: CatFrame) -> CGImage?

    /// Draws the pictures of `frames` that are not kept and hands all of
    /// them to `completion` on the main thread; a picture that could not be
    /// drawn is left out. Called on the main thread. With every picture
    /// kept, `completion` runs before this returns.
    @discardableResult
    func draw(_ frames: [CatFrame], urgent: Bool, completion: @escaping ([CatFrame: CGImage]) -> Void) -> CatDrawing
}

/// Pictures that are being drawn. Cancelled, their completion never runs.
final class CatDrawing {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

/// Draws the cat's pictures with Metal, off screen and off the main thread
/// (#370, #371). A picture is drawn once for a pose, a coat and a size and
/// then kept: a companion that stands still costs no drawing at all, and
/// one that walks only shows pictures that exist.
///
/// Every pixel is the mean of several samples of `CatShader`. A picture is
/// drawn in tiles, so that no single piece of work holds the GPU for long
/// while a wallpaper plays.
final class CatRenderer: CatFrameSource {
    /// Nil on a Mac without a Metal device; the companions then stay empty.
    static let shared: CatRenderer? = MTLCreateSystemDefaultDevice().map { CatRenderer(device: $0) }

    /// The side of a tile, in pixels of the picture.
    private static let tile = 256

    private struct Tools {
        let queue: MTLCommandQueue
        let cat: MTLRenderPipelineState
        let reduce: MTLRenderPipelineState
    }

    private final class Key: NSObject {
        let frame: CatFrame

        init(_ frame: CatFrame) { self.frame = frame }

        override var hash: Int { frame.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? Key)?.frame == frame }
    }

    private let device: MTLDevice
    /// The samples along one side of a pixel.
    let samples: Int
    private let lock = NSLock()
    private var tools: Tools?
    private var isUnusable = false
    private let kept = NSCache<Key, CGImage>()
    /// The eyes and the picture a cat shows now go first; the steps of a
    /// walk wait behind each other.
    private let urgentWork = DispatchQueue(label: "com.wallnetic.cat.urgent", qos: .userInitiated)
    private let work = DispatchQueue(label: "com.wallnetic.cat.pictures", qos: .utility)

    init(device: MTLDevice) {
        self.device = device
        // An integrated GPU draws four samples for a pixel, the others nine.
        samples = device.isLowPower ? 2 : 3
        kept.totalCostLimit = 96 << 20
    }

    // MARK: - CatFrameSource

    func picture(_ frame: CatFrame) -> CGImage? {
        kept.object(forKey: Key(frame))
    }

    @discardableResult
    func draw(_ frames: [CatFrame], urgent: Bool, completion: @escaping ([CatFrame: CGImage]) -> Void) -> CatDrawing {
        let drawing = CatDrawing()
        var found: [CatFrame: CGImage] = [:]
        var missing: [CatFrame] = []
        for frame in frames {
            if let image = picture(frame) {
                found[frame] = image
            } else if !missing.contains(frame) {
                missing.append(frame)
            }
        }
        guard !missing.isEmpty else {
            completion(found)
            return drawing
        }
        let ready = found
        (urgent ? urgentWork : work).async { [weak self] in
            var found = ready
            for frame in missing {
                guard let self, !drawing.isCancelled else { return }
                if let image = self.picture(frame) ?? self.render(frame) { found[frame] = image }
            }
            DispatchQueue.main.async {
                if !drawing.isCancelled { completion(found) }
            }
        }
        return drawing
    }

    // MARK: - Drawing

    /// Draws one picture and keeps it. Safe on any thread; it waits for the
    /// GPU, so not for the main thread.
    func render(_ frame: CatFrame) -> CGImage? {
        guard let image = render(CatModel.scene(for: frame)) else { return nil }
        kept.setObject(image, forKey: Key(frame), cost: image.bytesPerRow * image.height)
        return image
    }

    /// Whether this Mac's GPU takes the shader. Compiles it when that has
    /// not happened yet.
    var isUsable: Bool { makeTools() != nil }

    private func makeTools() -> Tools? {
        lock.lock()
        defer { lock.unlock() }
        if let tools { return tools }
        guard !isUnusable else { return nil }
        do {
            let library = try device.makeLibrary(source: CatShader.source, options: nil)
            let cat = MTLRenderPipelineDescriptor()
            cat.vertexFunction = library.makeFunction(name: "catVertex")
            cat.fragmentFunction = library.makeFunction(name: "catFragment")
            cat.colorAttachments[0].pixelFormat = .rgba8Unorm
            let reduce = MTLRenderPipelineDescriptor()
            reduce.vertexFunction = library.makeFunction(name: "catVertex")
            reduce.fragmentFunction = library.makeFunction(name: "reduceFragment")
            reduce.colorAttachments[0].pixelFormat = .bgra8Unorm
            guard let queue = device.makeCommandQueue() else {
                isUnusable = true
                return nil
            }
            let made = Tools(queue: queue, cat: try device.makeRenderPipelineState(descriptor: cat),
                             reduce: try device.makeRenderPipelineState(descriptor: reduce))
            tools = made
            return made
        } catch {
            isUnusable = true
            Log.app.error("Companion: Metal cannot draw the cat: \(error.localizedDescription)")
            return nil
        }
    }

    /// Draws a scene's piece: every tile first as samples, then as the
    /// means of its samples into the picture.
    func render(_ scene: CatModel.Scene) -> CGImage? {
        let width = scene.piece.width, height = scene.piece.height
        guard width > 0, height > 0, let tools = makeTools() else { return nil }
        let tile = Self.tile

        let pictureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        pictureDescriptor.usage = [.renderTarget]
        // Only a GPU that shares the Mac's memory can be read without a copy.
        pictureDescriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        let sampleDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: min(tile, width) * samples, height: min(tile, height) * samples,
            mipmapped: false)
        sampleDescriptor.usage = [.renderTarget, .shaderRead]
        sampleDescriptor.storageMode = .private
        guard let picture = device.makeTexture(descriptor: pictureDescriptor),
              let sampled = device.makeTexture(descriptor: sampleDescriptor) else { return nil }

        var values = CatShader.values(for: scene, samples: samples, pieceX: scene.piece.x, pieceY: scene.piece.y)
        var buffers: [MTLCommandBuffer] = []
        for y in stride(from: 0, to: height, by: tile) {
            for x in stride(from: 0, to: width, by: tile) {
                let tileWidth = min(tile, width - x), tileHeight = min(tile, height - y)
                guard let commands = tools.queue.makeCommandBuffer() else { return nil }

                let sampling = MTLRenderPassDescriptor()
                sampling.colorAttachments[0].texture = sampled
                sampling.colorAttachments[0].loadAction = .clear
                sampling.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
                sampling.colorAttachments[0].storeAction = .store
                guard let sampler = commands.makeRenderCommandEncoder(descriptor: sampling) else { return nil }
                sampler.setRenderPipelineState(tools.cat)
                sampler.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(tileWidth * samples),
                                                height: Double(tileHeight * samples), znear: 0, zfar: 1))
                sampler.setScissorRect(MTLScissorRect(x: 0, y: 0, width: tileWidth * samples,
                                                      height: tileHeight * samples))
                values[0].z = Float((scene.piece.x + x) * samples)
                values[0].w = Float((scene.piece.y + y) * samples)
                values.withUnsafeBytes { sampler.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0) }
                sampler.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                sampler.endEncoding()

                let reducing = MTLRenderPassDescriptor()
                reducing.colorAttachments[0].texture = picture
                reducing.colorAttachments[0].loadAction = buffers.isEmpty ? .clear : .load
                reducing.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
                reducing.colorAttachments[0].storeAction = .store
                guard let reducer = commands.makeRenderCommandEncoder(descriptor: reducing) else { return nil }
                reducer.setRenderPipelineState(tools.reduce)
                reducer.setViewport(MTLViewport(originX: Double(x), originY: Double(y), width: Double(tileWidth),
                                                height: Double(tileHeight), znear: 0, zfar: 1))
                reducer.setScissorRect(MTLScissorRect(x: x, y: y, width: tileWidth, height: tileHeight))
                reducer.setFragmentTexture(sampled, index: 0)
                var piece = SIMD4<Float>(Float(x), Float(y), Float(samples), 0)
                reducer.setFragmentBytes(&piece, length: MemoryLayout<SIMD4<Float>>.size, index: 0)
                reducer.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                reducer.endEncoding()

                commands.commit()
                buffers.append(commands)
            }
        }
        if picture.storageMode == .managed {
            guard let commands = tools.queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else {
                return nil
            }
            blit.synchronize(resource: picture)
            blit.endEncoding()
            commands.commit()
            buffers.append(commands)
        }
        // They finish in the order they were sent.
        buffers.last?.waitUntilCompleted()
        guard buffers.allSatisfy({ $0.status == .completed }) else {
            Log.app.error("Companion: the GPU did not finish a picture of the cat")
            return nil
        }

        let bytesPerRow = width * 4
        var bytes = Data(count: bytesPerRow * height)
        bytes.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            picture.getBytes(base, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, width, height),
                             mipmapLevel: 0)
        }
        // The shader's colours are sRGB's, times the opacity; BGRA is what
        // the window server composites as it is.
        guard let provider = CGDataProvider(data: bytes as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let layout = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: layout), provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}
