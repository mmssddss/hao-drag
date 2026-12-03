import Foundation

/// 参与触发窗口拖拽/缩放的核心修饰键集合（屏蔽 CapsLock、Fn 等干扰位）。
public struct ModifierCombo: OptionSet, Hashable, Codable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue & 0b1111
    }

    public static let control = ModifierCombo(rawValue: 1 << 0)
    public static let option  = ModifierCombo(rawValue: 1 << 1)
    public static let shift   = ModifierCombo(rawValue: 1 << 2)
    public static let command = ModifierCombo(rawValue: 1 << 3)

    public static let commandShift: ModifierCombo = [.command, .shift]
    public static let optionShift: ModifierCombo  = [.option, .shift]
    public static let controlCommand: ModifierCombo = [.control, .command]
    public static let controlOption: ModifierCombo  = [.control, .option]
    public static let controlShift: ModifierCombo   = [.control, .shift]
    public static let commandOption: ModifierCombo  = [.command, .option]

    /// 菜单中供快速选择的常见双键组合。
    public static let presets: [ModifierCombo] = [
        .commandShift,
        .optionShift,
        .controlCommand,
        .controlOption,
        .controlShift,
        .commandOption
    ]

    /// 包含的修饰键数量。
    public var keyCount: Int {
        rawValue.nonzeroBitCount
    }

    /// 至少 2 个修饰键，避免日常打字或单击触发误操作。
    public var isValid: Bool {
        keyCount >= 2
    }

    /// macOS 标准符号顺序：⌃ ⌥ ⇧ ⌘
    public var symbols: String {
        var result = ""
        if contains(.control) { result += "⌃" }
        if contains(.option)  { result += "⌥" }
        if contains(.shift)   { result += "⇧" }
        if contains(.command) { result += "⌘" }
        return result.isEmpty ? "无" : result
    }

    /// 易读按键名，如 "Shift + Cmd"
    public var displayName: String {
        var parts: [String] = []
        if contains(.control) { parts.append("Control") }
        if contains(.option)  { parts.append("Option") }
        if contains(.shift)   { parts.append("Shift") }
        if contains(.command) { parts.append("Cmd") }
        return parts.isEmpty ? "无" : parts.joined(separator: " + ")
    }
}
