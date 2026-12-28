import SwiftUI

struct RootView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView {
                HomeView()
                    .tabItem { Label("首页", systemImage: "house.fill") }
                DiscoverView()
                    .tabItem { Label("发现", systemImage: "safari.fill") }
                LibraryView()
                    .tabItem { Label("资料库", systemImage: "music.note.list") }
                ProfileView()
                    .tabItem { Label("我的", systemImage: "person.fill") }
            }
            .accentColor(MoeTheme.accent)

            MiniPlayerBar()
                .padding(.bottom, 52)
        }
        .fullScreenCover(isPresented: Binding(
            get: { app.player.showFullPlayer },
            set: { app.player.showFullPlayer = $0 }
        )) {
            FullPlayerView()
                .environmentObject(app)
        }
        .task {
            await app.bootstrap()
        }
    }
}
