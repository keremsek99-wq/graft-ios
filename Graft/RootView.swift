import SwiftUI
import GraftKit

/// Sign in → join the clinic → enter the procedure → Today.
/// A build without a Supabase key shows only the promise and a sample day.
struct RootView: View {
    @Environment(Backend.self) private var backend
    @State private var showingSample = false
    @State private var showingSignIn = false
    @State private var capturing: SessionRow?
    @State private var showingTimelapse = false
    @State private var showingNormalCheck = false
    @State private var ratingMonth: Int?
    @AppStorage("graft.reviewLinksDismissed") private var reviewLinksDismissed = false
    /// The patient id whose consents screen has been shown once after setup.
    @AppStorage("graft.consentsShownFor") private var consentsShownFor = ""
    private let content: GuideContent? = try? GuideContent.bundled()

    var body: some View {
        NavigationStack {
            Group {
                switch backend.phase {
                case .loading:
                    ProgressView()
                case .signedOut:
                    WelcomeView(
                        onStart: AppConfig.isConfigured ? { showingSignIn = true } : nil,
                        onSample: { showingSample = true }
                    )
                case .needsClinic:
                    JoinClinicView()
                case .needsSetup:
                    SetupView()
                case .ready where backend.patient.map({ $0.id != consentsShownFor }) ?? false:
                    ConsentsView(onboarding: true, onDone: { consentsShownFor = backend.patient?.id ?? "" })
                case .ready:
                    if let content, let procedure = backend.procedure, let opDate = LocalDate(iso: procedure.opDate) {
                        TodayView(
                            engine: PhaseEngine(content: content.applying(backend.overrides)),
                            opDate: opDate,
                            today: LocalDate.today(),
                            clinicName: backend.clinic?.name,
                            photosDue: backend.sessionDueNow != nil,
                            nextPhotoDate: backend.nextSession.flatMap { LocalDate(iso: $0.dueDate) },
                            onTakePhotos: { capturing = backend.sessionDueNow },
                            onTimelapse: PhotoStore.shared.photos.count >= 2 ? { showingTimelapse = true } : nil,
                            onNormalCheck: { showingNormalCheck = true },
                            ratingMonth: Milestones.ratingDue(day: Journey.day(opDate: opDate, today: LocalDate.today()), answered: backend.ratedMonths),
                            onRate: { ratingMonth = Milestones.ratingDue(day: Journey.day(opDate: opDate, today: LocalDate.today()), answered: backend.ratedMonths) },
                            showReviewLinks: !reviewLinksDismissed
                                && Milestones.showsReviewLinks(day: Journey.day(opDate: opDate, today: LocalDate.today()))
                                && (backend.clinic?.reviewGoogleUrl != nil || backend.clinic?.reviewTrustpilotUrl != nil),
                            onDismissReviewLinks: { reviewLinksDismissed = true }
                        )
                        .toolbar {
                            NavigationLink { SettingsView() } label: { Image(systemName: "gearshape") }
                                .accessibilityLabel(Text("Settings"))
                        }
                    } else {
                        Text("The guide could not be loaded.")
                    }
                }
            }
            .navigationDestination(isPresented: $showingSample) {
                if let content {
                    let today = LocalDate.today()
                    TodayView(engine: PhaseEngine(content: content), opDate: today.adding(days: -23), today: today, clinicName: nil)
                } else {
                    Text("The guide could not be loaded.")
                }
            }
            .navigationDestination(isPresented: $showingSignIn) {
                SignInView()
            }
            .navigationDestination(isPresented: $showingTimelapse) {
                TimelapseView()
            }
            .navigationDestination(item: $ratingMonth) { month in
                RatingView(month: month, onDone: { ratingMonth = nil })
            }
            .navigationDestination(isPresented: $showingNormalCheck) {
                if let content, let procedure = backend.procedure, let opDate = LocalDate(iso: procedure.opDate) {
                    NormalCheckView(
                        engine: PhaseEngine(content: content.applying(backend.overrides)),
                        day: Journey.day(opDate: opDate, today: LocalDate.today())
                    )
                }
            }
            .navigationDestination(item: $capturing) { session in
                CaptureFlowView(
                    day: session.plannedDay,
                    sessionId: session.id,
                    angles: PhotoPlan.angles(zones: backend.procedure?.zones ?? []),
                    onFinish: { capturing = nil }
                )
            }
        }
        .tint(accent)
        .task { await backend.refresh() }
        .onChange(of: backend.phase) { _, phase in
            if phase != .signedOut { showingSignIn = false }
        }
    }

    /// The clinic's colour where it stays readable and clear of the safety colours; otherwise GRAFT's.
    private var accent: Color {
        Color(hexString: BrandGuard.accent(for: backend.clinic?.primaryColor).hex) ?? Theme.accent
    }
}

struct WelcomeView: View {
    var onStart: (() -> Void)?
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
                if let onStart {
                    Button(action: onStart) {
                        Text("Get started")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: 16))
                    Button("See a sample day", action: onSample)
                        .frame(maxWidth: .infinity)
                } else {
                    Button(action: onSample) {
                        Text("See a sample day")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: 16))
                }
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
