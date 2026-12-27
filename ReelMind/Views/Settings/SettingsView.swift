import SwiftUI
import UniformTypeIdentifiers
import AuthenticationServices

public struct SettingsView: View {
    @State public var viewModel = SettingsViewModel()
    @Environment(\.openURL) private var openURL

    @ViewBuilder
    private var iCloudSyncSection: some View {
        // iCloud Sync toggle: always shown, but disabled in server mode
        HStack {
            Text("iCloud Sync (CloudKit)")
            Spacer()
            Toggle("", isOn: $viewModel.iCloudSyncEnabled)
                .toggleStyle(.switch)
                .disabled(viewModel.useServerMode)
                .onChange(of: viewModel.iCloudSyncEnabled) { _, _ in
                    viewModel.saveSettings()
                }
        }

        // Notifications toggle (only shown when not in server mode)
        if !viewModel.useServerMode {
            HStack {
                Button {
                    Task {
                        await viewModel.requestNotificationPermission()
                        await viewModel.refreshNotificationStatus()
                    }
                } label: {
                    HStack {
                        Image(systemName: "bell.badge")
                        Text("Activar notificaciones de bóveda")
                    }
                }
                .disabled(viewModel.isSyncingICloud)

                if viewModel.notificationsEnabled {
                    Text("Activas")
                        .font(.caption2)
                        .foregroundStyle(.green)
                } else {
                    Text("Desactivadas")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }

        // Sync status and button (only shown when not in server mode)
        if !viewModel.useServerMode {
            HStack {
                Button {
                    Task {
                        await viewModel.syncICloudNow()
                    }
                } label: {
                    HStack {
                        Image(systemName: "arrow.counterclockwise")
                        Text("Sincronizar ahora")
                    }
                }
                .disabled(viewModel.isSyncingICloud)
                .foregroundStyle(viewModel.isSyncingICloud ? Color.primary : Color.accentColor)

                if viewModel.isSyncingICloud {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .scaleEffect(0.8)
                } else if viewModel.iCloudSyncEnabled {
                    Text(viewModel.iCloudSyncStatusText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var serverSection: some View {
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

        // OAuth Buttons section (always visible when in server mode, but can be shown elsewhere)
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
                            Image("google-logo") // Assuming asset, or use system image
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
            // ReelMind Cloud Subscription row inside serverSection
            HStack {
                Button {
                    Task {
                        await viewModel.showCloudSubscriptionSheet = true
                    }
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

    @ViewBuilder
    private var securitySection: some View {
        Section {
            Toggle("Lock with Face ID / Passcode", isOn: Binding(
                get: { AppLockService.shared.isBiometricEnabled },
                set: { AppLockService.shared.isBiometricEnabled = $0 }
            ))
            .tint(NeoBrutalTheme.lime)

            HStack {
                Label("Keychain Protection", systemImage: "lock.shield.fill")
                Spacer()
                Text("iOS Keychain")
                    .font(.caption)
                    .foregroundStyle(Color.green)
            }

            HStack {
                Label("Data Sandbox", systemImage: "iphone")
                Spacer()
                Text("On-Device Only")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
        } header: {
            HStack { Image(systemName: "lock.shield.fill"); Text("Security") }
        } footer: {
            Text("App requires passcode to open")
        }
    }

    @ViewBuilder
    private var backupSection: some View {
        Section {
            Button {
                Task {
                    await viewModel.prepareFullBackup()
                }
            } label: {
                Label("Exportar Backup Completo (JSON)", systemImage: "arrow.down.doc.fill")
            }

            Button {
                viewModel.showBackupImporter = true
            } label: {
                Label("Importar Backup Completo (JSON)", systemImage: "arrow.up.doc.fill")
            }

            if let backupMsg = viewModel.backupStatusMessage {
                Text(backupMsg)
                    .font(.caption)
                    .foregroundStyle(viewModel.backupSuccess == true ? Color.green : Color.red)
            }

            Button {
                Task {
                    await viewModel.prepareExport()
                }
            } label: {
                Label("Export Vault as Markdown", systemImage: "square.and.arrow.up")
            }

            Button(role: .destructive) {
                viewModel.showRestoreConfirmation = true
            } label: {
                Label("Restore Sample Reels", systemImage: "arrow.counterclockwise")
            }

            Button(role: .destructive) {
                viewModel.showDeleteAccountConfirmation = true
            } label: {
                Label("Eliminar cuenta y datos", systemImage: "trash.fill")
            }
        }
    }

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                // Section 0: Active Mode Banner
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: viewModel.useServerMode ? "server.rack" : "iphone")
                            .font(.title2)
                            .foregroundStyle(viewModel.useServerMode ? Color.green : Color.accentColor)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(viewModel.useServerMode ? "Modo Servidor Propio" : "Modo Local Autónomo")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.primary)

                                Text(viewModel.useServerMode ? "Activo" : "Local")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(viewModel.useServerMode ? Color.green.opacity(0.15) : Color.accentColor.opacity(0.15))
                                    .foregroundStyle(viewModel.useServerMode ? Color.green : Color.accentColor)
                                    .clipShape(Capsule())
                            }

                            Text(viewModel.useServerMode
                                 ? "El análisis de vídeo (yt-dlp + fotogramas) y la base de datos multiusuario se gestionan en tu servidor."
                                 : "El análisis se procesa directamente en tu iPhone usando tu clave personal de Gemini AI Studio.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                // Section 1: AI Engine Configuration (Zero-Server / App Store Friendly)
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
                        HStack(spacing: 6) {
                            Image(systemName: viewModel.connectionSuccess == true ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            Text(displayMessage)
                        }
                        .font(.footnote)
                        .foregroundStyle(viewModel.connectionSuccess == true ? Color.green : Color.red)
                    }
                } header: {
                    Text("AI Intelligence Engine")
                } footer: {
                    Text("ReelMind runs 100% locally on your iPhone using your private Gemini Key. Your data never touches any third-party server.")
                }

                // Section 2: Advanced Homelab Mode (Optional)
                serverSection

                // Section 3: Security & Privacy
                securitySection

                // Section 4: Vault Data & Backups
                backupSection

                // Section 4: About
                Section(header: Text("About ReelMind")) {
                    HStack {
                        Text("Mode")
                        Spacer()
                        Text(viewModel.useServerMode ? "Remote Server" : "Local Device (On-Device)")
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("Architecture")
                        Spacer()
                        Text("Swift 6 + MVVM")
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("Privacy")
                        Spacer()
                        Text("Local-First (On-Device)")
                            .foregroundStyle(.secondary)
                    }

                    // iCloud Sync section
                    Section { iCloudSyncSection }

                    if let privacyURL = URL(string: "https://github.com/EverFolk-Studio/reelmind-ios/blob/main/PrivacyPolicy.md") {
                        Link(destination: privacyURL) {
                            Label("Privacy Policy", systemImage: "hand.raised.fill")
                        }
                    }

                    if let termsURL = URL(string: "https://github.com/EverFolk-Studio/reelmind-ios/blob/main/TERMS.md") {
                        Link(destination: termsURL) {
                            Label("Terms of Service & DMCA", systemImage: "doc.text.fill")
                        }
                    }

                    if let supportURL = URL(string: "https://github.com/EverFolk-Studio/reelmind-ios/issues") {
                        Link(destination: supportURL) {
                            Label("Contact & Support", systemImage: "envelope.fill")
                        }
                    }

                    feedbackSectionButton
                }
            }
            .tint(Color.accentColor)
            .onDisappear {
                viewModel.saveSettings()
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $viewModel.showExportSheet) {
                NavigationStack {
                    ScrollView {
                        Text(viewModel.exportedMarkdown)
                            .font(.system(.caption, design: .monospaced))
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .navigationTitle("Vault Backup")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { viewModel.showExportSheet = false }
                        }
                        ToolbarItem(placement: .primaryAction) {
                            ShareLink(item: viewModel.exportedMarkdown) {
                                Label("Share", systemImage: "square.and.arrow.up")
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $viewModel.showBackupShareSheet) {
                NavigationStack {
                    VStack(spacing: 20) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(.green)

                        Text("Backup Completo Listo")
                            .font(.headline)

                        Text("Guarda este archivo JSON en Archivos o iCloud Drive. Incluye tus reels, carpetas, prompts, URL del servidor, claves y ajustes.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)

                        if let url = viewModel.backupFileURL {
                            ShareLink(item: url) {
                                Label("Guardar / Compartir Backup JSON", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .padding(.horizontal)
                        }
                    }
                    .padding()
                    .navigationTitle("Backup JSON")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cerrar") { viewModel.showBackupShareSheet = false }
                        }
                    }
                }
                .presentationDetents([.medium])
            }
            .fileImporter(
                isPresented: $viewModel.showBackupImporter,
                allowedContentTypes: [.json]
            ) { result in
                switch result {
                case .success(let url):
                    Task {
                        await viewModel.importFullBackup(from: url)
                    }
                case .failure(let error):
                    viewModel.backupSuccess = false
                    viewModel.backupStatusMessage = "Error seleccionando archivo: \(error.localizedDescription)"
                }
            }
            .scrollContentBackground(.hidden)
            .background(NeoBrutalTheme.canvas.ignoresSafeArea())
            .confirmationDialog("Restore Initial Samples?", isPresented: $viewModel.showRestoreConfirmation, titleVisibility: .visible) {
                Button("Restore Samples", role: .destructive) {
                    Task {
                        await viewModel.restoreSampleVault()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will reload the initial tutorial reels into your local vault.")
            }
            .confirmationDialog("¿Eliminar cuenta y datos?", isPresented: $viewModel.showDeleteAccountConfirmation, titleVisibility: .visible) {
                Button("Eliminar permanentemente", role: .destructive) {
                    Task {
                        await viewModel.deleteAccountAndData()
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se eliminarán permanentemente tus datos locales, credenciales del Keychain y, si estás conectado al servidor, tu cuenta en el servidor.")
            }
        }
    }

    private var feedbackSectionButton: some View {
        Button {
            let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.9.9"
            let buildVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
            let iosVersion = UIDevice.current.systemVersion
            let supportEmail = (Bundle.main.object(forInfoDictionaryKey: "SUPPORT_EMAIL") as? String) ?? "support@example.com"
            let subject = "ReelMind Feedback - v\(appVersion) (\(buildVersion))"
            let body = "App: ReelMind \(appVersion) (\(buildVersion))\niOS: \(iosVersion)\n\nFeedback / Bug:\n"
            let encodedSubject = subject.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let encodedBody = body.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            if let mailtoURL = URL(string: "mailto:\(supportEmail)?subject=\(encodedSubject)&body=\(encodedBody)") {
                openURL(mailtoURL)
            }
        } label: {
            Label("Enviar Feedback / Reportar Fallo", systemImage: "bubble.left.and.exclamationmark.bubble.right")
        }
    }
}
