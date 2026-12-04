import Foundation
import UIKit
import Vision
import GraftKit

/// One photo kept on the iPhone. Photos leave the device only with consent (a).
struct StoredPhoto: Codable, Identifiable, Equatable {
    let id: UUID
    let day: Int
    let angle: PhotoAngle
    let file: String
    let takenAt: Date
    let face: FaceMeasure?
    let attitude: Attitude?
    /// Fine alignment to the previous photo of the same view (Vision translational registration), in pixels.
    var shift: [Double]?
    var uploaded: Bool
}

/// The photo diary on disk (Application Support/Photos). Files use complete data protection:
/// readable only while the iPhone is unlocked.
final class PhotoStore {
    static let shared = PhotoStore()

    private let folder: URL
    private let indexURL: URL
    private(set) var photos: [StoredPhoto] = []

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = base.appendingPathComponent("Photos", isDirectory: true)
        indexURL = folder.appendingPathComponent("index.json")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL), let list = try? JSONDecoder().decode([StoredPhoto].self, from: data) {
            photos = list
        }
    }

    func latest(_ angle: PhotoAngle) -> StoredPhoto? {
        photos.filter { $0.angle == angle }.max { $0.takenAt < $1.takenAt }
    }

    func image(_ photo: StoredPhoto) -> UIImage? {
        UIImage(contentsOfFile: folder.appendingPathComponent(photo.file).path)
    }

    /// Saves a new photo, replacing an earlier one of the same day and view.
    @discardableResult
    func save(_ data: Data, day: Int, angle: PhotoAngle, face: FaceMeasure?, attitude: Attitude?) throws -> StoredPhoto {
        let previous = latest(angle)
        let id = UUID()
        let file = "\(id.uuidString).jpg"
        try data.write(to: folder.appendingPathComponent(file), options: [.atomic, .completeFileProtection])
        var photo = StoredPhoto(id: id, day: day, angle: angle, file: file, takenAt: Date(), face: face, attitude: attitude, shift: nil, uploaded: false)
        if let previous, let before = image(previous)?.cgImage, let after = UIImage(data: data)?.cgImage {
            photo.shift = Self.shift(from: before, to: after)
        }
        for old in photos where old.day == day && old.angle == angle {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(old.file))
        }
        photos.removeAll { $0.day == day && $0.angle == angle }
        photos.append(photo)
        try writeIndex()
        return photo
    }

    func markUploaded(_ id: UUID) {
        guard let i = photos.firstIndex(where: { $0.id == id }) else { return }
        photos[i].uploaded = true
        try? writeIndex()
    }

    func markAllNotUploaded() {
        for i in photos.indices { photos[i].uploaded = false }
        try? writeIndex()
    }

    func data(_ photo: StoredPhoto) -> Data? {
        try? Data(contentsOf: folder.appendingPathComponent(photo.file))
    }

    /// Account deletion: the diary on this iPhone goes too.
    func deleteAll() {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        photos = []
    }

    private func writeIndex() throws {
        let data = try JSONEncoder().encode(photos)
        try data.write(to: indexURL, options: [.atomic, .completeFileProtection])
    }

    /// How far the new photo sits from the previous one; the timelapse uses it to steady the frames.
    private static func shift(from reference: CGImage, to image: CGImage) -> [Double]? {
        let request = VNTranslationalImageRegistrationRequest(targetedCGImage: image)
        try? VNImageRequestHandler(cgImage: reference).perform([request])
        guard let result = request.results?.first as? VNImageTranslationAlignmentObservation else { return nil }
        let t = result.alignmentTransform
        return [Double(t.tx), Double(t.ty)]
    }
}
