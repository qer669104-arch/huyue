import SwiftUI
import UIKit
import WidgetKit

/// Keeps the app portrait-only except while the fullscreen video
/// player is up (see OrientationLock in Components).
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?)
        -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}

@main
struct HuYueApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var session = SessionStore()
    @StateObject private var settings = SettingsStore()
    @StateObject private var theme = ThemeStore()
    @StateObject private var history = HistoryStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(settings)
                .environmentObject(theme)
                .environmentObject(history)
                .preferredColorScheme(settings.colorScheme)
                .tint(theme.accent)
                .animation(Motion.elegant, value: theme.themeColorHex)
                .onAppear {
                    HupuAPI.shared.cookieProvider = {
                        KeychainStore.read(key: "hupu-cookie")
                    }
                    HighRefreshRate.apply(enabled: HighRefreshRate.isEnabled)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        HighRefreshRate.apply(enabled: HighRefreshRate.isEnabled)
                        WidgetCenter.shared.reloadAllTimelines()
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
                .tabContentMotion(isSelected: selectedTab == 0)
                .tabItem { tabLabel("论坛", systemImage: "bubble.left.and.bubble.right.fill", tab: 0) }
                .tag(0)
            MatchListView()
                .tabContentMotion(isSelected: selectedTab == 1)
                .tabItem { tabLabel("赛事", systemImage: "sportscourt.fill", tab: 1) }
                .tag(1)
            SearchView()
                .tabContentMotion(isSelected: selectedTab == 2)
                .tabItem { tabLabel("搜索", systemImage: "magnifyingglass", tab: 2) }
                .tag(2)
            ProfileView()
                .tabContentMotion(isSelected: selectedTab == 3)
                .tabItem { tabLabel("我的", systemImage: "person.crop.circle.fill", tab: 3) }
                .tag(3)
        }
        .haptic(.selection, trigger: selectedTab)
        .onOpenURL { url in
            // Widget deep links: huyue://match, huyue://board/1
            switch url.host {
            case "match": selectedTab = 1
            case "board": selectedTab = 0
            default: break
            }
        }
    }

    private func tabLabel(_ title: String, systemImage: String, tab: Int) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage)
                .symbolEffect(.bounce, value: selectedTab == tab)
        }
    }
}
