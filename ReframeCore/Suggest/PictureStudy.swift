// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreML
import CoreVideo
import Foundation
import Vision

/// Looks at pictures with Vision. On a queue of its own, because Vision blocks while it works.
actor PictureStudy {
    private let queue = DispatchSerialQueue(label: "reframe.suggest", qos: .userInitiated, autoreleaseFrequency: .workItem)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    /// The only picture that is kept.
    private var before: GrayPicture?

    /// - Parameter number: of the frame in its Shot. With 0 a new Shot begins.
    func sight(_ frame: Frame, number: Int, turn: PictureTurn) throws -> Sighting {
        let faces = VNDetectFaceRectanglesRequest(), people = VNDetectHumanRectanglesRequest()
        // The version decides what is found, so it does not depend on the version of iOS.
        faces.revision = VNDetectFaceRectanglesRequestRevision3
        people.revision = VNDetectHumanRectanglesRequestRevision2
        people.upperBodyOnly = true
        for request in [faces, people] { try request.prepareForSimulator() }
        try VNImageRequestHandler(cvPixelBuffer: frame.pixelBuffer, orientation: turn.orientation).perform([faces, people])
        var sighting = Sighting(frame: number)
        sighting.faces = (faces.results ?? []).filter { $0.confidence >= 0.4 }.map { face in
            Sighting.Face(box: Box(face.boundingBox), gaze: sin(face.yaw?.doubleValue ?? 0))
        }
        sighting.people = (people.results ?? []).filter { $0.confidence >= 0.5 }.map { Box($0.boundingBox) }

        let now = try GrayPicture(frame.pixelBuffer, turn: turn)
        if number > 0, let before { sighting.change = try CameraMovement(before: before, now: now).change() }
        before = now
        return sighting
    }

    /// What the picture looks like, as numbers: Vision's feature print.
    func look(_ frame: Frame, turn: PictureTurn) throws -> [Float] {
        #if targetEnvironment(simulator)
        // Vision cannot tell pictures apart there. So that the app can be tested, brightness takes their place.
        return try GrayPicture(frame.pixelBuffer, turn: turn).contrast
        #else
        let request = VNGenerateImageFeaturePrintRequest()
        request.revision = VNGenerateImageFeaturePrintRequestRevision2
        try VNImageRequestHandler(cvPixelBuffer: frame.pixelBuffer, orientation: turn.orientation).perform([request])
        guard let print = request.results?.first, print.elementType == .float else { throw CocoaError(.featureUnsupported) }
        return print.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        #endif
    }
}

#if targetEnvironment(simulator)
extension GrayPicture {
    /// As far apart as feature prints: 0 for the same picture, around 1 for pictures that have nothing in common.
    fileprivate var contrast: [Float] {
        let mean = values.reduce(0, +) / Float(values.count)
        let length = max((2 * values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }).squareRoot(), 1)
        return values.map { ($0 - mean) / length }
    }
}
#endif

extension VNRequest {
    /// The simulator has neither a Neural Engine nor a GPU that Vision can use, and fails instead of taking the CPU.
    fileprivate func prepareForSimulator() throws {
        #if targetEnvironment(simulator)
        for (stage, devices) in try supportedComputeStageDevices {
            setComputeDevice(devices.first { if case .cpu = $0 { true } else { false } }, for: stage)
        }
        #endif
    }
}

extension Box {
    /// Vision counts from the lower left.
    init(_ rect: CGRect) {
        self.init(x: rect.minX ... rect.maxX, y: 1 - rect.maxY ... 1 - rect.minY)
    }
}
