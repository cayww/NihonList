import SwiftUI

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var store = AppStore()
    @StateObject private var examPresenter = ExamDetailPresenter()
    /// 首次引导点了「跳过」后不再强制回到引导页（仍可在主界面里创建计划）。
    @AppStorage(SetupView.skippedKey) private var setupSkipped = false
    /// 设置里的「界面动画」开关；默认开启，关闭后所有界面动效直接完成。
    @AppStorage(MotionDefaults.animationsEnabledKey) private var animationsEnabled = true

    var body: some View {
        ZStack {
            Group {
                if !store.isReady {
                    LaunchPlaceholderView()
                        .transition(animationsEnabled ? .opacity : .identity)
                } else if store.plan == nil && store.grammarPlan == nil && !setupSkipped {
                    SetupView()
                        .transition(animationsEnabled ? .opacity : .identity)
                } else {
                    MainStudyView()
                        .transition(animationsEnabled ? .opacity : .identity)
                }
            }
            // 试卷信息页 / 做题页常驻层：iPhone 全屏覆盖；iPad 由真题页右侧分栏承载。
            if horizontalSizeClass != .regular {
                ExamOverlayHost()
            }
        }
        .tint(.brandBlue)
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
        .appAnimationsEnabled(animationsEnabled)
    }

    /// 启动加载完成后再触发提醒 / 同步 / 打卡，避免用空的初始状态执行副作用。
    private func bootstrapIfReady() {
        guard store.isReady else { return }
        let s = store.settings
        if s.reminderEnabled {
            NotificationService.shared.sync(
                enabled: true,
                hour: s.reminderHour,
                minute: s.reminderMinute
            )
        }
        SyncService.shared.handleForeground()
        store.syncAppBadge()
        store.beginStudySession()
    }
}

/// 后台加载 SQLite / 内置词库期间显示与启动页一致的静态背景，避免闪现空数据的设置页。
private struct LaunchPlaceholderView: View {
    var body: some View {
        ZStack {
            Color(red: 0.9608, green: 0.9608, blue: 0.9490)
                .ignoresSafeArea()
            ZStack {
                LaunchLogoFallback()
                Image("LaunchIcon", bundle: .module)
                    .resizable()
                    .scaledToFit()
            }
            .frame(width: 220, height: 220)
        }
    }
}

/// SwiftPM 资源异常时的绘制兜底，保证启动占位不会退化成整屏空白。
private struct LaunchLogoFallback: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Color(white: 0.99))
            Text("日")
                .font(.system(size: 132, weight: .black))
                .foregroundStyle(Color(red: 0.12, green: 0.12, blue: 0.12))
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(red: 0.73, green: 0.22, blue: 0.14))
                .frame(width: 58, height: 58)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(.white.opacity(0.85), lineWidth: 2)
                        .padding(5)
                )
                .overlay(
                    Text("語")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                )
                .offset(x: 68, y: 66)
        }
        .frame(width: 220, height: 220)
    }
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
                .task(id: toast) {
                    let shown = toast
                    try? await Task.sleep(nanoseconds: 2_400_000_000)
                    guard !Task.isCancelled else { return }
                    if store.toast == shown { store.toast = nil }
                }
        }
    }
}
