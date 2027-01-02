import SwiftUI
import UIKit

/// 全 App 共用的动效时长与曲线：只用于状态变化反馈，避免装饰性常驻动画。
enum MotionSpec {
    static let press = Animation.easeOut(duration: 0.12)
    static let quick = Animation.easeOut(duration: 0.16)
    static let state = Animation.easeOut(duration: 0.22)
    static let selection = Animation.snappy(duration: 0.22)
    static let screen = Animation.easeInOut(duration: 0.22)
    static let progress = Animation.easeOut(duration: 0.32)
    static let finish = Animation.snappy(duration: 0.28)
}

enum MotionDefaults {
    static let animationsEnabledKey = UserSettingsKeys.animationsEnabled
}

private struct AppAnimationsEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var appAnimationsEnabled: Bool {
        get { self[AppAnimationsEnabledKey.self] }
        set { self[AppAnimationsEnabledKey.self] = newValue }
    }
}

extension View {
    /// 由根视图注入设置里的「界面动画」开关；未注入时默认开启。
    func appAnimationsEnabled(_ enabled: Bool) -> some View {
        environment(\.appAnimationsEnabled, enabled)
    }
}

extension AnyTransition {
    /// 页面 / 卡片进入过渡；开启减弱动态效果时只保留淡入，关闭界面动画时直接出现。
    static func appMotionSlide(
        edge: Edge = .trailing,
        distance: CGFloat = 14,
        reduceMotion: Bool,
        enabled: Bool
    ) -> AnyTransition {
        guard enabled else { return .identity }
        if reduceMotion { return .opacity }
        let offset: AnyTransition
        switch edge {
        case .top: offset = .offset(y: -distance)
        case .bottom: offset = .offset(y: distance)
        case .leading: offset = .offset(x: -distance)
        case .trailing: offset = .offset(x: distance)
        }
        return .asymmetric(insertion: offset.combined(with: .opacity), removal: .opacity)
    }
}

/// 卡片、入口与主 CTA 的统一按压反馈：轻微缩放 + 透明度，关闭界面动画或减弱动态效果时只保留即时透明度。
struct PressableButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.98

    func makeBody(configuration: Configuration) -> some View {
        PressableButtonBody(configuration: configuration, pressedScale: pressedScale)
    }

    private struct PressableButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let pressedScale: CGFloat
        @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let canScale = appAnimationsEnabled && !reduceMotion
            configuration.label
                .scaleEffect(canScale && configuration.isPressed ? pressedScale : 1)
                .opacity(configuration.isPressed ? 0.86 : 1)
                .animation(canScale ? MotionSpec.press : nil, value: configuration.isPressed)
        }
    }
}

/// 主操作按钮统一入口：iOS 26+ 使用系统 Liquid Glass prominent，旧系统回退渐变高光胶囊。
struct GlassProminentButton<Label: View>: View {
    var tint: Color = .accentFill
    var minHeight: CGFloat = 50
    var controlSize: ControlSize = .large
    let action: () -> Void
    let label: () -> Label

    init(
        tint: Color = .accentFill,
        minHeight: CGFloat = 50,
        controlSize: ControlSize = .large,
        action: @escaping () -> Void,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.tint = tint
        self.minHeight = minHeight
        self.controlSize = controlSize
        self.action = action
        self.label = label
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(action: action) {
                label()
                    .foregroundStyle(.white)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .tint(tint)
            .controlSize(controlSize)
            .frame(minHeight: minHeight)
        } else {
            Button(action: action) {
                label()
                    .foregroundStyle(.white)
                    .frame(minHeight: minHeight)
                    .padding(.horizontal, 14)
            }
            .buttonStyle(GlossyProminentButtonStyle(tint: tint))
        }
    }
}

/// 纯文字主按钮：占满可用宽度。
struct GlassProminentActionButton: View {
    let title: String
    var tint: Color = .accentFill
    var controlSize: ControlSize = .large
    let action: () -> Void

    var body: some View {
        GlassProminentButton(tint: tint, controlSize: controlSize, action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
    }
}

/// 旧系统回退：主体色 + 顶部高光 + 边缘描边，模拟 iOS 26 Liquid Glass 的胶囊光泽。
struct GlossyProminentButtonStyle: ButtonStyle {
    var tint: Color = .accentFill

