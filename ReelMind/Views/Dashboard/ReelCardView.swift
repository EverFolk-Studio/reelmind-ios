import SwiftUI

public struct ReelCardView: View {
    public let reel: Reel
    public let folderName: String?
    public let onToggleFavorite: () -> Void

    public init(reel: Reel, folderName: String? = nil, onToggleFavorite: @escaping () -> Void) {
        self.reel = reel
        self.folderName = folderName
        self.onToggleFavorite = onToggleFavorite
    }

    private var resolvedCategory: String? {
        let candidate = (folderName ?? reel.folderName)?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let candidate, !candidate.isEmpty else { return nil }
        return candidate
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header: Platform Icon, Category Badge (if assigned) & Favorite Toggle
            HStack(spacing: 8) {
                PlatformIconView(platform: reel.platform, size: 15, tint: NeoBrutalTheme.muted)

                if let category = resolvedCategory {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(NeoBrutalTheme.ink)
                            .frame(width: 7, height: 7)
                        Text(category.uppercased())
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(NeoBrutalTheme.ink)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(NeoBrutalTheme.yellow, in: Capsule())
                    .overlay(Capsule().stroke(NeoBrutalTheme.ink, lineWidth: 1.5))
                }

                Spacer()

                if let time = reel.estimatedTime {
                    HStack(spacing: 3) {
                        Image(systemName: "clock")
                        Text(time)
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(NeoBrutalTheme.muted)
                }

                Button(action: onToggleFavorite) {
                    Image(systemName: reel.status == "favorite" ? "heart.fill" : "heart")
                        .foregroundStyle(reel.status == "favorite" ? .red : NeoBrutalTheme.ink)
                        .font(.subheadline.weight(.bold))
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.impact(weight: .medium), trigger: reel.status == "favorite")
                .accessibilityLabel(reel.status == "favorite" ? "Remove from favorites" : "Add to favorites")
            }

            // Title
            Text(reel.title)
                .font(.headline.weight(.heavy))
                .lineLimit(2)
                .foregroundStyle(NeoBrutalTheme.ink)

            // Executive Summary
            Text(reel.summary)
                .font(.subheadline)
                .foregroundStyle(NeoBrutalTheme.muted)
                .lineLimit(3)

            // AI Tools Pills
            if !reel.aiTools.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(reel.aiTools, id: \.self) { tool in
                            Text(tool)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(NeoBrutalTheme.lime, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(NeoBrutalTheme.ink, lineWidth: 1.5)
                                )
                                .foregroundStyle(NeoBrutalTheme.ink)
                        }
                    }
                }
            }

            // Footer info
            HStack {
                if !reel.prompts.isEmpty {
                    Label("\(reel.prompts.count) Prompts", systemImage: "sparkles")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(NeoBrutalTheme.ink)
                }

                if !reel.keySteps.isEmpty {
                    Label("\(reel.keySteps.count) Steps", systemImage: "list.number")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(NeoBrutalTheme.ink)
                }

                Spacer()

                Text(reel.difficulty.uppercased())
                    .font(.caption2.weight(.heavy))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(NeoBrutalTheme.canvas, in: Capsule())
                    .overlay(Capsule().stroke(NeoBrutalTheme.ink, lineWidth: 1.25))
                    .foregroundStyle(NeoBrutalTheme.ink)
            }
        }
        .padding(16)
        .neoBrutalCard(background: NeoBrutalTheme.card, cornerRadius: 14, shadowOffset: 4)
    }
}
