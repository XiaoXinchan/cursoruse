# MoeKoe iOS

把 [MoeKoeMusic](https://github.com/chanbaihai/MoeKoeMusic) 的 Web 前端打包进 iOS App。启动后在本机拉起本地静态服务加载前端，接口请求转发到：

`http://www.chanbaihai.cn:18766`

## 结构

- `web/`：MoeKoeMusic 前端源码（GPL-2.0）
- `ios/`：原生 WKWebView 壳工程
- `scripts/build-web.sh`：构建前端并写入 App 资源
- `scripts/build-ios.sh`：生成 Xcode 工程并打包 `.app` / `.ipa`

## 构建

需要 Node.js >= 24、pnpm、Xcode 与 `xcodegen`。

```sh
cd music
./scripts/build-ios.sh
```

产物在 `music/dist/`：

- `MoeKoeMusic-Simulator.app`：模拟器包
- `MoeKoeMusic.app`：未签名真机包
- `MoeKoeMusic.ipa`：未签名 IPA（需自行签名后才能装到真机）

当前工程默认关闭代码签名，便于在没有证书的环境打包。真机安装前请用自己的开发者证书重新签名。

## 运行方式

1. App 启动后在 `127.0.0.1` 随机端口提供内置前端资源
2. 页面内的接口基址会被设置为同源 `/__api`
3. 本地服务把 `/__api/*` 转发到 `http://www.chanbaihai.cn:18766`

这样可以避开 WKWebView 跨域限制，同时保证后端仍然请求指定服务。
