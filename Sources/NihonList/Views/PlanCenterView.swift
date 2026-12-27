import SwiftUI

/// 主界面「学习计划」弹层：当前计划 + 全部计划（跨标准 / 扩展库）+ 新建计划。
/// 单词设置 / 语法设置只保留显示与点击偏好，计划管理统一收在这里。
struct PlanCenterView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let subject: PlanSubject

    @State private var showNewPlan = false
    @State private var pendingDeleteKey: String?

    var body: some View {
        NavigationStack {
            Form {
                currentSection
                plansSection
            }
            .readableFormWidth()
            .navigationTitle("学习计划")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .adaptiveFullScreen(isPresented: $showNewPlan) {
                NewPlanFlowView(subject: subject, showsCancel: true) {
                    showNewPlan = false
                    dismiss()
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var currentSection: some View {
        Section {
            if currentPlan != nil {
                SettingsInfoRow(title: "当前计划", value: currentTitle)
                SettingsInfoRow(title: "内容来源", value: currentSourceNote)
                if let p = rawCurrentPlan, store.isPlanDeferred(startDate: p.startDate) {
                    SettingsInfoRow(title: "学习进度", value: "明天开始 · 共 \(p.maxDay) 天")
                } else if let plan = currentPlan {
                    SettingsInfoRow(title: "学习进度", value: "第 \(plan.currentDay) / \(plan.maxDay) 天")
                }
                if let plan = currentPlan {
                    ProgressView(
                        value: Double(min(plan.currentDay, plan.maxDay)),
                        total: Double(max(1, plan.maxDay))
                    )
                    .tint(.brandAccent)
                }
                if let p = rawCurrentPlan, store.isPlanDeferred(startDate: p.startDate), let key = activeKey {
                    Button("今天立即开始") {
                        switchTo(key, deferToTomorrow: false)
                    }
                }
                SettingsConfirmButton(action: .restart, role: .destructive, perform: handleConfirm) {
                    Text("重新开始当前计划")
                }
                SettingsConfirmButton(action: .clear, role: .destructive, perform: handleConfirm) {
                    Text("清除当前计划")
                }
            } else {
                Text("暂无进行中的\(subject.title)计划")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }
        } header: {
            Text("当前计划")
        }
    }

    @ViewBuilder
    private var plansSection: some View {
        Section {
            ForEach(entries) { entry in
                PlanSwitchButton(
                    title: entry.title,
                    requiresConfirmation: needsSwitchConfirmation(entry),
                    onTap: { requestSwitch(entry) },
                    onStartToday: { switchTo(entry.key, deferToTomorrow: false) },
                    onStartTomorrow: { switchTo(entry.key, deferToTomorrow: true) }
                ) {
                    PlanLibraryRow(
                        title: entry.title,
                        detail: entry.deferred
                            ? "\(entry.subtitle) · 明天开始 · \(entry.count) \(subject.unit)"
                            : "\(entry.subtitle) · 第 \(entry.day)/\(entry.maxDay) 天 · \(entry.count) \(subject.unit)",
                        active: entry.key == activeKey
                    )
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        pendingDeleteKey = entry.key
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                }
                .confirmationDialog(
                    PlanCenterAction.delete(key: entry.key, title: entry.title).title,
                    isPresented: Binding(
                        get: { pendingDeleteKey == entry.key },
                        set: { isPresented in
                            if !isPresented, pendingDeleteKey == entry.key {
                                pendingDeleteKey = nil
                            }
                        }
                    ),
                    titleVisibility: .visible,
                    presenting: entry
                ) { target in
                    let action = PlanCenterAction.delete(key: target.key, title: target.title)
                    Button(action.confirmLabel, role: action.confirmRole) {
                        handleConfirm(action)
                    }
                    Button("取消", role: .cancel) {}
                } message: { target in
                    Text(PlanCenterAction.delete(key: target.key, title: target.title).message)
                }
            }
            Button {
                showNewPlan = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 19))
                        .foregroundColor(.brandAccent)
                    Text("新建计划")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.brandAccent)
                    Spacer(minLength: 6)
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } header: {
            Text("全部计划")
        } footer: {
            Text("切换计划不会丢失进度；当天已打卡时，可自行选择今天或明天开始新计划。")
        }
    }

    // MARK: - Subject dispatch

    private struct Entry: Identifiable {
        let key: String
        let title: String
        let subtitle: String
        let day: Int
        let maxDay: Int
        let count: Int
        let deferred: Bool
        var id: String { key }
    }

    private var rawCurrentPlan: (startDate: String?, maxDay: Int)? {
        switch subject {
        case .words:
            guard let p = store.plan else { return nil }
            return (p.startDate, store.maxDay(p))
        case .grammar:
            guard let p = store.grammarPlan else { return nil }
            return (p.startDate, store.grammarMaxDay(p))
        }
    }

    private var currentPlan: (currentDay: Int, maxDay: Int)? {
        switch subject {
        case .words:
            guard let p = store.plan else { return nil }
            return (p.currentDay, store.maxDay(p))
        case .grammar:
            guard let p = store.grammarPlan else { return nil }
            return (p.currentDay, store.grammarMaxDay(p))
        }
    }

    private var currentTitle: String {
        switch subject {
        case .words:
            return store.activeTitle
        case .grammar:
            return store.grammarPlan.map { store.grammarPlanTitle(for: $0.config) } ?? "—"
        }
    }

    private var currentSourceNote: String {
        switch subject {
        case .words: return store.activeSourceNote
        case .grammar: return store.grammarActiveSourceNote
        }
    }

    private var activeKey: String? {
        switch subject {
        case .words: return store.activePlanKey
        case .grammar: return store.grammarActiveKey
        }
    }

    private var entries: [Entry] {
        switch subject {
        case .words:
            return store.wordPlanEntries().map {
                Entry(
                    key: $0.key,
                    title: $0.title,
                    subtitle: $0.subtitle,
                    day: $0.plan.currentDay,
                    maxDay: store.maxDay($0.plan),
                    count: $0.wordCount,
                    deferred: store.isPlanDeferred(startDate: $0.plan.startDate)
                )
            }
        case .grammar:
            return store.grammarPlanEntries().map {
                Entry(
                    key: $0.key,
                    title: $0.title,
                    subtitle: $0.subtitle,
                    day: $0.plan.currentDay,
                    maxDay: store.grammarMaxDay($0.plan),
                    count: $0.pointCount,
                    deferred: store.isPlanDeferred(startDate: $0.plan.startDate)
                )
            }
        }
    }

    private func needsSwitchConfirmation(_ entry: Entry) -> Bool {
        guard entry.key != activeKey else { return false }
        return store.hasCheckedInToday(for: subject)
            && !entry.deferred
            && !store.isPlanCompletedToday(subject: subject, key: entry.key)
    }

    private func requestSwitch(_ entry: Entry) {
        if entry.key == activeKey {
            dismiss()
        } else {
            switchTo(entry.key, deferToTomorrow: entry.deferred)
        }
    }

    private func switchTo(_ key: String, deferToTomorrow: Bool = false) {
        switch subject {
        case .words:
            store.updateSettings { $0.studyModeRaw = StudyMode.words.rawValue }
            guard store.switchWordPlan(key: key, deferToTomorrow: deferToTomorrow) else { return }
        case .grammar:
            store.updateSettings { $0.studyModeRaw = StudyMode.grammar.rawValue }
            store.switchGrammarPlan(key: key, deferToTomorrow: deferToTomorrow)
        }
        dismiss()
    }

    private func handleConfirm(_ action: PlanCenterAction) {
        perform(action)
        ToolHaptic.success()
    }

    private func perform(_ action: PlanCenterAction) {
        switch subject {
        case .words:
            switch action {
            case .restart: store.restartCurrentPlan()
            case .clear: store.clearCurrentPlan()
            case .delete(let key, _): store.deleteWordPlan(key: key)
            }
        case .grammar:
            switch action {
            case .restart: store.restartGrammarPlan()
            case .clear: store.clearGrammarPlan()
            case .delete(let key, _): store.deleteGrammarPlan(key: key)
            }
        }
    }
}

enum PlanCenterAction: SettingsConfirmAction {
    case restart
    case clear
    case delete(key: String, title: String)

    var title: String {
        switch self {
        case .restart: return "重新开始当前计划？"
        case .clear: return "清除当前计划？"
        case .delete(_, let title): return "删除「\(title)」计划？"
        }
    }

    var message: String {
        switch self {
        case .restart:
            return "当前计划的打卡记录与已掌握列表会被清空，不会影响其他计划（生词本等记录保留）。"
        case .clear:
            return "当前计划会被移除，其他计划与学习记录保留；若没有其他计划，对应模式会重新选择学习内容。"
        case .delete:
            return "该计划的打卡与已掌握列表会被删除，其他计划不受影响。"
        }
    }

    var confirmLabel: String {
        switch self {
        case .restart: return "重新开始"
        case .clear: return "清除计划"
        case .delete: return "删除"
        }
    }

    var confirmRole: ButtonRole? { .destructive }
}

/// 计划行按钮：当天已打卡时把切换确认直接挂在来源按钮上。
private struct PlanSwitchButton<Label: View>: View {
    let title: String
    let requiresConfirmation: Bool
    let onTap: () -> Void
    let onStartToday: () -> Void
    let onStartTomorrow: () -> Void
    let label: () -> Label

    @State private var showConfirmation = false

    init(
        title: String,
        requiresConfirmation: Bool,
        onTap: @escaping () -> Void,
        onStartToday: @escaping () -> Void,
        onStartTomorrow: @escaping () -> Void,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.title = title
        self.requiresConfirmation = requiresConfirmation
        self.onTap = onTap
        self.onStartToday = onStartToday
        self.onStartTomorrow = onStartTomorrow
        self.label = label
    }

    var body: some View {
        Button {
            if requiresConfirmation {
                showConfirmation = true
            } else {
                onTap()
            }
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .confirmationDialog(
            "今天已完成打卡",
            isPresented: $showConfirmation,
            titleVisibility: .visible
        ) {
            Button("明天开始（推荐）") { onStartTomorrow() }
            Button("今天先学新计划") { onStartToday() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("今天的打卡记录会保留。「\(title)」要从明天开始，还是今天就开始学？")
        }
    }
}
