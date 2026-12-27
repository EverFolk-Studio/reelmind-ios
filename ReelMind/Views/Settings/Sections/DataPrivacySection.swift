import SwiftUI
import UIKit

/// Backups, Markdown export, cache cleanup, legal links and destructive account actions.
struct DataPrivacySection: View {
    @Bindable var viewModel: SettingsViewModel
    @Environment(\.openURL) private var openURL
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

            feedbackButton
        } header: {
            Text("Legal & Support")
        }
    }

    private var feedbackButton: some View {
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