    func makeBody(configuration: Configuration) -> some View {
        GlossyProminentButtonBody(configuration: configuration, tint: tint)
    }

    private struct GlossyProminentButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let canScale = isEnabled && appAnimationsEnabled && !reduceMotion
            configuration.label
                .background {
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    tint.opacity(0.92),
                                    tint,
                                    tint.opacity(0.82)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay {
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            .white.opacity(0.50),
                                            .white.opacity(0.08),
                                            .clear
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(height: 24)
                                .blur(radius: 2)
                                .padding(.horizontal, 4)
                                .offset(y: -2)
                                .clipShape(Capsule(style: .continuous))
                        }
                        .overlay {
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            .white.opacity(0.45),
                                            .white.opacity(0.06),
                                            .black.opacity(0.16)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 1
                                )
                        }
                        .shadow(color: .black.opacity(0.20), radius: 8, x: 0, y: 5)
                        .shadow(color: tint.opacity(0.25), radius: 12, x: 0, y: 5)
                }
                .contentShape(Capsule(style: .continuous))
                .saturation(isEnabled ? 1 : 0.25)
                .scaleEffect(canScale && configuration.isPressed ? 0.97 : 1)
                .opacity(isEnabled ? (configuration.isPressed ? 0.9 : 1) : 0.45)
                .animation(canScale ? MotionSpec.press : nil, value: configuration.isPressed)
        }
    }
}

/// 首次出现时从 0 增长的确定性进度条，供统计页、成绩页等数据卡片复用。
struct GrowingProgressBar: View {
    let fraction: Double
    var tint: Color = .brandAccent
    var height: CGFloat = 6

    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    private var clampedFraction: Double {
        min(max(fraction, 0), 1)
    }

    private var canAnimate: Bool {
        appAnimationsEnabled && !reduceMotion
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15))
                Capsule().fill(tint)
                    .frame(width: geo.size.width * clampedFraction * (revealed || !canAnimate ? 1 : 0))
            }
        }
        .frame(height: height)
        .animation(canAnimate ? MotionSpec.progress : nil, value: clampedFraction)
        .onAppear {
            if canAnimate {
                withAnimation(MotionSpec.progress) { revealed = true }
            } else {
                revealed = true
            }
        }
    }
}

/// 答题正误图标：首次插入时轻微放大、淡入并跳动一次；关闭界面动画或减弱动态效果时静态出现。
struct FeedbackSymbol: View {
    let name: String
    let color: Color
    var font: Font = .body

    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bounceTrigger = false

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    var body: some View {
        Image(systemName: name)
            .font(font)
            .foregroundColor(color)
            .symbolEffect(.bounce, value: bounceTrigger)
            .onAppear {
                guard motionAllowed else { return }
                bounceTrigger = true
            }
    }
}

/// 拼词 / 拼句错误块的短促横向抖动；几何动画交由调用方按开关决定是否触发。
struct ShakeEffect: GeometryEffect {
    var amount: CGFloat = 6
    var shakesPerUnit: CGFloat = 3
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let translation = amount * CGFloat(sin(Double(animatableData) * Double.pi * Double(shakesPerUnit)))
        return ProjectionTransform(CGAffineTransform(translationX: translation, y: 0))
    }
}

/// 完成页的绿色印章：首次出现时轻微放大并淡入，作为短促的完成确认。
struct CompletionSeal: View {
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        let animated = appAnimationsEnabled && !reduceMotion
        Image(systemName: "checkmark.seal.fill")
            .font(.system(size: 48))
            .foregroundColor(.doneGreen)
            .scaleEffect(animated ? (appeared ? 1 : 0.82) : 1)
            .opacity(animated && !appeared ? 0 : 1)
            .onAppear {
                guard animated else {
                    appeared = true
                    return
                }
                withAnimation(MotionSpec.finish) { appeared = true }
            }
    }
}

