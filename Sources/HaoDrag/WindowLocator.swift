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

/// 负责获取屏幕坐标与极速定位鼠标正下方最顶层的可操作窗口。
enum WindowLocator {
    private static let axTimeoutSeconds: Float = 0.08
    private static let maxParentDepth = 12

    /// 优先直接从当前 NSEvent 对应的 CGEvent 读取屏幕坐标，零额外对象分配；无事件时实时查询 CGEvent。
    static func currentMouseScreenPoint(from event: NSEvent? = nil) -> CGPoint {
        if let location = event?.cgEvent?.location {
            return location
        }
        if let cgEvent = CGEvent(source: nil) {
            return cgEvent.location
        }
        let nsPoint = NSEvent.mouseLocation
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: nsPoint.x, y: primaryHeight - nsPoint.y)
    }

    /// 定位鼠标正下方最顶层、且满足对应模式可写要求的窗口。
    /// 主路径改用极速的 CGWindowList + AXWindows 容差匹配（约 1~2ms，避免遍历浏览器/Electron 大 DOM 树）；
    /// 仅在未命中时兜底使用 AXUIElementCopyElementAtPosition。
    static func locateWindow(at point: CGPoint, for mode: DragMode) -> TargetWindow? {
        guard mode != .idle else { return nil }
        let ownPID = ProcessInfo.processInfo.processIdentifier

        // 1. 极速主路径：CGWindowListCopyWindowInfo + AXWindows 容差匹配
        if let window = locateViaCGWindowList(at: point, excludingPID: ownPID, mode: mode) {
            return window
        }

        // 2. 兜底路径：AXUIElementCopyElementAtPosition（兼容非标准层级/特殊面板窗口）
        if let window = locateViaAXHitTest(at: point, excludingPID: ownPID, mode: mode) {
            Log.window.debug("Located window via AXHitTest fallback")
            return window
        }

        return nil
    }

    // MARK: - 主路径：CGWindowListCopyWindowInfo + 容差匹配

    private static func locateViaCGWindowList(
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

    // MARK: - 兜底路径：AXUIElementCopyElementAtPosition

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

        var windowValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXWindowAttribute as CFString, &windowValue) == .success,
           let windowValue,
           CFGetTypeID(windowValue) == AXUIElementGetTypeID() {
            return unsafeDowncast(windowValue, to: AXUIElement.self)
        }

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

    // MARK: - 校验窗口是否可操作

    private static func validateAndBuildTarget(
        windowElement: AXUIElement,
        pid: pid_t,
        mode: DragMode
    ) -> TargetWindow? {
        AXUIElementSetMessagingTimeout(windowElement, axTimeoutSeconds)

        if axBoolAttribute(windowElement, "AXFullScreen") == true {
            Log.window.debug("Ignoring fullscreen window (pid=\(pid))")
            return nil
        }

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
