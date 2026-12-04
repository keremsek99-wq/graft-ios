import SwiftUI
import GraftKit

/// "Is this normal?": what is expected at this stage, and the signs to write to the clinic about.
/// No diagnosis. A warning sign opens the clinic's WhatsApp in one tap and shows up in the panel.
struct NormalCheckView: View {
    let engine: PhaseEngine
    let day: Int

    @Environment(Backend.self) private var backend
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale
    @State private var chosenFlag: Symptom?

    private var language: String { backend.patient?.language ?? locale.language.languageCode?.identifier ?? "en" }

    var body: some View {
        let symptoms = engine.symptoms(forDay: day)
        List {
            Section {
                Text("Day \(day) · \(engine.phase(forDay: day).name.text(language))")
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink2)
            }
            Section {
                ForEach(symptoms.normal) { symptom in
                    DisclosureGroup {
                        Text(symptom.explanation.text(language))
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    } label: {
                        Label(symptom.label.text(language), systemImage: "checkmark.circle")
                            .foregroundStyle(Theme.normal)
                    }
                }
            } header: {
                Text("Normal right now")
            }
            Section {
                ForEach(symptoms.flags) { symptom in
                    Button { chosenFlag = symptom } label: {
                        Label(symptom.label.text(language), systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.flag)
                    }
                }
            } header: {
                Text("Write to your clinic")
            } footer: {
                Text("This list doesn't diagnose anything. If something worries you, write to your clinic. In an emergency, call your local emergency number.")
            }
            Section {
                Text("Your clinic's instructions come first.")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.ink2)
            }
        }
        .navigationTitle("Is this normal?")
        .task { await backend.track(.normalCheck) }
        .confirmationDialog(
            chosenFlag.map { $0.label.text(language) } ?? "",
            isPresented: Binding(get: { chosenFlag != nil }, set: { if !$0 { chosenFlag = nil } }),
            titleVisibility: .visible,
            presenting: chosenFlag
        ) { symptom in
            if let link = whatsappLink(for: symptom) {
                Button("Write to \(clinicName) on WhatsApp") {
                    Task {
                        await backend.reportFlag(symptom.key)
                        await backend.track(.whatsappOpen)
                        openURL(link)
                    }
                }
            } else {
                Button("Let \(clinicName) know") {
                    Task { await backend.reportFlag(symptom.key) }
                }
            }
        } message: { _ in
            Text("Your clinic will see this in its list. If it's urgent, also call them.")
        }
    }

    private var clinicName: String { backend.clinic?.name ?? String(localized: "your clinic") }

    private func whatsappLink(for symptom: Symptom) -> URL? {
        guard let phone = backend.clinic?.whatsapp?.filter(\.isNumber), phone.count >= 8 else { return nil }
        let name = backend.patient?.firstName ?? ""
        let text = String(localized: "Hello, this is \(name) (GRAFT, day \(day)). I have: \(symptom.label.text(language)).")
        var parts = URLComponents(string: "https://wa.me/\(phone)")
        parts?.queryItems = [URLQueryItem(name: "text", value: text)]
        return parts?.url
    }
}
