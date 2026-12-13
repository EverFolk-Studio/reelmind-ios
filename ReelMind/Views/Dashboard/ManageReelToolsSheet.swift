import SwiftUI

/// Sheet to create, rename and delete manual AI tools.
struct ManageReelToolsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var viewModel: ReelListViewModel

    @State private var newToolName = ""
    @State private var renamingTool: String? = nil
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Crear Nueva Herramienta IA") {
                    HStack {
                        TextField("Ej: Claude, Midjourney, Cursor...", text: $newToolName)
                            .autocorrectionDisabled()
                        Button("Crear") {
                            let clean = newToolName.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !clean.isEmpty else { return }
                            viewModel.createTool(name: clean)
                            newToolName = ""
                        }
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            newToolName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? Color(.systemGray4)
                                : NeoBrutalTheme.lime,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .foregroundStyle(
                            newToolName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? Color.secondary
                                : Color(red: 10 / 255, green: 10 / 255, blue: 10 / 255)
                        )
                        .disabled(newToolName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section("Herramientas Existentes") {
                    if viewModel.allKnownTools.isEmpty {
                        Text("No hay herramientas creadas todavía.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.allKnownTools, id: \.self) { tool in
                            HStack {
                                Label(tool, systemImage: "wrench.and.screwdriver")
                                Spacer()
                                Button {
                                    renamingTool = tool
                                    renameText = tool
                                } label: {
                                    Image(systemName: "pencil")
                                        .foregroundStyle(Color.accentColor)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Renombrar \(tool)")
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    Task { await viewModel.deleteTool(name: tool) }
                                } label: {
                                    Label("Eliminar", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Herramientas IA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .alert("Renombrar Herramienta", isPresented: Binding(
                get: { renamingTool != nil },
                set: { if !$0 { renamingTool = nil } }
            )) {
                TextField("Nuevo nombre", text: $renameText)
                Button("Guardar") {
                    if let old = renamingTool {
                        let target = renameText
                        Task { await viewModel.renameTool(from: old, to: target) }
                    }
                    renamingTool = nil
                }
                Button("Cancelar", role: .cancel) {
                    renamingTool = nil
                }
            } message: {
                Text("Se actualizará el nombre en los reels que tengan esta herramienta asignada.")
            }
        }
    }
}
