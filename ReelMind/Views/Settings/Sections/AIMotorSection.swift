import SwiftUI

/// Gemini BYOK configuration: API key, model selection and engine verification.
struct AIMotorSection: View {
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        Section {
            if viewModel.useServerMode {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(Color.accentColor)
                    Text("In Server Mode, your self-hosted instance uses the key configured in its backend. The local key is optional as a backup.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Google Gemini API Key")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)

                SecureField("AIzaSy...", text: $viewModel.geminiApiKey)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { viewModel.saveSettings() }
            }

            if let url = URL(string: "https://aistudio.google.com/app/apikey") {
                Link(destination: url) {
                    HStack(spacing: 6) {
                        Image(systemName: "key.fill")
                        Text("Get Free Gemini Key (1 click)")
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                }
            }

            Picker("AI Model", selection: $viewModel.geminiModel) {
                Text("Gemini 3.5 Flash Lite (Recommended)").tag("gemini-3.5-flash-lite")
                Text("Gemini 3.8 Flash (Balanced)").tag("gemini-3.8-flash")
                Text("Gemini 3.1 Flash Lite").tag("gemini-3.1-flash-lite")
                Text("Gemini 3.8 Pro (Deep Reasoning)").tag("gemini-3.8-pro")
            }
            .onChange(of: viewModel.geminiModel) { _, _ in
                viewModel.saveSettings()
            }

            Button {
                Task {
                    await viewModel.testConnection()
                }
            } label: {
                HStack {
                    if viewModel.isTesting {
                        ProgressView()
                            .padding(.trailing, 4)
                    }
                    Text("Verify AI Engine")
                }
            }
            .disabled(viewModel.isTesting)

            if let message = viewModel.statusMessage {
                let displayMessage = message.isEmpty ? "No messages" : message
                let isError = viewModel.connectionSuccess == false
                HStack(spacing: 6) {
                    Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    Text(displayMessage)
                }
                .font(.footnote)
                .foregroundStyle(isError ? Color.red : Color.green)
            }
        } header: {
            Text("AI Intelligence Engine")
        } footer: {
            Text("ReelMind runs 100% locally on your iPhone using your private Gemini Key. Your data never touches any third-party server.")
        }
    }
}
