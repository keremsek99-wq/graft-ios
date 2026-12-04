import AVFoundation
import AudioToolbox
import CoreMotion
import UIKit
import Vision
import GraftKit

/// The ghost camera's engine: live frames → light, face (front view) or tilt (crown, donor) checks →
/// automatic photo once the frame has matched the last photo for a moment.
final class CameraModel: NSObject, ObservableObject {
    @Published private(set) var hints: [AlignmentHint] = [.noFace]
    @Published private(set) var progress: Double = 0
    @Published private(set) var authorized: Bool?
    @Published private(set) var captured: CapturedPhoto?

    let session = AVCaptureSession()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let photoOutput = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "graft.camera")
    private let motion = CMMotionManager()

    // Read and written on `queue` only.
    private var angle: PhotoAngle = .front
    private var faceTarget = AlignmentCheck.defaultFace
    private var tiltTarget = AlignmentCheck.defaultAttitude(for: .front)
    private var shutter = AutoShutter()
    private var lastAnalysis: CFTimeInterval = 0
    private var face: FaceMeasure?
    private var attitude: Attitude?
    private var wasAligned = false
    private var configured: PhotoAngle?

    struct CapturedPhoto {
        let data: Data
        let face: FaceMeasure?
        let attitude: Attitude?
    }

    func start(angle: PhotoAngle, face: FaceMeasure?, attitude: Attitude?) {
        queue.async {
            self.angle = angle
            self.faceTarget = face ?? AlignmentCheck.defaultFace
            self.tiltTarget = attitude ?? AlignmentCheck.defaultAttitude(for: angle)
            self.shutter.reset()
            self.face = nil
            self.wasAligned = false
        }
        DispatchQueue.main.async {
            self.captured = nil
            self.progress = 0
        }
        if angle != .front { startMotion() } else { motion.stopDeviceMotionUpdates() }
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async { self.authorized = granted }
            guard granted else { return }
            self.queue.async {
                if self.configured != angle { self.configure(for: angle) }
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    /// Manual shutter, offered when automatic capture doesn't come.
    func takePhoto() {
        queue.async { self.capture() }
    }

    // MARK: - Setup

    private func configure(for angle: PhotoAngle) {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        for input in session.inputs { session.removeInput(input) }
        for output in session.outputs { session.removeOutput(output) }
        let position: AVCaptureDevice.Position = angle == .front ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        videoOutput.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
        // Portrait, and mirrored on the front camera like a mirror, so the ghost and the live view match.
        for connection in [videoOutput.connection(with: .video), photoOutput.connection(with: .video)].compactMap({ $0 }) {
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = angle == .front
            }
        }
        configured = angle
    }

    private func startMotion() {
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 20
        motion.startDeviceMotionUpdates(to: OperationQueue()) { [weak self] data, _ in
            guard let self, let data else { return }
            let reading = Attitude(pitch: data.attitude.pitch * 180 / .pi, roll: data.attitude.roll * 180 / .pi)
            self.queue.async { self.attitude = reading }
        }
    }

    // MARK: - Capture

    private func capture() {
        guard session.isRunning else { return }
        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        photoOutput.capturePhoto(with: settings, delegate: self)
        DispatchQueue.main.async {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            AudioServicesPlaySystemSound(1108)
        }
    }

    /// Mean brightness of the luma plane, sampled on a coarse grid. 0...1.
    private static func meanLuma(_ pixel: CVPixelBuffer) -> Double {
        CVPixelBufferLockBaseAddress(pixel, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixel, .readOnly) }
        guard CVPixelBufferGetPlaneCount(pixel) > 0, let base = CVPixelBufferGetBaseAddressOfPlane(pixel, 0) else { return 0.5 }
        let width = CVPixelBufferGetWidthOfPlane(pixel, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixel, 0)
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(pixel, 0)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        var sum = 0
        var count = 0
        for y in Swift.stride(from: 0, to: height, by: 16) {
            for x in Swift.stride(from: 0, to: width, by: 16) {
                sum += Int(bytes[y * rowBytes + x])
                count += 1
            }
        }
        return count > 0 ? Double(sum) / Double(count) / 255 : 0.5
    }

    private static func measure(_ face: VNFaceObservation) -> FaceMeasure {
        let box = face.boundingBox
        var roll = (face.roll?.doubleValue ?? 0) * 180 / .pi
        // The eye line from landmarks is steadier than the coarse roll estimate when it is available.
        if let left = face.landmarks?.leftEye?.normalizedPoints, let right = face.landmarks?.rightEye?.normalizedPoints,
           !left.isEmpty, !right.isEmpty {
            let l = left.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
            let r = right.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
            let lc = CGPoint(x: l.x / CGFloat(left.count) * box.width, y: l.y / CGFloat(left.count) * box.height)
            let rc = CGPoint(x: r.x / CGFloat(right.count) * box.width, y: r.y / CGFloat(right.count) * box.height)
            roll = Double(atan2(rc.y - lc.y, rc.x - lc.x)) * 180 / .pi
        }
        return FaceMeasure(
            centerX: Double(box.midX),
            centerY: Double(1 - box.midY),
            width: Double(box.width),
            roll: roll,
            yaw: (face.yaw?.doubleValue ?? 0) * 180 / .pi
        )
    }
}

extension CameraModel: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = CACurrentMediaTime()
        guard now - lastAnalysis >= 0.1, !shutter.fired, let pixel = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastAnalysis = now

        var found = AlignmentCheck.light(Self.meanLuma(pixel))
        if angle == .front {
            let request = VNDetectFaceLandmarksRequest()
            try? VNImageRequestHandler(cvPixelBuffer: pixel, orientation: .up).perform([request])
            face = request.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }).map(Self.measure)
            found += AlignmentCheck.face(face, target: faceTarget)
        } else {
            found += AlignmentCheck.tilt(attitude, target: tiltTarget)
        }

        let aligned = found.isEmpty
        let fire = shutter.update(aligned: aligned, at: now)
        let fill = shutter.progress(at: now)
        let becameAligned = aligned && !wasAligned
        wasAligned = aligned
        DispatchQueue.main.async {
            self.hints = found
            self.progress = fill
            if becameAligned {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                AudioServicesPlaySystemSound(1057)
            }
        }
        if fire { capture() }
    }
}

extension CameraModel: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = photo.fileDataRepresentation() else { return }
        queue.async {
            let result = CapturedPhoto(data: data, face: self.face, attitude: self.attitude)
            DispatchQueue.main.async { self.captured = result }
        }
    }
}
