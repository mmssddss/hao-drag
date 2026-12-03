import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

private struct SendableAXElement: @unchecked Sendable {
    let raw: AXUIElement
}

/// 在高优先级 `.userInteractive` 专用线程上执行 AX 写入，采用「零延迟单飞合并（Single-Flight）」策略：
/// - 空闲时收到移动/缩放指令立刻 0ms 下发，绝不使用 sleep/timer 制造人为延迟；
/// - 若上一次跨进程 AX 调用尚未返回，期间到来的新坐标直接覆盖最新待发值（不排队堆积）；
/// - 上一次调用返回瞬间立即下发最新值，松手即停，零惯性漂移。
private final class AXDispatchWorker: @unchecked Sendable {
    enum Operation {
        case move(AXUIElement, CGPoint)
        case resize(AXUIElement, CGSize)
    }

    private let queue = DispatchQueue(
        label: "com.maverickli.hao-drag.ax-worker",
        qos: .userInteractive
    )
    private let lock = NSLock()
    private var pendingOperation: Operation?
    private var isDraining = false
    private var generation: UInt64 = 0

    func submit(_ operation: Operation) {
        lock.lock()
        pendingOperation = operation
        let currentGen = generation
        let shouldStart = !isDraining
        if shouldStart {
            isDraining = true
        }
        lock.unlock()

        if shouldStart {
            queue.async { [weak self] in
                self?.drain(startingGeneration: currentGen)
            }
        }
    }

    func cancelPending() {
        lock.lock()
        generation &+= 1
        pendingOperation = nil
        lock.unlock()
    }

    func runAsync(_ block: @escaping @Sendable () -> Void) {
        queue.async(execute: block)
    }

    private func drain(startingGeneration: UInt64) {
        while true {
            lock.lock()
            guard generation == startingGeneration, let op = pendingOperation else {
                isDraining = false
                lock.unlock()
                return
            }
            pendingOperation = nil
            lock.unlock()

            Self.apply(op)
        }
    }

    private static func apply(_ operation: Operation) {
        switch operation {
        case .move(let window, var origin):
            guard let axPoint = AXValueCreate(.cgPoint, &origin) else { return }
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, axPoint)

        case .resize(let window, var size):
            guard let axSize = AXValueCreate(.cgSize, &size) else { return }
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, axSize)
        }
    }
}

/// 封装窗口实时移动/缩放、防 App Nap 活动声明，以及目标 App 的 `AXEnhancedUserInterface` 临时关闭。
@MainActor
final class WindowManipulator {
    private let worker = AXDispatchWorker()
    private var activityToken: NSObjectProtocol?
    private var suppressedEnhancedUIApp: AXUIElement?

    /// 开始一次实时拖拽/缩放会话：禁用 App Nap，并在目标 App 开启了 AXEnhancedUserInterface 时临时关闭以消除过渡动画延迟。
    func beginSession(for target: TargetWindow) {
        endSession()

        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInteractive, .latencyCritical],
            reason: "HaoDrag realtime window manipulation"
        )

        let appElement = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(appElement, 0.05)

        var value: CFTypeRef?
        let attr = "AXEnhancedUserInterface" as CFString
        if AXUIElementCopyAttributeValue(appElement, attr, &value) == .success,
           let enabled = value as? Bool,
           enabled {
            AXUIElementSetAttributeValue(appElement, attr, kCFBooleanFalse)
            suppressedEnhancedUIApp = appElement
            Log.window.debug("Temporarily disabled AXEnhancedUserInterface for pid=\(target.pid)")
        }
    }

    func scheduleMove(_ window: AXUIElement, to origin: CGPoint) {
        worker.submit(.move(window, origin))
    }

    func scheduleResize(_ window: AXUIElement, to size: CGSize) {
        worker.submit(.resize(window, size))
    }

    /// 可选：将目标窗口置前并激活所属应用。
    func raiseWindow(_ target: TargetWindow) {
        let wrapped = SendableAXElement(raw: target.element)
        worker.runAsync {
            AXUIElementPerformAction(wrapped.raw, kAXRaiseAction as CFString)
        }
        if let app = NSRunningApplication(processIdentifier: target.pid) {
            app.activate(options: [])
        }
    }

    /// 结束当前会话：立即丢弃未下发帧、恢复 AXEnhancedUserInterface 并结束防 App Nap 声明。
    func endSession() {
        worker.cancelPending()

        if let appElement = suppressedEnhancedUIApp {
            suppressedEnhancedUIApp = nil
            let wrapped = SendableAXElement(raw: appElement)
            worker.runAsync {
                AXUIElementSetAttributeValue(wrapped.raw, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            }
        }

        if let token = activityToken {
            ProcessInfo.processInfo.endActivity(token)
            activityToken = nil
        }
    }
}
