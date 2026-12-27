import SwiftUI
import StoreKit

public struct MainTabView: View {
    @AppStorage("selectedTab") private var selectedTab: Int = 0
    @Environment(\.requestReview) private var requestReview
    @State private var reviewPromptService = ReviewPromptService.shared

    public init() {}

    public var body: some View {
        TabView(selection: $selectedTab) {
            DashboardView()
                .tabItem {
                    Label("Vault", systemImage: "square.grid.2x2.fill")
                }
                .tag(0)

            SavedPromptsView()
                .tabItem {
                    Label("Prompts", systemImage: "text.book.closed.fill")
                }
                .tag(4)

            AskVaultView()
                .tabItem {
                    Label("Ask AI", systemImage: "brain.head.profile")
                }
                .tag(2)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
                .tag(3)
        }
        .onOpenURL { url in
            switch url.host {
            case "vault":
                selectedTab = 0
            case "studio":
                selectedTab = 4
            case "ask":
                selectedTab = 2
            case "settings":
                selectedTab = 3
            case "prompts":
                selectedTab = 4
            default:
                break
            }
        }
        .tint(Color("AccentColor"))
        .onChange(of: reviewPromptService.pendingReviewRequest) { _, isPending in
            guard isPending else { return }
            requestReview()
            AnalyticsService.shared.track(.reviewRequested, metadata: ["surface": "root"])
            reviewPromptService.consumePendingReviewRequest()
        }
    }
}
