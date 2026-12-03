# HaoDrag

原生 macOS 菜单栏窗口拖拽与右下角缩放工具，纯 Swift 6（SwiftPM，零第三方依赖，macOS 14+）。

## 目录结构

- `Sources/HaoDragCore/`：纯 Swift 逻辑层（无 AppKit/AX 依赖，通过 `swift test` 单测）
  - `ModifierCombo.swift`：修饰键组合集合（`⌃⌥⇧⌘`）、预设与合法性校验
  - `DragMode.swift`：模式枚举与 `HotkeyConfig` 精确匹配
  - `DragSessionEngine.swift`：状态机（`idle` / `armed` / `active` / `suppressed`）、死区激活、普通键打断、初始锚点移动与右下角缩放
  - `WindowBoundsMatcher.swift`：兜底路径下的窗口矩形容差与标题匹配
- `Sources/HaoDrag/`：macOS 系统集成与菜单栏 UI
  - `HaoDragApp.swift`：`@main` 入口，`MenuBarExtra(.window)` + `.accessory` 策略
  - `AppModel.swift`：`@MainActor @Observable` 全局状态与 `UserDefaults` 持久化
  - `DragController.swift`：常驻 `flagsChanged` 监听 + 按需挂卸 `mouseMoved`/`keyDown`/点击监听
  - `WindowLocator.swift`：直接取 `event.cgEvent?.location` 坐标、`CGWindowList` + `AXWindows` 容差主定位 + `AXUIElementCopyElementAtPosition` 兜底、80ms AX 超时、全屏/可写性过滤
  - `WindowManipulator.swift`：`.userInteractive` 专用线程零延迟单飞合并（Single-Flight）、防 App Nap 活动声明与目标 App `AXEnhancedUserInterface` 临时关闭
  - `AccessibilityManager.swift`：`AXIsProcessTrusted` 检测、弹窗引导与轮询自动生效
  - `LoginItemManager.swift`：`SMAppService.mainApp` 开机自启
  - `MenuBarView.swift`：SwiftUI 菜单栏设置面板
  - `Logger.swift`：`os.Logger` 统一日志（subsystem `com.maverickli.hao-drag`）
- `Tests/HaoDragCoreTests/`：Swift Testing 单元测试
- `scripts/`：`build-app.sh`（支持 `--arch arm64|x86_64` 与 `--out`）、`run.sh`、`install-mac.sh`（安装到 `~/Applications/Dev/HaoDrag.app`）、`release.sh`（分别构建 arm64 与 x86_64 两个签名公证 DMG 并发布 GitHub Release）

## 常用命令

```bash
swift test
./scripts/build-app.sh release
./scripts/build-app.sh release --arch arm64
./scripts/build-app.sh release --arch x86_64
./scripts/run.sh
./scripts/install-mac.sh
./scripts/release.sh 1.0.0 --publish
```

## 约束与注意点

- 缩放保持**右下角模式**（固定左上角 `origin`，基于初始 `size + totalDelta` 计算目标宽高，不做四象限缩放）。
- 打包脚本会优先使用本机 `Developer ID Application`（其次 `Apple Development`）以固定 Bundle ID `com.maverickli.hao-drag` 签名，避免重建后 TCC 撤销辅助功能授权。
- 修改交互逻辑优先落在 `HaoDragCore` 并补充 `swift test` 用例。
