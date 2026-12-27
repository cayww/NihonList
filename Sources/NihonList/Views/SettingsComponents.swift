import SwiftUI
import UIKit

/// 图标列表行：设置页与学习工具页共用（彩色图标 + 标题 + 右侧摘要）。
struct IconRow: View {
    let icon: String
    let color: Color
    let title: String
    var detail: String? = nil
    var showsChevron: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color))
            Text(title)
                .font(.system(size: 17))
                .foregroundColor(.primary)
                .layoutPriority(1)
            Spacer(minLength: 8)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color.secondary.opacity(0.5))
            }
        }
    }
}

/// 设置键值行：左标题 + 右等宽数字 / 摘要，供计划进度、学习记录等复用。
struct SettingsInfoRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .font(.system(size: 15))
                .foregroundColor(.secondary)
                .monospacedDigit()
        }
    }
}

/// 可折叠的设置分组标题：标题 + 数量摘要 + 展开 / 收起箭头。
struct SettingsDisclosureHeader: View {
    let title: String
    let summary: String
    @Binding var isExpanded: Bool

    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(appAnimationsEnabled && !reduceMotion ? MotionSpec.quick : nil) {
                isExpanded.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                Spacer(minLength: 8)
                Text(isExpanded ? "收起" : summary)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .textCase(nil)
        .accessibilityLabel(isExpanded ? "收起\(title)" : "展开\(title)")
    }
}

/// 设置页危险操作的统一确认弹窗协议。
protocol SettingsConfirmAction: Identifiable {
    var title: String { get }
    var message: String { get }
    var confirmLabel: String { get }
    var confirmRole: ButtonRole? { get }
}

/// 单条确认操作的通用描述，供只需要一个确认弹窗的页面直接复用。
struct BasicConfirmAction: SettingsConfirmAction {
    let id: String
    let title: String
    let message: String
    let confirmLabel: String
    var confirmRole: ButtonRole? = .destructive
}

extension View {
    func settingsConfirmDialog<A: SettingsConfirmAction>(
        _ action: Binding<A?>,
        onCancel: (() -> Void)? = nil,
        perform: @escaping (A) -> Void
    ) -> some View {
        modifier(SettingsConfirmDialogModifier(action: action, onCancel: onCancel, perform: perform))
    }
}

/// 设置页统一确认弹窗：用自定义遮罩 + 居中卡片替代系统 confirmationDialog，
/// 配合弹簧缩放与淡入淡出，避免危险操作弹窗生硬地直接闪现。
private struct SettingsConfirmDialogModifier<A: SettingsConfirmAction>: ViewModifier {
    @Binding var action: A?
    let onCancel: (() -> Void)?
    let perform: (A) -> Void

    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motion: Animation? {
        guard appAnimationsEnabled else { return nil }
        return reduceMotion ? MotionSpec.quick : MotionSpec.dialog
    }

    private var cardTransition: AnyTransition {
        guard appAnimationsEnabled else { return .identity }
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity
                .combined(with: .scale(scale: 0.92))
                .combined(with: .offset(y: 10)),
            removal: .opacity.combined(with: .scale(scale: 0.97))
        )
    }

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(action != nil)
            .overlay {
                ZStack {
                    if let item = action {
                        Color.black.opacity(0.38)
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture { dismiss() }
                            .transition(.opacity)
                            .accessibilityHidden(true)

                        dialog(item)
                            .padding(.horizontal, 32)
                            .transition(cardTransition)
                            .zIndex(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(motion, value: action?.id)
            }
    }

    private func dialog(_ item: A) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Text(item.title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                Text(item.message)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 18)

            VStack(spacing: 8) {
                Button {
                    confirm(item)
                } label: {
                    Text(item.confirmLabel)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(item.confirmRole == .destructive ? Color.brandAccent : Color.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.08)))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableButtonStyle(pressedScale: 0.985))

                Button {
                    dismiss()
                } label: {
                    Text("取消")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.05)))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableButtonStyle(pressedScale: 0.985))
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .frame(maxWidth: 340)
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.28), radius: 28, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private func confirm(_ item: A) {
        withAnimation(motion) {
            action = nil
        }
        perform(item)
    }

    private func dismiss() {
        withAnimation(motion) {
            action = nil
        }
        onCancel?()
    }
}

/// 每日计划提醒区块：每日定时提醒与桌面剩余任务数角标统一配置。
struct ReminderSettingsSection: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.openURL) private var openURL
    @State private var showDenied = false

    var body: some View {
        Section {
            Toggle("每日提醒", isOn: Binding(
                get: { store.settings.reminderEnabled },
                set: { enabled in
                    store.updateSettings { $0.reminderEnabled = enabled }
                    syncReminder()
                }
            ))
            if store.settings.reminderEnabled {
                DatePicker("提醒时间", selection: Binding(
                    get: { reminderDate },
                    set: { newDate in
                        let comps = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                        store.updateSettings { s in
                            s.reminderHour = comps.hour ?? 20
                            s.reminderMinute = comps.minute ?? 0
                        }
                        syncReminder()
                    }
                ), displayedComponents: .hourAndMinute)
            }
            Toggle("桌面角标", isOn: Binding(
                get: { store.settings.appBadgeEnabledValue },
                set: { newValue in
                    if newValue {
                        store.setAppBadgeEnabled(true) { granted in
                            if !granted {
                                store.setAppBadgeEnabled(false)
                                showDenied = true
                            }
                        }
                    } else {
                        store.setAppBadgeEnabled(false)
                    }
                }
            ))
        } header: {
            Text("每日计划提醒")
        } footer: {
            Text("角标显示今日剩余学习任务组数，完成后自动清零。")
        }
        .alert("无法开启提醒", isPresented: $showDenied) {
            Button("取消", role: .cancel) {}
            Button("前往设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
        } message: {
            Text("请在系统设置中允许 NihonList 发送通知，再开启每日提醒或桌面角标。")
        }
        .onAppear {
            guard store.settings.appBadgeEnabledValue else { return }
            store.syncAppBadge(requestPermission: true) { granted in
                guard !granted else { return }
                store.setAppBadgeEnabled(false)
                showDenied = true
            }
        }
    }

    private var reminderDate: Date {
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = store.settings.reminderHour
        comps.minute = store.settings.reminderMinute
        return Calendar.current.date(from: comps) ?? Date()
    }

    private func syncReminder() {
        let s = store.settings
        NotificationService.shared.sync(enabled: s.reminderEnabled, hour: s.reminderHour, minute: s.reminderMinute) { granted in
            if !granted && s.reminderEnabled {
                store.updateSettings { $0.reminderEnabled = false }
                showDenied = true
            } else if granted && s.reminderEnabled && s.appBadgeEnabledValue {
                // 刚授予通知权限（含 badge），顺手把今日剩余任务角标显示出来。
                store.syncAppBadge(requestPermission: false)
            }
        }
    }
}
