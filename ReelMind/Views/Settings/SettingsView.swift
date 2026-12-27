import SwiftUI
import UniformTypeIdentifiers

/// Settings screen shell: composes focused section views and owns modal flows
/// whose presentation state is coordinated by `SettingsViewModel`.
public struct SettingsView: View {
    @State public var viewModel = SettingsViewModel()

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                activeModeBanner

                AIMotorSection(viewModel: viewModel)

                CloudAccountSection(viewModel: viewModel)

                SecuritySection()

                ICloudSyncSection(viewModel: viewModel)

                DataPrivacySection(viewModel: viewModel)

                AboutSection(useServerMode: viewModel.useServerMode)
            }
            .tint(Color.accentColor)
            .onDisappear {
                viewModel.saveSettings()
            }
            .navigationTitle("Ajustes")
            .sheet(isPresented: $viewModel.showExportSheet) {
                exportSheet
            }
            .sheet(isPresented: $viewModel.showBackupShareSheet) {
                backupShareSheet
            }
            .sheet(isPresented: $viewModel.showCloudSubscriptionSheet) {
                CloudSubscriptionView()
                    .environment(SubscriptionService.shared)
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
            .confirmationDialog("¿Restaurar ejemplos iniciales?", isPresented: $viewModel.showRestoreConfirmation, titleVisibility: .visible) {
                Button("Restaurar ejemplos", role: .destructive) {
                    Task {
                        await viewModel.restoreSampleVault()
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se volverán a cargar los reels de tutorial iniciales en tu baúl local.")
            }
            .confirmationDialog(
                "¿Restaurar la copia automática más reciente?",
                isPresented: $viewModel.showRestoreAutoBackupConfirmation,
                titleVisibility: .visible
            ) {
                Button("Restaurar copia", role: .destructive) {
                    Task {
                        await viewModel.restoreLatestAutoBackup()
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se reemplazarán tus reels, carpetas y prompts actuales por los de la copia automática más reciente. Tus credenciales del Keychain no se modifican.")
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

    // MARK: - Active Mode Banner

    @ViewBuilder
    private var activeModeBanner: some View {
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
    }

    // MARK: - Export Sheet

    @ViewBuilder
    private var exportSheet: some View {
        NavigationStack {
            ScrollView {
                Text(viewModel.exportedMarkdown)
                    .font(.system(.caption, design: .monospaced))
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Backup del Baúl")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { viewModel.showExportSheet = false }
                }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: viewModel.exportedMarkdown) {
                        Label("Compartir", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
    }

    // MARK: - Backup Share Sheet

    @ViewBuilder
    private var backupShareSheet: some View {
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
}
