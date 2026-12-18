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
                .onAppear {
                    HupuAPI.shared.cookieProvider = {
                        KeychainStore.read(key: "hupu-cookie")
                    }
                }
        }
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            ForumHomeView()
                .tabItem { Label("论坛", systemImage: "bubble.left.and.bubble.right") }
            MatchListView()
                .tabItem { Label("赛事", systemImage: "sportscourt") }
            SearchView()
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }
            ProfileView()
                .tabItem { Label("我的", systemImage: "person.crop.circle") }
        }
    }
}
