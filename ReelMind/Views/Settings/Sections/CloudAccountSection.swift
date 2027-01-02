import SwiftUI
import AuthenticationServices

/// Self-hosted server mode configuration, PIN/PIN-registration, OAuth providers
/// and the ReelMind Cloud subscription entry point.
struct CloudAccountSection: View {
    @Bindable var viewModel: SettingsViewModel
    @State private var isEditingServerConfig: Bool = false
    @State private var showingTipJarSheet: Bool = false

    private var hasConfiguredServer: Bool {
        !viewModel.serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (viewModel.isServerAuthenticated
                || !viewModel.apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        Section {
            // ReelMind Cloud Subscription row — always visible in Settings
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

            Button {
                showingTipJarSheet = true
            } label: {
                Label("Apoyar a ReelMind (Propina)", systemImage: "bolt.heart.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color.pink)
            }
            .buttonStyle(.plain)
        } header: {
            Text("Suscripción")
        } footer: {
            Text("Activa ReelMind Cloud para el análisis con IA sin configurar nada.")
        }
        .sheet(isPresented: $showingTipJarSheet) {
            TipJarSheet()
        }

        Section {
            Toggle("Modo Servidor Propio", isOn: $viewModel.useServerMode)
                .tint(NeoBrutalTheme.lime)
                .onChange(of: viewModel.useServerMode) { _, _ in
                    viewModel.saveSettings()
                }

            if viewModel.useServerMode {
                if hasConfiguredServer && !isEditingServerConfig {
                    // Protected / collapsed mode: prevents accidental deletion of server URL or PIN
                    HStack(spacing: 10) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Servidor protegido")
                                .font(.subheadline.bold())
                            Text(viewModel.serverURL)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text("Credenciales guardadas")
                                .font(.caption2)
                                .foregroundStyle(.green)
                        }
                        Spacer()
                        Button {
                            isEditingServerConfig = true
                        } label: {
                            Label("Editar", systemImage: "pencil")
                                .font(.footnote)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.vertical, 2)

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
                            Label("Verificar Conexión con el Servidor", systemImage: "arrow.counterclockwise")
                        }
                    }
                    .disabled(viewModel.isTestingServer)
                } else {
                    // Edit mode: full editable fields
                    VStack(alignment: .leading, spacing: 4) {
                        Text("URL del Servidor")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        TextField("https://tu-servidor-reelmind.com", text: $viewModel.serverURL)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .onChange(of: viewModel.serverURL) { _, _ in
                                viewModel.normalizeServerURLScheme()
                            }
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
                            Text("PIN / Token de Acceso")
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
                                Label("Verificar Conexión con el Servidor", systemImage: "arrow.counterclockwise")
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

                    if hasConfiguredServer {
                        Button {
                            viewModel.saveSettings()
                            isEditingServerConfig = false
                        } label: {
                            Label("Guardar y bloquear", systemImage: "lock.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(NeoBrutalTheme.lime)
                    }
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
            Text("Configuración Avanzada")
        } footer: {
            Text("El modo servidor conecta con tu instancia propia para análisis en la nube y sincronización.")
        }

        if viewModel.useServerMode {
            Section(header: Text("Autenticación")) {
                if viewModel.isServerAuthenticated {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title2)
                                .foregroundStyle(.green)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("Sesión iniciada")
                                        .font(.subheadline.bold())
                                    if viewModel.isServerAdmin {
                                        Text("Admin")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.2))
                                            .foregroundStyle(.orange)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text(viewModel.authenticatedUsername ?? "Usuario")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                if let providerLabel = providerDisplayName(viewModel.authenticatedProvider) {
                                    Text("Proveedor: \(providerLabel)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        Button(role: .destructive) {
                            Task {
                                await viewModel.logoutServerSession()
                            }
                        } label: {
                            Label("Cerrar sesión", systemImage: "rectangle.portrait.and.arrow.right")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                    }
                    .padding(.vertical, 4)
                } else {
                    OAuthButtonsStack(viewModel: viewModel)
                        .padding(.vertical, 4)
                }

                if viewModel.isOAuthLoading {
                    HStack {
                        Spacer()
                        ProgressView()
                            .progressViewStyle(.circular)
                        Spacer()
                    }
                }
            }
            .task(id: viewModel.useServerMode) {
                if viewModel.useServerMode {
                    await viewModel.refreshServerSession()
                }
            }
        }
    }

    private func providerDisplayName(_ provider: String?) -> String? {
        guard let raw = provider?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        switch raw.lowercased() {
        case "google": return "Google"
        case "apple": return "Apple"
        case "github": return "GitHub"
        case "pin": return "PIN"
        default: return raw.capitalized
        }
    }
}

private struct OAuthButtonsStack: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    var viewModel: SettingsViewModel

    var body: some View {
        VStack(spacing: 10) {
            // 1. Official Sign in with Apple
            SignInWithAppleButton(.signIn) { request in
                request.requestedScopes = [.fullName, .email]
            } onCompletion: { result in
                Task { await viewModel.handleAppleSignIn(result) }
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .disabled(viewModel.isOAuthLoading)

            // 2. Official Google Sign-In styling
            Button {
                Task {
                    await viewModel.signInWithOAuth(provider: "google") { url, scheme in
                        try await webAuthenticationSession.authenticate(using: url, callbackURLScheme: scheme)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    GoogleGLogo()
                        .frame(width: 18, height: 18)
                    Text("Continuar con Google")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color(red: 31/255, green: 31/255, blue: 31/255))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(red: 218/255, green: 220/255, blue: 224/255), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isOAuthLoading)

            // 3. Official GitHub Sign-In styling
            Button {
                Task {
                    await viewModel.signInWithOAuth(provider: "github") { url, scheme in
                        try await webAuthenticationSession.authenticate(using: url, callbackURLScheme: scheme)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    GitHubOctocatLogo()
                        .frame(width: 18, height: 18)
                        .foregroundStyle(.white)
                    Text("Continuar con GitHub")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(Color(red: 36/255, green: 41/255, blue: 47/255))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.white.opacity(colorScheme == .dark ? 0.16 : 0), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isOAuthLoading)
        }
    }
}

private struct GoogleGLogo: View {
    var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height) / 24.0
            context.scaleBy(x: s, y: s)

            // Blue
            var blue = Path()
            blue.move(to: CGPoint(x: 22.56, y: 12.25))
            blue.addCurve(to: CGPoint(x: 22.36, y: 10), control1: CGPoint(x: 22.56, y: 11.47), control2: CGPoint(x: 22.49, y: 10.72))
            blue.addLine(to: CGPoint(x: 12, y: 10))
            blue.addLine(to: CGPoint(x: 12, y: 14.26))
            blue.addLine(to: CGPoint(x: 17.92, y: 14.26))
            blue.addCurve(to: CGPoint(x: 15.71, y: 17.57), control1: CGPoint(x: 17.66, y: 15.63), control2: CGPoint(x: 16.88, y: 16.79))
            blue.addLine(to: CGPoint(x: 15.71, y: 20.34))
            blue.addLine(to: CGPoint(x: 19.28, y: 20.34))
            blue.addCurve(to: CGPoint(x: 22.56, y: 12.25), control1: CGPoint(x: 21.36, y: 18.42), control2: CGPoint(x: 22.56, y: 15.6))
            blue.closeSubpath()
            context.fill(blue, with: .color(Color(red: 66/255, green: 133/255, blue: 244/255)))

            // Green
            var green = Path()
            green.move(to: CGPoint(x: 12, y: 23))
            green.addCurve(to: CGPoint(x: 19.28, y: 20.34), control1: CGPoint(x: 14.97, y: 23), control2: CGPoint(x: 17.46, y: 22.02))
            green.addLine(to: CGPoint(x: 15.71, y: 17.57))
            green.addCurve(to: CGPoint(x: 12, y: 18.63), control1: CGPoint(x: 14.73, y: 18.23), control2: CGPoint(x: 13.48, y: 18.63))
            green.addCurve(to: CGPoint(x: 5.84, y: 14.09), control1: CGPoint(x: 9.14, y: 18.63), control2: CGPoint(x: 6.71, y: 16.7))
            green.addLine(to: CGPoint(x: 2.18, y: 14.09))
            green.addLine(to: CGPoint(x: 2.18, y: 16.93))
            green.addCurve(to: CGPoint(x: 12, y: 23), control1: CGPoint(x: 4.02, y: 20.57), control2: CGPoint(x: 7.77, y: 23))
            green.closeSubpath()
            context.fill(green, with: .color(Color(red: 52/255, green: 168/255, blue: 83/255)))

            // Yellow
            var yellow = Path()
            yellow.move(to: CGPoint(x: 5.84, y: 14.09))
            yellow.addCurve(to: CGPoint(x: 5.49, y: 12), control1: CGPoint(x: 5.62, y: 13.43), control2: CGPoint(x: 5.49, y: 12.73))
            yellow.addCurve(to: CGPoint(x: 5.84, y: 9.91), control1: CGPoint(x: 5.49, y: 11.27), control2: CGPoint(x: 5.62, y: 10.57))
            yellow.addLine(to: CGPoint(x: 5.84, y: 7.07))
            yellow.addLine(to: CGPoint(x: 2.18, y: 7.07))
            yellow.addCurve(to: CGPoint(x: 1, y: 12), control1: CGPoint(x: 1.43, y: 8.55), control2: CGPoint(x: 1, y: 10.22))
            yellow.addCurve(to: CGPoint(x: 2.18, y: 16.93), control1: CGPoint(x: 1, y: 13.78), control2: CGPoint(x: 1.43, y: 15.45))
            yellow.addLine(to: CGPoint(x: 5.84, y: 14.09))
            yellow.closeSubpath()
            context.fill(yellow, with: .color(Color(red: 251/255, green: 188/255, blue: 5/255)))

            // Red
            var red = Path()
            red.move(to: CGPoint(x: 12, y: 5.38))
            red.addCurve(to: CGPoint(x: 16.21, y: 7.02), control1: CGPoint(x: 13.62, y: 5.38), control2: CGPoint(x: 15.06, y: 5.94))
            red.addLine(to: CGPoint(x: 19.36, y: 3.87))
            red.addCurve(to: CGPoint(x: 12, y: 1), control1: CGPoint(x: 17.45, y: 2.09), control2: CGPoint(x: 14.97, y: 1))
            red.addCurve(to: CGPoint(x: 2.18, y: 7.07), control1: CGPoint(x: 7.77, y: 1), control2: CGPoint(x: 4.02, y: 3.43))
            red.addLine(to: CGPoint(x: 5.84, y: 9.91))
            red.addCurve(to: CGPoint(x: 12, y: 5.38), control1: CGPoint(x: 6.71, y: 7.3), control2: CGPoint(x: 9.14, y: 5.38))
            red.closeSubpath()
            context.fill(red, with: .color(Color(red: 234/255, green: 67/255, blue: 53/255)))
        }
    }
}

private struct GitHubOctocatLogo: View {
    var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height) / 24.0
            context.scaleBy(x: s, y: s)

            var p = Path()
            p.move(to: CGPoint(x: 12, y: 1.5))
            p.addCurve(to: CGPoint(x: 1.5, y: 12), control1: CGPoint(x: 6.2, y: 1.5), control2: CGPoint(x: 1.5, y: 6.2))
            p.addCurve(to: CGPoint(x: 8.68, y: 21.96), control1: CGPoint(x: 1.5, y: 16.64), control2: CGPoint(x: 4.51, y: 20.57))
            p.addCurve(to: CGPoint(x: 9.38, y: 21.35), control1: CGPoint(x: 9.2, y: 22.05), control2: CGPoint(x: 9.38, y: 21.74))
            p.addLine(to: CGPoint(x: 9.38, y: 19.2))
            p.addCurve(to: CGPoint(x: 6.25, y: 17.9), control1: CGPoint(x: 6.46, y: 19.83), control2: CGPoint(x: 5.85, y: 17.9))
            p.addCurve(to: CGPoint(x: 4.9, y: 16.3), control1: CGPoint(x: 5.77, y: 16.7), control2: CGPoint(x: 5.08, y: 16.38))
            p.addCurve(to: CGPoint(x: 5.0, y: 16.0), control1: CGPoint(x: 4.0, y: 15.69), control2: CGPoint(x: 4.97, y: 15.4))
            p.addCurve(to: CGPoint(x: 6.62, y: 17.1), control1: CGPoint(x: 6.07, y: 16.08), control2: CGPoint(x: 6.63, y: 17.1))
            p.addCurve(to: CGPoint(x: 9.42, y: 17.85), control1: CGPoint(x: 7.56, y: 18.7), control2: CGPoint(x: 9.08, y: 18.24))
            p.addCurve(to: CGPoint(x: 10.12, y: 16.32), control1: CGPoint(x: 9.51, y: 17.17), control2: CGPoint(x: 9.79, y: 16.7))
            p.addCurve(to: CGPoint(x: 5.4, y: 11.2), control1: CGPoint(x: 7.78, y: 16.05), control2: CGPoint(x: 5.4, y: 15.15))
            p.addCurve(to: CGPoint(x: 6.48, y: 8.38), control1: CGPoint(x: 5.4, y: 10.07), control2: CGPoint(x: 5.8, y: 9.15))
            p.addCurve(to: CGPoint(x: 6.58, y: 5.6), control1: CGPoint(x: 6.37, y: 8.11), control2: CGPoint(x: 6.01, y: 7.03))
            p.addCurve(to: CGPoint(x: 9.47, y: 6.69), control1: CGPoint(x: 6.58, y: 5.6), control2: CGPoint(x: 7.46, y: 5.32))
            p.addCurve(to: CGPoint(x: 12, y: 6.35), control1: CGPoint(x: 10.31, y: 6.46), control2: CGPoint(x: 11.2, y: 6.35))
            p.addCurve(to: CGPoint(x: 14.53, y: 6.69), control1: CGPoint(x: 12.8, y: 6.35), control2: CGPoint(x: 13.69, y: 6.46))
            p.addCurve(to: CGPoint(x: 17.42, y: 5.6), control1: CGPoint(x: 16.54, y: 5.32), control2: CGPoint(x: 17.42, y: 5.6))
            p.addCurve(to: CGPoint(x: 17.52, y: 8.38), control1: CGPoint(x: 17.99, y: 7.03), control2: CGPoint(x: 17.63, y: 8.11))
            p.addCurve(to: CGPoint(x: 18.6, y: 11.2), control1: CGPoint(x: 18.2, y: 9.15), control2: CGPoint(x: 18.6, y: 10.07))
            p.addCurve(to: CGPoint(x: 13.87, y: 16.32), control1: CGPoint(x: 18.6, y: 15.16), control2: CGPoint(x: 16.21, y: 16.05))
            p.addCurve(to: CGPoint(x: 14.62, y: 18.26), control1: CGPoint(x: 14.28, y: 16.68), control2: CGPoint(x: 14.62, y: 17.34))
            p.addLine(to: CGPoint(x: 14.62, y: 21.35))
            p.addCurve(to: CGPoint(x: 15.32, y: 21.96), control1: CGPoint(x: 14.62, y: 21.74), control2: CGPoint(x: 14.8, y: 22.05))
            p.addCurve(to: CGPoint(x: 22.5, y: 12), control1: CGPoint(x: 19.49, y: 20.57), control2: CGPoint(x: 22.5, y: 16.64))
            p.addCurve(to: CGPoint(x: 12, y: 1.5), control1: CGPoint(x: 22.5, y: 6.2), control2: CGPoint(x: 17.8, y: 1.5))
            p.closeSubpath()
            context.fill(p, with: .foreground)
        }
    }
}
