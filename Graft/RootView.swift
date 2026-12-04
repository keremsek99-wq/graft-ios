import SwiftUI
import GraftKit

/// Scaffold flow: the promise, then a sample day built from the real phase engine.
/// Sign-in with an invite or clinic code replaces the sample in the next pull request.
struct RootView: View {
    @State private var showingSample = false
    private let engine: PhaseEngine? = (try? GuideContent.bundled()).map(PhaseEngine.init)

    var body: some View {
        NavigationStack {
            WelcomeView(onSample: { showingSample = true })
                .navigationDestination(isPresented: $showingSample) {
                    if let engine {
                        let today = LocalDate.today()
                        TodayView(engine: engine, opDate: today.adding(days: -23), today: today)
                    } else {
                        Text("The guide could not be loaded.")
                    }
                }
        }
    }
}

struct WelcomeView: View {
    var onSample: () -> Void

    var body: some View {
        ZStack {
            Theme.paper.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 24) {
                Spacer()
                KemerMark()
                    .frame(width: 64, height: 64)
                Text("In 12 months, you'll have a video of your own change.")
                    .font(Theme.display(40))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Your clinic gives you GRAFT: a day-by-day guide and a photo diary taken from the same angle every time.")
                    .font(Theme.body)
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(action: onSample) {
                    Text("See a sample day")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 16))
                Text("You'll need an invite or code from your clinic to start.")
                    .font(.footnote)
                    .foregroundStyle(Theme.ink2)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
        }
    }
}

/// The GRAFT mark: the last photo as a thin arch behind, today as the solid arch in front.
struct KemerMark: View {
    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height) / 64
            ZStack(alignment: .topLeading) {
                ArchShape()
                    .stroke(Theme.ink2.opacity(0.6), lineWidth: 3.4 * s)
                    .frame(width: 36 * s, height: 42 * s)
                    .offset(x: 10 * s, y: 10 * s)
                ArchShape()
                    .fill(Theme.accent)
                    .frame(width: 36 * s, height: 42 * s)
                    .offset(x: 18 * s, y: 16 * s)
            }
        }
        .accessibilityHidden(true)
    }
}

struct ArchShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let r = rect.width / 2
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addArc(center: CGPoint(x: rect.midX, y: rect.minY + r), radius: r, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
