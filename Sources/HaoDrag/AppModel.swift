import AppKit
import HaoDragCore
import Observation

@MainActor
@Observable
final class AppModel {
    private enum DefaultsKey {
        static let isEnabled = "HaoDrag.isEnabled"
        static let moveComboRaw = "HaoDrag.moveComboRaw"
        static let resizeComboRaw = "HaoDrag.resizeComboRaw"
        static let bringWindowToFront = "HaoDrag.bringWindowToFront"
        static let deadZonePoints = "HaoDrag.deadZonePointsV2"
    }

    var isAccessibilityTrusted: Bool
    var activeMode: DragMode = .idle
    var launchAtLogin: Bool
    var loginItemNote: String?

    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: DefaultsKey.isEnabled)
            dragController.isEnabled = isEnabled
        }
    }

    var moveCombo: ModifierCombo {
        didSet {
            guard moveCombo.isValid, moveCombo != resizeCombo else {
                moveCombo = oldValue
                return
            }
            defaults.set(Int(moveCombo.rawValue), forKey: DefaultsKey.moveComboRaw)
            syncHotkeys()
        }
    }

    var resizeCombo: ModifierCombo {
        didSet {
            guard resizeCombo.isValid, resizeCombo != moveCombo else {
                resizeCombo = oldValue
                return
            }
            defaults.set(Int(resizeCombo.rawValue), forKey: DefaultsKey.resizeComboRaw)
            syncHotkeys()
        }
    }

    var bringWindowToFront: Bool {
        didSet {
            defaults.set(bringWindowToFront, forKey: DefaultsKey.bringWindowToFront)
            dragController.bringWindowToFront = bringWindowToFront
        }
    }

    var deadZonePoints: Double {
        didSet {
            defaults.set(deadZonePoints, forKey: DefaultsKey.deadZonePoints)
            dragController.deadZonePoints = CGFloat(deadZonePoints)
        }
    }

    var menuBarSymbolName: String {
        if !isAccessibilityTrusted {
            return "exclamationmark.triangle"
        }
        if !isEnabled {
            return "arrow.up.and.down.and.arrow.left.and.right"
        }
        switch activeMode {
        case .idle:
            return "macwindow.on.rectangle"
        case .move:
            return "arrow.up.and.down.and.arrow.left.and.right"
        case .resize:
            return "arrow.up.left.and.arrow.down.right"
        }
    }

    private let defaults = UserDefaults.standard
    private let accessibilityManager = AccessibilityManager()
    private let dragController = DragController()
    private var started = false

    init() {
        let initialTrusted = accessibilityManager.isTrusted
        self.isAccessibilityTrusted = initialTrusted
        self.launchAtLogin = LoginItemManager.isEnabled
        self.loginItemNote = LoginItemManager.statusDescription

        self.isEnabled = defaults.object(forKey: DefaultsKey.isEnabled) as? Bool ?? true

        let savedMove = defaults.object(forKey: DefaultsKey.moveComboRaw) as? Int
        let parsedMove = savedMove.map { ModifierCombo(rawValue: UInt8(truncatingIfNeeded: $0)) }
        let initialMove = (parsedMove?.isValid == true) ? parsedMove! : .commandShift

        let savedResize = defaults.object(forKey: DefaultsKey.resizeComboRaw) as? Int
        let parsedResize = savedResize.map { ModifierCombo(rawValue: UInt8(truncatingIfNeeded: $0)) }
        let initialResize = (parsedResize?.isValid == true && parsedResize != initialMove)
            ? parsedResize!
            : (initialMove == .optionShift ? .controlOption : .optionShift)

        self.moveCombo = initialMove
        self.resizeCombo = initialResize
        self.bringWindowToFront = defaults.bool(forKey: DefaultsKey.bringWindowToFront)
        self.deadZonePoints = defaults.object(forKey: DefaultsKey.deadZonePoints) as? Double ?? 0.0

        dragController.isEnabled = isEnabled
        dragController.bringWindowToFront = bringWindowToFront
        dragController.deadZonePoints = CGFloat(deadZonePoints)
        dragController.hotkeyConfig = HotkeyConfig(moveCombo: moveCombo, resizeCombo: resizeCombo)
        dragController.onActiveModeChange = { [weak self] mode in
            self?.activeMode = mode
        }
    }

    func start() {
        guard !started else { return }
        started = true

        dragController.start()

        if !isAccessibilityTrusted {
            _ = accessibilityManager.requestPermissionPrompt()
            isAccessibilityTrusted = accessibilityManager.isTrusted
        }

        accessibilityManager.startPolling { [weak self] trusted in
            guard let self else { return }
            self.isAccessibilityTrusted = trusted
            if !trusted {
                self.dragController.resetSession()
            }
        }
    }

    func stop() {
        accessibilityManager.stopPolling()
        dragController.stop()
        started = false
    }

    func requestAccessibilityPermission() {
        let trusted = accessibilityManager.requestPermissionPrompt()
        isAccessibilityTrusted = trusted
        if !trusted {
            accessibilityManager.openSystemSettings()
        }
    }

    func openAccessibilitySettings() {
        accessibilityManager.openSystemSettings()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        _ = LoginItemManager.setEnabled(enabled)
        launchAtLogin = LoginItemManager.isEnabled
        loginItemNote = LoginItemManager.statusDescription
    }

    func resetDefaults() {
        moveCombo = .commandShift
        resizeCombo = .optionShift
        bringWindowToFront = false
        deadZonePoints = 0.0
        isEnabled = true
    }

    func quit() {
        stop()
        NSApplication.shared.terminate(nil)
    }

    private func syncHotkeys() {
        dragController.hotkeyConfig = HotkeyConfig(moveCombo: moveCombo, resizeCombo: resizeCombo)
    }
}
