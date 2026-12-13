import SwiftUI

/// Sheet to create, rename and delete refined prompt categories.
struct ManagePromptCategoriesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var viewModel: SavedPromptsViewModel

    @State private var newCategoryName = ""
    @State private var renamingCategory: String? = nil
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Crear Nueva Categoría") {
                    HStack {
                        TextField("Ej: SwiftUI, Finanzas, Copy...", text: $newCategoryName)
                        Button("Crear") {
                            viewModel.createCategory(name: newCategoryName)
                            newCategoryName = ""
                        }
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? Color(.systemGray4)
                                : NeoBrutalTheme.lime,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .foregroundStyle(
                            newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? Color.secondary
                                : Color(red: 10 / 255, green: 10 / 255, blue: 10 / 255)
                        )
                        .disabled(newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section("Categorías Disponibles") {
                    ForEach(viewModel.allKnownCategories, id: \.self) { cat in
                        HStack {
                            Label(cat, systemImage: "folder.fill")
                            Spacer()
                            Button("Renombrar") {
                                renamingCategory = cat
                                renameText = cat
                            }
                            .font(.caption.bold())
                            .buttonStyle(.bordered)
                        }
                        .swipeActions(edge: .trailing) {
                            if cat != "General" {
                                Button(role: .destructive) {
                                    Task { await viewModel.deleteCategory(name: cat) }
                                } label: {
                                    Label("Eliminar", systemImage: "trash")
                                }
                                .tint(.red)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Categorías de Prompts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .alert("Renombrar Categoría", isPresented: Binding(
                get: { renamingCategory != nil },
                set: { if !$0 { renamingCategory = nil } }
            )) {
                TextField("Nuevo nombre", text: $renameText)
                Button("Guardar") {
                    if let old = renamingCategory {
                        let target = renameText
                        Task { await viewModel.renameCategory(from: old, to: target) }
                    }
                    renamingCategory = nil
                }
                Button("Cancelar", role: .cancel) {
                    renamingCategory = nil
                }
            } message: {
                Text("Se actualizarán todos los prompts de esta categoría en el espacio actual.")
            }
        }
    }
}
