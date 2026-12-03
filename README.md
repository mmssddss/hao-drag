# HaoDrag

一款极简、原生的 macOS 菜单栏窗口拖拽与缩放工具（Swift 6 + SwiftUI + AppKit，零第三方依赖，分别提供 Apple Silicon 与 Intel 原生包，macOS 14+）。

按住修饰键并直接移动鼠标（无需点击鼠标左键），即可在窗口任意位置移动窗口，或以右下角模式流畅调整窗口大小——并且支持在不激活后台窗口的情况下直接操作。

## 默认快捷键

- **移动窗口**：`⇧ + ⌘` + 移动鼠标
- **右下角缩放**：`⌥ + ⇧` + 移动鼠标

可在菜单栏面板中自定义为其他双键组合（如 `⌃⌘`、`⌃⌥`、`⌃⇧`、`⌘⌥`）。

## 相比传统小工具的优化

1. **极速窗口定位**：优先通过 `CGWindowListCopyWindowInfo` + `AXWindows` 几何容差/标题匹配锁定顶层窗口（约 1–2ms，避免遍历浏览器/Electron 大 DOM 树），未命中时再兜底使用 `AXUIElementCopyElementAtPosition`；自动跳过全屏窗口与不可写属性。
2. **原生多屏坐标**：直接读取事件自带的 `CGEvent` 全局屏幕坐标，天然适配多显示器任意排列与负坐标，无需 AppKit ↔ CoreGraphics 坐标系手动翻转。
3. **无漂移锚点计算**：移动与右下角缩放均在激活瞬间记录初始 `frame` 与鼠标锚点，后续只按总位移下发目标值，消除累计误差并减少一半 Accessibility IPC 读取。
4. **零延迟单飞合并（Single-Flight）**：在 `.userInteractive` 专用线程下发 AX 调用，空闲时 0ms 立即执行；繁忙时只保留最新一帧覆盖不排队，松手瞬间立刻取消；拖拽期间禁用 App Nap 并临时关闭目标应用的 `AXEnhancedUserInterface` 隐式动画。
5. **防误触机制**：
   - 默认 `0 pt` 起步（一动即跟手），也支持在菜单中调大防误触死区（`0–16 pt`）。
   - 按下任意普通键（如 `⌘⇧P`、`⌘⇧4`）或鼠标点击时立即取消本次触发。
   - 仅精确匹配目标修饰键集合，屏蔽 CapsLock/Fn 干扰位。
   - 空闲时卸载 `mouseMoved` 与键盘监听，零待机开销。
6. **现代 macOS 集成**：SwiftUI `MenuBarExtra` 菜单栏面板、`SMAppService.mainApp` 开机自启、`os.Logger` 系统统一日志、辅助功能权限授予后自动生效无需重启。

## 下载安装

前往 [Releases](https://github.com/mmssddss/hao-drag/releases) 按芯片下载对应版本（均已通过 Apple Developer ID 签名与公证）：
- **Apple Silicon（M1 / M2 / M3 / M4+）**：`HaoDrag-*-arm64.dmg`
- **Intel Mac**：`HaoDrag-*-x86_64.dmg`

将 `HaoDrag.app` 拖入「应用程序」文件夹启动即可。

## 本地构建与发布

```bash
# 运行核心单元测试
swift test

# 编译打包签名并直接运行 build/HaoDrag.app
./scripts/run.sh

# 编译 release 版本并安装到 ~/Applications/Dev/HaoDrag.app
./scripts/install-mac.sh

# 分别构建 arm64 与 x86_64 两个独立 DMG、签名并 Apple 公证（加上 --publish 自动发布 GitHub Release）
./scripts/release.sh 1.0.0 --publish
```

> 首次运行时，请在「系统设置 → 隐私与安全性 → 辅助功能」中允许 `HaoDrag`。脚本会自动使用本机开发/发布证书签名，后续重新编译无需重复授权。

## 查看调试日志

日志使用 Apple Unified Logging（`os.Logger`），不写入磁盘垃圾文件：

```bash
log stream --predicate 'subsystem == "com.maverickli.hao-drag"' --level debug
```
