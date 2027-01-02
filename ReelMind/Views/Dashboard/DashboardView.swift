import SwiftUI
import TipKit
import PhotosUI
import CloudKit

public struct DashboardView: View {
    @State public var viewModel = ReelListViewModel()
    @State private var showingIngestionSheet = false
    @State private var reelPendingReport: Reel?
    @State private var authorPendingBlock: String?
    @State private var showingFoldersSheet = false
    @State private var showingToolsSheet = false
    @State private var showNewOrgAlert = false
    @State private var newOrgName = ""
    @State private var showInviteMemberAlert = false
    @State private var inviteUsername = ""
    @State private var showRenameOrgAlert = false
    @State private var renameOrgName = ""
    @State private var selectedOrgLogoItem: PhotosPickerItem? = nil
    @State private var showOrgLogoPicker = false
    @State private var logoRefreshToken = UUID()
    @State private var orgLogoProcessingTask: Task<Void, Never>? = nil
    @State private var showingCloudKitShareSheet = false
    @State private var showingTipJarSheet = false
    @State private var shareShare: CKShare?
    @State private var shareContainer: CKContainer?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openURL) private var openURL
    private let shareTip = ShareExtensionTip()

    public init() {}

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // TipKit Coach Mark for Share Extension
                TipView(shareTip)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .padding(.top, 4)

                // Onboarding / AI Setup Banner if cloud AI is not active
                if !VaultRepository.shared.hasAICredentials {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        aiSetupBannerContent
                            .padding(12)
                            .neoBrutalCard(background: NeoBrutalTheme.yellow, cornerRadius: 12, shadowOffset: 3)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Opens Settings to activate ReelMind Cloud.")
                }

                // Folder Filter Bar
                FolderFilterBar(
                    folders: viewModel.folders,
                    selectedFolderId: $viewModel.selectedFolderId,
                    onManageFolders: { showingFoldersSheet = true }
                )
                .padding(.top, 4)

                // Tool Filter Bar (if available)
                if !viewModel.availableTools.isEmpty {
                    ToolFilterBar(
                        tools: viewModel.availableTools,
                        selectedTool: $viewModel.selectedTool
                    )
                }

                // Main Content List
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
                            Task {
                                await viewModel.loadData()
                            }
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

                if viewModel.isLoading && viewModel.reels.isEmpty {
                    Spacer()
                    ProgressView("Loading ReelMind Vault...")
                        .font(.subheadline)
                    Spacer()
                } else if viewModel.filteredReels.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: "brain.head.profile")
                            .font(.system(size: 48))
                            .foregroundStyle(.secondary)
                        Text("No Reels in this view")
                            .font(.headline)
                        Text("Tap + to ingest a reel or video from Instagram, TikTok or YouTube.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                    Spacer()
                } else {
                    List {
                        ForEach(viewModel.filteredReels) { reel in
                            NavigationLink(value: reel) {
                                let resolvedFolderName = reel.folderName ?? viewModel.folderName(forId: reel.folderId)
                                ReelCardView(reel: reel, folderName: resolvedFolderName) {
                                    Task {
                                        await viewModel.toggleFavorite(for: reel)
                                    }
                                }
                            }
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .onAppear {
                                Task {
                                    await viewModel.loadMoreReelsIfNeeded(currentItem: reel)
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    Task {
                                        await viewModel.deleteReel(id: reel.id)
                                    }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                .tint(.red)
                            }
                            .contextMenu {
                                if viewModel.selectedOrganization == nil {
                                    if !viewModel.organizations.isEmpty {
                                        Menu("Copiar a Organización") {
                                            ForEach(viewModel.organizations) { org in
                                                let alreadyThere = viewModel.isReel(reel, alreadyInOrganization: org.id)
                                                Button {
                                                    Task { await viewModel.copyReel(reel, toOrganization: org) }
                                                } label: {
                                                    Label(
                                                        alreadyThere ? "\(org.name) (Ya copiado)" : org.name,
                                                        systemImage: alreadyThere ? "checkmark.circle.fill" : "building.2"
                                                    )
                                                }
                                                .disabled(alreadyThere)
                                            }
                                        }
                                    }
                                } else {
                                    let alreadyPersonal = viewModel.isReel(reel, alreadyInOrganization: nil)
                                    Button {
                                        Task { await viewModel.copyReel(reel, toOrganization: nil) }
                                    } label: {
                                        Label(
                                            alreadyPersonal ? "Ya en Bóveda Personal" : "Copiar a Bóveda Personal",
                                            systemImage: alreadyPersonal ? "checkmark.circle.fill" : "person.crop.circle"
                                        )
                                    }
                                    .disabled(alreadyPersonal)
                                }

                                // MARK: - Report & Block UGC (App Store Guideline 1.2)
                                Divider()
                                Button(role: .destructive) {
                                    reelPendingReport = reel
                                } label: {
                                    Label("Reportar contenido", systemImage: "flag")
                                }
                                if let author = reel.author,
                                   !author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Button(role: .destructive) {
                                        authorPendingBlock = author
                                    } label: {
                                        Label("Bloquear autor @\(author)", systemImage: "person.crop.circle.badge.xmark")
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .refreshable {
                        await viewModel.loadData()
                    }
                }
            }
            .background(NeoBrutalTheme.canvas.ignoresSafeArea())
            .navigationTitle("ReelMind")
            .navigationDestination(for: Reel.self) { reel in
                ReelDetailView(reel: reel)
            }
            .searchable(text: $viewModel.searchQuery, prompt: "Search reels, tools, prompts...")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Section("Espacio de Trabajo") {
                            Button {
                                Task {
                                    await viewModel.switchOrganization(to: nil)
                                }
                            } label: {
                                HStack {
                                    Text("👤 Bóveda Personal")
                                    if viewModel.selectedOrganization == nil {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }

                        if !viewModel.organizations.isEmpty {
                            Section("Organizaciones") {
                                ForEach(viewModel.organizations) { org in
                                    Button {
                                        Task {
                                            await viewModel.switchOrganization(to: org)
                                        }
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

                        if let currentOrg = viewModel.selectedOrganization {
                            Section("Equipo \(currentOrg.name)") {
                                Button {
                                    inviteUsername = ""
                                    showInviteMemberAlert = true
                                } label: {
                                    Label("Invitar Miembro (@usuario)...", systemImage: "person.badge.plus")
                                }

                                Button {
                                    renameOrgName = currentOrg.name
                                    showRenameOrgAlert = true
                                } label: {
                                    Label("Cambiar Nombre...", systemImage: "pencil")
                                }

                                Button {
                                    showOrgLogoPicker = true
                                } label: {
                                    Label("Cambiar Logo...", systemImage: "photo.badge.plus")
                                }

                                if OrganizationLogoStore.shared.loadLogoData(for: currentOrg) != nil {
                                    Button(role: .destructive) {
                                        OrganizationLogoStore.shared.removeLogo(for: currentOrg.id)
                                        logoRefreshToken = UUID()
                                        Task {
                                            await viewModel.updateOrganizationLogo(data: nil)
                                        }
                                    } label: {
                                        Label("Quitar Logo", systemImage: "trash")
                                    }
                                }

                                // MARK: - CloudKit Share
                                if !VaultRepository.shared.isServerModeEnabled {
                                    Button {
                                        Task {
                                            do {
                                                let result = try await CloudKitSharingService.shared.prepareShare(for: currentOrg)
                                                shareShare = result.share
                                                shareContainer = result.container
                                                showingCloudKitShareSheet = true
                                            } catch {
                                                viewModel.statusAlertMessage = "Error preparando share: \(error.localizedDescription)"
                                            }
                                        }
                                    } label: {
                                        Label("Compartir bóveda por iCloud", systemImage: "square.and.arrow.up")
                                    }
                                }
                            }
                        }

                        Section {
                            Button {
                                newOrgName = ""
                                showNewOrgAlert = true
                            } label: {
                                Label("Nueva Organización...", systemImage: "plus.rectangle.on.folder")
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            OrganizationBadgeView(
                                organization: viewModel.selectedOrganization,
                                refreshToken: logoRefreshToken
                            )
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
                            showingTipJarSheet = true
                        } label: {
                            Image(systemName: "bolt.heart.fill")
                                .font(.title3)
                                .foregroundStyle(Color.pink)
                        }
                        .accessibilityLabel("Apoyar a ReelMind")

                        Button {
                            showingFoldersSheet = true
                        } label: {
                            Image(systemName: "folder.badge.gearshape")
                                .font(.title3)
                                .foregroundStyle(NeoBrutalTheme.ink)
                        }
                        .accessibilityLabel("Gestionar categorías")

                        Button {
                            showingToolsSheet = true
                        } label: {
                            Image(systemName: "wrench.and.screwdriver")
                                .font(.title3)
                                .foregroundStyle(NeoBrutalTheme.ink)
                        }
                        .accessibilityLabel("Gestionar herramientas")

                        Button {
                            showingIngestionSheet = true
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)
                        }
                        .accessibilityLabel("Add new reel to vault")
                    }
                }
            }
            .alert("Nueva Organización", isPresented: $showNewOrgAlert) {
                TextField("Nombre del equipo (ej: Equipo IA)", text: $newOrgName)
                Button("Crear") {
                    let name = newOrgName
                    Task {
                        await viewModel.createOrganization(name: name)
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Crea una organización para compartir una bóveda de trucos y herramientas con otros miembros.")
            }
            .alert("Invitar Miembro", isPresented: $showInviteMemberAlert) {
                TextField("Nombre de usuario (ej: carlos)", text: $inviteUsername)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Invitar") {
                    let user = inviteUsername
                    Task {
                        _ = await viewModel.inviteMember(username: user)
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Introduce el nombre del usuario registrado para darle acceso a esta bóveda.")
            }
            .alert("Renombrar Organización", isPresented: $showRenameOrgAlert) {
                TextField("Nuevo nombre de la organización", text: $renameOrgName)
                Button("Guardar") {
                    let name = renameOrgName
                    Task {
                        await viewModel.renameOrganization(name: name)
                    }
                }
                .disabled(renameOrgName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancelar", role: .cancel) {}
            }
            .sheet(isPresented: $showingFoldersSheet) {
                ManageReelFoldersSheet(viewModel: viewModel)
            }
            .sheet(isPresented: $showingIngestionSheet) {
                IngestionSheetView(orgId: viewModel.selectedOrganization?.id) {
                    viewModel.recordAnalyzedReelSaved()
                    Task {
                        await viewModel.loadData()
                    }
                }
            }
            .sheet(isPresented: $showingCloudKitShareSheet) {
                if let share = shareShare, let container = shareContainer {
                    CloudKitShareSheet(share: share, container: container)
                }
            }
            .sheet(isPresented: $showingTipJarSheet) {
                TipJarSheet()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("ReelMindCloudKitShareAccepted"))) { _ in
                Task {
                    await viewModel.loadData()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: HiddenContentStore.didChangeNotification)) { _ in
                viewModel.refreshModerationState()
            }
            .task {
                await viewModel.loadData()
            }
            .onChange(of: selectedOrgLogoItem) { _, newItem in
                // Rapid re-picks must cancel the previous decode/resize/upload pipeline
                // so a stale logo can never overwrite the latest selection.
                orgLogoProcessingTask?.cancel()
                guard let newItem, let org = viewModel.selectedOrganization else {
                    selectedOrgLogoItem = nil
                    return
                }
                orgLogoProcessingTask = Task {
                    guard let raw = try? await newItem.loadTransferable(type: Data.self) else {
                        if !Task.isCancelled { selectedOrgLogoItem = nil }
                        return
                    }
                    guard !Task.isCancelled else { return }
                    let store = OrganizationLogoStore.shared
                    // Decode, downscale and JPEG compression run on a detached task so
                    // `@MainActor` stays responsive while the photo is processed.
                    guard let resized = await store.resizedLogoDataOffMain(from: raw) else {
                        if !Task.isCancelled { selectedOrgLogoItem = nil }
                        return
                    }
                    guard !Task.isCancelled else { return }
                    await store.saveLogoOffMain(resized, for: org.id)
                    guard !Task.isCancelled else { return }
                    logoRefreshToken = UUID()
                    selectedOrgLogoItem = nil
                    await viewModel.updateOrganizationLogo(data: resized)
                }
            }
            .onDisappear {
                orgLogoProcessingTask?.cancel()
            }
            .alert("ReelMind", isPresented: Binding(
                get: { viewModel.statusAlertMessage != nil },
                set: { if !$0 { viewModel.statusAlertMessage = nil } }
            )) {
                Button("OK", role: .cancel) {
                    viewModel.statusAlertMessage = nil
                }
            } message: {
                Text(viewModel.statusAlertMessage ?? "")
            }
            .confirmationDialog(
                "¿Reportar este contenido?",
                isPresented: Binding(
                    get: { reelPendingReport != nil },
                    set: { if !$0 { reelPendingReport = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Reportar y ocultar", role: .destructive) {
                    guard let reel = reelPendingReport else { return }
                    reelPendingReport = nil
                    let mailURL = SupportContact.reportContentURL(for: reel)
                    Task {
                        await viewModel.hideAndReportReel(reel)
                        if let mailURL {
                            openURL(mailURL)
                        }
                    }
                }
                Button("Cancelar", role: .cancel) {
                    reelPendingReport = nil
                }
            } message: {
                Text("El contenido se ocultará de tu bóveda. También puedes enviarnos un correo con los detalles para que lo revisemos.")
            }
            .confirmationDialog(
                "¿Bloquear este autor?",
                isPresented: Binding(
                    get: { authorPendingBlock != nil },
                    set: { if !$0 { authorPendingBlock = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Bloquear autor", role: .destructive) {
                    if let author = authorPendingBlock {
                        viewModel.blockAuthor(author)
                    }
                    authorPendingBlock = nil
                }
                Button("Cancelar", role: .cancel) {
                    authorPendingBlock = nil
                }
            } message: {
                Text(authorPendingBlock.map { "No volverás a ver contenido de @\($0) en ninguna de tus bóvedas." } ?? "")
            }
            .sheet(isPresented: $showingToolsSheet) {
                ManageReelToolsSheet(viewModel: viewModel)
            }
            .photosPicker(isPresented: $showOrgLogoPicker, selection: $selectedOrgLogoItem, matching: .images)
        }
    }

    // MARK: - AI Setup Banner (Dynamic Type friendly)

    /// Banner layout adapts so text always wraps instead of truncating:
    /// inline (icon + text + chevron) at standard sizes, stacked at accessibility sizes.
    @ViewBuilder
    private var aiSetupBannerContent: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                    aiSetupBannerIcon
                    aiSetupBannerHeadline
                        .layoutPriority(1)
                }
                aiSetupBannerSubtitle
                    .layoutPriority(1)
                aiSetupBannerChevron
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 12) {
                aiSetupBannerIcon
                VStack(alignment: .leading, spacing: 2) {
                    aiSetupBannerHeadline
                    aiSetupBannerSubtitle
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
                aiSetupBannerChevron
            }
        }
    }

    private var aiSetupBannerIcon: some View {
        Image(systemName: "sparkles")
            .font(.title2.weight(.bold))
            .foregroundStyle(NeoBrutalTheme.ink)
            .accessibilityHidden(true)
    }

    private var aiSetupBannerChevron: some View {
        Image(systemName: "chevron.right")
            .font(.caption.bold())
            .foregroundStyle(NeoBrutalTheme.ink)
            .accessibilityHidden(true)
    }

    private var aiSetupBannerHeadline: some View {
        Text("Activate ReelMind Cloud")
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(NeoBrutalTheme.ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var aiSetupBannerSubtitle: some View {
        Text("Tap here to open Settings and enable AI analysis with ReelMind Cloud.")
            .font(.caption.weight(.medium))
            .foregroundStyle(NeoBrutalTheme.ink.opacity(0.8))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
