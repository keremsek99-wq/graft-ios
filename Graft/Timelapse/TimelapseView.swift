import AVKit
import SwiftUI
import GraftKit

/// The patient's own before-and-after video. Always theirs to keep and share.
struct TimelapseView: View {
    @Environment(Backend.self) private var backend
    @State private var angle: PhotoAngle = .front
    @State private var format: TimelapseFormat = .portrait
    @State private var progress: Double?
    @State private var result: URL?
    @State private var player: AVPlayer?
    @State private var error: String?

    private var available: Int { PhotoStore.shared.photos.filter { $0.angle == angle }.count }

    var body: some View {
        Form {
            Section {
                Picker("View", selection: $angle) {
                    Text("Front").tag(PhotoAngle.front)
                    Text("Crown").tag(PhotoAngle.crown)
                    Text("Back").tag(PhotoAngle.donor)
                }
                .pickerStyle(.segmented)
                Picker("Format", selection: $format) {
                    Text("9:16").tag(TimelapseFormat.portrait)
                    Text("1:1").tag(TimelapseFormat.square)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Made on your iPhone from your own photos. Every frame shows its date; nothing is retouched.")
            }

            Section {
                if available < 2 {
                    Text("You need at least two photos of this view.")
                        .foregroundStyle(Theme.ink2)
                }
                Button("Make my video") { Task { await make() } }
                    .disabled(available < 2 || progress != nil)
                if let progress {
                    ProgressView(value: progress)
                }
                if let error {
                    Text(error).foregroundStyle(Theme.flag)
                }
            }

            if let result, let player {
                Section {
                    VideoPlayer(player: player)
                        .frame(height: format == .portrait ? 480 : 320)
                        .onAppear { player.play() }
                    ShareLink(item: result) {
                        Label("Save or share", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .navigationTitle("My timelapse")
        .onChange(of: angle) { reset() }
        .onChange(of: format) { reset() }
    }

    private func reset() {
        result = nil
        player = nil
        error = nil
    }

    private func make() async {
        reset()
        progress = 0
        defer { progress = nil }
        do {
            let url = try await TimelapseMaker.make(
                PhotoStore.shared.photos,
                angle: angle,
                format: format,
                clinicName: backend.clinic?.name,
                progress: { value in Task { @MainActor in progress = value } }
            )
            result = url
            player = AVPlayer(url: url)
            await backend.track(.timelapseExport)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
