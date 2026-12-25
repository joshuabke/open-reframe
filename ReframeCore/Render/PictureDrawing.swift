// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreVideo
import Foundation
import Metal
import Synchronization

enum DrawingError: Error {
    case noMetal
    /// Not one of the formats `PlaneFormat` knows, or no texture for it.
    case pixelFormat(OSType)
}

/// The one drawing routine: a Crop of a stored picture, turned for display, in the size of the target buffer.
///
/// Brightness and colour are scaled each from its own sample positions and are never turned into RGB, so the values keep
/// their meaning and their tags. Only HDR that has to fit into 8 bit becomes Rec.709, after scaling, and a picture for
/// the screen becomes RGB, with the same primaries and curve.
///
/// Every user makes its own. `draw` blocks until the picture is there, `start` does not.
final class PictureDrawing {
    /// Tags of what is drawn.
    let tags: ColorTags
    var device: any MTLDevice { kernels.device }

    private let facts: SourceFacts
    /// Nil for the screen.
    private let target: PlaneFormat?
    private let becomesRec709: Bool
    /// Pictures that become much smaller are halved on the way in.
    private let isQuick: Bool

    private let kernels: Kernels
    private let queue: any MTLCommandQueue
    private let cache: CVMetalTextureCache
    /// Kept from picture to picture: a still Shot needs the same weights again, and all have the same size.
    private var axes: [Int: Axis] = [:]
    private var scaled: [Int: any MTLTexture] = [:]

    /// - Parameter facts: of the Source the pictures come from.
    /// - Parameter pixelFormat: of the buffers to draw into.
    /// - Parameter isQuick: a third of the work for a picture that shrinks to two fifths or less. The filter then sees the
    ///   mean of two samples instead of each, which the GPU gives for nothing. For the Proxy, not for an export.
    convenience init(_ facts: SourceFacts, to pixelFormat: OSType, isQuick: Bool = false) throws {
        guard let target = PlaneFormat(pixelFormat) else { throw DrawingError.pixelFormat(pixelFormat) }
        try self.init(facts, target, isQuick: isQuick)
    }

    /// For the screen. HDR has to be Rec.709 already, as in the Proxy.
    /// - Parameter facts: of the Proxy.
    convenience init(forScreen facts: SourceFacts) throws { try self.init(facts, nil, isQuick: false) }

