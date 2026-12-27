import SwiftUI

/// Read-only summary of the active operating mode and architecture.
struct AboutSection: View {
    let useServerMode: Bool

    var body: some View {
        Section(header: Text("About ReelMind")) {
            HStack {
                Text("Mode")
                Spacer()
                Text(useServerMode ? "Remote Server" : "Local Device (On-Device)")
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
        }
    }
}