// MARK: - 视觉方向：iOS 原生质感 + 一处日式朱印记号
// 以系统分组背景、SF 字体与留白建立层级，只在语法本、进度、打卡等关键处使用朱红强调；
// 单词内容用系统字体保证 iOS 上的可读性与动态字体兼容，不再堆叠小号标签。

extension Color {
    static let card = Color(.secondarySystemGroupedBackground)
    static let softFill = Color(.tertiarySystemFill)
    static let ink = Color(.label)
    /// 朱色：用于选中、强调文字与进度。
    static let brandAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.941, green: 0.478, blue: 0.384, alpha: 1)
            : UIColor(red: 0.698, green: 0.227, blue: 0.153, alpha: 1)
    })
    /// 实心主按钮底色（保证白字对比度）。
    static let accentFill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.753, green: 0.275, blue: 0.204, alpha: 1)
            : UIColor(red: 0.698, green: 0.227, blue: 0.153, alpha: 1)
    })
    /// 完成状态：系统语义绿，保持克制。
    static let doneGreen = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.373, green: 0.780, blue: 0.522, alpha: 1)
            : UIColor(red: 0.184, green: 0.490, blue: 0.310, alpha: 1)
    })
    static let brandOrange = Color(.systemOrange)
    /// 作答选中：系统蓝，区别于绿色正确与朱红错误。
    static let optionSelected = Color(.systemBlue)
    static let hairline = Color(.separator)
}

/// 手机端记单词 / 记语法顶栏共用尺寸。
enum StudyTopBarMetrics {
    static let titleAreaWidth: CGFloat = 108
    /// 顶栏玻璃圆按钮直径。
    static let glassButtonSize: CGFloat = 38
    /// 交互式玻璃圆按钮按压/拖拽放大预留的透明边距：玻璃本身的渲染区域要比可见圆大一圈，
    /// 否则系统在按压或拖动时会按视图边界裁掉扩张部分。
    static let glassInteractiveSlop: CGFloat = 16
    /// 三个学习页统一的排序图标。
    static let sortSymbol = "arrow.up.arrow.down"
    /// 大屏主屏标题栏：达到此宽度才给工具图标配文字，中屏宽度只显示图标。
    static let wideHeaderLabelMinWidth: CGFloat = 620
}

/// 大屏主屏标题栏右侧的工具菜单标签：宽屏图标 + 文字，中屏只保留图标。
struct StudyHeaderMenuLabel: View {
    let title: String
    let systemImage: String
    let showsText: Bool
    var tint: Color = .primary

    var body: some View {
        Group {
            if showsText {
                Label(title, systemImage: systemImage)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(tint)
                    .frame(height: 40)
                    .contentShape(Rectangle())
            } else {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(tint)
                    .frame(width: 36, height: 40)
                    .contentShape(Rectangle())
            }
        }
        .accessibilityLabel(title)
    }
}

/// 在更大的矩形内绘制固定直径的圆：给交互式液态玻璃的按压放大留出透明空间，避免被视图边界截断。
struct InsetCircle: Shape {
    let diameter: CGFloat

    func path(in rect: CGRect) -> Path {
        let d = min(diameter, min(rect.width, rect.height))
        return Path(ellipseIn: CGRect(x: rect.midX - d / 2, y: rect.midY - d / 2, width: d, height: d))
    }
}

/// iOS 26+ 的 Liquid Glass 圆形按钮背景；旧系统退回超薄材质圆形。
extension View {
    @ViewBuilder
    func liquidGlassCircle() -> some View {
        if #available(iOS 26.0, *) {
            // 交互式玻璃按压/拖动时会向外扩张；glassEffect 作用在包含透明边距的视图上，
            // 这样玻璃层本身拥有完整的余量，不会被自己的图层边界截断；
            // 外层再收回布局尺寸，按钮间距与位置保持不变。
            self
                .padding(StudyTopBarMetrics.glassInteractiveSlop)
                .glassEffect(
                    .regular.interactive(),
                    in: InsetCircle(diameter: StudyTopBarMetrics.glassButtonSize)
                )
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
        } else {
            self
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        }
    }

    /// iOS 26+ 的圆角矩形液态玻璃；旧系统退回超薄材质。
    @ViewBuilder
    func liquidGlassRounded(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        }
    }

    /// 成对 / 成组的控件共用一个玻璃胶囊；iOS 26+ 用系统液态玻璃。
    @ViewBuilder
    func liquidGlassCapsule() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: Capsule(style: .continuous))
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        }
    }
}

