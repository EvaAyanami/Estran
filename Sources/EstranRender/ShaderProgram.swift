import CoreGraphics
import Foundation
import Metal

public enum ShaderError: LocalizedError {
    case noGPU, noEntryPoint

    public var errorDescription: String? {
        switch self {
        case .noGPU: String(localized: "This Mac has no GPU that supports Metal")
        case .noEntryPoint: String(localized: "The shader does not define a fragment function named wallpaper")
        }
    }
}

/// Compiles wallpaper shaders at run time, the same way for built-in and third-party ones.
/// Metal keeps the result in its own disk cache, so later launches skip the compilation.
enum ShaderProgram {
    static func prepare(_ url: URL) async throws -> (pipeline: MTLRenderPipelineState, queue: MTLCommandQueue) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(maxCommandBufferCount: 3) else {
            throw ShaderError.noGPU
        }
        let source = try prelude + String(contentsOf: url, encoding: .utf8)
        let library = try await device.makeLibrary(source: source, options: nil)
        guard let vertex = library.makeFunction(name: "estranVertex"), let fragment = library.makeFunction(name: "wallpaper") else {
            throw ShaderError.noEntryPoint
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        return (try await device.makeRenderPipelineState(descriptor: descriptor), queue)
    }

    static func encode(_ frame: inout FrameUniforms, pipeline: MTLRenderPipelineState, target: MTLTexture, buffer: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// One frame as an image, for thumbnails. Returns the GPU time too, for benchmarks.
    static func snapshot(_ url: URL, width: Int, height: Int, time: Float) async throws -> (image: CGImage?, gpuSeconds: Double) {
        let (pipeline, queue) = try await prepare(url)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget]
        descriptor.storageMode = queue.device.hasUnifiedMemory ? .shared : .managed
        guard let texture = queue.device.makeTexture(descriptor: descriptor), let buffer = queue.makeCommandBuffer() else {
            throw ShaderError.noGPU
        }
        var frame = FrameUniforms(size: CGSize(width: width, height: height), time: time, pointer: .init(-1, -1))
        encode(&frame, pipeline: pipeline, target: texture, buffer: buffer)
        if !queue.device.hasUnifiedMemory, let blit = buffer.makeBlitCommandEncoder() {
            blit.synchronize(resource: texture)
            blit.endEncoding()
        }
        await withCheckedContinuation { done in
            buffer.addCompletedHandler { _ in done.resume() }
            buffer.commit()
        }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let image = CGDataProvider(data: Data(bytes) as CFData).flatMap {
            CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: [.byteOrder32Little, .init(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)],
                provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent
            )
        }
        return (image, buffer.gpuEndTime - buffer.gpuStartTime)
    }

    static let prelude = """
    #include <metal_stdlib>
    using namespace metal;

    struct Frame {
        float2 resolution;  // pixels
        float2 pointer;     // 0...1 from the top left, negative when absent
        float time;         // seconds
        float padding;
    };

    vertex float4 estranVertex(uint id [[vertex_id]]) {
        return float4(id == 1 ? 3 : -1, id == 2 ? 3 : -1, 0, 1);
    }

    static inline float hash21(float2 p) {
        float3 q = fract(float3(p.xyx) * 0.1031);
        q += dot(q, q.yzx + 33.33);
        return fract((q.x + q.y) * q.z);
    }

    static inline float2 hash22(float2 p) {
        float3 q = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
        q += dot(q, q.yzx + 33.33);
        return fract((q.xx + q.yz) * q.zy);
    }

    static inline float valueNoise(float2 p) {
        float2 i = floor(p), f = fract(p);
        f = f * f * (3 - 2 * f);
        return mix(mix(hash21(i), hash21(i + float2(1, 0)), f.x),
                   mix(hash21(i + float2(0, 1)), hash21(i + 1), f.x), f.y);
    }

    static inline float fbm(float2 p, int octaves) {
        float sum = 0, weight = 0.5;
        for (int i = 0; i < octaves; i++) {
            sum += weight * valueNoise(p);
            p = float2x2(0.8, 0.6, -0.6, 0.8) * p * 2.03;
            weight *= 0.5;
        }
        return sum;
    }

    // Breaks up the banding of slow gradients on 8-bit displays.
    static inline float4 finish(float3 color, float4 position) {
        return float4(saturate(color + (hash21(position.xy) - 0.5) / 255), 1);
    }

    #line 1
    """ + "\n"
}
