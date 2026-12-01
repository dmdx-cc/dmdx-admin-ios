# dmdxAdmin — 代码独行 iOS 客户端（未签名 IPA 源码）

## 它是什么

一个 iOS 外壳 App，原生 TabBar 三个页签，分别加载：

| 页签 | 地址 | 说明 |
|---|---|---|
| 前台 | https://www.dmdx.cc/ | 代码独行商城前台 |
| 后台 | https://www.dmdx.cc/admin/ | 完整管理后台（含所有菜单） |
| 客服 | https://www.dmdx.cc/admin/support-console | 客服工作台（独立路由） |

三页共用同一个 `WKProcessPool`，登录态/Cookie 互通：在任意一页登录，另外两页同时生效。

## 不是什么

- 不是原生重写的三套界面。页面内容仍是响应式网页，外壳（TabBar、导航栏、进度条、下拉刷新、错误处理、弹窗接管）是原生 UIKit。
- 产物是**未签名 IPA**，需要用你自己的证书重签后才能安装到 iPhone。

## 构建

推送到任意公开 GitHub 仓库的 `main` 分支，`.github/workflows/build.yml` 会在 `macos-latest` 上自动构建，产出：

- Workflow artifact：`dmdxAdmin-unsigned-ipa`
- Release 下载：`https://github.com/<owner>/<repo>/releases/download/ios-unsigned-latest/dmdxAdmin-unsigned.ipa`

手动本地构建（需 macOS + Xcode）：

```bash
xcodebuild -project dmdxAdmin.xcodeproj -target dmdxAdmin \
  -configuration Release -sdk iphoneos -derivedDataPath ./build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" PROVISIONING_PROFILE_SPECIFIER="" build
mkdir -p Payload && cp -R ./build/Build/Products/Release-iphoneos/dmdxAdmin.app Payload/
zip -qry dmdxAdmin-unsigned.ipa Payload
```

## 改地址

只改 `dmdxAdmin/Config.h` 里的三个常量，重新构建即可。

## 签名安装（你自己操作）

未签名 IPA 不能直装。常见做法：

1. 用 AltStore / Sidelyoad / 爱思助手等，用自己的 Apple ID 或企业证书重签。
2. 或用企业证书 + `codesign` 重签后分发。

**注意**：Bundle ID 是 `cc.dmdx.adminios`。如果你的证书有 App ID 限制，重签时需要改成证书允许的 ID。

## 技术细节

- 最低系统：iOS 13.0
- 设备：iPhone + iPad
- 语言：Objective-C（无第三方依赖，无 CocoaPods）
- 已适配：深色模式（跟随系统）、安全区、刘海屏、下拉刷新、加载进度、网络错误重试、JS 弹窗原生化、`target=_blank` 当前页打开
