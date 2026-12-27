import SwiftUI

/// iCloud/CloudKit sync controls, push notification permission and CloudKit share status.
struct ICloudSyncSection: View {
    @Bindable var viewModel: SettingsViewModel

    private var cloudShareStatusText: String {
        if viewModel.useServerMode {
            return "No disponible (Modo Servidor)"
        }
        return viewModel.iCloudSyncEnabled ? "Disponible" : "Desactivado"
    }

    var body: some View {
        Section {
            // iCloud Sync toggle: always shown, but disabled in server mode
            HStack {
                Text("iCloud Sync (CloudKit)")
                Spacer()
                Toggle("", isOn: $viewModel.iCloudSyncEnabled)
                    .toggleStyle(.switch)
                    .disabled(viewModel.useServerMode)
                    .accessibilityLabel("iCloud Sync (CloudKit)")
                    .onChange(of: viewModel.iCloudSyncEnabled) { _, _ in
                        viewModel.saveSettings()
                    }
            }

            // Notifications control (only shown when not in server mode)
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

            // CloudKit share status
            HStack {
                Label("CloudKit Share", systemImage: "person.2.circle.fill")
                Spacer()
                Text(cloudShareStatusText)
                    .font(.caption)
                    .foregroundStyle(viewModel.iCloudSyncEnabled && !viewModel.useServerMode ? Color.green : Color.secondary)
            }
        } header: {
            HStack {
                Image(systemName: "icloud.fill")
                Text("iCloud Sync")
            }
        } footer: {
            Text("Sincroniza tu bóveda entre dispositivos con iCloud y comparte organizaciones mediante CloudKit.")
        }
    }
}
