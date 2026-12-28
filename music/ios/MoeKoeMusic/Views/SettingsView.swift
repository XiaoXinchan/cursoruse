import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        Form {
            Section("界面") {
                Picker("外观", selection: binding(\.appearance)) {
                    ForEach(AppAppearance.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                Picker("主色调", selection: binding(\.themeColor)) {
                    ForEach(ThemeColor.allCases) { item in
                        HStack {
                            Circle().fill(item.color).frame(width: 12, height: 12)
                            Text(item.title)
                        }
                        .tag(item)
                    }
                }
                Picker("启动页", selection: binding(\.startupPage)) {
                    ForEach(StartupPage.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                Picker("搜索模式", selection: binding(\.searchRecommend)) {
                    Text("快速搜索").tag(false)
                    Text("推荐搜索").tag(true)
                }
                Toggle("启动问候语", isOn: binding(\.greetings))
            }

            Section("声音") {
                Picker("默认音质", selection: binding(\.quality)) {
                    ForEach(AudioQuality.allCases) { item in
                        Text(item.detail).tag(item)
                    }
                }
                Toggle("输出设备变化时自动暂停", isOn: binding(\.pauseOnRouteChange))
            }

            Section("歌词") {
                Toggle("显示歌词翻译", isOn: binding(\.lyricsTranslation))
            }

            Section {
                Text("桌面歌词、托盘、开机启动、代理和自定义接口属于原桌面客户端，未迁入 iOS 版。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("设置")
    }

    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<SettingsStore, Value>) -> Binding<Value> {
        Binding(
            get: { app.settings[keyPath: keyPath] },
            set: { app.settings[keyPath: keyPath] = $0 }
        )
    }
}
