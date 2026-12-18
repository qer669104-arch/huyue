import SwiftUI

@main
struct HuYueApp: App {
    @StateObject private var session = SessionStore()
    @StateObject private var settings = SettingsStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(settings)
                .preferredColorScheme(settings.colorScheme)
                .tint(Theme.accent)
                .onAppear {
                    HupuAPI.shared.cookieProvider = {
                        KeychainStore.read(key: "hupu-cookie")
                    }
                }
        }
    }
}

struct RootView: View {
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            ForumHomeView()
                .tabItem { Label("论坛", systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(0)
            MatchListView()
                .tabItem { Label("赛事", systemImage: "sportscourt.fill") }
                .tag(1)
            SearchView()
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }
                .tag(2)
            ProfileView()
                .tabItem { Label("我的", systemImage: "person.crop.circle.fill") }
                .tag(3)
        }
        .haptic(.selection, trigger: selectedTab)
    }
}
