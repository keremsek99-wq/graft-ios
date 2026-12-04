import AVFoundation
import ImageIO
import UIKit
import GraftKit

/// Builds the before-and-after video on the iPhone: one view, cross-faded photos, each frame labelled
/// with its day or month and date, and the clinic's name. Nothing is retouched.
enum TimelapseMaker {
    enum MakerError: LocalizedError {
        case notEnoughPhotos, frame, write

        var errorDescription: String? {
            switch self {
            case .notEnoughPhotos: return String(localized: "You need at least two photos of this view.")
            case .frame, .write: return String(localized: "The video couldn't be made. Try again.")
            }
        }
    }

    struct Shot {
        let image: CGImage
        let day: Int
        let date: Date
    }

    static func make(_ photos: [StoredPhoto], angle: PhotoAngle, format: TimelapseFormat, clinicName: String?,
                     progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let ordered = photos.filter { $0.angle == angle }.sorted { $0.day < $1.day }
        let shots: [Shot] = ordered.compactMap { photo in
            guard let data = PhotoStore.shared.data(photo), let image = downscaled(data, maxPixels: 1920) else { return nil }
            return Shot(image: image, day: photo.day, date: photo.takenAt)
        }
        guard shots.count >= 2 else { throw MakerError.notEnoughPhotos }

        let size = CGSize(width: format.width, height: format.height)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("GRAFT-\(angle.rawValue)-\(format.rawValue).mp4")
        try? FileManager.default.removeItem(at: url)

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: format.width,
            AVVideoHeightKey: format.height,
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: format.width,
            kCVPixelBufferHeightKey as String: format.height,
        ])
        guard writer.canAdd(input) else { throw MakerError.write }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? MakerError.write }
        writer.startSession(atSourceTime: .zero)

        let fps: Int32 = 30
        let schedule = TimelapseSchedule(count: shots.count)
        let total = Int(schedule.duration * Double(fps))
        let rendererFormat = UIGraphicsImageRendererFormat()
        rendererFormat.scale = 1
        rendererFormat.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: rendererFormat)

        for n in 0..<total {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            let t = Double(n) / Double(fps)
            let frame = schedule.frame(at: t)
            let shown = shots[schedule.labelIndex(at: t)]
            let picture = renderer.image { context in
                draw(frame, shots: shots, label: shown, clinicName: clinicName, size: size, in: context.cgContext)
            }
            guard let cg = picture.cgImage, let pool = adaptor.pixelBufferPool, let buffer = pixelBuffer(cg, pool: pool) else {
                throw MakerError.frame
            }
            _ = adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: fps))
            progress(Double(n + 1) / Double(total))
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? MakerError.write }
        return url
    }

    // MARK: - Drawing

    private static func draw(_ frame: TimelapseSchedule.Frame, shots: [Shot], label: Shot, clinicName: String?, size: CGSize, in ctx: CGContext) {
        UIColor.black.setFill()
        ctx.fill(CGRect(origin: .zero, size: size))
        drawPhoto(shots[frame.index].image, alpha: 1, size: size, in: ctx)
        if let next = frame.next {
            drawPhoto(shots[next].image, alpha: CGFloat(frame.mix), size: size, in: ctx)
        }

        // A soft band behind the words so they read on any photo.
        let band = CGRect(x: 0, y: size.height - 300, width: size.width, height: 300)
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: [UIColor.black.withAlphaComponent(0).cgColor, UIColor.black.withAlphaComponent(0.65).cgColor] as CFArray,
                                     locations: [0, 1]) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: band.minY), end: CGPoint(x: 0, y: band.maxY), options: [])
        }

        let title = TimelapseLabel.usesDays(label.day)
            ? String(localized: "Day \(label.day)")
            : String(localized: "Month \(TimelapseLabel.month(forDay: label.day))")
        let date = LocalDate(label.date).dotted
        let big: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 88, weight: .semibold), .foregroundColor: UIColor.white]
        let small: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedDigitSystemFont(ofSize: 40, weight: .regular), .foregroundColor: UIColor.white.withAlphaComponent(0.9)]
        NSAttributedString(string: title, attributes: big).draw(at: CGPoint(x: 64, y: size.height - 230))
        NSAttributedString(string: date, attributes: small).draw(at: CGPoint(x: 66, y: size.height - 120))

        if let clinicName, !clinicName.isEmpty {
            let badge: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 36, weight: .semibold), .foregroundColor: UIColor.white]
            let text = NSAttributedString(string: clinicName, attributes: badge)
            let textSize = text.size()
            let box = CGRect(x: 48, y: 64, width: textSize.width + 48, height: textSize.height + 28)
            UIColor.black.withAlphaComponent(0.45).setFill()
            UIBezierPath(roundedRect: box, cornerRadius: box.height / 2).fill()
            text.draw(at: CGPoint(x: box.minX + 24, y: box.minY + 14))
        }
    }

    /// Fills the frame (centre crop) without changing the photo itself.
    private static func drawPhoto(_ image: CGImage, alpha: CGFloat, size: CGSize, in ctx: CGContext) {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let scale = max(size.width / w, size.height / h)
        let rect = CGRect(x: (size.width - w * scale) / 2, y: (size.height - h * scale) / 2, width: w * scale, height: h * scale)
        UIImage(cgImage: image).draw(in: rect, blendMode: .normal, alpha: alpha)
    }

    /// Decodes at most `maxPixels` on the long side, already rotated upright.
    private static func downscaled(_ data: Data, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func pixelBuffer(_ image: CGImage, pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var created: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &created)
        guard let buffer = created else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: CVPixelBufferGetWidth(buffer),
            height: CVPixelBufferGetHeight(buffer),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer)))
        return buffer
    }
}
