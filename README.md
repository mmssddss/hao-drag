# HaoDrag

English | [中文](README.zh-CN.md)

Move and resize any macOS window from anywhere inside it—without clicking the title bar, hunting for window borders, or even pressing a mouse button. Hold two modifier keys and move your pointer.

[Website](https://www.maverickli.org/hao-drag) · [Releases](https://github.com/mmssddss/hao-drag/releases/latest)

## What it does

- **Move from anywhere**: hold **⇧ + ⌘** and move the mouse to drag the window under your pointer.
- **Resize from the bottom-right**: hold **⌥ + ⇧** and move the mouse to resize the window smoothly, keeping the top-left corner anchored.
- **Works on background windows**: drag or resize windows behind your active app without pulling focus away (bringing the window to front is optional in the menu bar).
- **No mouse button required**: unlike click-and-drag utilities, you only hold the modifiers and glide the pointer.
- **Built-in mis-trigger protection**: pressing any regular key (such as `⌘⇧P` or `⌘⇧4`) or clicking the mouse cancels the current gesture immediately. An optional activation dead zone (`0–16 pt`) is available in the menu bar.
- **Native & lightweight**: pure Swift 6 + SwiftUI + AppKit with zero third-party dependencies (~125 KB DMG). Stays quietly in the menu bar, supports Launch at Login (`SMAppService`), and logs only to Apple's Unified Logging (`os.Logger`).

## Requirements

- macOS 14 (Sonoma) or later
- Separate native builds for **Apple Silicon (`arm64`)** and **Intel (`x86_64`)**

## Install

1. Download the DMG for your Mac from [Releases](https://github.com/mmssddss/hao-drag/releases/latest):
   - **Apple Silicon (M1 / M2 / M3 / M4+)**: `HaoDrag-<version>-arm64.dmg`
   - **Intel Mac**: `HaoDrag-<version>-x86_64.dmg`
   Both builds are signed with an Apple Developer ID and notarized by Apple.
2. Open the DMG and drag **HaoDrag.app** into **Applications**.
3. Launch **HaoDrag** and allow **Accessibility** access in **System Settings → Privacy & Security → Accessibility**. Once granted, HaoDrag picks it up automatically—no restart needed.

## Shortcuts & settings

Click the HaoDrag icon in the menu bar to:

- Pause or resume window dragging at any time
- Customize the **Move** and **Resize** modifier pairs (`⇧⌘`, `⌥⇧`, `⌃⌘`, `⌃⌥`, `⌃⇧`, `⌘⌥`)
- Toggle **Bring window to front while dragging**
- Adjust the **Activation dead zone** (`0–16 pt`, default `0 pt`)
- Toggle **Launch at login**

## How it works

- **Fast window lookup**: locates the top-most window under the pointer using `CGWindowListCopyWindowInfo` plus geometric/title tolerance matching against `AXWindows` (falling back to `AXUIElementCopyElementAtPosition`), avoiding slow DOM tree traversals on browsers and Electron apps.
- **Multi-display ready**: reads screen coordinates directly from `CGEvent`, matching the Accessibility coordinate space across arbitrary display layouts and negative coordinates.
- **Zero-drift, low-latency updates**: records the window's initial frame and pointer anchor once at activation, then dispatches updates on a dedicated `.userInteractive` single-flight worker thread—no timer throttling, no queued backlog, and instant stop on key release. During an active gesture, App Nap is inhibited and the target app's `AXEnhancedUserInterface` is temporarily disabled (and restored on release) to avoid implicit transition lag.
- **Zero idle overhead**: while idle, HaoDrag only listens for `flagsChanged`. Pointer movement and key-cancellation monitors are attached on demand and removed immediately when you release the modifiers.

## Privacy

HaoDrag makes zero network requests, collects no analytics, and writes no log files to disk. Accessibility permission is used solely to read and update the position and size of the window under your pointer.

## Uninstall

1. Turn off **Launch at login** in the menu bar, quit HaoDrag, and move **HaoDrag.app** to the Trash.
2. Remove saved preferences:

   ```bash
   defaults delete com.maverickli.hao-drag
   ```

3. Remove **HaoDrag** from **System Settings → Privacy & Security → Accessibility**.

## Build from source

```bash
# Run unit tests (HaoDragCore)
swift test

# Build, sign, and launch locally
./scripts/run.sh

# Build release and install to ~/Applications/Dev/HaoDrag.app
./scripts/install-mac.sh

# Build separate signed & notarized arm64 + x86_64 DMGs
./scripts/release.sh 1.0.0
```

Debug logs can be streamed via Apple Unified Logging:

```bash
log stream --predicate 'subsystem == "com.maverickli.hao-drag"' --level debug
```

## Feedback

Found a bug or have a suggestion? [Open an issue](https://github.com/mmssddss/hao-drag/issues).

## License

MIT, see [LICENSE](LICENSE). Made by [Maverick Li](https://www.maverickli.org).
