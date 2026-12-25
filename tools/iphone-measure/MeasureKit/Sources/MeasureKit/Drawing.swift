// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreVideo
import Metal

/// The little Metal the measurements need: a moving test picture, and shrinking a decoded picture for the Proxy.
/// Every user makes its own; an instance is not shared between tasks.
final class Drawing {
    private let queue: any MTLCommandQueue
    private let luma: any MTLComputePipelineState
    private let chroma: any MTLComputePipelineState
    private let shrink: any MTLComputePipelineState
    private let cache: CVMetalTextureCache

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw MeasureError("Kein Metal auf diesem Gerät")
        }
        let library = try device.makeLibrary(source: Self.source, options: nil)
        func pipeline(_ name: String) throws -> any MTLComputePipelineState {
            guard let function = library.makeFunction(name: name) else { throw MeasureError("Metal: \(name) fehlt") }
            return try device.makeComputePipelineState(function: function)
        }
        self.queue = queue
        luma = try pipeline("testLuma")
        chroma = try pipeline("testChroma")
        shrink = try pipeline("shrink")
        var cache: CVMetalTextureCache?
        try check(CVMetalTextureCacheCreate(nil, nil, device, nil, &cache), "Metal-Texturspeicher")
        self.cache = cache!
    }

    /// The planes of a pixel buffer as textures. The CVMetalTextures have to live as long as the GPU uses them.
    struct Planes {
        let holders: [CVMetalTexture]
        let textures: [any MTLTexture]
    }

    /// Texture formats for the planes of a pixel format, nil if we have no direct match.
    static func textureFormats(_ pixelFormat: OSType) -> [MTLPixelFormat]? {
        switch pixelFormat {
        case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
             kCVPixelFormatType_422YpCbCr8BiPlanarVideoRange:
            [.r8Unorm, .rg8Unorm]
        case kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr10BiPlanarFullRange,
             kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_422YpCbCr16BiPlanarVideoRange:
            [.r16Unorm, .rg16Unorm]
        case kCVPixelFormatType_32BGRA: [.bgra8Unorm]
        case kCVPixelFormatType_4444AYpCbCr16: [.rgba16Unorm]
        default: nil
        }
    }

    func planes(of buffer: CVPixelBuffer) throws -> Planes {
        let format = CVPixelBufferGetPixelFormatType(buffer)
        guard let formats = Self.textureFormats(format) else {
            throw MeasureError("kein passendes Texturformat für \(fourCC(format))")
        }
        let planar = CVPixelBufferIsPlanar(buffer)
        let holders = try formats.enumerated().map { plane, textureFormat in
            var texture: CVMetalTexture?
            let width = planar ? CVPixelBufferGetWidthOfPlane(buffer, plane) : CVPixelBufferGetWidth(buffer)
            let height = planar ? CVPixelBufferGetHeightOfPlane(buffer, plane) : CVPixelBufferGetHeight(buffer)
            let usage = [kCVMetalTextureUsage: MTLTextureUsage([.shaderRead, .shaderWrite]).rawValue] as CFDictionary
            try check(CVMetalTextureCacheCreateTextureFromImage(
                nil, cache, buffer, usage, textureFormat, width, height, plane, &texture), "Metal-Textur")
            return texture!
        }
        return Planes(holders: holders, textures: try holders.map {
            guard let texture = CVMetalTextureGetTexture($0) else { throw MeasureError("Metal-Textur ist leer") }
            return texture
        })
    }

    /// Draws picture `frame` of the test video and waits for it.
    /// - Parameter shot: another one has other shapes, light and colours.
    func drawTestPicture(_ frame: Int, shot: Int = 0, into buffer: CVPixelBuffer) throws {
        let planes = try planes(of: buffer)
        let command = try begin()
        let size = planes.textures[0]
        for (plane, texture) in planes.textures.enumerated() {
            let parameters: [UInt32] = [
                UInt32(frame), UInt32(size.width / texture.width), UInt32(size.height / texture.height),
                texture.pixelFormat == .r8Unorm || texture.pixelFormat == .rg8Unorm ? 8 : 10, UInt32(shot),
            ]
            try encode(command, plane == 0 ? luma : chroma, [texture], size: texture) {
                $0.setBytes(parameters, length: 20, index: 0)
            }
        }
        command.commit()
        try Self.wait(for: command, planes)
    }

    /// Starts to shrink `source` to the size of `target`. `Pending.wait` returns when the picture is there.
    func startShrinking(_ source: CVPixelBuffer, into target: CVPixelBuffer) throws -> Pending {
        let from = try planes(of: source), to = try planes(of: target)
        let command = try begin()
        for (input, output) in zip(from.textures, to.textures) {
            try encode(command, shrink, [input, output], size: output) { _ in }
        }
        command.commit()
        return Pending(command: command, source: source, target: target, planes: [from, to])
    }

    /// A picture the GPU is working on, with everything that has to stay alive until then.
    struct Pending {
        fileprivate let command: any MTLCommandBuffer
        fileprivate let source: CVPixelBuffer
        let target: CVPixelBuffer
        fileprivate let planes: [Planes]

        func wait() throws { try Drawing.wait(for: command, self) }
    }

    private func begin() throws -> any MTLCommandBuffer {
        guard let command = queue.makeCommandBuffer() else { throw MeasureError("Metal nimmt keine Arbeit an") }
        return command
    }

    private func encode(
        _ command: any MTLCommandBuffer, _ pipeline: any MTLComputePipelineState, _ textures: [any MTLTexture],
        size: any MTLTexture, _ configure: (any MTLComputeCommandEncoder) -> Void
    ) throws {
        guard let encoder = command.makeComputeCommandEncoder() else {
            throw MeasureError("Metal nimmt keine Arbeit an")
        }
        encoder.setComputePipelineState(pipeline)
        for (index, texture) in textures.enumerated() { encoder.setTexture(texture, index: index) }
        configure(encoder)
        encoder.dispatchThreads(
            MTLSize(width: size.width, height: size.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, height: 8, depth: 1))
        encoder.endEncoding()
    }

    fileprivate static func wait(for command: any MTLCommandBuffer, _ keepAlive: Any) throws {
        withExtendedLifetime(keepAlive) { command.waitUntilCompleted() }
        if command.status != .completed {
            throw command.error ?? MeasureError("Metal: Zustand \(command.status.rawValue)")
        }
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Test { uint frame; uint stepX; uint stepY; uint bits; uint shot; };

    // Ten bit samples sit in the upper bits of sixteen.
    static float store(float value, uint bits) {
        return bits == 8 ? value : round(saturate(value) * 1023.0) * 64.0 / 65535.0;
    }

    static float noise(uint2 p, uint frame) {
        uint h = p.x * 374761393u + p.y * 668265263u + frame * 2246822519u;
        h = (h ^ (h >> 13)) * 1274126177u;
        return float((h ^ (h >> 16)) & 0xffffu) / 65535.0 - 0.5;
    }

    kernel void testLuma(texture2d<float, access::write> out [[texture(0)]],
                         constant Test &t [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
        float v = 0.5 + 0.22 * sin(float(p.x + 6 * t.frame) * 0.013) * cos(float(p.y) * 0.011);
        v += ((((p.x + 5 * t.frame) / 97) ^ (p.y / 83)) & 1) ? 0.08 : -0.08;
        if (t.shot) {
            uint2 block = uint2(p.x + 3 * t.frame, p.y) / (uint2(410, 530) + 90 * (t.shot % 3));
            v = 0.1 + 0.8 * (noise(block, 7919 * t.shot) + 0.5) + 0.1 * (v - 0.5);
        }
        v += 0.04 * noise(p, t.frame);
        out.write(float4(store(0.0625 + 0.855 * v, t.bits)), p);
    }

    kernel void testChroma(texture2d<float, access::write> out [[texture(0)]],
                           constant Test &t [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
        float2 q = float2(p.x * t.stepX + 4 * t.frame, p.y * t.stepY);
        float cb = 0.5 + 0.2 * sin(q.x * 0.004 + t.shot), cr = 0.5 + 0.2 * cos(q.y * 0.005 + 2 * t.shot);
        out.write(float4(store(cb, t.bits), store(cr, t.bits), 0, 0), p);
    }

    kernel void shrink(texture2d<float, access::sample> in [[texture(0)]],
                       texture2d<float, access::write> out [[texture(1)]], uint2 p [[thread_position_in_grid]]) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        out.write(in.sample(s, (float2(p) + 0.5) / float2(out.get_width(), out.get_height())), p);
    }
    """
}
