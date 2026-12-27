import SwiftUI

public struct ReelDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State public var viewModel: ReelDetailViewModel
    @State private var showingToolsPicker = false
    @State private var showingReportDialog = false
    @State private var showingBlockDialog = false

    public init(reel: Reel) {
        self._viewModel = State(initialValue: ReelDetailViewModel(reel: reel))
    }

    private var blockDialogTitle: String {
        if let author = viewModel.reel.author, !author.isEmpty {
            return "¿Bloquear a @\(author)?"
        }
        return "¿Bloquear este autor?"
    }

    private var safeWebURL: URL? {
        guard let url = URL(string: viewModel.reel.url),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else {
            return nil
        }
        return url
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header: Title, Platform, Duration & Difficulty
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        PlatformIconView(platform: viewModel.reel.platform, size: 16, tint: .secondary)

                        if let author = viewModel.reel.author {
                            Text("@\(author)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Picker("Status", selection: $viewModel.reel.status) {
                            Text("Pending").tag("pending")
                            Text("Tested").tag("tested")
                            Text("Favorite").tag("favorite")
                        }
                        .pickerStyle(.menu)
                        .onChange(of: viewModel.reel.status) { _, newStatus in
                            Task {
                                await viewModel.updateStatus(to: newStatus)
                            }
                        }
                    }

                    Text(viewModel.reel.title)
                        .font(.title2.bold())
                        .foregroundStyle(.primary)

                    if let url = safeWebURL {
                        Link(destination: url) {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.right.square")
                                Text("Open original video")
                            }
                            .font(.subheadline)
                            .foregroundStyle(Color.accentColor)
                        }
                    }

                    if !viewModel.folders.isEmpty {
                        HStack {
                            Label("Categoría", systemImage: "folder.fill")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Picker("Categoría", selection: Binding(
                                get: { viewModel.reel.folderId ?? "" },
                                set: { newVal in
                                    Task {
                                        await viewModel.updateFolder(to: newVal.isEmpty ? nil : newVal)
                                    }
                                }
                            )) {
                                Text("Sin categoría").tag("")
                                ForEach(viewModel.folders) { folder in
                                    Text("\(folder.icon) \(folder.name)").tag(folder.id)
                                }
                            }
                            .pickerStyle(.menu)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 16)

                // Summary
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Executive Summary", systemImage: "text.alignleft")
                            .font(.headline)
                        Spacer()
                        Text("Generado con IA")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                    Text(viewModel.reel.summary)
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(.rect(cornerRadius: 14))
                .padding(.horizontal, 16)

                // AI Tools (Manual Assignment)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Herramientas IA", systemImage: "wrench.and.screwdriver")
                            .font(.headline)
                        Spacer()
                        Button {
                            showingToolsPicker = true
                        } label: {
                            Label("Asignar", systemImage: "plus.circle.fill")
                                .font(.caption.weight(.bold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    if viewModel.reel.aiTools.isEmpty {
                        Text("Sin herramientas asignadas")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        FlowLayout(spacing: 8) {
                            ForEach(viewModel.reel.aiTools, id: \.self) { tool in
                                HStack(spacing: 5) {
                                    Text(tool)
                                    Button {
                                        let next = viewModel.reel.aiTools.filter { $0.caseInsensitiveCompare(tool) != .orderedSame }
                                        Task { await viewModel.updateTools(to: next) }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Quitar \(tool)")
                                }
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Color.accentColor.opacity(0.12))
                                .foregroundStyle(Color.accentColor)
                                .clipShape(Capsule())
                            }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(.rect(cornerRadius: 14))
                .padding(.horizontal, 16)
                .sheet(isPresented: $showingToolsPicker) {
                    AssignToolsSheet(
                        selectedTools: viewModel.reel.aiTools,
                        onSave: { newTools in
                            Task { await viewModel.updateTools(to: newTools) }
                        }
                    )
                }

                // Steps
                if !viewModel.reel.keySteps.isEmpty {
                    StepsSectionView(steps: viewModel.reel.keySteps) { text in
                        viewModel.copyToClipboard(text: text)
                    }
                    .padding(.horizontal, 16)
                }

                // Prompts
                if !viewModel.reel.prompts.isEmpty {
                    PromptsSectionView(prompts: viewModel.reel.prompts) { text in
                        viewModel.copyToClipboard(text: text)
                    }
                    .padding(.horizontal, 16)
                }

                // User Notes Editor
                VStack(alignment: .leading, spacing: 8) {
                    Label("Personal Notes & Learnings", systemImage: "note.text")
                        .font(.headline)

                    TextEditor(text: $viewModel.userNotes)
                        .frame(minHeight: 100)
                        .padding(8)
                        .background(Color(.tertiarySystemGroupedBackground))
                        .clipShape(.rect(cornerRadius: 10))

                    Button {
                        Task {
                            if await viewModel.saveNotes() {
                                dismiss()
                            }
                        }
                    } label: {
                        if viewModel.isSaving {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                        } else {
                            Text("Save Notes")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isSaving)
                    .padding(.top, 4)
                }
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(.rect(cornerRadius: 14))
                .padding(.horizontal, 16)
            }
            .padding(.vertical, 16)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("Reel Breakdown")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Section("Moderación") {
                        Button(role: .destructive) {
                            showingReportDialog = true
                        } label: {
                            Label("Reportar contenido", systemImage: "flag")
                        }
                        if let author = viewModel.reel.author,
                           !author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button(role: .destructive) {
                                showingBlockDialog = true
                            } label: {
                                Label("Bloquear autor @\(author)", systemImage: "person.crop.circle.badge.xmark")
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Más opciones")
            }
        }
        .confirmationDialog("¿Reportar este contenido?", isPresented: $showingReportDialog, titleVisibility: .visible) {
            Button("Reportar y ocultar", role: .destructive) {
                let reel = viewModel.reel
                HiddenContentStore.shared.hideReel(id: reel.id)
                if let mailURL = SupportContact.reportContentURL(for: reel) {
                    openURL(mailURL)
                }
                dismiss()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("El contenido se ocultará de tu bóveda. También puedes enviarnos un correo con los detalles para que lo revisemos.")
        }
        .confirmationDialog(
            blockDialogTitle,
            isPresented: $showingBlockDialog,
            titleVisibility: .visible
        ) {
            Button("Bloquear autor", role: .destructive) {
                if let author = viewModel.reel.author {
                    HiddenContentStore.shared.blockAuthor(author)
                }
                dismiss()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("No volverás a ver contenido de este autor en ninguna de tus bóvedas.")
        }
        .sensoryFeedback(.success, trigger: viewModel.showCopiedAlert)
        .sensoryFeedback(.selection, trigger: viewModel.reel.status)
        .alert("Copied to Clipboard", isPresented: $viewModel.showCopiedAlert) {
            Button("OK", role: .cancel) {}
        }
        .task {
            await viewModel.loadFolders()
        }
    }
}

private struct AssignToolsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSave: ([String]) -> Void

    @State private var selected: [String]
    @State private var newToolName = ""
    private var catalog = ToolCatalogStore.shared

    init(selectedTools: [String], onSave: @escaping ([String]) -> Void) {
        self._selected = State(initialValue: selectedTools)
        self.onSave = onSave
    }

    private var allTools: [String] {
        catalog.allTools(including: selected)
    }

    private func isSelected(_ tool: String) -> Bool {
        selected.contains { $0.caseInsensitiveCompare(tool) == .orderedSame }
    }

    private func toggle(_ tool: String) {
        if isSelected(tool) {
            selected.removeAll { $0.caseInsensitiveCompare(tool) == .orderedSame }
        } else {
            selected.append(tool)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Añadir nueva herramienta") {
                    HStack {
                        TextField("Ej. Claude, Midjourney, Cursor...", text: $newToolName)
                            .autocorrectionDisabled()
                        Button("Añadir") {
                            let clean = newToolName.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !clean.isEmpty else { return }
                            catalog.addTool(clean)
                            if !isSelected(clean) {
                                selected.append(clean)
                            }
                            newToolName = ""
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(newToolName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section("Herramientas disponibles") {
                    if allTools.isEmpty {
                        Text("Todavía no has creado herramientas. Añade una arriba.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(allTools, id: \.self) { tool in
                            Button {
                                toggle(tool)
                            } label: {
                                HStack {
                                    Text(tool)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if isSelected(tool) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Color.accentColor)
                                    } else {
                                        Image(systemName: "circle")
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Herramientas IA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        onSave(selected)
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }
}

// Simple FlowLayout for tags and tools
public struct FlowLayout: Layout {
    public var spacing: CGFloat

    public init(spacing: CGFloat = 8) {
        self.spacing = spacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        var height: CGFloat = 0
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > width, currentX > 0 {
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + spacing
        }
        height = currentY + lineHeight
        return CGSize(width: width, height: height)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > bounds.maxX, currentX > bounds.minX {
                currentX = bounds.minX
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: currentX, y: currentY), proposal: .unspecified)
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + spacing
        }
    }
}
