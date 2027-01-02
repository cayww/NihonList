import SwiftUI

/// 习题答题页承载层：iPhone 在根视图全屏覆盖，iPad 放入题库页右侧分栏；
/// 不使用 sheet，进入后由同一个 ClozeQuizView 切换题目数据。
struct ExerciseOverlayHost: View {
    @EnvironmentObject private var presenter: ExercisePresenter
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// iPad 右侧分栏传 false；默认 true 供 iPhone 全屏覆盖使用。
    var usesNavigationChrome: Bool = true

    private var canSlide: Bool { appAnimationsEnabled && !reduceMotion }
    private var transitionAnimation: Animation? {
        appAnimationsEnabled ? (reduceMotion ? MotionSpec.quick : MotionSpec.screen) : nil
    }

    var body: some View {
        // 使用常驻 ZStack 承载转场，确保插入动画由稳定容器驱动，与真题信息页转场保持一致；
        // Group 会被透明展开，动画修饰器随新插入的子视图一起创建，转场容易不按预期播放。
        ZStack {
            if let launch = presenter.active {
                host(for: launch)
                    .transition(
                        .appMotionSlide(
                            edge: .trailing,
                            distance: 14,
                            reduceMotion: reduceMotion,
                            enabled: appAnimationsEnabled
                        )
                    )
            } else if let subjectLaunch = presenter.activeSubject {
                subjectHost(for: subjectLaunch)
                    .transition(
                        .appMotionSlide(
                            edge: .trailing,
                            distance: 14,
                            reduceMotion: reduceMotion,
                            enabled: appAnimationsEnabled
                        )
                    )
            }
        }
        .animation(transitionAnimation, value: presenter.active?.id)
        .animation(transitionAnimation, value: presenter.activeSubject?.id)
        .animation(transitionAnimation, value: presenter.isQuizStarted)
    }

    @ViewBuilder
    private func host(for launch: ExerciseLaunch) -> some View {
        chrome(title: presenter.isQuizStarted ? launch.type.title : "准备练习") {
            overlayContent(for: launch)
        }
    }

    @ViewBuilder
    private func subjectHost(for launch: ExerciseSubjectLaunch) -> some View {
        chrome(title: launch.subject.title) {
            ExerciseTypePickerView(launch: launch)
                .edgeSwipeBack { presenter.close() }
        }
    }

    private func chrome<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Group {
            if usesNavigationChrome {
                NavigationStack {
                    content()
                        .navigationTitle(title)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                // 保持原生 toolbar Button，不附加自定义 ButtonStyle 或固定 frame；
                                // 否则 iOS 26 会按自定义栏内容绘制成扁椭圆并缩小点击区域。
                                Button {
                                    presenter.close()
                                } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 16, weight: .semibold))
                                }
                                .accessibilityLabel("返回题库")
                            }
                        }
                }
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Button {
                            presenter.close()
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("返回题库")
                        Spacer(minLength: 0)
                    }
                    .frame(height: 52)
                    .padding(.horizontal, 8)
                    .background(.bar)

                    content()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    @ViewBuilder
    private func overlayContent(for launch: ExerciseLaunch) -> some View {
        if presenter.isQuizStarted {
            quizView(for: launch)
        } else {
            ExerciseSetupView(launch: launch)
                .edgeSwipeBack { presenter.close() }
        }
    }

    @ViewBuilder
    private func quizView(for launch: ExerciseLaunch) -> some View {
        ClozeQuizView(
            subject: launch.subject,
            type: launch.type,
            level: launch.level,
            startQuestionID: launch.startQuestionID,
            configuration: presenter.configuration ?? .standard
        ) {
            presenter.close()
        }
    }
}
