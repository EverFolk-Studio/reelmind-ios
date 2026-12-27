import SwiftUI
import UIKit

/// Backups, Markdown export, cache cleanup, legal links and destructive account actions.
struct DataPrivacySection: View {
    @Bindable var viewModel: SettingsViewModel
    @Environment(\.openURL) private var openURL
    @AppStorage(AnalyticsService.enabledDefaultsKey, store: UserDefaults.appGroup)
    private var analyticsEnabled = true
    @State private var cacheCleanupMessage: String?

    var body: some View {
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

            Button(role: .destructive) {
                viewModel.showRestoreAutoBackupConfirmation = true
            } label: {
                Label("Restaurar copia automática", systemImage: "clock.arrow.circlepath")
            }
            .disabled(viewModel.latestAutoBackupDate == nil)

            if let latestAutoBackupDate = viewModel.latestAutoBackupDate {
                Text("Última copia automática: \(latestAutoBackupDate.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Aún no hay copias automáticas disponibles.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
        } header: {
            Text("Data & Backups")
        }
        .task {
            await viewModel.refreshLatestAutoBackupDate()
        }

        Section {
            Button {
                viewModel.clearTemporaryCaches()
                cacheCleanupMessage = "Caché temporal y backups temporales eliminados."
            } label: {
                Label("Limpiar caché temporal", systemImage: "trash.slash.fill")
            }

            if let cacheCleanupMessage {
                Text(cacheCleanupMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Storage & Cache")
        } footer: {
            Text("Elimina la caché de red y los archivos de backup temporales sin afectar a tu bóveda.")
        }

        Section {
            Toggle(isOn: $analyticsEnabled) {
                Label("Estadísticas anónimas locales", systemImage: "chart.bar.xaxis")
            }
        } header: {
            Text("Privacidad")
        } footer: {
            Text("Solo se registran contadores anónimos en este dispositivo (sin URLs, títulos, correos ni datos personales). Puedes desactivarlo en cualquier momento.")
        }

        Section {
            Link(destination: SupportContact.privacyPolicyURL) {
                Label("Privacy Policy", systemImage: "hand.raised.fill")
            }

            Link(destination: SupportContact.termsOfServiceURL) {
                Label("Terms of Service & DMCA", systemImage: "doc.text.fill")
            }

            Link(destination: SupportContact.supportURL) {
                Label("Contact & Support", systemImage: "envelope.fill")
            }

            feedbackButton
        } header: {
            Text("Legal & Support")
        }
    }

    private var feedbackButton: some View {
        Button {
            if let mailtoURL = SupportContact.feedbackURL(iosVersion: UIDevice.current.systemVersion) {
                openURL(mailtoURL)
            }
        } label: {
            Label("Enviar Feedback / Reportar Fallo", systemImage: "bubble.left.and.exclamationmark.bubble.right")
        }
    }
}
