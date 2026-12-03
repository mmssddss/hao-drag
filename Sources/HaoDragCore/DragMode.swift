import Foundation

/// 当前窗口操作模式。
public enum DragMode: String, Equatable, Sendable {
    case idle
    case move
    case resize
}

/// 移动与缩放快捷键配置。
public struct HotkeyConfig: Equatable, Codable, Sendable {
    public var moveCombo: ModifierCombo
    public var resizeCombo: ModifierCombo

    public static let `default` = HotkeyConfig(
        moveCombo: .commandShift,
        resizeCombo: .optionShift
    )

    public init(moveCombo: ModifierCombo = .commandShift, resizeCombo: ModifierCombo = .optionShift) {
        self.moveCombo = moveCombo
        self.resizeCombo = resizeCombo
    }

    /// 仅当按下的核心修饰键精确等于配置组合时返回对应模式，避免三键快捷键误触。
    public func mode(for activeModifiers: ModifierCombo) -> DragMode {
        if moveCombo.isValid && activeModifiers == moveCombo {
            return .move
        }
        if resizeCombo.isValid && activeModifiers == resizeCombo {
            return .resize
        }
        return .idle
    }
}
