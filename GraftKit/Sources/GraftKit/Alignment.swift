import Foundation

/// The three standard views of the photo diary.
public enum PhotoAngle: String, CaseIterable, Codable, Sendable {
    /// Hairline, front camera, face visible.
    case front
    /// Crown, rear camera, phone held flat above the head.
    case crown
    /// Donor area, rear camera, phone held upright behind the head.
    case donor
}

/// Where the face sits in a frame. All values are normalised to the image (origin top-left).
public struct FaceMeasure: Codable, Equatable, Sendable {
    public var centerX: Double
    public var centerY: Double
    /// Face box width as a share of the image width: the distance proxy.
    public var width: Double
    /// Eye-line angle in degrees.
    public var roll: Double
    /// Head turn in degrees (nose axis).
    public var yaw: Double

    public init(centerX: Double, centerY: Double, width: Double, roll: Double, yaw: Double) {
        self.centerX = centerX
        self.centerY = centerY
        self.width = width
        self.roll = roll
        self.yaw = yaw
    }
}

/// Phone attitude in degrees, from Core Motion. Flat with the screen up is (0, 0); upright portrait is pitch 90.
public struct Attitude: Codable, Equatable, Sendable {
    public var pitch: Double
    public var roll: Double

    public init(pitch: Double, roll: Double) {
        self.pitch = pitch
        self.roll = roll
    }
}

/// What still stands between this frame and a photo that matches the last one.
public enum AlignmentHint: String, CaseIterable, Sendable {
    case noFace, centre, closer, further, levelHead, lookStraight, tilt, tooDark, tooBright
}

public enum AlignmentCheck {
    public static let centreTolerance = 0.05
    public static let sizeTolerance = 0.08
    public static let rollTolerance = 4.0
    public static let yawTolerance = 10.0
    public static let tiltTolerance = 5.0
    public static let lumaRange = 0.30...0.85

    /// Used until the patient has a first photo of this view.
    public static let defaultFace = FaceMeasure(centerX: 0.5, centerY: 0.42, width: 0.45, roll: 0, yaw: 0)

    public static func defaultAttitude(for angle: PhotoAngle) -> Attitude {
        switch angle {
        case .front, .donor: return Attitude(pitch: 90, roll: 0)
        case .crown: return Attitude(pitch: 0, roll: 0)
        }
    }

    public static func face(_ m: FaceMeasure?, target: FaceMeasure) -> [AlignmentHint] {
        guard let m else { return [.noFace] }
        var hints: [AlignmentHint] = []
        if abs(m.centerX - target.centerX) > centreTolerance || abs(m.centerY - target.centerY) > centreTolerance {
            hints.append(.centre)
        }
        let ratio = m.width / max(target.width, 0.01)
        if ratio < 1 - sizeTolerance { hints.append(.closer) }
        if ratio > 1 + sizeTolerance { hints.append(.further) }
        if abs(m.roll - target.roll) > rollTolerance { hints.append(.levelHead) }
        if abs(m.yaw - target.yaw) > yawTolerance { hints.append(.lookStraight) }
        return hints
    }

    public static func tilt(_ a: Attitude?, target: Attitude) -> [AlignmentHint] {
        guard let a else { return [.tilt] }
        return abs(a.pitch - target.pitch) > tiltTolerance || abs(a.roll - target.roll) > tiltTolerance ? [.tilt] : []
    }

    /// `luma` is the frame's mean brightness, 0...1.
    public static func light(_ luma: Double) -> [AlignmentHint] {
        if luma < lumaRange.lowerBound { return [.tooDark] }
        if luma > lumaRange.upperBound { return [.tooBright] }
        return []
    }
}

/// Takes the photo once the frame has stayed aligned for `hold` seconds, and only once.
/// The crown is photographed without seeing the screen, so steadiness matters more than speed.
public struct AutoShutter: Sendable {
    public let hold: Double
    private var alignedSince: Double?
    public private(set) var fired = false

    public init(hold: Double = 0.8) {
        self.hold = hold
    }

    /// Returns true on the frame that should trigger the photo.
    public mutating func update(aligned: Bool, at time: Double) -> Bool {
        guard !fired else { return false }
        guard aligned else {
            alignedSince = nil
            return false
        }
        let start = alignedSince ?? time
        alignedSince = start
        if time - start >= hold {
            fired = true
            return true
        }
        return false
    }

    /// 0...1, for the ring that fills while the patient holds still.
    public func progress(at time: Double) -> Double {
        if fired { return 1 }
        guard let start = alignedSince else { return 0 }
        return min(1, max(0, (time - start) / hold))
    }

    public mutating func reset() {
        alignedSince = nil
        fired = false
    }
}

/// Which views a photo session asks for. The front and donor views are always taken; the
/// crown only when the procedure covers the mid-scalp or crown.
public enum PhotoPlan {
    public static func angles(zones: [String]) -> [PhotoAngle] {
        zones.contains("crown") || zones.contains("mid") ? [.front, .crown, .donor] : [.front, .donor]
    }
}
