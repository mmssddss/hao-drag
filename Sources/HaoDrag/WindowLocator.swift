import AppKit
import ApplicationServices
import CoreGraphics
import HaoDragCore

/// 定位到的可操作目标窗口。
struct TargetWindow {
    let element: AXUIElement
    let pid: pid_t
    let initialFrame: CGRect
    let title: String?
}

/// 负责获取屏幕坐标与定位鼠标正下方最顶层的可操作窗口。
enum WindowLocator {
    private static let axTimeoutSeconds: Float = 0.08
    private static let maxParentDepth = 12

    /// 获取 CoreGraphics 全局屏幕坐标（原点在主屏左上角，Y 轴向下，天然兼容多屏与负坐标）。
    static func currentMouseScreenPoint() -> CGPoint {
        if let cgEvent = CGEvent(source: nil) {
            return cgEvent.location
        }
        // 极端情况下的兜底转换
        let nsPoint = NSEvent.mouseLocation
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: nsPoint.x, y: primaryHeight - nsPoint.y)
    }

    /// 定位鼠标正下方最顶层、且满足对应模式可写要求的窗口。
    static func locateWindow(at point: CGPoint, for mode: DragMode) -> TargetWindow? {
        guard mode != .idle else { return nil }
        let ownPID = ProcessInfo.processInfo.processIdentifier

        // 1. 主路径：直接向系统级 AXUIElement 询问鼠标坐标下的元素，一步到位拿到窗口
        if let window = locateViaAXHitTest(at: point, excludingPID: ownPID, mode: mode) {
            return window
        }

        // 2. 兜底路径：通过 CGWindowListCopyWindowInfo + 容差几何匹配，兼容无障碍树不完整的 App
        if let window = locateViaCGWindowListFallback(at: point, excludingPID: ownPID, mode: mode) {
            Log.window.debug("Located window via CGWindowList fallback")
            return window
        }

        return nil
    }

    // MARK: - 主路径：AXUIElementCopyElementAtPosition

    private static func locateViaAXHitTest(
        at point: CGPoint,
        excludingPID ownPID: pid_t,
        mode: DragMode
    ) -> TargetWindow? {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, axTimeoutSeconds)

        var rawElement: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &rawElement)
        guard status == .success, let element = rawElement else {
            return nil
        }

        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        guard pid != 0, pid != ownPID else {
            return nil
        }

        guard let windowElement = resolveWindowElement(from: element) else {
            return nil
        }

        return validateAndBuildTarget(windowElement: windowElement, pid: pid, mode: mode)
    }

    private static func resolveWindowElement(from element: AXUIElement) -> AXUIElement? {
        AXUIElementSetMessagingTimeout(element, axTimeoutSeconds)

        if axStringAttribute(element, kAXRoleAttribute) == kAXWindowRole {
            return element
        }

        // 大多数标准控件直接暴露 kAXWindowAttribute
        var windowValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXWindowAttribute as CFString, &windowValue) == .success,
           let windowValue,
           CFGetTypeID(windowValue) == AXUIElementGetTypeID() {
            return unsafeDowncast(windowValue, to: AXUIElement.self)
        }

        // 沿 kAXParentAttribute 向上追溯
        var current = element
        for _ in 0..<maxParentDepth {
            var parentValue: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parentValue) == .success,
                  let parentValue,
                  CFGetTypeID(parentValue) == AXUIElementGetTypeID() else {
                break
            }
            let parent = unsafeDowncast(parentValue, to: AXUIElement.self)
            AXUIElementSetMessagingTimeout(parent, axTimeoutSeconds)
            if axStringAttribute(parent, kAXRoleAttribute) == kAXWindowRole {
                return parent
            }
            current = parent
        }

        return nil
    }

    // MARK: - 兜底路径：CGWindowListCopyWindowInfo + 容差匹配

    private static func locateViaCGWindowListFallback(
        at point: CGPoint,
        excludingPID ownPID: pid_t,
        mode: DragMode
    ) -> TargetWindow? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }

        for info in windowInfoList {
            // 仅考虑普通应用窗口层（layer == 0），跳过菜单栏、系统浮层和桌面图标层
            let layer = (info[kCGWindowLayer as String] as? Int) ?? -1
            guard layer == 0 else { continue }

            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID != ownPID else {
                continue
            }

            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width >= 20, bounds.height >= 20,
                  bounds.contains(point) else {
                continue
            }

            let targetTitle = info[kCGWindowName as String] as? String
            let appElement = AXUIElementCreateApplication(ownerPID)
            AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)

            var windowsValue: CFTypeRef?
            guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue) == .success,
                  let axWindows = windowsValue as? [AXUIElement],
                  !axWindows.isEmpty else {
                continue
            }

            var candidates: [WindowCandidate] = []
            candidates.reserveCapacity(axWindows.count)
            for (idx, axWin) in axWindows.enumerated() {
                AXUIElementSetMessagingTimeout(axWin, axTimeoutSeconds)
                guard let frame = axFrame(of: axWin) else { continue }
                let title = axStringAttribute(axWin, kAXTitleAttribute)
                candidates.append(WindowCandidate(index: idx, frame: frame, title: title))
            }

            if let matchIdx = WindowBoundsMatcher.bestMatchIndex(
                targetFrame: bounds,
                targetTitle: targetTitle,
                candidates: candidates,
                tolerance: 4.0
            ) {
                let matchedWindow = axWindows[matchIdx]
                if let target = validateAndBuildTarget(windowElement: matchedWindow, pid: ownerPID, mode: mode) {
                    return target
                }
            }
        }

        return nil
    }

    // MARK: - 校验窗口是否可操作

    private static func validateAndBuildTarget(
        windowElement: AXUIElement,
        pid: pid_t,
        mode: DragMode
    ) -> TargetWindow? {
        AXUIElementSetMessagingTimeout(windowElement, axTimeoutSeconds)

        // 排除全屏窗口
        if axBoolAttribute(windowElement, "AXFullScreen") == true {
            Log.window.debug("Ignoring fullscreen window (pid=\(pid))")
            return nil
        }

        // 检查目标属性是否可写
        let requiredAttribute: String = (mode == .move) ? kAXPositionAttribute : kAXSizeAttribute
        var settable: DarwinBoolean = false
        let settableStatus = AXUIElementIsAttributeSettable(windowElement, requiredAttribute as CFString, &settable)
        guard settableStatus == .success, settable.boolValue else {
            Log.window.debug("Attribute \(requiredAttribute, privacy: .public) not settable for pid=\(pid)")
            return nil
        }

        guard let frame = axFrame(of: windowElement) else {
            return nil
        }

        let title = axStringAttribute(windowElement, kAXTitleAttribute)
        return TargetWindow(element: windowElement, pid: pid, initialFrame: frame, title: title)
    }

    // MARK: - AX 属性读取工具

    static func axFrame(of window: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?

        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }

        var origin = CGPoint.zero
        var size = CGSize.zero
        let posVal = unsafeDowncast(posRef, to: AXValue.self)
        let sizeVal = unsafeDowncast(sizeRef, to: AXValue.self)

        guard AXValueGetValue(posVal, .cgPoint, &origin),
              AXValueGetValue(sizeVal, .cgSize, &size) else {
            return nil
        }

        return CGRect(origin: origin, size: size)
    }

    private static func axStringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private static func axBoolAttribute(_ element: AXUIElement, _ attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? Bool
    }
}
