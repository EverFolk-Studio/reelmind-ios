import SwiftUI

public struct MainTabView: View {
    @AppStorage("selectedTab") private var selectedTab: Int = 0

    public init() {}

    public var body: some View {
        TabView(selection: $selectedTab) {
            DashboardView()
                .tabItem {
                    Label("Vault", systemImage: "square.grid.2x2.fill")
                }
                .tag(0)

            PromptStudioView()
                .tabItem {
                    Label("Studio", systemImage: "sparkles")
                }
                .tag(1)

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
                selectedTab = 1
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
    }
}
