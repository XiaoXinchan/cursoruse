import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        NavigationView {
            List {
                Section {
                    if let user = app.session.user {
                        HStack(spacing: 12) {
                            CoverImage(urlString: user.pic, cornerRadius: 28)
                                .frame(width: 56, height: 56)
                            VStack(alignment: .leading) {
                                Text(user.nickname.isEmpty ? "已登录" : user.nickname).font(.headline)
                                Text("UID \(user.userid)").font(.caption).foregroundColor(.secondary)
                            }
                        }
                        Button("退出登录", role: .destructive) {
                            app.session.logout()
                        }
                    } else {
                        NavigationLink("登录酷狗账号", destination: LoginView())
                    }
                }
                Section {
                    NavigationLink(destination: PlayHistoryView()) {
                        HStack {
                            Label("播放记录", systemImage: "clock")
                            Spacer()
                            Text("\(app.history.items.count) 首")
                                .foregroundColor(.secondary)
                        }
                    }
                    NavigationLink(destination: SettingsView()) {
                        Label("设置", systemImage: "gearshape")
                    }
                }
                Section("下载") {
                    Text("已保存 \(app.downloads.tracks.count) 首")
                }
            }
            .navigationTitle("我的")
        }
        .navigationViewStyle(.stack)
    }
}
