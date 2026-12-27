import SwiftUI

/// Face ID / passcode lock and on-device storage summary.
struct SecuritySection: View {
    var body: some View {
        Section {
            Toggle("Bloquear con Face ID / Código", isOn: Binding(
                get: { AppLockService.shared.isBiometricEnabled },
                set: { AppLockService.shared.isBiometricEnabled = $0 }
            ))
            .tint(NeoBrutalTheme.lime)

            HStack {
                Label("Protección en Llavero", systemImage: "lock.shield.fill")
                Spacer()
                Text("Llavero de iOS")
                    .font(.caption)
                    .foregroundStyle(Color.green)
            }

            HStack {
                Label("Aislamiento de datos", systemImage: "iphone")
                Spacer()
                Text("Solo en el dispositivo")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
        } header: {
            HStack { Image(systemName: "lock.shield.fill"); Text("Seguridad") }
        } footer: {
            Text("La app pedirá código o Face ID al abrirse")
        }
    }
}
