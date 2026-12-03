import AppKit
import HaoDragCore

/// 全局事件监听控制器：常驻仅监听 flagsChanged，进入拖拽/缩放预备态后按需挂载鼠标与防误触监听。
@MainActor
final class DragController {
    var hotkeyConfig: HotkeyConfig = .default {
        didSet {
            if hotkeyConfig != oldValue {
                resetSession()
            }
        }
    }

    var bringWindowToFront: Bool = false
    var deadZonePoints: CGFloat = 4.0 {
        didSet {
            engine.activationThreshold = deadZonePoints
        }
    }

    var isEnabled: Bool = true {
        didSet {
            if !isEnabled {
                resetSession()
            }
        }
    }

    var onActiveModeChange: ((DragMode) -> Void)?

    private var engine = DragSessionEngine(activationThreshold: 4.0)
    private let manipulator = WindowManipulator()
    private var currentTarget: TargetWindow?
    private var reportedMode: DragMode = .idle

    // 常驻修饰键监听
    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?

    // 按需挂载的活动期监听（空闲时彻底卸载，零待机开销）
    private var globalActiveMonitor: Any?
    private var localActiveMonitor: Any?

    private var sleepObserver: NSObjectProtocol?

    func start() {
        guard globalFlagsMonitor == nil else { return }

        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleFlagsChanged(event.modifierFlags)
            }
        }

        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlagsChanged(event.modifierFlags)
            return event
        }

        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.resetSession()
            }
        }

        Log.drag.info("DragController started")
    }

    func stop() {
        resetSession()

        if let monitor = globalFlagsMonitor {
            NSEvent.removeMonitor(monitor)
            globalFlagsMonitor = nil
        }
        if let monitor = localFlagsMonitor {
            NSEvent.removeMonitor(monitor)
            localFlagsMonitor = nil
        }
        if let observer = sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            sleepObserver = nil
        }

        Log.drag.info("DragController stopped")
    }

    func resetSession() {
        _ = engine.reset()
        endCurrentSession()
        syncActiveMonitors()
    }

    // MARK: - 事件处理

    private func handleFlagsChanged(_ flags: NSEvent.ModifierFlags) {
        guard isEnabled, AXIsProcessTrusted() else {
            resetSession()
            return
        }

        let combo = Self.modifierCombo(from: flags)
        let newMode = hotkeyConfig.mode(for: combo)
        let mousePoint = WindowLocator.currentMouseScreenPoint()

        let action = engine.handleModeChange(newMode, mousePoint: mousePoint)
        execute(action)
        syncActiveMonitors()
    }

    private func handleActiveEvent(_ event: NSEvent) {
        guard isEnabled else {
            resetSession()
            return
        }

        switch event.type {
        case .mouseMoved:
            let point = WindowLocator.currentMouseScreenPoint()
            let action = engine.handleMouseMove(to: point)
            execute(action)
            syncActiveMonitors()

        case .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown:
            // 按下任意普通键（如 ⌘⇧P、⌘⇧4）或鼠标点击（如 ⌘⇧Click），立即抑制本次拖拽
            let action = engine.handleRegularKeyDown()
            execute(action)
            syncActiveMonitors()

        default:
            break
        }
    }

    private func execute(_ action: DragSessionEngine.Action) {
        switch action {
        case .none:
            break

        case .requestActivation(let mode, let point):
            guard let target = WindowLocator.locateWindow(at: point, for: mode) else {
                engine.failActivation()
                endCurrentSession()
                return
            }

            currentTarget = target
            engine.confirmActivation(mode: mode, initialFrame: target.initialFrame, anchorPoint: point)
            reportMode(mode)

            if bringWindowToFront {
                manipulator.raiseWindow(target)
            }

            Log.drag.debug("Activated \(mode.rawValue, privacy: .public) on pid=\(target.pid) title=\(target.title ?? "<untitled>", privacy: .public)")

        case .moveWindow(let origin):
            guard let target = currentTarget else { return }
            manipulator.scheduleMove(target.element, to: origin)

        case .resizeWindow(let size):
            guard let target = currentTarget else { return }
            manipulator.scheduleResize(target.element, to: size)

        case .endSession:
            endCurrentSession()
        }
    }

    private func endCurrentSession() {
        manipulator.cancelPending()
        currentTarget = nil
        reportMode(.idle)
    }

    private func reportMode(_ mode: DragMode) {
        guard reportedMode != mode else { return }
        reportedMode = mode
        onActiveModeChange?(mode)
    }

    // MARK: - 按需挂卸活动期监听器

    private func syncActiveMonitors() {
        if engine.needsActiveMonitors {
            installActiveMonitorsIfNeeded()
        } else {
            removeActiveMonitors()
        }
    }

    private func installActiveMonitorsIfNeeded() {
        guard globalActiveMonitor == nil else { return }

        let activeMask: NSEvent.EventTypeMask = [
            .mouseMoved,
            .keyDown,
            .leftMouseDown,
            .rightMouseDown,
            .otherMouseDown
        ]

        globalActiveMonitor = NSEvent.addGlobalMonitorForEvents(matching: activeMask) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleActiveEvent(event)
            }
        }

        localActiveMonitor = NSEvent.addLocalMonitorForEvents(matching: activeMask) { [weak self] event in
            self?.handleActiveEvent(event)
            return event
        }
    }

    private func removeActiveMonitors() {
        if let monitor = globalActiveMonitor {
            NSEvent.removeMonitor(monitor)
            globalActiveMonitor = nil
        }
        if let monitor = localActiveMonitor {
            NSEvent.removeMonitor(monitor)
            localActiveMonitor = nil
        }
    }

    private static func modifierCombo(from flags: NSEvent.ModifierFlags) -> ModifierCombo {
        var combo: ModifierCombo = []
        if flags.contains(.control) { combo.insert(.control) }
        if flags.contains(.option)  { combo.insert(.option) }
        if flags.contains(.shift)   { combo.insert(.shift) }
        if flags.contains(.command) { combo.insert(.command) }
        return combo
    }
}
