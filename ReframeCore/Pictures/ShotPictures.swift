// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// The folder `thumbs` of a Project: a small picture per Shot and one of the whole video for the Library. They show the
/// whole displayed picture; the Crop is laid over it on screen, so a new Crop needs no new picture.
public struct ShotPictures: Sendable {
    static let longSide = 800

    let folder: URL

    /// - Parameter folder: is created with the first picture, but not the folder around it.
    public init(folder: URL) { self.folder = folder }

    /// The picture of a Shot is its middle frame, which gives the name too. If the Cuts around it move, it gets another.
    public func file(for shot: Range<Int>) -> URL {
        folder.appendingPathComponent("\(shot.lowerBound + shot.count / 2).jpg")
    }

    public var cover: URL { folder.appendingPathComponent("cover.jpg") }

    /// Makes the pictures that are missing, as far as the Proxy is finished.
    /// - Parameter range: of the Proxy.
    public func make(for shots: [Range<Int>], proxy: URL, range: Range<Int>, rate: FrameRate) async throws {
        let films = ProxyFolder(url: proxy)
        var open: (index: Int, generator: AVAssetImageGenerator)?
        var inHDR = ProxyPictures(proxy: proxy, range: range, rate: rate)
        for shot in shots {
            try Task.checkCancellation()
            let (target, frame) = (file(for: shot), shot.lowerBound + shot.count / 2 - range.lowerBound)
            let (index, position) = frame.quotientAndRemainder(dividingBy: ProxyFolder.pieceLength)
            guard frame >= 0, !target.isThere, films.film(index).isThere else { continue }
            if films.plan(index)?.isHDR == true {
                try write(await inHDR.image(of: range.lowerBound + frame, longSide: Self.longSide), to: target)
                continue
            }
            if open?.index != index {
                let generator = AVURLAsset(url: films.film(index)).pictureGenerator(longSide: Self.longSide)
                (generator.requestedTimeToleranceBefore, generator.requestedTimeToleranceAfter) = (.zero, .zero)
                open = (index, generator)
            }
            // The middle of the frame, so that no rounding leads to the one before.
            let time = CMTime(value: (2 * Int64(position) + 1) * Int64(rate.denominator), timescale: 2 * rate.numerator)
            if let picture = try await open?.generator.image(at: time).image { try write(picture, to: target) }
        }
    }

    /// A picture for the Library, from a tenth into the video: many begin with black.
    public func makeCover(of source: Source) async throws {
        guard !cover.isThere else { return }
        for await picture in source.pictures(at: [source.timeline.length / 10], longSide: Self.longSide) {
            try write(picture.image, to: cover)
        }
    }

    private func write(_ picture: CGImage, to file: URL) throws {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(target, picture, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
        // Only this one folder: if the Project was deleted meanwhile, it must not come back.
        if !folder.isThere { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false) }
        try (data as Data).write(to: file, options: .atomic)
    }

    /// Reads a picture for the screen. Nil if there is none.
    /// - Parameter longSide: in pixels. The picture is decoded in this size.
    public static func load(_ file: URL, longSide: Int) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longSide,
        ] as CFDictionary)
    }
}

extension Source {
    /// Pictures for orientation: close to the frames, which is much faster than exactly there. Those that cannot be read
    /// are left out.
    /// - Parameter distance: how many frames a picture may be off. Nil is any number, up to the next keyframe.
    public func pictures(at frames: [Int], within distance: Int? = nil, longSide: Int) -> AsyncStream<(frame: Int, image: CGImage)> {
        AsyncStream { stream in
            let task = Task.detached(priority: .userInitiated) {
                let generator = asset.pictureGenerator(longSide: longSide)
                if let distance {
                    let time = CMTime(value: Int64(distance) * Int64(timeline.rate.denominator), timescale: timeline.rate.numerator)
                    (generator.requestedTimeToleranceBefore, generator.requestedTimeToleranceAfter) = (time, time)
                }
                for frame in frames {
                    guard !Task.isCancelled else { break }
                    if let image = try? await generator.image(at: timeline.time(of: frame)).image { stream.yield((frame, image)) }
                }
                stream.finish()
            }
            stream.onTermination = { _ in task.cancel() }
        }
    }
}

extension AVURLAsset {
    fileprivate func pictureGenerator(longSide: Int) -> AVAssetImageGenerator {
        let generator = AVAssetImageGenerator(asset: self)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: longSide, height: longSide)
        return generator
    }
}

extension URL {
    fileprivate var isThere: Bool { FileManager.default.fileExists(atPath: path) }
}