    private init(_ facts: SourceFacts, _ target: PlaneFormat?, isQuick: Bool) throws {
        (self.facts, self.target, self.isQuick) = (facts, target, isQuick)
        becomesRec709 = facts.colorTags.isHDR && target?.depth == 8
        tags = becomesRec709 ? .rec709 : facts.colorTags

        kernels = try Kernels.shared()
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, kernels.device, nil, &cache)
        guard let queue = kernels.device.makeCommandQueue(), let cache else { throw DrawingError.noMetal }
        (self.queue, self.cache) = (queue, cache)
    }

    /// Compiled once, but tried again if it fails. Metal allows these to be used from everywhere.
    private struct Kernels: @unchecked Sendable {
        let device: any MTLDevice
        let across: any MTLComputePipelineState
        let acrossQuick: any MTLComputePipelineState
        let finishPlane: any MTLComputePipelineState
        let finishRec709: any MTLComputePipelineState
        let finishScreen: any MTLComputePipelineState

        private static let compiled = Mutex<Kernels?>(nil)

        static func shared() throws -> Kernels {
            try compiled.withLock { kept in
                let kernels = try kept ?? Kernels()
                kept = kernels
                return kernels
            }
        }

        private init() throws {
            guard let device = MTLCreateSystemDefaultDevice() else { throw DrawingError.noMetal }
            let library = try device.makeLibrary(source: shaders, options: nil)
            let pipeline = { (name: String) in
                guard let function = library.makeFunction(name: name) else { throw DrawingError.noMetal }
                return try device.makeComputePipelineState(function: function)
            }
            self.device = device
            across = try pipeline("across")
            acrossQuick = try pipeline("acrossQuick")
            finishPlane = try pipeline("finishPlane")
            finishRec709 = try pipeline("finishRec709")
            finishScreen = try pipeline("finishScreen")
        }
    }

    /// A picture the GPU is at work on. Everything it needs stays alive until then, also if nobody waits.
    struct Pending: @unchecked Sendable {
        fileprivate let command: any MTLCommandBuffer

        /// Blocks until the picture is there.
        func wait() throws {
            command.waitUntilCompleted()
            guard command.status == .completed else { throw command.error ?? DrawingError.noMetal }
        }

        /// How long the GPU worked on it, once it is there.
        var seconds: Double { command.gpuEndTime - command.gpuStartTime }
    }

    /// - Parameter picture: as the decoder hands it out.
    /// - Parameter crop: in the displayed picture. It fills `result`.
    func draw(_ picture: CVPixelBuffer, _ crop: Crop, into result: CVPixelBuffer) throws { try start(picture, crop, into: result).wait() }

    /// The same without waiting. The next picture can be started at once: the GPU draws them one after the other.
    /// - Parameter next: draws the whole result once more into another buffer, in the same go.
    func start(
        _ picture: CVPixelBuffer, _ crop: Crop, into result: CVPixelBuffer, then next: (drawing: PictureDrawing, result: CVPixelBuffer)? = nil
    ) throws -> Pending {
        try commit { encoder in
            let stored = try planes(of: picture)
            let drawn = try encode(encoder, picture, stored, crop, into: result)
            guard let next else { return stored + drawn }
            // Read through the textures it was written to, so Metal knows that one depends on the other.
            return try stored + drawn + next.drawing.encode(encoder, result, drawn, Crop(cx: 0.5, cy: 0.5, w: 1, h: 1), into: next.result)
        }
    }

    /// Gives back the planes of the result.
    private func encode(
        _ encoder: any MTLComputeCommandEncoder, _ picture: CVPixelBuffer, _ from: [Plane], _ crop: Crop, into result: CVPixelBuffer
    ) throws -> [Plane] {
        guard target != nil else { throw DrawingError.pixelFormat(CVPixelBufferGetPixelFormatType(result)) }
        let planes = try planes(of: result)
        mark(result, like: picture)
        try encode(encoder, picture, from, crop, into: planes.map(\.texture), width: CVPixelBufferGetWidth(result), height: CVPixelBufferGetHeight(result))
        return planes
    }

    /// Fills a texture for the screen with the values of `tags` as RGB.
    func draw(_ picture: CVPixelBuffer, _ crop: Crop, onto screen: any MTLTexture) throws {
        try commit { encoder in
            let stored = try planes(of: picture)
            try encode(encoder, picture, stored, crop, into: [screen], width: screen.width, height: screen.height)
            return stored
        }.wait()
    }

    /// - Parameter body: gives back what has to live until the GPU is done. What it encodes runs one after the other.
    private func commit(_ body: (any MTLComputeCommandEncoder) throws -> [Plane]) throws -> Pending {
        guard let command = queue.makeCommandBuffer(), let encoder = command.makeComputeCommandEncoder() else { throw DrawingError.noMetal }
        nonisolated(unsafe) let used: [Plane]
        do {
            defer { encoder.endEncoding() }
            used = try body(encoder)
        }
        command.addCompletedHandler { _ in withExtendedLifetime(used) {} }
        command.commit()
        return Pending(command: command)
    }

    private func encode(
        _ encoder: any MTLComputeCommandEncoder, _ picture: CVPixelBuffer, _ from: [Plane], _ crop: Crop, into to: [any MTLTexture], width: Int, height: Int
    ) throws {
        guard let stored = PlaneFormat(CVPixelBufferGetPixelFormatType(picture)) else {
            throw DrawingError.pixelFormat(CVPixelBufferGetPixelFormatType(picture))
        }
        for plane in to.indices {
            // The light of a sample depends on both planes, each at the place of the sample that is drawn.
            let needsBoth = becomesRec709 || target == nil
            let inputs = try (needsBoth ? [0, 1] : [plane]).map { input in
                let (columns, rows) = try axes(plane, from: input, stored, picture, crop, to[plane], width: width, height: height)
                let texture = try scaledTexture(2 * plane + input, columns.grid.count, rows.samples, like: from[input].texture)
                scale(encoder, from[input].texture, columns, rows, into: texture)
                return (texture: texture, rows: rows)
            }
            let finish = target == nil ? kernels.finishScreen : becomesRec709 ? kernels.finishRec709 : kernels.finishPlane
            encoder.setComputePipelineState(finish)
            for (index, input) in inputs.enumerated() {
                encoder.setTexture(input.texture, index: index)
                encoder.setBuffer(input.rows.first, offset: 0, index: 2 * index)
                encoder.setBuffer(input.rows.weights, offset: 0, index: 2 * index + 1)
            }
            encoder.setTexture(to[plane], index: inputs.count)
            var values = values(plane, stored)
            (values.taps, values.colorTaps) = (Int32(inputs[0].rows.taps), Int32(inputs[inputs.count - 1].rows.taps))
            encoder.setBytes(&values, length: MemoryLayout<Finish>.stride, index: 4)
            run(encoder, finish, width: to[plane].width, height: to[plane].height)
        }
    }

    // MARK: Where the samples lie

    /// One side of the stored picture with its weights on the GPU.
    private struct Axis {
        let grid: Resampling.Grid
        let samples: Int
        /// Stored samples that count as one: 2 where the picture is halved on the way in.
        let span: Int
        let used: Range<Int>
        let taps: Int
        let first: any MTLBuffer
        let weights: any MTLBuffer
    }

    /// For the samples of a plane of the result: how the columns and rows of a stored plane are read.
    /// - Parameter width: of the whole result in pixels, like `height`.
    private func axes(
        _ plane: Int, from input: Int, _ stored: PlaneFormat, _ picture: CVPixelBuffer, _ crop: Crop, _ result: any MTLTexture, width: Int, height: Int
    ) throws -> (columns: Axis, rows: Axis) {
        // The part of each side that is seen, as shares. The length is negative where the result runs the other way.
        typealias Part = (start: Double, length: Double)
        let flipped = { (part: Part) -> Part in (1 - part.start, -part.length) }
        let across: Part = (crop.cx - crop.w / 2, crop.w), down: Part = (crop.cy - crop.h / 2, crop.h)
        var (columns, rows) = switch facts.rotation {
        case 90: (down, flipped(across))
        case 180: (flipped(across), flipped(down))
        case 270: (flipped(down), across)
        default: (across, down)
        }
        if facts.isMirrored { columns = flipped(columns) }

        // The samples of brightness lie in the middle of the pixels, like those of the screen.
        let new = (target ?? stored).samples(of: plane, location: nil), old = stored.samples(of: input, location: facts.chromaLocation)
        let newAcross = (samples: new.across, count: result.width, pixels: width)
        let newDown = (samples: new.down, count: result.height, pixels: height)
        let grid = { (part: Part, new: (samples: PlaneFormat.Samples, count: Int, pixels: Int), old: PlaneFormat.Samples, pixels: Int) in
            let scale = part.length * Double(pixels) / Double(new.pixels)
            let start = part.start * Double(pixels) + new.samples.first * scale
            return Resampling.Grid(origin: (start - old.first) / old.spacing, step: new.samples.spacing * scale / old.spacing, count: new.count)
        }
        return (
            try axis(4 * plane + 2 * input, grid(columns, isTurned ? newDown : newAcross, old.across, CVPixelBufferGetWidth(picture)), CVPixelBufferGetWidthOfPlane(picture, input)),
            try axis(4 * plane + 2 * input + 1, grid(rows, isTurned ? newAcross : newDown, old.down, CVPixelBufferGetHeight(picture)), CVPixelBufferGetHeightOfPlane(picture, input))
        )
    }

    private var isTurned: Bool { facts.rotation % 180 != 0 }

    private func axis(_ place: Int, _ stored: Resampling.Grid, _ storedSamples: Int) throws -> Axis {
        // With less than this the filter could no longer hold back what is too fine for the result.
        let span = isQuick && abs(stored.step) >= 2.5 ? 2 : 1
        let grid = span == 1 ? stored : Resampling.Grid(origin: (stored.origin - 0.5) / 2, step: stored.step / 2, count: stored.count)
        let samples = (storedSamples + span - 1) / span
        if let axis = axes[place], axis.grid == grid, axis.samples == samples { return axis }
        let new = Resampling(grid, samples: samples)
        guard let first = kernels.device.makeBuffer(bytes: new.first, length: 4 * new.first.count, options: .storageModeShared),
              let weights = kernels.device.makeBuffer(bytes: new.weights, length: 4 * new.weights.count, options: .storageModeShared)
        else { throw DrawingError.noMetal }
        let axis = Axis(grid: grid, samples: samples, span: span, used: new.used, taps: new.taps, first: first, weights: weights)
        axes[place] = axis
        return axis
    }

    // MARK: The GPU

    /// The same layout as in Shaders.swift.
    private struct Finish {
        var signal = SIMD4<Float>()
        var rgb = SIMD4<Float>()
        var red = SIMD4<Float>(), green = SIMD4<Float>(), blue = SIMD4<Float>()
        var gain: Float = 0, bias: Float = 0, highest: Float = 0, unit: Float = 0
        var taps: Int32 = 0, colorTaps: Int32 = 0, isTurned: Int32 = 0, isColor: Int32 = 0
        var isPQ: Int32 = 0, unused = (Int32(0), Int32(0), Int32(0))
    }

    private func values(_ plane: Int, _ stored: PlaneFormat) -> Finish {
        var values = Finish()
        (values.isTurned, values.isColor) = (isTurned ? 1 : 0, plane == 1 ? 1 : 0)
        if becomesRec709 || target == nil {
            let (y, c) = (stored.levels(of: 0), stored.levels(of: 1))
            values.signal = SIMD4(
                Float(1 / (stored.unit * y.span)), Float(-y.zero / y.span), Float(1 / (stored.unit * c.span)), Float(-c.zero / c.span)
            )
            var tags = facts.colorTags
            // Where a file says nothing, players take Rec.709.
            if target == nil, tags.matrix == nil { tags.matrix = ColorTags.rec709.matrix }
            let (red, blue) = tags.redAndBlue
            let green = 1 - red - blue
            values.rgb = SIMD4(
                Float(2 * (1 - red)), Float(-2 * blue * (1 - blue) / green), Float(-2 * red * (1 - red) / green), Float(2 * (1 - blue))
            )
            let rows = tags.toRec709
            (values.red, values.green, values.blue) = (rows[0], rows[1], rows[2])
            values.isPQ = tags.isPQ ? 1 : 0
        }
        guard let target else { return values }
        let new = target.levels(of: plane), old = stored.levels(of: plane)
        if becomesRec709 {
            (values.gain, values.bias) = (Float(new.span), Float(new.zero))
        } else {
            // From one number of bits and one range to another. Black stays black and white stays white.
            let gain = new.span / old.span
            (values.gain, values.bias) = (Float(gain / stored.unit), Float(new.zero - old.zero * gain))
        }
        (values.highest, values.unit) = (Float(target.highestCode), Float(target.unit))
        return values
    }

    /// The first step. Only the rows that the second one reads.
    private func scale(
        _ encoder: any MTLComputeCommandEncoder, _ stored: any MTLTexture, _ columns: Axis, _ rows: Axis, into scaled: any MTLTexture
    ) {
        let across = isQuick ? kernels.acrossQuick : kernels.across
        encoder.setComputePipelineState(across)
        encoder.setTexture(stored, index: 0)
        encoder.setTexture(scaled, index: 1)
        encoder.setBuffer(columns.first, offset: 0, index: 0)
        encoder.setBuffer(columns.weights, offset: 0, index: 1)
        var values = (Int32(columns.taps), Int32(rows.used.lowerBound), Int32(columns.span), Int32(rows.span))
        encoder.setBytes(&values, length: 16, index: 2)
        run(encoder, across, width: columns.grid.count, height: rows.used.count)
    }

    private func run(_ encoder: any MTLComputeCommandEncoder, _ pipeline: any MTLComputePipelineState, width: Int, height: Int) {
        let columns = pipeline.threadExecutionWidth
        encoder.dispatchThreads(
            MTLSize(width: width, height: height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: columns, height: pipeline.maxTotalThreadsPerThreadgroup / columns, depth: 1)
        )
    }

    /// Room for the first step: as wide as the result and as high as the picture the filter sees. In 32 bit, because 16 would
    /// round 10 bit values.
    private func scaledTexture(_ place: Int, _ width: Int, _ height: Int, like stored: any MTLTexture) throws -> any MTLTexture {
        if let texture = scaled[place], texture.width == width, texture.height == height { return texture }
        let isColor = stored.pixelFormat == .rg8Unorm || stored.pixelFormat == .rg16Unorm
        let description = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: isColor ? .rg32Float : .r32Float, width: width, height: height, mipmapped: false
        )
        (description.usage, description.storageMode) = ([.shaderRead, .shaderWrite], .private)
        guard let texture = kernels.device.makeTexture(descriptor: description) else { throw DrawingError.noMetal }
        scaled[place] = texture
        return texture
    }

    /// A plane of a buffer as a texture. The holder has to live as long as the GPU uses the texture.
    private typealias Plane = (texture: any MTLTexture, holder: CVMetalTexture)

    private func planes(of buffer: CVPixelBuffer) throws -> [Plane] {
        guard let format = PlaneFormat(CVPixelBufferGetPixelFormatType(buffer)) else { throw DrawingError.pixelFormat(CVPixelBufferGetPixelFormatType(buffer)) }
        return try format.textures.enumerated().map { plane, pixelFormat in
            var holder: CVMetalTexture?
            let usage = [kCVMetalTextureUsage: MTLTextureUsage([.shaderRead, .shaderWrite]).rawValue] as CFDictionary
            CVMetalTextureCacheCreateTextureFromImage(
                nil, cache, buffer, usage, pixelFormat, CVPixelBufferGetWidthOfPlane(buffer, plane), CVPixelBufferGetHeightOfPlane(buffer, plane), plane, &holder
            )
            guard let holder, let texture = CVMetalTextureGetTexture(holder) else {
                throw DrawingError.pixelFormat(CVPixelBufferGetPixelFormatType(buffer))
            }
            return (texture, holder)
        }
    }

    private func mark(_ result: CVPixelBuffer, like picture: CVPixelBuffer) {
        tags.mark(result)
        if target?.down == 2 { CVBufferSetAttachment(result, kCVImageBufferChromaLocationTopFieldKey, kCVImageBufferChromaLocation_Left, .shouldPropagate) }
        guard !becomesRec709 else { return }
        // What the film was graded on. Only HDR has these.
        for key in [kCVImageBufferMasteringDisplayColorVolumeKey, kCVImageBufferContentLightLevelInfoKey] {
            if let value = CVBufferCopyAttachment(picture, key, nil) { CVBufferSetAttachment(result, key, value, .shouldPropagate) }
        }
    }
}
