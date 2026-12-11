import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(StatusRepository.self) private var repo
    @Environment(\.dismiss) private var dismiss

    @State private var portText = ""
    @State private var tokenDraft = ""
    @State private var testResult: Result<String, PiError>?
    @State private var testing = false
    @State private var confirmReset = false

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    field("Host") {
                        TextField("raspberrypi.local", text: $settings.host)
                            .textContentType(.URL)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    NavigationLink {
                        PairingView()
                    } label: {
                        Label(settings.hasToken ? "Paired · pair again" : "Pair with code",
                              systemImage: settings.hasToken ? "checkmark.seal.fill" : "number.square")
                            .foregroundStyle(settings.hasToken ? Deck.normal : Deck.ink)
                    }
                    .disabled(settings.host.trimmingCharacters(in: .whitespaces).isEmpty)
                    field("Port") {
                        TextField("8765", text: $portText)
                            .onSubmit { applyPort() }
                    }
                    Button {
                        Task { await runTest() }
                    } label: {
                        HStack {
                            Text("Test Connection")
                            Spacer()
                            if testing { ProgressView().frame(width: 18) }
                        }
                    }
                    .disabled(testing)
                    if let testResult {
                        switch testResult {
                        case .success(let text):
                            Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(Deck.normal).font(.footnote)
                        case .failure(let error):
                            Label(error.message, systemImage: "xmark.octagon.fill").foregroundStyle(Deck.high).font(.footnote)
                        }
                    }
                } header: {
                    Text("Raspberry Pi")
                } footer: {
                    Text("On the Pi, open Cyberdeck Chat → Settings → Pair Apple Watch (or run cyberdeck-pair), then enter the 6-digit code here.")
                }

                Section {
                    field(settings.hasToken ? "Token · saved" : "Token") {
                        SecureField(settings.hasToken ? "Replace token" : "Paste API token", text: $tokenDraft)
                            .onSubmit { saveToken() }
                    }
                } header: {
                    Text("Advanced")
                } footer: {
                    Text("Only if pairing isn't possible. Stored in the Keychain and never shown again.")
                }

                Section("Display") {
                    Picker("Start In", selection: $settings.startMode) {
                        ForEach(StartMode.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Refresh", selection: $settings.refreshSeconds) {
                        ForEach(AppSettings.refreshChoices, id: \.self) { Text("\(Int($0)) s").tag($0) }
                    }
                    Picker("Animation", selection: $settings.intensity) {
                        ForEach(AnimationIntensity.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Celsius", isOn: $settings.celsius)
                }

                Section {
                    Toggle("Demo Mode", isOn: $settings.demoMode)
                } footer: {
                    Text("Simulated data, clearly labelled DEMO. Never cached as real readings.")
                }

                Section {
                    Button("Reset Configuration", role: .destructive) { confirmReset = true }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { close() }
                }
            }
            .confirmationDialog("Reset everything?", isPresented: $confirmReset) {
                Button("Reset", role: .destructive) {
                    settings.reset()
                    portText = String(settings.port)
                    tokenDraft = ""
                    testResult = nil
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Clears the address, token and preferences.")
            }
        }
        .onAppear { portText = String(settings.port) }
        // However the sheet closes (Done or the system close button), apply and reconnect.
        .onDisappear {
            applyPort()
            saveToken()
            repo.restart()
        }
    }

    private func field<F: View>(_ label: String, @ViewBuilder _ content: () -> F) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(Deck.inkDim)
            content()
        }
    }

    private func applyPort() {
        if let p = Int(portText.trimmingCharacters(in: .whitespaces)), (1...65_535).contains(p) {
            settings.port = p
        } else {
            portText = String(settings.port)
            testResult = .failure(.notConfigured("Port must be 1–65535."))
        }
    }

    private func saveToken() {
        guard !tokenDraft.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        settings.setToken(tokenDraft)
        tokenDraft = "" // the field never shows the saved token
    }

    private func runTest() async {
        applyPort()
        saveToken()
        testing = true
        testResult = await repo.testConnection()
        testing = false
    }

    private func close() { dismiss() }
}
