import SwiftUI

public struct FolderFilterBar: View {
    public let folders: [Folder]
    @Binding public var selectedFolderId: String?
    public var onManageFolders: (() -> Void)? = nil

    public init(
        folders: [Folder],
        selectedFolderId: Binding<String?>,
        onManageFolders: (() -> Void)? = nil
    ) {
        self.folders = folders
        self._selectedFolderId = selectedFolderId
        self.onManageFolders = onManageFolders
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Button {
                    selectedFolderId = nil
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "tray.fill")
                        Text("All")
                    }
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .foregroundStyle(NeoBrutalTheme.ink)
                    .neoBrutalPill(background: selectedFolderId == nil ? NeoBrutalTheme.lime : NeoBrutalTheme.card)
                }
                .accessibilityLabel("Show all folders")

                ForEach(folders.filter { VaultCatalog.isNonEmptyFolder($0) || selectedFolderId == $0.id }) { folder in
                    Button {
                        selectedFolderId = folder.id
                    } label: {
                        HStack(spacing: 6) {
                            Text(folder.icon)
                            Text(folder.name)
                            if folder.totalReelCount > 0 {
                                Text("\(folder.totalReelCount)")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(NeoBrutalTheme.yellow, in: Capsule())
                                    .overlay(Capsule().stroke(NeoBrutalTheme.ink, lineWidth: 1))
                            }
                        }
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .foregroundStyle(NeoBrutalTheme.ink)
                        .neoBrutalPill(
                            background: selectedFolderId == folder.id ? NeoBrutalTheme.lime : NeoBrutalTheme.card
                        )
                    }
                    .accessibilityLabel("Filter by folder \(folder.name)")
                }

                if let onManageFolders {
                    Button(action: onManageFolders) {
                        Label("Gestionar", systemImage: "folder.badge.plus")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .foregroundStyle(NeoBrutalTheme.ink)
                            .background(NeoBrutalTheme.canvas, in: Capsule())
                            .overlay(Capsule().stroke(NeoBrutalTheme.ink.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                    }
                    .accessibilityLabel("Gestionar carpetas")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }
}
