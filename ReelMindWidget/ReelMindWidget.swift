import AppIntents
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Interactive AppIntent (Copy Prompt)

struct CopyPromptIntent: AppIntent {
    static let title: LocalizedStringResource = "Copiar Prompt"
    static let description = IntentDescription("Copia el prompt seleccionado al portapapeles.")

    @Parameter(title: "Texto del Prompt")
    var promptText: String

    init() {
        self.promptText = ""
    }

    init(promptText: String) {
        self.promptText = promptText
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if !promptText.isEmpty {
            UIPasteboard.general.string = promptText
        }
        return .result()
    }
}

// MARK: - Timeline Entry & Provider

struct ReelMindWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetVaultSnapshot
}

struct ReelMindWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ReelMindWidgetEntry {
        ReelMindWidgetEntry(
            date: Date(),
            snapshot: WidgetVaultSnapshot(
                reelsCount: 12,
                promptsCount: 8,
                latestReelTitle: "Workflow IA para automatizar PDFs",
                latestReelTools: ["Claude", "MarkItDown"],
                featuredPromptTitle: "Auditoría de código Swift",
                featuredPromptText: "Act as a Senior Swift Architect and review this code for concurrency safety."
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (ReelMindWidgetEntry) -> Void) {
        completion(ReelMindWidgetEntry(date: Date(), snapshot: WidgetVaultReader.loadSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ReelMindWidgetEntry>) -> Void) {
        let entry = ReelMindWidgetEntry(date: Date(), snapshot: WidgetVaultReader.loadSnapshot())
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }
}

// MARK: - Theme Palette

private enum WidgetPalette {
    static let background = Color(red: 0.06, green: 0.063, blue: 0.08)
    static let surface = Color(red: 0.11, green: 0.115, blue: 0.145)
    static let lime = Color(red: 0.64, green: 0.90, blue: 0.21)
}

// MARK: - Widget 1: Vault Summary & Quick Actions

struct ReelMindSummaryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ReelMindWidgetEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "brain.head.profile")
                    .font(.title3)
            }
            .widgetURL(URL(string: "reelmind://ask"))

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("ReelMind", systemImage: "brain.head.profile")
                    .font(.headline)
                Text("\(entry.snapshot.reelsCount) reels · \(entry.snapshot.promptsCount) prompts")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .widgetURL(URL(string: "reelmind://ask"))

        case .systemSmall:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "square.grid.2x2.fill")
                        .foregroundStyle(WidgetPalette.lime)
                    Text("ReelMind")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                    Spacer()
                }

                Spacer()

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(entry.snapshot.reelsCount)")
                            .font(.title2.bold())
                            .foregroundStyle(.white)
                        Text("Reels")
                            .font(.caption2)
                            .foregroundStyle(.gray)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(entry.snapshot.promptsCount)")
                            .font(.title2.bold())
                            .foregroundStyle(WidgetPalette.lime)
                        Text("Prompts")
                            .font(.caption2)
                            .foregroundStyle(.gray)
                    }
                }

                if let title = entry.snapshot.latestReelTitle {
                    Text(title)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                }
            }
            .padding(14)
            .containerBackground(WidgetPalette.background, for: .widget)
            .widgetURL(URL(string: "reelmind://vault"))

        default:
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "square.grid.2x2.fill")
                            .foregroundStyle(WidgetPalette.lime)
                        Text("Tu Bóveda")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                    }

                    Text("\(entry.snapshot.reelsCount) reels · \(entry.snapshot.promptsCount) prompts")
                        .font(.caption)
                        .foregroundStyle(.gray)

                    Spacer()

                    Text(entry.snapshot.latestReelTitle ?? "Comparte un reel para empezar")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }

                VStack(spacing: 8) {
                    Link(destination: URL(string: "reelmind://ask")!) {
                        Label("Ask AI", systemImage: "brain.head.profile")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(WidgetPalette.lime)
                            .foregroundStyle(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    Link(destination: URL(string: "reelmind://studio")!) {
                        Label("Prompts", systemImage: "text.book.closed.fill")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(WidgetPalette.surface)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .frame(width: 106)
            }
            .padding(14)
            .containerBackground(WidgetPalette.background, for: .widget)
        }
    }
}

struct ReelMindSummaryWidget: Widget {
    let kind: String = "ReelMindSummaryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ReelMindWidgetProvider()) { entry in
            ReelMindSummaryWidgetView(entry: entry)
        }
        .configurationDisplayName("Resumen de Bóveda")
        .description("Consulta tus reels y prompts y abre Ask AI o Prompts en un toque.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
        .contentMarginsDisabled()
    }
}

// MARK: - Widget 2: Featured Prompt with Copy Action

struct ReelMindPromptWidgetView: View {
    let entry: ReelMindWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(entry.snapshot.featuredPromptTitle ?? "Prompt destacado", systemImage: "text.book.closed.fill")
                    .font(.caption.bold())
                    .foregroundStyle(WidgetPalette.lime)
                    .lineLimit(1)
                Spacer()
                if let text = entry.snapshot.featuredPromptText, !text.isEmpty {
                    Button(intent: CopyPromptIntent(promptText: text)) {
                        Label("Copiar", systemImage: "doc.on.doc")
                            .font(.caption2.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(WidgetPalette.lime)
                            .foregroundStyle(.black)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(entry.snapshot.featuredPromptText ?? "Guarda un prompt favorito en ReelMind para copiarlo desde aquí.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(3)

            Spacer(minLength: 0)
        }
        .padding(14)
        .containerBackground(WidgetPalette.background, for: .widget)
        .widgetURL(URL(string: "reelmind://prompts"))
    }
}

struct ReelMindPromptWidget: Widget {
    let kind: String = "ReelMindPromptWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ReelMindWidgetProvider()) { entry in
            ReelMindPromptWidgetView(entry: entry)
        }
        .configurationDisplayName("Prompt Rápido")
        .description("Copia tu prompt favorito al portapapeles sin abrir la app.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

// MARK: - Widget Bundle

@main
struct ReelMindWidgetBundle: WidgetBundle {
    var body: some Widget {
        ReelMindSummaryWidget()
        ReelMindPromptWidget()
    }
}
