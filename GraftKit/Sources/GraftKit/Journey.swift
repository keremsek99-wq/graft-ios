import Foundation

/// The 12-month journey: day numbers, phases and the drawing curve.
public enum Journey {
    public static let days = 365
    public static let weeks = 52

    /// Day 0 is the procedure day; clamped to 0...365.
    public static func day(opDate: LocalDate, today: LocalDate) -> Int {
        min(days, max(0, today.days(since: opDate)))
    }

    /// Representative share of final visible density by week, for the journey strip and
    /// illustrations only. Not a measurement and never shown as a number.
    public static func growth(atWeek week: Double) -> Double {
        let curve: [(Double, Double)] = [
            (0, 0.32), (1, 0.30), (2, 0.20), (3, 0.12), (5, 0.08), (8, 0.10),
            (12, 0.22), (17, 0.38), (26, 0.60), (39, 0.84), (51, 1.00)
        ]
        let w = max(0, min(51, week))
        for i in 1..<curve.count where w <= curve[i].0 {
            let (w0, v0) = curve[i - 1]
            let (w1, v1) = curve[i]
            return v0 + (v1 - v0) * (w - w0) / (w1 - w0)
        }
        return 1
    }
}

public struct DaySymptoms: Sendable {
    public let normal: [Symptom]
    public let flags: [Symptom]
}

public struct PhaseEngine: Sendable {
    public let content: GuideContent

    public init(content: GuideContent) {
        self.content = content
    }

    public func phase(forDay day: Int) -> Phase {
        let d = min(Journey.days, max(0, day))
        return content.phases.first { d >= $0.fromDay && d <= $0.toDay } ?? content.phases[content.phases.count - 1]
    }

    public func symptoms(forDay day: Int) -> DaySymptoms {
        let inRange = content.symptoms.filter { day >= $0.fromDay && day <= $0.toDay }
        return DaySymptoms(normal: inRange.filter { $0.type == .normal }, flags: inRange.filter { $0.type == .flag })
    }
}
