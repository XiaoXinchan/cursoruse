# HM&Music

原生 SwiftUI 音乐客户端。界面在 iOS 26 及以上使用液态玻璃，iOS 16 到 25 使用系统毛玻璃兜底。接口请求：

`http://www.chanbaihai.cn:18766/api`

## 结构

- `web/`：原 MoeKoeMusic 前端源码，仅作功能对照
- `ios/`：原生 iOS 工程
- `scripts/build-ios.sh`：生成 Xcode 工程并打包 `.app` / `.ipa`

## 首期功能

- 首页、发现、搜索、资料库、登录、设置
- 原生播放：上一首、下一首、拖动进度、播放列表、音质切换、下载
- 系统媒体控制：锁屏、控制中心、耳机线控
- 下载真实音频和歌词到 `Documents/HM&Music`，可在“文件”App 中查看
- 播放页同时展示歌手图片轮播和滚动歌词，可下载歌曲和歌词
- “我的”里保存播放记录，只记录歌曲元数据；同一首歌只保留最新一条，点击后把历史记录带入播放列表
- 搜索支持综合、单曲、歌单、专辑、MV、歌手分类切换
- 设置可迁移：外观、主色调、启动页、搜索模式、默认音质、歌词翻译、输出设备变化暂停
- 跟随系统浅色/深色外观
- 首次打开若尚未授权网络，授权后会自动重新注册设备并刷新页面数据

## 构建

需要 Xcode 与 `xcodegen`。

```sh
cd music
./scripts/build-ios.sh
```

产物：

- `dist/HMMusic-Simulator.app`
- `dist/HMMusic.app`
- `dist/HMMusic.ipa`
- `release/HMMusic.ipa`

当前工程默认关闭代码签名。真机安装前请用自己的开发者证书重新签名。

后端地址目前只有 IPv6。构建机如果没有公网 IPv6，界面可以启动，在线曲库需要在支持 IPv6 的真机网络上验证。
