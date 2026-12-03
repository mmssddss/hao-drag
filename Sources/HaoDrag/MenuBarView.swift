import HaoDragCore
import SwiftUI

struct MenuBarView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection

            if !model.isAccessibilityTrusted {
                permissionBanner
            }

            Divider()

            hotkeySection

            Divider()

            behaviorSection

            Divider()

            footerSection
        }
        .padding(14)
        .frame(width: 292)
    }

    // MARK: - 顶部标题与总开关

    private var headerSection: some View {
        HStack(spacing: 10) {
            Image(systemName: model.menuBarSymbolName)
                .font(.title3)
                .foregroundStyle(statusTint)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text("HaoDrag")
                    .font(.headline)
                Text(statusSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Toggle("", isOn: $model.isEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }

    private var statusTint: Color {
        if !model.isAccessibilityTrusted { return .orange }
        if !model.isEnabled { return .secondary }
        return .accentColor
    }

    private var statusSubtitle: String {
        if !model.isAccessibilityTrusted { return "等待辅助功能权限" }
        if !model.isEnabled { return "已暂停" }
        switch model.activeMode {
        case .idle: return "运行中 · 无需按左键"
        case .move: return "正在移动窗口"
        case .resize: return "正在右下角缩放"
        }
    }

    // MARK: - 权限提示条

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("需要开启「辅助功能」权限", systemImage: "lock.shield")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.orange)

            Text("授权后会自动生效，无需重启 HaoDrag。")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button("前往系统设置") {
                    model.openAccessibilitySettings()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("弹出授权提示") {
                    model.requestAccessibilityPermission()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - 快捷键设置

    private var hotkeySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("快捷键（按住并移动鼠标）")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack {
                Label("移动窗口", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                    .font(.subheadline)
                Spacer()
                comboPicker(
                    selection: $model.moveCombo,
                    forbidden: model.resizeCombo
                )
            }

            HStack {
                Label("右下角缩放", systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.subheadline)
                Spacer()
                comboPicker(
                    selection: $model.resizeCombo,
                    forbidden: model.moveCombo
                )
            }
        }
    }

    private func comboPicker(
        selection: Binding<ModifierCombo>,
        forbidden: ModifierCombo
    ) -> some View {
        Picker("", selection: selection) {
            ForEach(ModifierCombo.presets, id: \.self) { combo in
                Text("\(combo.symbols)  \(combo.displayName)")
                    .tag(combo)
                    .disabled(combo == forbidden)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .frame(width: 152)
        .controlSize(.small)
    }

    // MARK: - 行为与防误触选项

    private var behaviorSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("行为选项")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Toggle("拖动时将窗口置前", isOn: $model.bringWindowToFront)
                .font(.subheadline)
                .toggleStyle(.checkbox)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("防误触死区")
                        .font(.subheadline)
                    Spacer()
                    Text("\(Int(model.deadZonePoints)) pt")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $model.deadZonePoints, in: 0...16, step: 2)
                    .controlSize(.small)
                Text("按下普通键或鼠标点击时也会自动取消本次触发")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Toggle(
                "开机自动启动",
                isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                )
            )
            .font(.subheadline)
            .toggleStyle(.checkbox)

            if let note = model.loginItemNote {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
    }

    // MARK: - 底部操作

    private var footerSection: some View {
        HStack {
            Button("恢复默认") {
                model.resetDefaults()
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)

            Spacer()

            Button("退出 HaoDrag") {
                model.quit()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .keyboardShortcut("q", modifiers: .command)
        }
    }
}
