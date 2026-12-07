import SwiftUI
import GraftKit

/// "Day 23 / 365", the 52-week journey strip and today's three cards from the phase engine.
struct TodayView: View {
    let engine: PhaseEngine
    let opDate: LocalDate
    let today: LocalDate
    /// Shown under the day count once the patient is linked to a clinic.
    var clinicName: String? = nil
    /// Photo day: whether photos are due now, and when the next ones are.
    var photosDue: Bool = false
    var nextPhotoDate: LocalDate? = nil
    var onTakePhotos: (() -> Void)? = nil
    var onTimelapse: (() -> Void)? = nil
    var onNormalCheck: (() -> Void)? = nil
    /// Milestone month whose satisfaction question is open, if any.
    var ratingMonth: Int? = nil
    var onRate: (() -> Void)? = nil
    var showReviewLinks = false
    var onDismissReviewLinks: (() -> Void)? = nil

    @Environment(\.locale) private var locale

    private var language: String { locale.language.languageCode?.identifier ?? "en" }

    var body: some View {
        let day = Journey.day(opDate: opDate, today: today)
        let phase = engine.phase(forDay: day)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Day \(day) / 365")
                        .font(Theme.display(44))
                        .foregroundStyle(Theme.ink)
                    Text(phase.name.text(language))
                        .font(.headline)
                        .foregroundStyle(Theme.ink2)
                    if let clinicName {
                        Text("With \(clinicName)")
                            .font(.footnote)
                            .foregroundStyle(Theme.ink2)
                    }
                }
                if let onTakePhotos, photosDue {
                    Button(action: onTakePhotos) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Photo day").font(.headline)
                                Text("A minute, same place and light as last time.").font(.footnote)
                            }
                            Spacer()
                            Image(systemName: "camera.fill")
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(.white)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                } else if let nextPhotoDate {
                    Text("Next photos: \(nextPhotoDate.dotted)")
                        .font(.footnote)
                        .foregroundStyle(Theme.ink2)
                }
                if let onTimelapse {
                    Button(action: onTimelapse) {
                        Label("My timelapse", systemImage: "play.rectangle")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                if let ratingMonth, let onRate {
                    Button(action: onRate) {
                        HStack {
                            Image(systemName: "star.bubble")
                            Text("Month \(ratingMonth): how is it going?").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.forward").font(.footnote)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(Theme.ink)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
                    }
                    .buttonStyle(.plain)
                }
                if showReviewLinks {
                    ReviewLinksCard(onDismiss: { onDismissReviewLinks?() })
                }
                JourneyStrip(day: day)
                    .frame(height: 72)
                    .accessibilityLabel(Text("Week \(min(52, day / 7 + 1)) of 52"))
                if let onNormalCheck {
                    Button(action: onNormalCheck) {
                        HStack {
                            Image(systemName: "questionmark.circle")
                            Text("Is this normal?").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.forward").font(.footnote)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(Theme.ink)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
                    }
                    .buttonStyle(.plain)
                }
                CardView(title: "Do", text: phase.cards.doThis.text(language), tone: Theme.accent)
                CardView(title: "Don't", text: phase.cards.avoid.text(language), tone: Theme.ink)
                CardView(title: "Normal right now", text: phase.cards.normal.text(language), tone: Theme.normal)
                Text("Your clinic's instructions come first.")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.ink2)
                    .padding(.top, 4)
            }
            .padding(20)
        }
        .background(Theme.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CardView: View {
    let title: LocalizedStringKey
    let text: String
    let tone: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(Theme.label)
                .textCase(.uppercase)
                .foregroundStyle(tone)
            Text(text)
                .font(.body)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
    }
}

/// 52 strands, one per week; past weeks in the accent, this week marked, the rest faint.
/// Heights follow the drawing curve, which dips while grafts shed and rises after month 3.
struct JourneyStrip: View {
    let day: Int

    var body: some View {
        GeometryReader { geo in
            let week = Double(day) / 7
            let gap: CGFloat = 2
            let w = (geo.size.width - gap * CGFloat(Journey.weeks - 1)) / CGFloat(Journey.weeks)
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(0..<Journey.weeks, id: \.self) { i in
                    let h = geo.size.height * (0.12 + 0.88 * Journey.growth(atWeek: Double(i)))
                    Capsule()
                        .fill(color(for: Double(i), current: week))
                        .frame(width: max(1, w), height: h)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    private func color(for i: Double, current: Double) -> Color {
        if i + 1 <= current { return Theme.accent }
        if i <= current { return Theme.accent.opacity(0.55) }
        return Theme.line
    }
}
