import Foundation

public struct PlannedShot: Hashable, Sendable {
    /// Days after the procedure; 0 is the baseline.
    public let day: Int
    public let due: LocalDate
}

public enum ShotStatus: String, Sendable {
    case taken, missed, due, upcoming
}

/// When the ghost camera asks for a photo: every day for the first 10 days, weekly to day 28,
/// then monthly to month 12. Same rule as the clinic panel.
public enum ShotSchedule {
    /// A shot counts as missed once this many days have passed after its due date.
    public static let missedGraceDays = 2

    public static func plannedDays() -> [Int] {
        var days = [0]
        days += Array(1...10)
        days += [14, 21, 28]
        for month in 2...12 {
            days.append(monthDay(month))
        }
        return days
    }

    /// Day number of a month milestone (month 8 is day 244).
    public static func monthDay(_ month: Int) -> Int {
        Int((Double(month) * 30.4375).rounded())
    }

    public static func shots(opDate: LocalDate) -> [PlannedShot] {
        plannedDays().map { PlannedShot(day: $0, due: opDate.adding(days: $0)) }
    }

    public static func status(of shot: PlannedShot, takenOn: LocalDate?, today: LocalDate) -> ShotStatus {
        if takenOn != nil { return .taken }
        let late = today.days(since: shot.due)
        if late > missedGraceDays { return .missed }
        if late >= 0 { return .due }
        return .upcoming
    }
}

/// Satisfaction and reviews.
public enum Milestones {
    /// 1–5 score plus a short note at these months; both go to the clinic.
    public static let ratingMonths = [3, 6, 9, 12]

    /// From this month every patient sees the clinic's Google / Trustpilot links.
    /// The score is deliberately not an input: asking only happy patients (review gating)
    /// breaks Google's and Trustpilot's rules.
    public static let reviewLinkMonth = 9

    /// The first milestone that has arrived and is still unanswered.
    public static func ratingDue(day: Int, answered: Set<Int>) -> Int? {
        ratingMonths.first { day >= ShotSchedule.monthDay($0) && !answered.contains($0) }
    }

    public static func showsReviewLinks(day: Int) -> Bool {
        day >= ShotSchedule.monthDay(reviewLinkMonth)
    }
}
