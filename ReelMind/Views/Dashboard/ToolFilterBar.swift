import SwiftUI

/// Horizontal AI tools filter bar. Hidden by the parent when no tools are assigned.
struct ToolFilterBar: View {
    let tools: [String]
    @Binding var selectedTool: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button {
                    selectedTool = nil
                } label: {
                    Text("All Tools")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(selectedTool == nil ? Color(.label) : Color(.tertiarySystemFill))
                        .foregroundStyle(selectedTool == nil ? Color(.systemBackground) : .primary)
                        .clipShape(Capsule())
                }
                .accessibilityLabel("Show all AI tools")

                ForEach(tools, id: \.self) { tool in
                    Button {
                        selectedTool = (selectedTool == tool) ? nil : tool
                    } label: {
                        Text(tool)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(selectedTool == tool ? Color.accentColor : Color(.tertiarySystemFill))
                            .foregroundStyle(selectedTool == tool ? .white : .primary)
                            .clipShape(Capsule())
                    }
                    .accessibilityLabel("Filter by tool \(tool)")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
    }
}
