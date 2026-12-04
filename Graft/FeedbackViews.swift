import SwiftUI
import GraftKit

/// Satisfaction at months 3, 6, 9 and 12: a 1–5 score and a short note, both sent to the clinic.
struct RatingView: View {
    let month: Int
    var onDone: () -> Void

    @Environment(Backend.self) private var backend
    @State private var score = 0
    @State private var note = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    ForEach(1...5, id: \.self) { value in
                        Button { score = value } label: {
                            Image(systemName: value <= score ? "star.fill" : "star")
                                .font(.title)
                                .foregroundStyle(value <= score ? Theme.accent : Theme.line)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("\(value) of 5"))
                    }
                }
                .frame(maxWidth: .infinity)
            } header: {
                Text("How happy are you with your recovery so far?")
            }
            Section {
                TextField("Anything you'd like your clinic to know? (optional)", text: $note, axis: .vertical)
                    .lineLimit(3...6)
            } footer: {
                Text("Your score and note go to your clinic as you write them.")
            }
            if let error {
                Section { Text(error).foregroundStyle(Theme.flag) }
            }
            Section {
                Button("Send") { Task { await send() } }
                    .disabled(score == 0 || busy)
            }
        }
        .navigationTitle("Month \(month)")
    }

    private func send() async {
        busy = true
        defer { busy = false }
        do {
            try await backend.submitRating(month: month, score: score, note: note)
            onDone()
        } catch {
            self.error = String(localized: "That didn't send. Check your connection and try again.")
        }
    }
}

/// From month 9, every patient sees the clinic's review links (no filtering by score).
struct ReviewLinksCard: View {
    @Environment(Backend.self) private var backend
    @Environment(\.openURL) private var openURL
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Would you leave a review?").font(.headline)
            Text("A few words help other people choosing a clinic. Write whatever you think, good or bad.")
                .font(.footnote)
                .foregroundStyle(Theme.ink2)
            HStack {
                if let google = backend.clinic?.reviewGoogleUrl.flatMap(URL.init(string:)) {
                    Button("Google") { open(google) }.buttonStyle(.bordered)
                }
                if let trustpilot = backend.clinic?.reviewTrustpilotUrl.flatMap(URL.init(string:)) {
                    Button("Trustpilot") { open(trustpilot) }.buttonStyle(.bordered)
                }
                Spacer()
                Button("Not now", action: onDismiss).font(.footnote)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
    }

    private func open(_ url: URL) {
        Task { await backend.track(.reviewLinkClick) }
        openURL(url)
    }
}

/// The patient's personal link to recommend the clinic. Counted for the clinic; no reward.
struct ReferralRow: View {
    @Environment(Backend.self) private var backend
    @State private var link: URL?
    @State private var failed = false

    var body: some View {
        Group {
            if let link {
                ShareLink(item: link, message: Text("The clinic that did my hair transplant")) {
                    Label("Recommend my clinic", systemImage: "square.and.arrow.up")
                }
            } else if failed {
                Text("The link couldn't be created right now.").foregroundStyle(Theme.ink2)
            } else {
                ProgressView()
            }
        }
        .task {
            do { link = try await backend.referralLink() } catch { failed = true }
        }
    }
}
