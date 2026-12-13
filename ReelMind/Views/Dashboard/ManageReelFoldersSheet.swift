import SwiftUI

/// Sheet to create, rename and delete reel categories (folders).
struct ManageReelFoldersSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var viewModel: ReelListViewModel

    @State private var newFolderName = ""
    @State private var renamingFolder: Folder? = nil
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Crear Nueva Categoría / Carpeta") {
                    HStack {
                        TextField("Ej: SwiftUI, Automatización, Diseño...", text: $newFolderName)
                        Button("Crear") {
                            let name = newFolderName
                            newFolderName = ""
                            Task { await viewModel.createFolder(name: name) }
                        }
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? Color(.systemGray4)
                                : NeoBrutalTheme.lime,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .foregroundStyle(
                            newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? Color.secondary
                                : Color(red: 10 / 255, green: 10 / 255, blue: 10 / 255)
                        )
                        .disabled(newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section("Categorías Actuales") {
                    if viewModel.folders.isEmpty {
                        Text("No hay categorías todavía en este espacio.")
                            .foregroundStyle(.secondary)
                            .font(.subheadline)
                    } else {
                        ForEach(viewModel.folders) { folder in
                            HStack {
                                Text("\(folder.icon) \(folder.name)")
                                Spacer()
                                Button("Renombrar") {
                                    renamingFolder = folder
                                    renameText = folder.name
                                }
                                .font(.caption.bold())
                                .buttonStyle(.bordered)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    Task { await viewModel.deleteFolder(folder) }
                                } label: {
                                    Label("Eliminar", systemImage: "trash")
                                }
                                .tint(.red)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Categorías de Reels")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .alert("Renombrar Categoría", isPresented: Binding(
                get: { renamingFolder != nil },
                set: { if !$0 { renamingFolder = nil } }
            )) {
                TextField("Nuevo nombre", text: $renameText)
                Button("Guardar") {
                    if let folder = renamingFolder {
                        let target = renameText
                        Task { await viewModel.renameFolder(folder, to: target) }
                    }
                    renamingFolder = nil
                }
                Button("Cancelar", role: .cancel) {
                    renamingFolder = nil
                }
            } message: {
                Text("Se actualizará el nombre de la categoría en tu bóveda.")
            }
        }
    }
}
