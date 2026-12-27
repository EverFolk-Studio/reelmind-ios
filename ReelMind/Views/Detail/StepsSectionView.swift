import SwiftUI
import UIKit

public struct StepsSectionView: View {
    public let steps: [String]
    public let onCopy: ((String) -> Void)?

    public init(steps: [String], onCopy: ((String) -> Void)? = nil) {
        self.steps = steps
        self.onCopy = onCopy
    }

    private var formattedAllSteps: String {
        steps.enumerated()
            .map { "\($0.offset + 1). \($0.element)" }
            .joined(separator: "\n")
    }

    private func copyText(_ text: String) {
        if let onCopy {
            onCopy(text)
        } else {
            UIPasteboard.general.string = text
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Step-by-Step Blueprint", systemImage: "list.number")
                    .font(.headline)
                    .foregroundStyle(.primary)

                Spacer()

                Button {
                    copyText(formattedAllSteps)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.12))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Capsule())
                }
                .accessibilityLabel("Copiar guía paso a paso")
            }

            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.caption.bold())
                        .frame(width: 24, height: 24)
                        .background(Color.accentColor.opacity(0.15))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Circle())

                    Text(step)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)

                    Spacer(minLength: 4)

                    Button {
                        copyText(step)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Copiar paso \(index + 1)")
                }
                .padding(.vertical, 4)
                .contextMenu {
                    Button("Copiar paso", systemImage: "doc.on.doc") {
                        copyText(step)
                    }
                    Button("Copiar toda la guía", systemImage: "list.number") {
                        copyText(formattedAllSteps)
                    }
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(.rect(cornerRadius: 14))
    }
}
