import CoreGraphics
import Testing
@testable import HaoDragCore

@Suite("ModifierCombo & HotkeyConfig")
struct HotkeyConfigTests {
    @Test("符号展示按标准顺序 ⌃⌥⇧⌘ 输出")
    func symbolOrdering() {
        let combo: ModifierCombo = [.command, .control, .shift, .option]
        #expect(combo.symbols == "⌃⌥⇧⌘")
        #expect(ModifierCombo.commandShift.symbols == "⇧⌘")
        #expect(ModifierCombo.optionShift.symbols == "⌥⇧")
    }

    @Test("修饰键精确匹配，多按第三键不误触发")
    func exactModifierMatching() {
        let config = HotkeyConfig.default
        #expect(config.mode(for: [.command, .shift]) == .move)
        #expect(config.mode(for: [.option, .shift]) == .resize)
        // 多按了 Option 时不应误判为 move 或 resize
        #expect(config.mode(for: [.command, .shift, .option]) == .idle)
        #expect(config.mode(for: [.command]) == .idle)
        #expect(config.mode(for: []) == .idle)
    }

    @Test("单个修饰键视为无效组合")
    func singleModifierInvalid() {
        let single: ModifierCombo = [.command]
        #expect(!single.isValid)
        let config = HotkeyConfig(moveCombo: single, resizeCombo: .optionShift)
        #expect(config.mode(for: single) == .idle)
    }
}

@Suite("DragSessionEngine")
struct DragSessionEngineTests {
    @Test("防误触死区：小于阈值不激活，超过阈值请求激活")
    func deadZoneActivation() {
        var engine = DragSessionEngine(activationThreshold: 5.0)
        let start = CGPoint(x: 100, y: 100)

        #expect(engine.handleModeChange(.move, mousePoint: start) == .none)
        #expect(engine.needsActiveMonitors)

        // 移动 3pt，仍在死区内
        #expect(engine.handleMouseMove(to: CGPoint(x: 103, y: 100)) == .none)

        // 移动到距离 5pt，请求激活
        #expect(engine.handleMouseMove(to: CGPoint(x: 105, y: 100)) == .requestActivation(mode: .move, at: CGPoint(x: 105, y: 100)))
    }

    @Test("按下普通键（如 ⌘⇧P）立即抑制本次操作，松开修饰键后恢复")
    func regularKeySuppressesDrag() {
        var engine = DragSessionEngine(activationThreshold: 4.0)
        let start = CGPoint(x: 200, y: 200)

        engine.handleModeChange(.move, mousePoint: start)
        let action = engine.handleRegularKeyDown()
        #expect(action == .endSession)
        #expect(engine.phase == .suppressed)
        #expect(!engine.needsActiveMonitors)

        // 即使之后鼠标大幅移动也不再激活
        #expect(engine.handleMouseMove(to: CGPoint(x: 500, y: 500)) == .none)

        // 松开修饰键回到 idle
        #expect(engine.handleModeChange(.idle, mousePoint: CGPoint(x: 500, y: 500)) == .endSession)
        #expect(engine.phase == .idle)

        // 下一次按下修饰键恢复正常
        engine.handleModeChange(.move, mousePoint: CGPoint(x: 500, y: 500))
        #expect(engine.handleMouseMove(to: CGPoint(x: 510, y: 500)) == .requestActivation(mode: .move, at: CGPoint(x: 510, y: 500)))
    }

    @Test("移动窗口基于初始锚点计算，支持多屏负坐标且无漂移")
    func moveWindowWithNegativeCoordinates() {
        var engine = DragSessionEngine(activationThreshold: 4.0)
        engine.handleModeChange(.move, mousePoint: CGPoint(x: -500, y: -200))

        let activateAt = CGPoint(x: -495, y: -200)
        #expect(engine.handleMouseMove(to: activateAt) == .requestActivation(mode: .move, at: activateAt))

        let initialFrame = CGRect(x: -800, y: -400, width: 600, height: 400)
        engine.confirmActivation(mode: .move, initialFrame: initialFrame, anchorPoint: activateAt)

        // 向右移动 100.4pt，向下移动 50.6pt
        let moveAction = engine.handleMouseMove(to: CGPoint(x: -394.6, y: -149.4))
        #expect(moveAction == .moveWindow(to: CGPoint(x: -700, y: -349)))
    }

    @Test("右下角缩放基于初始尺寸锚点，受最小宽高约束")
    func bottomRightResizeWithClamping() {
        var engine = DragSessionEngine(
            activationThreshold: 0.0,
            minimumWindowSize: CGSize(width: 200, height: 150)
        )
        let start = CGPoint(x: 300, y: 300)
        #expect(engine.handleModeChange(.resize, mousePoint: start) == .requestActivation(mode: .resize, at: start))

        let initialFrame = CGRect(x: 100, y: 100, width: 400, height: 300)
        engine.confirmActivation(mode: .resize, initialFrame: initialFrame, anchorPoint: start)

        // 向右下拖动 (+120, +80) -> (520, 380)
        #expect(engine.handleMouseMove(to: CGPoint(x: 420, y: 380)) == .resizeWindow(to: CGSize(width: 520, height: 380)))

        // 向左上大幅拖动 (-350, -250) -> 钳制到最小尺寸 (200, 150)
        #expect(engine.handleMouseMove(to: CGPoint(x: -50, y: 50)) == .resizeWindow(to: CGSize(width: 200, height: 150)))

        // 拖回原点 -> 精准回到原始尺寸 (400, 300)，无累计误差
        #expect(engine.handleMouseMove(to: start) == .resizeWindow(to: CGSize(width: 400, height: 300)))
    }
}

@Suite("WindowBoundsMatcher")
struct WindowBoundsMatcherTests {
    @Test("容忍小数像素与 -0.0 差异")
    func matchesWithinTolerance() {
        let target = CGRect(x: 0.0, y: 25.0, width: 800.0, height: 600.0)
        let candidates = [
            WindowCandidate(index: 0, frame: CGRect(x: 50, y: 50, width: 800, height: 600), title: "Other"),
            WindowCandidate(index: 1, frame: CGRect(x: -0.0, y: 25.5, width: 800.4, height: 599.6), title: "Main")
        ]
        #expect(WindowBoundsMatcher.bestMatchIndex(targetFrame: target, candidates: candidates) == 1)
    }

    @Test("完全重叠的同尺寸窗口优先按标题匹配")
    func prefersMatchingTitleOnOverlappingWindows() {
        let rect = CGRect(x: 100, y: 100, width: 900, height: 700)
        let candidates = [
            WindowCandidate(index: 0, frame: rect, title: "Window A"),
            WindowCandidate(index: 1, frame: rect, title: "Window B")
        ]
        #expect(WindowBoundsMatcher.bestMatchIndex(targetFrame: rect, targetTitle: "Window B", candidates: candidates) == 1)
    }

    @Test("超出容差范围返回 nil")
    func rejectsOutOfTolerance() {
        let target = CGRect(x: 100, y: 100, width: 500, height: 400)
        let candidates = [
            WindowCandidate(index: 0, frame: CGRect(x: 110, y: 100, width: 500, height: 400))
        ]
        #expect(WindowBoundsMatcher.bestMatchIndex(targetFrame: target, candidates: candidates, tolerance: 4.0) == nil)
    }
}
