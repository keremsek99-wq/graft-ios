import SwiftUI
import GraftKit

/// Email sign-in: the email carries a link (opened on this iPhone) and, with a custom template, a code.
struct SignInView: View {
    @Environment(Backend.self) private var backend
    @State private var email = ""
    @State private var code = ""
    @State private var sent = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                TextField("Email", text: $email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(sent)
            } footer: {
                Text("No password. We email you a sign-in link.")
            }
            if sent {
                Section {
                    TextField("6-digit code", text: $code)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                } header: {
                    Text("Check your email")
                } footer: {
                    Text("Open the link in the email on this iPhone. If the email shows a 6-digit code, you can type it here instead.")
                }
            }
            if let error {
                Section { Text(error).foregroundStyle(Theme.flag) }
            }
            Section {
                Button(sent ? LocalizedStringKey("Sign in with code") : LocalizedStringKey("Send sign-in email")) { Task { await submit() } }
                    .disabled(busy || !isValidEmail || (sent && code.count != 6))
                if sent {
                    Button("Use another email") {
                        sent = false
                        code = ""
                    }
                }
            }
        }
        .navigationTitle("Sign in")
    }

    private var isValidEmail: Bool {
        let e = email.trimmingCharacters(in: .whitespaces)
        return e.contains("@") && e.contains(".") && e.count <= 254
    }

    private func submit() async {
        busy = true
        error = nil
        defer { busy = false }
        let address = email.trimmingCharacters(in: .whitespaces).lowercased()
        do {
            if sent {
                try await backend.verify(email: address, code: code)
            } else {
                try await backend.sendSignInEmail(to: address)
                sent = true
            }
        } catch {
            self.error = sent ? String(localized: "That code didn't work. Ask for a new email.") : String(localized: "We couldn't send the email. Check the address and try again.")
        }
    }
}

/// Links the account to the clinic: the invite from a link, or the clinic's six-character code.
struct JoinClinicView: View {
    @Environment(Backend.self) private var backend
    @State private var code = ""
    @State private var firstName = ""
    @State private var language = AppConfig.deviceLanguage
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Form {
            if backend.pendingInvite != nil {
                Section {
                    Label("Your clinic's invite is ready.", systemImage: "checkmark.seal")
                } footer: {
                    Button("I don't have an invite, use a code") { backend.forgetInvite() }
                        .font(.footnote)
                }
            } else {
                Section {
                    TextField("Clinic code", text: $code)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .onChange(of: code) { _, new in code = String(new.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(6)) }
                } footer: {
                    Text("Six letters and numbers. Your clinic gives you this code.")
                }
            }
            Section {
                TextField("First name", text: $firstName)
                    .textContentType(.givenName)
                Picker("Language", selection: $language) {
                    ForEach(AppConfig.languages, id: \.self) { code in
                        Text(Locale.current.localizedString(forLanguageCode: code) ?? code).tag(code)
                    }
                }
            }
            if let error {
                Section { Text(error).foregroundStyle(Theme.flag) }
            }
            Section {
                Button("Join my clinic") { Task { await submit() } }
                    .disabled(busy || firstName.trimmingCharacters(in: .whitespaces).isEmpty || (backend.pendingInvite == nil && code.count != 6))
                Button("Sign out", role: .destructive) { Task { await backend.signOut() } }
            }
        }
        .navigationTitle("Your clinic")
    }

    private func submit() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await backend.join(clinicCode: code, firstName: firstName, language: language)
        } catch {
            let text = String(describing: error)
            if text.contains("invite_invalid") {
                self.error = String(localized: "This invite has expired or was already used. Ask your clinic for a new one, or use the clinic code.")
            } else if text.contains("code_invalid") {
                self.error = String(localized: "We don't recognise that clinic code.")
            } else {
                self.error = String(localized: "Something went wrong. Try again.")
            }
        }
    }
}

/// Procedure details. They set day 0 and the photo schedule; the clinic sees them.
struct SetupView: View {
    @Environment(Backend.self) private var backend
    @State private var opDate = Date()
    @State private var technique = "FUE"
    @State private var grafts = ""
    @State private var zones: Set<String> = ["hairline"]
    @State private var busy = false
    @State private var error: String?

    private let zoneNames: [(String, LocalizedStringKey)] = [("hairline", "Hairline"), ("mid", "Mid-scalp"), ("crown", "Crown")]

    var body: some View {
        Form {
            Section {
                DatePicker("Procedure date", selection: $opDate, in: ...Date(), displayedComponents: .date)
                Picker("Technique", selection: $technique) {
                    ForEach(["FUE", "DHI", "FUT"], id: \.self) { Text($0).tag($0) }
                }
                TextField("Grafts (optional)", text: $grafts)
                    .keyboardType(.numberPad)
            } footer: {
                Text("Your clinic can tell you these if you're not sure.")
            }
            Section("Areas") {
                ForEach(zoneNames, id: \.0) { zone in
                    Toggle(zone.1, isOn: Binding(
                        get: { zones.contains(zone.0) },
                        set: { on in if on { zones.insert(zone.0) } else { zones.remove(zone.0) } }
                    ))
                }
            }
            if let error {
                Section { Text(error).foregroundStyle(Theme.flag) }
            }
            Section {
                Button("Start my 12 months") { Task { await submit() } }
                    .disabled(busy || zones.isEmpty)
            }
        }
        .navigationTitle("Your procedure")
    }

    private func submit() async {
        busy = true
        error = nil
        defer { busy = false }
        let count = Int(grafts.filter(\.isNumber))
        do {
            try await backend.saveSetup(
                opDate: LocalDate(opDate),
                technique: technique,
                grafts: count.flatMap { (100...8000).contains($0) ? $0 : nil },
                zones: ["hairline", "mid", "crown"].filter { zones.contains($0) }
            )
        } catch {
            self.error = String(localized: "We couldn't save this. Check your connection and try again.")
        }
    }
}

struct SettingsView: View {
    @Environment(Backend.self) private var backend
    @State private var confirming = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Form {
            if let clinic = backend.clinic {
                Section("Your clinic") { Text(clinic.name) }
            }
            Section {
                NavigationLink("Consents") { ConsentsView() }
            }
            Section {
                ReferralRow()
            } footer: {
                Text("A personal link to your clinic's page. It counts how many people visit; nobody gets a reward or payment.")
            }
            Section {
                Button("Sign out") { Task { await backend.signOut() } }
            }
            Section {
                Button("Delete my account", role: .destructive) { confirming = true }
                    .disabled(busy)
            } footer: {
                Text("Deletes your photos, your answers and your account from GRAFT's servers. Photos and videos you saved to your own phone stay with you.")
            }
            if let error {
                Section { Text(error).foregroundStyle(Theme.flag) }
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Delete your account?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Delete account", role: .destructive) { Task { await delete() } }
        } message: {
            Text("This can't be undone.")
        }
    }

    private func delete() async {
        busy = true
        defer { busy = false }
        do {
            try await backend.deleteAccount()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
