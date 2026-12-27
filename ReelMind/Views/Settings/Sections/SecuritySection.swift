import SwiftUI

/// Face ID / passcode lock and on-device storage summary.
struct SecuritySection: View {
    var body: some View {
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
}
