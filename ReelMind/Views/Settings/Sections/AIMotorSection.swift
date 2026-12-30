import SwiftUI

/// AI analysis configuration. Cloud AI is managed through ReelMind Cloud or a
/// self-hosted server; no external API keys are requested inside the iOS app.
struct AIMotorSection: View {
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        Section {
            HStack(spacing: 8) {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(Color.accentColor)
                Text(viewModel.useServerMode
                     ? "In Server Mode, your self-hosted instance manages AI analysis with its own backend configuration."
                     : "AI analysis is managed with ReelMind Cloud. Activate your subscription in Settings to start analyzing reels.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)

            if viewModel.useServerMode {
                Picker("AI Model", selection: $viewModel.geminiModel) {
                    Text("Gemini 3.5 Flash Lite (Recommended)").tag("gemini-3.5-flash-lite")
                    Text("Gemini 3.8 Flash (Balanced)").tag("gemini-3.8-flash")
                    Text("Gemini 3.1 Flash Lite").tag("gemini-3.1-flash-lite")
                    Text("Gemini 3.8 Pro (Deep Reasoning)").tag("gemini-3.8-pro")
                }
                .onChange(of: viewModel.geminiModel) { _, _ in
                    viewModel.saveSettings()
                }
            }
        } header: {
            Text("AI Intelligence Engine")
        } footer: {
            Text("ReelMind Cloud includes managed AI analysis with no extra setup or external accounts required.")
        }
    }
}