/// 把相邻的玻璃元素放进同一个 GlassEffectContainer，让液态玻璃光影自然融合；旧系统直接平铺。
struct LiquidGlassGroup<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            // 容器内部也留出同样的透明余量，避免容器边界裁掉玻璃按压时的扩张。
            GlassEffectContainer(spacing: spacing) {
                content()
                    .padding(StudyTopBarMetrics.glassInteractiveSlop)
            }
            .padding(-StudyTopBarMetrics.glassInteractiveSlop)
        } else {
            content()
        }
    }
}

/// 系统分组背景。
struct AppBackground: View {
    var body: some View {
        Color(.systemGroupedBackground)
            .ignoresSafeArea()
    }
}

/// 宽屏（iPad）全屏工具页统一的内容限宽：与「学习统计」一致，内容居中、两侧留白。
enum PadContentWidth {
    static let regular: CGFloat = 720
}

/// iPad 全屏学习本页面使用的居中空状态卡片，避免整屏空白只有一个很小的图标。
struct BookEmptyCard: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 40, weight: .regular))
                .foregroundColor(.secondary)
                .frame(width: 76, height: 76)
                .background(Circle().fill(Color.softFill))
            Text(title)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.primary)
            Text(message)
                .font(.system(size: 14))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 40)
        .padding(.horizontal, 32)
        .frame(maxWidth: 420)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.card))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }
}

/// 打卡完成后出现的朱印「済」，作为贯穿界面的唯一品牌记号。
struct CompletionStamp: View {
    var size: CGFloat = 34

    private var scale: CGFloat { size / 34 }

    var body: some View {
        Text("済")
            .font(.system(size: 17 * scale, weight: .bold))
            .foregroundColor(.brandAccent)
            .frame(width: size, height: size)
            .overlay(
                RoundedRectangle(cornerRadius: max(4, 7 * scale), style: .continuous)
                    .stroke(Color.brandAccent, lineWidth: max(1, 1.6 * scale))
            )
            .overlay(
                RoundedRectangle(cornerRadius: max(2.5, 5 * scale), style: .continuous)
                    .stroke(Color.brandAccent.opacity(0.45), lineWidth: max(0.45, 0.6 * scale))
                    .padding(3.5 * scale)
            )
            .accessibilityLabel("已完成")
    }
}

/// iPad 宽屏下把 Form 限制在居中列宽，避免整屏拉伸；iPhone 上宽度不足时不生效。
extension View {
    func readableFormWidth(_ maxWidth: CGFloat = 700) -> some View {
        self
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
            .background(Color(.systemGroupedBackground))
    }
}

/// 左侧「不会程度」竖条，随点击次数加深朱色。
struct HardnessBar: View {
    var level: Int
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let clamped = min(max(level, 0), 10)
        let opacity = clamped == 0 ? 0.0 : (0.20 + 0.080 * Double(clamped - 1))
        Capsule(style: .continuous)
            .fill(Color.brandAccent.opacity(min(opacity, 1.0)))
            .frame(width: 4, height: 30)
            .opacity(clamped == 0 ? 0 : 1)
            .animation(appAnimationsEnabled && !reduceMotion ? MotionSpec.quick : nil, value: clamped)
            .accessibilityLabel("不会程度 \(clamped)")
    }
}

/// 学习页的状态提示卡片：计划延后开始、当日打卡完成等场景共用同一套居中布局与按钮样式。
struct StudyPromptCard: View {
    let systemImage: String
    var iconColor: Color = .brandAccent
    let title: String
    let message: String
    var buttonTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 34))
                .foregroundColor(iconColor)
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.primary)
            Text(message)
                .font(.system(size: 14))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let buttonTitle, let action {
                GlassProminentButton(minHeight: 40, controlSize: .regular, action: action) {
                    Text(buttonTitle)
                        .font(.system(size: 15, weight: .semibold))
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 44)
    }
}
