import AppKit
import ApplicationServices

/// 负责辅助功能（Accessibility）权限查询、系统设置引导与授权状态轮询。
@MainActor
final class AccessibilityManager {
    private var pollTask: Task<Void, Never>?

    var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// 触发系统自带的辅助功能授权提示弹窗（首次可自动把 HaoDrag 加入系统设置列表）。
    @discardableResult
    func requestPermissionPrompt() -> Bool {
        let promptKey = "AXTrustedCheckOptionPrompt"
        let options = [promptKey: true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        Log.accessibility.info("Accessibility permission check (with prompt): \(trusted, privacy: .public)")
        return trusted
    }

    /// 直接打开系统设置的「隐私与安全性 -> 辅助功能」页面。
    func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    /// 在未授权期间定时轮询，一旦用户勾选权限立即回调，无需重启应用。
    func startPolling(onChange: @escaping @MainActor (Bool) -> Void) {
        stopPolling()
        pollTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var lastValue = self.isTrusted
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(lastValue ? 5.0 : 1.0))
                if Task.isCancelled { break }
                let current = self.isTrusted
                if current != lastValue {
                    lastValue = current
                    Log.accessibility.info("Accessibility permission changed: \(current, privacy: .public)")
                    onChange(current)
                }
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }
}
