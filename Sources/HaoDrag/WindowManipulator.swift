import AppKit
import ApplicationServices
import CoreGraphics

/// 封装对 AXUIElement 的位置/尺寸写入，并对高回报率鼠标事件做合帧节流（约 120Hz）。
@MainActor
final class WindowManipulator {
    private enum PendingOperation {
        case move(AXUIElement, CGPoint)
        case resize(AXUIElement, CGSize)
    }

    /// 最小下发间隔（8ms ≈ 125Hz），防止 1000Hz 游戏鼠标打爆跨进程 Accessibility IPC。
    private let minInterval: TimeInterval = 1.0 / 120.0
    private var lastDispatchTime: CFAbsoluteTime = 0
    private var pendingOperation: PendingOperation?
    private var flushTask: Task<Void, Never>?

    func scheduleMove(_ window: AXUIElement, to origin: CGPoint) {
        schedule(.move(window, origin))
    }

    func scheduleResize(_ window: AXUIElement, to size: CGSize) {
        schedule(.resize(window, size))
    }

    /// 可选：将目标窗口置前并激活所属应用。
    func raiseWindow(_ target: TargetWindow) {
        AXUIElementPerformAction(target.element, kAXRaiseAction as CFString)
        if let app = NSRunningApplication(processIdentifier: target.pid) {
            app.activate(options: [])
        }
    }

    /// 松开快捷键时立刻取消挂起的尾帧任务，确保松手即停、无惯性漂移。
    func cancelPending() {
        flushTask?.cancel()
        flushTask = nil
        pendingOperation = nil
    }

    private func schedule(_ operation: PendingOperation) {
        let now = CFAbsoluteTimeGetCurrent()
        let elapsed = now - lastDispatchTime

        if elapsed >= minInterval {
            flushTask?.cancel()
            flushTask = nil
            pendingOperation = nil
            apply(operation)
            lastDispatchTime = now
            return
        }

        // 记录最新目标值，并在剩余间隔后补发尾帧
        pendingOperation = operation
        if flushTask == nil {
            let remaining = max(0.001, minInterval - elapsed)
            flushTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(remaining))
                guard let self, !Task.isCancelled else { return }
                self.flushTask = nil
                if let op = self.pendingOperation {
                    self.pendingOperation = nil
                    self.apply(op)
                    self.lastDispatchTime = CFAbsoluteTimeGetCurrent()
                }
            }
        }
    }

    private func apply(_ operation: PendingOperation) {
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
