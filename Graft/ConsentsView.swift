import SwiftUI
import GraftKit

/// The patient's consents, each separate, off by default, revocable at any time.
/// Shown once after setup and always reachable from Settings.
struct ConsentsView: View {
    var onboarding = false
    var onDone: (() -> Void)?

    @Environment(Backend.self) private var backend
    @State private var busy: ConsentKind?
    @State private var confirmRevokeA = false
    @State private var error: String?
    private let catalog = try? ConsentCatalog.bundled()

    private var language: String { backend.patient?.language ?? AppConfig.deviceLanguage }
    private var clinicName: String { backend.clinic?.name ?? String(localized: "your clinic") }

    var body: some View {
        List {
            Section {
                Text("Each choice is separate and optional. Saying no changes nothing in your treatment, and you can change your mind here at any time.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink2)
            }
            if let catalog {
                ForEach(ConsentKind.allCases, id: \.self) { kind in
                    if let shown = catalog.rendered(kind, language: language, clinic: clinicName) {
                        Section {
                            Toggle(isOn: binding(kind, catalog: catalog, shown: shown)) {
                                Text(shown.title).font(.headline)
                            }
                            .disabled(busy != nil)
                            DisclosureGroup("Read the full text") {
                                Text(shown.body)
                                    .font(.footnote)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let row = backend.consents[kind.rawValue], let day = LocalDate(iso: String(row.grantedAt.prefix(10))) {
                                Text("Given on \(day.dotted) · version \(row.version)")
                                    .font(.caption)
                                    .foregroundStyle(Theme.ink2)
                            }
                        }
                    }
                }
                if Build.isTester {
                    Section {
                        Text("Draft wording · \(catalog.review)")
                            .font(.caption)
                            .foregroundStyle(Theme.flag)
                    }
                }
            }
            if let error {
                Section { Text(error).foregroundStyle(Theme.flag) }
            }
            if onboarding {
                Section {
                    Button("Continue") { onDone?() }
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle("Consents")
        .confirmationDialog("Stop sharing photos with your clinic?", isPresented: $confirmRevokeA, titleVisibility: .visible) {
            Button("Stop sharing and delete", role: .destructive) { Task { await change(.a, on: false, catalog: nil, shown: nil) } }
        } message: {
            Text("The photos already sent are deleted from the server. They stay on your iPhone.")
        }
    }

    private func binding(_ kind: ConsentKind, catalog: ConsentCatalog, shown: (title: String, body: String)) -> Binding<Bool> {
        Binding(
            get: { backend.hasConsent(kind) },
            set: { on in
                if !on && kind == .a {
                    confirmRevokeA = true
                } else {
                    Task { await change(kind, on: on, catalog: catalog, shown: shown) }
                }
            }
        )
    }

    private func change(_ kind: ConsentKind, on: Bool, catalog: ConsentCatalog?, shown: (title: String, body: String)?) async {
        busy = kind
        error = nil
        defer { busy = nil }
        do {
            if on, let catalog, let shown {
                try await backend.grant(kind, version: catalog.version, language: language, fingerprint: ConsentCatalog.fingerprint(title: shown.title, body: shown.body))
            } else if !on {
                try await backend.revoke(kind)
            }
        } catch {
            self.error = String(localized: "That didn't save. Check your connection and try again.")
        }
    }
}
