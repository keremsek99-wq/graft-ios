import AVFoundation
import SwiftUI
import GraftKit

/// Live camera layer for SwiftUI.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

/// One photo session: each view in turn, with the last photo of that view as a ghost.
struct CaptureFlowView: View {
    let day: Int
    let sessionId: String
    let angles: [PhotoAngle]
    var onFinish: () -> Void

    @Environment(Backend.self) private var backend
    @StateObject private var camera = CameraModel()
    @State private var index = 0
    @State private var started = false
    @State private var showManual = false
    @State private var saving = false
    @State private var error: String?

    private var angle: PhotoAngle { angles[min(index, angles.count - 1)] }

    var body: some View {
        Group {
            if !started {
                instructions
            } else if let shot = camera.captured {
                review(shot)
            } else {
                live
            }
        }
        .navigationTitle(title(for: angle))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { camera.stop() }
    }

    // MARK: - Steps

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Photo \(index + 1) of \(angles.count)")
                .font(Theme.label)
                .foregroundStyle(Theme.ink2)
            Text(title(for: angle))
                .font(Theme.display(34))
            Text(guide(for: angle))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("Same place, same light as last time if you can. The photo takes itself when everything lines up.")
                .font(.footnote)
                .foregroundStyle(Theme.ink2)
            Spacer()
            Button {
                started = true
                begin()
            } label: {
                Text("Open the camera").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 16))
        }
        .padding(24)
        .background(Theme.paper.ignoresSafeArea())
    }

    private var live: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if camera.authorized == false {
                Text("GRAFT needs the camera for your progress photos. You can allow it in Settings.")
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(32)
            } else {
                CameraPreview(session: camera.session).ignoresSafeArea()
                if let ghost = PhotoStore.shared.latest(angle).flatMap(PhotoStore.shared.image) {
                    Image(uiImage: ghost)
                        .resizable()
                        .scaledToFill()
                        .opacity(0.35)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                } else if angle == .front {
                    Ellipse()
                        .stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 3, dash: [8, 8]))
                        .frame(width: 230, height: 300)
                        .offset(y: -40)
                }
                VStack {
                    statusChips
                    Spacer()
                    shutterRing
                }
                .padding(.vertical, 24)
            }
        }
        .task(id: index) {
            showManual = false
            try? await Task.sleep(for: .seconds(12))
            showManual = true
        }
    }

    private var statusChips: some View {
        let hint = camera.hints.first
        return Text(hint.map(message) ?? String(localized: "Hold still"))
            .font(.headline)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(.black.opacity(0.55), in: Capsule())
            .foregroundStyle(.white)
            .accessibilityAddTraits(.updatesFrequently)
    }

    private var shutterRing: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().stroke(.white.opacity(0.35), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: camera.progress)
                    .stroke(Theme.normal, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if showManual {
                    Button { camera.takePhoto() } label: {
                        Circle().fill(.white).padding(10)
                    }
                    .accessibilityLabel(Text("Take the photo now"))
                }
            }
            .frame(width: 84, height: 84)
            if showManual {
                Text("Not lining up? Take it yourself.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
    }

    private func review(_ shot: CameraModel.CapturedPhoto) -> some View {
        VStack(spacing: 16) {
            if let image = UIImage(data: shot.data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 18))
            }
            if let error {
                Text(error).foregroundStyle(Theme.flag)
            }
            HStack(spacing: 12) {
                Button("Retake") { begin() }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                Button {
                    Task { await keep(shot) }
                } label: {
                    Text(index + 1 < angles.count ? LocalizedStringKey("Keep, next view") : LocalizedStringKey("Keep and finish")).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(saving)
            }
            Text("This photo stays on your iPhone. It goes to your clinic only if you've agreed to that.")
                .font(.footnote)
                .foregroundStyle(Theme.ink2)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .background(Theme.paper.ignoresSafeArea())
    }

    // MARK: - Actions

    private func begin() {
        let last = PhotoStore.shared.latest(angle)
        camera.start(angle: angle, face: last?.face, attitude: last?.attitude)
    }

    private func keep(_ shot: CameraModel.CapturedPhoto) async {
        saving = true
        defer { saving = false }
        do {
            try PhotoStore.shared.save(shot.data, day: day, angle: angle, face: shot.face, attitude: shot.attitude)
        } catch {
            self.error = String(localized: "The photo couldn't be saved. Check that your iPhone has free space.")
            return
        }
        if index + 1 < angles.count {
            index += 1
            started = false
            camera.stop()
        } else {
            camera.stop()
            await backend.markTaken(sessionId: sessionId)
            await backend.uploadPendingPhotos()
            onFinish()
        }
    }

    // MARK: - Words

    private func title(for angle: PhotoAngle) -> String {
        switch angle {
        case .front: return String(localized: "Front")
        case .crown: return String(localized: "Crown")
        case .donor: return String(localized: "Back of the head")
        }
    }

    private func guide(for angle: PhotoAngle) -> String {
        switch angle {
        case .front:
            return String(localized: "Hold the phone at eye level, push your hair back and look straight ahead. Line your face up with last time's photo.")
        case .crown:
            return String(localized: "Hold the phone flat above your head, screen facing up. You won't see the screen: it clicks when it's level and takes the photo itself.")
        case .donor:
            return String(localized: "Hold the phone upright behind your head, screen facing away from you. It takes the photo itself when it's straight.")
        }
    }

    private func message(_ hint: AlignmentHint) -> String {
        switch hint {
        case .noFace: return String(localized: "We can't see your face yet")
        case .centre: return String(localized: "Centre your face like last time")
        case .closer: return String(localized: "Move a little closer")
        case .further: return String(localized: "Move a little further away")
        case .levelHead: return String(localized: "Keep your head level")
        case .lookStraight: return String(localized: "Look straight at the camera")
        case .tilt: return String(localized: "Hold the phone like last time")
        case .tooDark: return String(localized: "More light, please")
        case .tooBright: return String(localized: "Too bright: step out of direct light")
        }
    }
}
