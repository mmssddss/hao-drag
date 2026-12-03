# HaoDrag

一款极简、原生的 macOS 菜单栏窗口拖拽与缩放工具（Swift 6 + SwiftUI + AppKit，零第三方依赖，Apple Silicon 原生）。

按住修饰键并直接移动鼠标（无需点击鼠标左键），即可在窗口任意位置移动窗口，或以右下角模式流畅调整窗口大小——并且支持在不激活后台窗口的情况下直接操作。

## 默认快捷键

- **移动窗口**：`⇧ + ⌘` + 移动鼠标
- **右下角缩放**：`⌥ + ⇧` + 移动鼠标

可在菜单栏面板中自定义为其他双键组合（如 `⌃⌘`、`⌃⌥`、`⌃⇧`、`⌘⌥`）。

## 相比传统小工具的优化

1. **精准窗口定位**：优先使用 `AXUIElementCopyElementAtPosition` 一步定位鼠标下方的 `AXWindow`，辅以 `CGWindowListCopyWindowInfo` + 几何容差/标题匹配兜底；自动跳过全屏窗口与不可写属性。
2. **原生多屏坐标**：直接使用 `CGEvent` 全局屏幕坐标，天然适配多显示器任意排列与负坐标，无需 AppKit ↔ CoreGraphics 坐标系手动翻转。
3. **无漂移锚点计算**：移动与右下角缩放均在激活瞬间记录初始 `frame` 与鼠标锚点，后续只按总位移下发目标值，消除累计误差并减少一半 Accessibility IPC 读取。
4. **高回报率鼠标节流**：内置 ~120Hz 合帧节流与尾帧补偿，避免高频鼠标移动压垮 Electron/浏览器等应用的 IPC 队列；松手瞬间立刻取消挂起帧。
5. **防误触机制**：
   - 默认 4pt 启动死区（可在菜单中调节），避免按 `⌘⇧P`、`⌘⇧4` 时手抖带偏窗口。
   - 按下任意普通键或鼠标点击时立即取消本次触发。
   - 仅精确匹配目标修饰键集合，屏蔽 CapsLock/Fn 干扰位。
   - 空闲时卸载 `mouseMoved` 与键盘监听，零待机开销。
6. **现代 macOS 集成**：SwiftUI `MenuBarExtra` 菜单栏面板、`SMAppService.mainApp` 开机自启、`os.Logger` 系统统一日志、辅助功能权限授予后自动生效无需重启。

## 构建与运行

```bash
# 运行核心单元测试
swift test

# 编译打包签名并直接运行 build/HaoDrag.app
./scripts/run.sh

# 编译 release 版本并安装到 ~/Applications/Dev/HaoDrag.app
./scripts/install-mac.sh
```

> 首次运行时，请在「系统设置 → 隐私与安全性 → 辅助功能」中允许 `HaoDrag`。脚本会自动使用本机开发/发布证书签名，后续重新编译无需重复授权。

## 查看调试日志

日志使用 Apple Unified Logging（`os.Logger`），不写入磁盘垃圾文件：

```bash
log stream --predicate 'subsystem == "com.maverickli.hao-drag"' --level debug
```
