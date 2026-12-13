import SwiftUI

/// Horizontal category filter bar for refined prompts.
struct PromptFilterBar: View {
    let categories: [String]
    @Binding var selectedCategory: String?
    let onManageCategories: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    selectedCategory = nil
                } label: {
                    Text("Todos")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .foregroundStyle(NeoBrutalTheme.ink)
                        .neoBrutalPill(background: selectedCategory == nil ? NeoBrutalTheme.lime : NeoBrutalTheme.card)
                }

                ForEach(categories, id: \.self) { category in
                    Button {
                        selectedCategory = (selectedCategory == category) ? nil : category
                    } label: {
                        Label(category, systemImage: "folder.fill")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .foregroundStyle(NeoBrutalTheme.ink)
                            .neoBrutalPill(background: selectedCategory == category ? NeoBrutalTheme.lime : NeoBrutalTheme.card)
                    }
                }

                Button(action: onManageCategories) {
                    Label("Gestionar", systemImage: "folder.badge.plus")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .foregroundStyle(NeoBrutalTheme.ink)
                        .background(NeoBrutalTheme.canvas, in: Capsule())
                        .overlay(Capsule().stroke(NeoBrutalTheme.ink.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }
}
