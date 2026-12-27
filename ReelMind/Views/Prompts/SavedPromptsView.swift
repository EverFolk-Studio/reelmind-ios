import SwiftUI

public struct SavedPromptsView: View {
    @State private var viewModel = SavedPromptsViewModel()
    @State private var showingCategoriesSheet = false

    private enum PromptEditorMode: Identifiable {
        case create
        case edit(SavedPrompt)
        var id: String {
            switch self {
            case .create: return "create"
            case .edit(let prompt): return prompt.id
            }
        }
        var existingPrompt: SavedPrompt? {
            if case .edit(let prompt) = self { return prompt }
            return nil
        }
    }
    @State private var editorMode: PromptEditorMode? = nil

    public init() {}

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !viewModel.filterBarCategories.isEmpty {
                    PromptFilterBar(
                        categories: viewModel.filterBarCategories,
                        selectedCategory: $viewModel.selectedCategoryFilter,
                        onManageCategories: { showingCategoriesSheet = true }
                    )
                }

                if let errorMessage = viewModel.errorMessage, !viewModel.isLoading {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(errorMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(NeoBrutalTheme.ink)
                            .lineLimit(3)
                        Spacer()
                        Button("Reintentar") {
                            Task { await viewModel.loadPrompts() }
                        }
                        .font(.caption.bold())
                        .buttonStyle(.borderedProminent)
                        .tint(Color.accentColor)
                        .foregroundStyle(.white)
                    }
                    .padding(12)
                    .neoBrutalCard(background: NeoBrutalTheme.card, cornerRadius: 12, shadowOffset: 3)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                }

                if viewModel.isLoading && viewModel.prompts.isEmpty {
                    Spacer()
                    ProgressView("Cargando prompts...")
                    Spacer()
                } else if viewModel.filteredPrompts.isEmpty {
                    Spacer()
                    VStack(spacing: 14) {
                        Image(systemName: "text.book.closed.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(NeoBrutalTheme.muted)

                        Text("Sin prompts refinados aún")
                            .font(.headline.weight(.heavy))
                            .foregroundStyle(NeoBrutalTheme.ink)

                        Text("Sintetiza los aprendizajes de tus vídeos y guarda aquí tus prompts definitivos listos para copiar y pegar.")
                            .font(.subheadline)
                            .foregroundStyle(NeoBrutalTheme.muted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)

                        Button {
                            editorMode = .create
                        } label: {
                            Label("Nuevo Prompt", systemImage: "plus")
                                .font(.subheadline.weight(.heavy))
                                .foregroundStyle(NeoBrutalTheme.ink)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .neoBrutalCard(background: NeoBrutalTheme.lime, cornerRadius: 12)
                        }
                        .padding(.top, 4)
                    }
                    Spacer()
                } else {
                    List {
                        ForEach(viewModel.filteredPrompts) { prompt in
                            PromptCardRow(
                                prompt: prompt,
                                isInOrganization: viewModel.selectedOrganization != nil,
                                organizations: viewModel.organizations,
                                isAlreadyInPersonal: viewModel.isPrompt(prompt, alreadyInOrganization: nil),
                                isAlreadyInAllOrgs: viewModel.isPromptInAllOrganizations(prompt),
                                isInOrg: { orgId in viewModel.isPrompt(prompt, alreadyInOrganization: orgId) },
                                onCopy: { viewModel.copyPrompt(prompt.content) },
                                onCopyEnglish: { viewModel.copyPrompt(prompt.englishContent) },
                                onToggleFavorite: {
                                    Task { await viewModel.toggleFavorite(for: prompt) }
                                },
                                onEdit: {
                                    editorMode = .edit(prompt)
                                },
                                onTransfer: { targetOrg in
                                    Task { await viewModel.copyPrompt(prompt, toOrganization: targetOrg) }
                                }
                            )
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .onAppear {
                                Task {
                                    await viewModel.loadMorePromptsIfNeeded(currentItem: prompt)
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    Task { await viewModel.deletePrompt(id: prompt.id) }
                                } label: {
                                    Label("Eliminar", systemImage: "trash")
                                }
                                .tint(.red)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .refreshable {
                        await viewModel.loadPrompts()
                    }
                }
            }
            .background(NeoBrutalTheme.canvas.ignoresSafeArea())
            .navigationTitle("Mis Prompts")
            .searchable(text: $viewModel.searchQuery, prompt: "Buscar prompts, tema, modelo o etiquetas...")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            Task { await viewModel.switchOrganization(to: nil) }
                        } label: {
                            HStack {
                                Text("👤 Bóveda Personal")
                                if viewModel.selectedOrganization == nil {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }

                        if !viewModel.organizations.isEmpty {
                            Section("Organizaciones") {
                                ForEach(viewModel.organizations) { org in
                                    Button {
                                        Task { await viewModel.switchOrganization(to: org) }
                                    } label: {
                                        HStack {
                                            Text("🏢 \(org.name)")
                                            if viewModel.selectedOrganization?.id == org.id {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            OrganizationBadgeView(organization: viewModel.selectedOrganization)
                            Text(viewModel.selectedOrganization?.name ?? "Personal")
                                .font(.subheadline.weight(.semibold))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(.secondarySystemFill))
                        .clipShape(Capsule())
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            showingCategoriesSheet = true
                        } label: {
                            Image(systemName: "folder.badge.gearshape")
                                .font(.title3)
                                .foregroundStyle(NeoBrutalTheme.ink)
                        }
                        .accessibilityLabel("Gestionar categorías")

                        Button {
                            editorMode = .create
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)
                        }
                        .accessibilityLabel("Nuevo prompt refinado")
                    }
                }
            }
            .sheet(isPresented: $showingCategoriesSheet) {
                ManagePromptCategoriesSheet(viewModel: viewModel)
            }
            .sheet(item: $editorMode) { mode in
                PromptEditorSheet(
                    viewModel: viewModel,
                    existing: mode.existingPrompt,
                    availableCategories: viewModel.allKnownCategories
                ) { title, content, englishContent, model, category, tags in
                    Task {
                        await viewModel.savePrompt(
                            existing: mode.existingPrompt,
                            title: title,
                            content: content,
                            englishContent: englishContent,
                            targetModel: model,
                            category: category,
                            tagsText: tags
                        )
                        AnalyticsService.shared.track(.promptSaved)
                    }
                }
                .id(mode.id)
            }
            .sensoryFeedback(.success, trigger: viewModel.copyAlert)
            .alert("¡Prompt copiado!", isPresented: $viewModel.copyAlert) {
                Button("OK", role: .cancel) {}
            }
            .alert("Prompts", isPresented: Binding(
                get: { viewModel.statusAlertMessage != nil },
                set: { if !$0 { viewModel.statusAlertMessage = nil } }
            )) {
                Button("OK", role: .cancel) {
                    viewModel.statusAlertMessage = nil
                }
            } message: {
                Text(viewModel.statusAlertMessage ?? "")
            }
            .task {
                await viewModel.loadPrompts()
            }
        }
    }
}