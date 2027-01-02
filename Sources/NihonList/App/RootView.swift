import SwiftUI
import UIKit

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var store = AppStore()
    @StateObject private var examPresenter = ExamDetailPresenter()
    @StateObject private var exercisePresenter = ExercisePresenter()
    /// 首次引导完成后不再强制回到引导页；之后即使删光全部计划也留在主界面。
    @AppStorage(SetupView.skippedKey) private var setupSkipped = false
    /// 设置里的「界面动画」开关；默认开启，关闭后所有界面动效直接完成。
    @AppStorage(MotionDefaults.animationsEnabledKey) private var animationsEnabled = true

    enum RootPhase: Equatable {
        case launching
        case setup
        case main
    }

    static func shouldMarkSetupCompleted(hasWordPlan: Bool, hasGrammarPlan: Bool) -> Bool {
        hasWordPlan || hasGrammarPlan
    }

    static func phase(isReady: Bool, hasAnyPlan: Bool, setupSkipped: Bool) -> RootPhase {
        guard isReady else { return .launching }
        if !hasAnyPlan && !setupSkipped { return .setup }
        return .main
    }

    var body: some View {
        ZStack {
            Group {
                switch Self.phase(
                    isReady: store.isReady,
                    hasAnyPlan: store.plan != nil || store.grammarPlan != nil,
                    setupSkipped: setupSkipped
                ) {
                case .launching:
                    LaunchPlaceholderView()
                        .transition(animationsEnabled ? .opacity : .identity)
                case .setup:
                    SetupView()
                        .transition(animationsEnabled ? .opacity : .identity)
                case .main:
                    MainStudyView()
                        .transition(animationsEnabled ? .opacity : .identity)
                }
            }
            // 试卷信息页 / 做题页常驻层：iPhone 全屏覆盖；iPad 由真题页右侧分栏承载。
            if horizontalSizeClass != .regular {
                ExamOverlayHost()
                ExerciseOverlayHost()
            }
        }
        .tint(.brandAccent)
        .task { store.startInitialLoadIfNeeded() }
        .onAppear { bootstrapIfReady() }
        .onChange(of: store.isReady) { _, ready in
            if ready { bootstrapIfReady() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard store.isReady else { return }
            switch phase {
            case .active:
                SyncService.shared.handleForeground()
                store.syncAppBadge()
                store.beginStudySession()
                HandwritingOCRService.shared.scheduleAllPending(store: store)
            case .background, .inactive:
                store.endStudySession()
                SyncService.shared.handleBackground()
            @unknown default:
                break
            }
        }
        .overlay(alignment: .bottom) { ToastOverlay() }
        .animation(animationsEnabled && !reduceMotion ? MotionSpec.state : nil, value: store.toast)
        .animation(animationsEnabled ? .easeInOut(duration: 0.2) : nil, value: store.isReady)
        .environmentObject(store)
        .environmentObject(examPresenter)
        .environmentObject(exercisePresenter)
        .appAnimationsEnabled(animationsEnabled)
    }

    /// 启动加载完成后再触发提醒 / 同步 / 打卡，避免用空的初始状态执行副作用。
    private func bootstrapIfReady() {
        guard store.isReady else { return }
        // 已有计划时标记引导已结束，避免后续删除全部计划时被送回首次引导。
        if Self.shouldMarkSetupCompleted(hasWordPlan: store.plan != nil, hasGrammarPlan: store.grammarPlan != nil) {
            setupSkipped = true
        }
        let s = store.settings
        // 即使提醒已关闭也调用一次，确保关闭/重置后能清掉系统中遗留的待触发通知。
        NotificationService.shared.sync(
            enabled: s.reminderEnabled,
            hour: s.reminderHour,
            minute: s.reminderMinute
        )
        SyncService.shared.handleForeground()
        store.syncAppBadge()
        store.beginStudySession()
        HandwritingOCRService.shared.scheduleAllPending(store: store)
    }
}

/// 后台加载 SQLite / 内置词库期间显示与启动页一致的静态背景，避免闪现空数据的设置页。
private struct LaunchPlaceholderView: View {
    /// 与 LaunchScreen.storyboard 相同，直接读取 App 根目录的 AppIcon.png，保证位置与渲染完全一致。
    private static let appIcon: UIImage? = {
        guard let url = Bundle.main.url(forResource: "AppIcon", withExtension: "png") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }()

    var body: some View {
        Color(red: 0.9608, green: 0.9608, blue: 0.9490)
            .ignoresSafeArea()
            .overlay {
                if let icon = Self.appIcon {
                    Image(uiImage: icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 220, height: 220)
                }
            }
    }
}

private struct ToastTaskID: Hashable {
    let message: String
    let revision: UInt64
}

struct ToastOverlay: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        if let toast = store.toast {
            Text(toast)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule(style: .continuous).fill(Color.black.opacity(0.82)))
                .padding(.horizontal, 24)
                .padding(.bottom, 64)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .task(id: ToastTaskID(message: toast, revision: store.toastRevision)) {
                    let shown = toast
                    let revision = store.toastRevision
                    try? await Task.sleep(nanoseconds: 2_400_000_000)
                    guard !Task.isCancelled else { return }
                    if store.toast == shown, store.toastRevision == revision {
                        store.toast = nil
                    }
                }
        }
    }
}
