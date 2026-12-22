# AutoBoot — TrollStore 开机自启（自研极简版）

目的：iPad 重启解锁后，被系统自动拉起，打开指定的 App（默认 RootHide 版 Dopamine `cn.zqbb.dopaRH`），
把「重启 → 手动点 Dopamine → 点越狱」的第一步入掉。

## 源码结构

| 文件 | 作用 |
|---|---|
| `project.yml` | XcodeGen 工程定义（主 App + Widget extension） |
| `entitlements.plist` | TrollStore 伪签名权限（对照 AutoRun 0.3.1 实测权限集） |
| `AutoBoot/AutoBootApp.swift` | SwiftUI 界面 + AppDelegate（启动时注册 VoIP / Hotspot Helper） |
| `AutoBoot/BootRunner.swift` | 三路触发 + 本次开机只执行一次 + 用 `LSApplicationWorkspace.openApplication(withBundleID:)` 拉起目标 App |
| `AutoBoot/Config.swift` | 启动项配置 `/var/mobile/Library/AutoBoot` 或 App Group `group.com.liush.autoboot` 下 `startup.json`，默认 `["cn.zqbb.dopaRH"]` |
| `AutoBootWidget/AutoBootWidget.swift` | 小组件（系统重启后刷新时间线，第三路备份 + 手动触发按钮） |
| `.github/workflows/build.yml` | GitHub Actions macOS runner：xcodegen → xcodebuild → ldid 伪签 → 打包 `.tipa` |

## 三路自启原理（与 AutoRun 相同机制）

1. **VoIP**：Info.plist `UIBackgroundModes = voip` + `com.apple.developer.legacyvoip` 权限，重启后系统重新拉起。
2. **Hotspot Helper**：`com.apple.developer.networking.HotspotHelper` 权限 + `NEHotspotHelper.register`，重启后系统回调拉起。
3. **Widget**：`WidgetKit` 扩展，重启后系统刷新 timeline；另提供按钮打开主 App 并强制跑一次。

三路都会调用 `BootRunner.trigger()`，内部按「开机时间戳 epoch」判断是否本次开机已执行，避免重复；首次执行延迟 3 秒等 SpringBoard 就绪。

## 构建（本机 Windows 无 Xcode，走 GitHub Actions）

1. 把 `E:\desktop\所有skill\ios-autoboot` 推到一个 GitHub 仓库（私有/公开都行）。
2. 仓库 Actions 里手动触发 `Build AutoBoot TIPA`。
3. 下载产物 `AutoBoot_0.1.0.tipa`，传回本地；用 TrollStore 安装。

> 权限集是照 AutoRun 0.3.1 二进制里的实测 entitlements 写的（含 `platform-application`、`com.apple.private.security.no-sandbox`、`springboard.launchapplications`、`legacyvoip`、`HotspotHelper` 等）。
> `application-identifier` 用的是 `com.liush.autoboot`，App Group 是 `group.com.liush.autoboot`。

## 安装后配置

- 首次打开 AutoBoot，默认启动项就是 `cn.zqbb.dopaRH`（RootHide 版 Dopamine）。
- 可加其他行（每行一个 bundle id）；地址栏 `autoboot://run` 可强制跑一次。
- 日志：App 内直接看；或 Filza 看 App Group 容器内 `AutoBoot/boot.log`。

## 与 TrollFools 二改（liushQAQ/TrollFools 4.4.2-263）的衔接

- 上游 v4.4-257 的实质代码改动 = 提交 `de4c8e19`（avoid dopamine being excluded，删掉 `excludedIdentifiers` 里的 `com.opa334.Dopamine` / Sileo / Zebra），你的二改 fork 已经包含它（HEAD 4.4.2-263 在它之后，设备上装的 build 263 正是二改版）。
- 你的 `ReinjectManager`（状态快照 + App 更新检测 + 严格状态保留的自动恢复注入）可直接用于：给 Dopamine RH 注入「自动点越狱」dylib 后，Dopamine 升级/被覆盖时自动恢复注入，不用手动重注。
- 注意：ReinjectManager 的「启动时自动恢复注入」开关默认关闭（`AutoRestoreInjectedOnLaunch = false`），需要在 TrollFools 高级设置里打开。

## 下一步（待做）

- 写针对 `cn.zqbb.dopaRH` 的注入 dylib：Dopamine RH 启动后自动触发越狱（等价 AutoRun 的 Auto Jailbreak 插件，但面向 RootHide 分支）。
