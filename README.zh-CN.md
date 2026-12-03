# HaoDrag

[English](README.md) | 中文

无需瞄准标题栏或窗口细边，甚至无需按下鼠标左键——按住两个修饰键并直接移动鼠标，就能在窗口任意位置丝滑拖拽移动，或以右下角模式实时缩放。

[官网介绍](https://www.maverickli.org/hao-drag/zh) · [下载最新版](https://github.com/mmssddss/hao-drag/releases/latest)

## 功能特点

- **任意位置移动窗口**：按住 **⇧ + ⌘** 并移动鼠标，直接拖动指针下方的窗口。
- **右下角实时缩放**：按住 **⌥ + ⇧** 并移动鼠标，保持左上角不动，流畅调整窗口宽高。
- **支持直接操作后台窗口**：默认不抢夺当前焦点，可以直接拖移或缩放底层的后台窗口（也可在菜单栏开启「拖动时将窗口置前」）。
- **无需按鼠标左键**：只按住修饰键滑动鼠标或触控板即可操作，用起来更省力。
- **防误触设计**：按住修饰键期间一旦按下任意普通键（如 `⌘⇧P`、`⌘⇧4`）或点击鼠标，会立刻取消本次触发；菜单栏还支持调节启动死区（`0–16 pt`）。
- **原生极简零依赖**：纯 Swift 6 + SwiftUI + AppKit 编写，无任何第三方库（安装包约 125 KB）；常驻菜单栏、支持 `SMAppService` 开机自启、使用系统 `os.Logger` 统一日志，不写磁盘垃圾文件。

## 系统要求

- macOS 14（Sonoma）或更高版本
- 分别提供 **Apple Silicon（`arm64`）** 与 **Intel（`x86_64`）** 独立原生包

## 下载安装

1. 前往 [Releases](https://github.com/mmssddss/hao-drag/releases/latest) 按你的 Mac 芯片下载对应安装包（均已通过 Apple Developer ID 签名与 Apple 公证，下载即可直接打开）：
   - **Apple Silicon（M1 / M2 / M3 / M4+）**：`HaoDrag-<version>-arm64.dmg`
   - **Intel Mac**：`HaoDrag-<version>-x86_64.dmg`
2. 打开 DMG，将 **HaoDrag.app** 拖入「应用程序（Applications）」文件夹。
3. 启动 **HaoDrag**，在「系统设置 → 隐私与安全性 → 辅助功能」中勾选允许。授权后会自动生效，无需重启应用。

## 快捷键与设置

点击菜单栏中的 HaoDrag 图标可以：

- 一键暂停或恢复功能
- 自定义**移动窗口**与**右下角缩放**的修饰键组合（支持 `⇧⌘`、`⌥⇧`、`⌃⌘`、`⌃⌥`、`⌃⇧`、`⌘⌥`）
- 开关「拖动时将窗口置前」
- 调节「防误触死区」（`0–16 pt`，默认 `0 pt`）
- 开关「开机自动启动」

## 实现原理

- **极速窗口定位**：优先通过 `CGWindowListCopyWindowInfo` 与 `AXWindows` 的几何容差及标题匹配锁定最顶层窗口（约 1–2ms，跳过浏览器与 Electron 的庞大 DOM 树），未命中时再兜底使用 `AXUIElementCopyElementAtPosition`。
- **原生多屏支持**：直接从事件自带的 `CGEvent` 读取全局屏幕坐标，与 Accessibility 坐标系天然一致，完美兼容多显示器任意排列与负坐标。
- **零漂移低延迟执行**：激活瞬间记录一次窗口初始 `frame` 与鼠标锚点，后续只按总位移下发目标值，在独立的 `.userInteractive` 单飞（Single-Flight）线程中执行——无定时器休眠延迟、不积压队列、松手即停；操作期间自动禁用 App Nap 并临时关闭目标应用的 `AXEnhancedUserInterface` 隐式动画，松手后恢复。
- **零待机开销**：空闲时仅监听 `flagsChanged`，进入操作状态后才按需挂载鼠标移动和按键打断监听，松开修饰键立刻卸载。

## 隐私说明

HaoDrag 不发起任何网络请求，不收集任何统计数据，也不在磁盘生成日志文件。辅助功能权限仅用于读取和修改鼠标下方窗口的位置与尺寸。

## 卸载

1. 在菜单栏关闭「开机自动启动」，退出 HaoDrag，将 **HaoDrag.app** 移到废纸篓。
2. 清理本地偏好设置：

   ```bash
   defaults delete com.maverickli.hao-drag
   ```

3. 在「系统设置 → 隐私与安全性 → 辅助功能」中移除 **HaoDrag**。

## 从源码构建

```bash
# 运行核心单元测试（HaoDragCore）
swift test

# 本地编译、签名并运行 build/HaoDrag.app
./scripts/run.sh

# 编译 release 版并安装到 ~/Applications/Dev/HaoDrag.app
./scripts/install-mac.sh

# 分别构建签名并公证的 arm64 与 x86_64 两个 DMG
./scripts/release.sh 1.0.0
```

如需查看调试日志，可使用系统统一日志流：

```bash
log stream --predicate 'subsystem == "com.maverickli.hao-drag"' --level debug
```

## 反馈

遇到问题或有功能建议，欢迎提 [GitHub Issue](https://github.com/mmssddss/hao-drag/issues)。

## 许可协议

MIT 协议，详见 [LICENSE](LICENSE)。由 [Maverick Li](https://www.maverickli.org) 制作。
