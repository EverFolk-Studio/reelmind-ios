import SwiftUI
import AuthenticationServices

/// Self-hosted server mode configuration, PIN/PIN-registration, OAuth providers
/// and the ReelMind Cloud subscription entry point.
struct CloudAccountSection: View {
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        Section {
            Toggle("Self-Hosted Server Mode", isOn: $viewModel.useServerMode)
                .tint(NeoBrutalTheme.lime)
                .onChange(of: viewModel.useServerMode) { _, _ in
                    viewModel.saveSettings()
                }

            if viewModel.useServerMode {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Server URL")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    TextField("https://tu-servidor-reelmind.com", text: $viewModel.serverURL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onSubmit { viewModel.saveSettings() }
                }

                Picker("Acceso al Servidor", selection: $viewModel.authMode) {
                    Text("Iniciar Sesión").tag(0)
                    Text("Crear Cuenta").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.vertical, 4)

                if viewModel.authMode == 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Access PIN / Token")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        SecureField("PIN personal", text: $viewModel.apiToken)
                            .onSubmit { viewModel.saveSettings() }
                    }

                    Button {
                        Task {
                            await viewModel.testServerConnection()
                        }
                    } label: {
                        HStack {
                            if viewModel.isTestingServer {
                                ProgressView()
                                    .padding(.trailing, 4)
                            }
                            Label("Verify Server Connection", systemImage: "arrow.counterclockwise")
                        }
                    }
                    .disabled(viewModel.isTestingServer)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Nombre de Usuario")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        TextField("ej. carlos", text: $viewModel.registerUsername)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("PIN de Acceso")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        SecureField("Mínimo 8 caracteres", text: $viewModel.registerPIN)
                    }

                    Toggle("Acepto los Términos de Servicio y la Política de Privacidad", isOn: $viewModel.acceptedTerms)
                        .font(.caption)
                        .tint(NeoBrutalTheme.lime)

                    Button {
                        Task {
                            await viewModel.registerAccount()
                        }
                    } label: {
                        HStack {
                            if viewModel.isRegistering {
                                ProgressView()
                                    .padding(.trailing, 4)
                            }
                            Text("Crear Cuenta e Iniciar Sesión")
                        }
                    }
                    .disabled(viewModel.isRegistering || !viewModel.acceptedTerms)
                }

                if let msg = viewModel.serverStatusMessage {
                    HStack(spacing: 6) {
                        Image(systemName: viewModel.serverConnectionSuccess == true ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        Text(msg)
                    }
                    .font(.footnote)
                    .foregroundStyle(viewModel.serverConnectionSuccess == true ? Color.green : Color.red)
                }
            }
        } header: {
            Text("Advanced Setup")
        } footer: {
            Text("Server mode connects to your self-hosted instance for cloud-side analysis and synchronization.")
        }

        if viewModel.useServerMode {
            Section(header: Text("Authentication")) {
                HStack(spacing: 12) {
                    // Sign in with Apple button
                    SignInWithAppleButton(.signIn) { request in
                        request.requestedScopes = [.fullName, .email]
                    } onCompletion: { result in
                        Task { await viewModel.handleAppleSignIn(result) }
                    }
                    .frame(height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                    // Continue with Google button
                    Button {
                        Task { await viewModel.signInWithOAuth(provider: "google") }
                    } label: {
                        HStack {
                            Image("google-logo")
                                .renderingMode(.template)
                                .foregroundColor(.red)
                            Text("Continuar con Google")
                                .font(.subheadline)
                        }
                    }
                    .frame(height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .disabled(viewModel.isOAuthLoading)

                    // Continue with GitHub button
                    Button {
                        Task { await viewModel.signInWithOAuth(provider: "github") }
                    } label: {
                        HStack {
                            Image(systemName: "github")
                                .foregroundColor(.black)
                            Text("Continuar con GitHub")
                                .font(.subheadline)
                        }
                    }
                    .frame(height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .disabled(viewModel.isOAuthLoading)
                }
                .padding(.vertical, 4)

                if viewModel.isOAuthLoading {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .scaleEffect(0.8)
                }
            }

            Section {
                // ReelMind Cloud Subscription row
                HStack {
                    Button {
                        viewModel.showCloudSubscriptionSheet = true
                    } label: {
                        HStack {
                            Image(systemName: "cloud.fill")
                            Text("ReelMind Cloud (0,99 €/mes)")
                                .font(.subheadline)
                        }
                    }
                    .buttonStyle(.plain)

                    if SubscriptionService.shared.isCloudSubscribed {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                            .font(.subheadline)
                    }
                }
            }
        }
    }
}
