// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreML
import CoreVideo
import Foundation
import Vision

/// Looks at pictures with Vision. On a queue of its own, because Vision blocks while it works.
actor PictureStudy {
    private let queue = DispatchSerialQueue(label: "reframe.suggest", qos: .userInitiated, autoreleaseFrequency: .workItem)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    /// The only pictures that are kept: the one looked at last, and the frame right before the next one.
    private var before: GrayPicture?
    private var near: GrayPicture?
    /// What the work so far took.
    private(set) var time = (people: Duration.zero, movement: Duration.zero)

    /// The frame right before the next picture.
    func prepare(_ frame: Frame, turn: PictureTurn) throws {
        let start = ContinuousClock.now
        near = try GrayPicture(frame.pixelBuffer, turn: turn)
        time.movement += .now - start
    }

    /// - Parameter number: of the frame in its Shot. With 0 a new Shot begins.
    /// - Parameter attention: with `movement` nobody looks for faces and people.
    func sight(_ frame: Frame, number: Int, turn: PictureTurn, _ attention: Attention) throws -> Sighting {
        var sighting = Sighting(frame: number)
        var start = ContinuousClock.now
        if attention == .people { try findPeople(in: frame, turn, &sighting) }
        time.people += .now - start

        start = .now
        let now = try GrayPicture(frame.pixelBuffer, turn: turn)
        if number > 0, let before {
            let change = try CameraMovement(before: before, now: now).change()
            // A camera that has not moved in between has not moved just now either.
            let isStill = !change.isLost && change.travel == 0
            sighting.quick = try near.map { try CameraMovement(before: $0, now: now).change(isStill: isStill) } ?? change
            sighting.change = change
        }
        (before, near) = (now, nil)
        time.movement += .now - start
        return sighting
    }

    private func findPeople(in frame: Frame, _ turn: PictureTurn, _ sighting: inout Sighting) throws {
        let faces = VNDetectFaceRectanglesRequest(), people = VNDetectHumanRectanglesRequest()
        // The version decides what is found, so it does not depend on the version of iOS.
        faces.revision = VNDetectFaceRectanglesRequestRevision3
        people.revision = VNDetectHumanRectanglesRequestRevision2
        people.upperBodyOnly = true
        for request in [faces, people] { try request.prepareForSimulator() }
        try VNImageRequestHandler(cvPixelBuffer: frame.pixelBuffer, orientation: turn.orientation).perform([faces, people])
        sighting.faces = (faces.results ?? []).filter { $0.confidence >= 0.4 }.map { face in
            Sighting.Face(box: Box(face.boundingBox), gaze: sin(face.yaw?.doubleValue ?? 0))
        }
        sighting.people = (people.results ?? []).filter { $0.confidence >= 0.5 }.map { Box($0.boundingBox) }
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
