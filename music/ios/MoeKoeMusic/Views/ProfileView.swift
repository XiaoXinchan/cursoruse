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
                    NavigationLink(destination: SettingsView()) {
                        Label("设置", systemImage: "gearshape")
                    }
                }
                Section("播放") {
                    Text("播放模式：\(app.player.mode.title)")
                    Text("默认音质：\(app.settings.quality.detail)")
                    Text("后台播放、锁屏控制和耳机线控已接入系统媒体中心。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                Section("下载") {
                    Text("已保存 \(app.downloads.tracks.count) 首到 App 文档目录")
                    if !app.downloads.lastError.isEmpty {
                        Text(app.downloads.lastError).foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("我的")
        }
        .navigationViewStyle(.stack)
    }
}
