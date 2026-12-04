import Foundation

public enum TimelapseFormat: String, CaseIterable, Sendable {
    /// 9:16, for stories and reels.
    case portrait
    /// 1:1, for feeds.
    case square

    public var width: Int { 1080 }
    public var height: Int { self == .portrait ? 1920 : 1080 }
}

/// When each photo shows in the video: held, then cross-faded into the next.
/// The pace adapts so a full year lands near the target length; the last photo stays a little longer.
public struct TimelapseSchedule: Sendable {
    public let count: Int
    public let hold: Double
    public let fade: Double
    public let ending: Double = 1.5

    public init(count: Int, targetSeconds: Double = 15) {
        self.count = max(count, 1)
        let perPhoto = min(1.5, max(0.4, targetSeconds / Double(max(count, 1))))
        hold = perPhoto * 0.6
        fade = perPhoto * 0.4
    }

    public var step: Double { hold + fade }
    public var duration: Double { Double(count - 1) * step + hold + ending }

    public struct Frame: Equatable, Sendable {
        public let index: Int
        public let next: Int?
        /// 0...1 share of the next photo in a cross-fade.
        public let mix: Double
    }

    public func frame(at t: Double) -> Frame {
        guard count > 1 else { return Frame(index: 0, next: nil, mix: 0) }
        let i = min(count - 1, max(0, Int(t / step)))
        if i == count - 1 { return Frame(index: i, next: nil, mix: 0) }
        let local = t - Double(i) * step
        if local <= hold { return Frame(index: i, next: nil, mix: 0) }
        return Frame(index: i, next: i + 1, mix: min(1, (local - hold) / fade))
    }

    /// The photo whose label shows at this moment (switches halfway through a cross-fade).
    public func labelIndex(at t: Double) -> Int {
        let f = frame(at: t)
        if let next = f.next, f.mix >= 0.5 { return next }
        return f.index
    }
}

public enum TimelapseLabel {
    /// "Day 12" in the first four weeks, then "Month 3".
    public static func usesDays(_ day: Int) -> Bool { day < 28 }

    public static func month(forDay day: Int) -> Int {
        Int((Double(day) / 30.4375).rounded())
    }
}
