import CoreGraphics
import Foundation

/// 拖拽与右下角缩放的核心状态机（纯逻辑，零系统依赖，可单测）。
public struct DragSessionEngine: Sendable {
    public enum Phase: Equatable, Sendable {
        case idle
        /// 已按下修饰键，等待移动超过死区后再真正锁定窗口（防 ⌘⇧P 等快捷键手抖误触）。
        case armed(mode: DragMode, armPoint: CGPoint)
        /// 已锁定窗口，基于初始 frame 与锚点进行无漂移的移动或右下角缩放。
        case active(mode: DragMode, initialFrame: CGRect, anchorPoint: CGPoint)
        /// 当前这次按住修饰键已被普通键打断或窗口不可操作，松开修饰键前保持静默。
        case suppressed
    }

    public enum Action: Equatable, Sendable {
        case none
        /// 请求定位鼠标下方窗口，并在成功定位后调用 `confirmActivation(initialFrame:anchorPoint:)`。
        case requestActivation(mode: DragMode, at: CGPoint)
        /// 将已锁定窗口移动到指定屏幕坐标（CG 左上角坐标系）。
        case moveWindow(to: CGPoint)
        /// 以右下角模式将已锁定窗口缩放到指定尺寸（保持左上角 origin 不变）。
        case resizeWindow(to: CGSize)
        /// 结束当前会话，释放窗口引用。
        case endSession
    }

    public private(set) var phase: Phase = .idle
    public var activationThreshold: CGFloat
    public var minimumWindowSize: CGSize

    public init(
        activationThreshold: CGFloat = 0.0,
        minimumWindowSize: CGSize = CGSize(width: 120, height: 80)
    ) {
        self.activationThreshold = max(0, activationThreshold)
        self.minimumWindowSize = minimumWindowSize
    }

    /// 是否需要挂载临时鼠标/键盘监听器。
    public var needsActiveMonitors: Bool {
        switch phase {
        case .armed, .active:
            return true
        case .idle, .suppressed:
            return false
        }
    }

    /// 修饰键状态变化时调用。
    @discardableResult
    public mutating func handleModeChange(_ newMode: DragMode, mousePoint: CGPoint) -> Action {
        if newMode == .idle {
            let wasBusy = (phase != .idle)
            phase = .idle
            return wasBusy ? .endSession : .none
        }

        switch phase {
        case .idle:
            if activationThreshold == 0 {
                phase = .armed(mode: newMode, armPoint: mousePoint)
                return .requestActivation(mode: newMode, at: mousePoint)
            }
            phase = .armed(mode: newMode, armPoint: mousePoint)
            return .none

        case .armed(let existingMode, _):
            if existingMode == newMode {
                return .none
            }
            phase = .armed(mode: newMode, armPoint: mousePoint)
            if activationThreshold == 0 {
                return .requestActivation(mode: newMode, at: mousePoint)
            }
            return .none

        case .active(let existingMode, _, _):
            if existingMode == newMode {
                return .none
            }
            // 用户在拖拽途中无缝切换修饰键（如从 move 切到 resize）
            phase = .armed(mode: newMode, armPoint: mousePoint)
            if activationThreshold == 0 {
                return .requestActivation(mode: newMode, at: mousePoint)
            }
            return .endSession

        case .suppressed:
            // 本次修饰键按压已被打断，必须完全松开回到 idle 后才重新允许触发
            return .none
        }
    }

    /// 在 armed 阶段按下任意普通键（例如 ⌘⇧P、⌘⇧4），立即抑制本次拖拽。
    @discardableResult
    public mutating func handleRegularKeyDown() -> Action {
        switch phase {
        case .armed:
            phase = .suppressed
            return .endSession
        case .active:
            phase = .suppressed
            return .endSession
        case .idle, .suppressed:
            return .none
        }
    }

    /// 外部窗口定位成功并确认可写后调用，正式进入 active 状态。
    public mutating func confirmActivation(mode: DragMode, initialFrame: CGRect, anchorPoint: CGPoint) {
        guard case .armed(let armedMode, _) = phase, armedMode == mode else {
            return
        }
        phase = .active(mode: mode, initialFrame: initialFrame, anchorPoint: anchorPoint)
    }

    /// 外部未能找到可操作窗口（例如鼠标在桌面/全屏窗口上），抑制本次操作直到松开修饰键。
    public mutating func failActivation() {
        if case .armed = phase {
            phase = .suppressed
        }
    }

    /// 鼠标移动时调用（传入 CoreGraphics 全局坐标）。
    @discardableResult
    public mutating func handleMouseMove(to point: CGPoint) -> Action {
        switch phase {
        case .idle, .suppressed:
            return .none

        case .armed(let mode, let armPoint):
            let dx = point.x - armPoint.x
            let dy = point.y - armPoint.y
            let distanceSquared = dx * dx + dy * dy
            let thresholdSquared = activationThreshold * activationThreshold
            if distanceSquared >= thresholdSquared {
                return .requestActivation(mode: mode, at: point)
            }
            return .none

        case .active(let mode, let initialFrame, let anchorPoint):
            let dx = point.x - anchorPoint.x
            let dy = point.y - anchorPoint.y

            switch mode {
            case .move:
                let newOrigin = CGPoint(
                    x: (initialFrame.origin.x + dx).rounded(),
                    y: (initialFrame.origin.y + dy).rounded()
                )
                return .moveWindow(to: newOrigin)

            case .resize:
                // 右下角模式：保持左上角 origin 不变，基于初始尺寸 + 总位移计算目标宽高
                let targetWidth = max(minimumWindowSize.width, (initialFrame.size.width + dx).rounded())
                let targetHeight = max(minimumWindowSize.height, (initialFrame.size.height + dy).rounded())
                return .resizeWindow(to: CGSize(width: targetWidth, height: targetHeight))

            case .idle:
                return .none
            }
        }
    }

    /// 强制重置（例如用户暂停工具、权限被撤销或系统休眠）。
    @discardableResult
    public mutating func reset() -> Action {
        let wasBusy = (phase != .idle)
        phase = .idle
        return wasBusy ? .endSession : .none
    }
}
