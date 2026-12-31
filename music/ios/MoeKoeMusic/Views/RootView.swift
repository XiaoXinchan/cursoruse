import SwiftUI

struct RootView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = 0
    @State private var didApplyStartupPage = false

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView()
                .tabItem { Label("首页", systemImage: "house.fill") }
                .tag(0)
            DiscoverView()
                .tabItem { Label("发现", systemImage: "safari.fill") }
                .tag(1)
            LibraryView()
                .tabItem { Label("资料库", systemImage: "music.note.list") }
                .tag(2)
            ProfileView()
                .tabItem { Label("我的", systemImage: "person.fill") }
                .tag(3)
        }
        .tint(app.settings.themeColor.color)
        .accentColor(app.settings.themeColor.color)
        .preferredColorScheme(app.settings.appearance.colorScheme)
        .fullScreenCover(isPresented: Binding(
            get: { app.player.showFullPlayer },
            set: { app.player.showFullPlayer = $0 }
        )) {
            FullPlayerView()
                .environmentObject(app)
        }
        .fullScreenCover(isPresented: Binding(
            get: { app.showLogin && !app.player.showFullPlayer },
            set: { if !$0 { app.showLogin = false } }
        )) {
            NavigationView {
                LoginView(isModal: true)
            }
            .environmentObject(app)
        }
        .onAppear {
            guard !didApplyStartupPage else { return }
            selectedTab = app.settings.startupPage.tabIndex
            didApplyStartupPage = true
        }
        .task {
            await app.bootstrap()
            await app.claimVIP(manual: false)
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                Task { await app.handleBecameActive() }
            } else {
                app.player.saveSession()
            }
        }
    }
}
