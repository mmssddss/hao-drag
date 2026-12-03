import Foundation
import ServiceManagement

/// 使用 macOS 13+ 官方 SMAppService.mainApp 管理开机自启。
@MainActor
enum LoginItemManager {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static var statusDescription: String? {
        switch SMAppService.mainApp.status {
        case .requiresApproval:
            return "需在系统设置 → 登录项中允许"
        default:
            return nil
        }
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                    try SMAppService.mainApp.unregister()
                }
            }
            Log.app.info("Login item updated: enabled=\(enabled, privacy: .public), status=\(String(describing: SMAppService.mainApp.status), privacy: .public)")
            return true
        } catch {
            Log.app.error("Failed to update login item: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
