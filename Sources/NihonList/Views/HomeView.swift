import SwiftUI
import Combine

/// 根 Tab：首页 / 单词 / 语法 / 题库。iPhone 与 iPad 都使用系统 Tab 栏，各页在 iPad 自行分栏。
enum RootTab: String, Hashable, CaseIterable, Identifiable {
    case home
    case words
    case grammar
    case exam

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "首页"
        case .words: return "单词"
        case .grammar: return "语法"
        case .exam: return "题库"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .words: return "book"
        case .grammar: return "list.bullet"
        case .exam: return "books.vertical"
        }
    }
}

/// 当前选中的 Tab：首页的入口与主按钮通过它跳到单词 / 语法，真题计时保护也读它。
@MainActor
final class RootTabRouter: ObservableObject {
    @Published var selection: RootTab = .home
}

private struct HomeDashboardHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// 首页按可用宽度和 Dynamic Type 选择布局，不按具体设备或方向分支。
/// 紧凑宽度单列；regular 宽度两栏；更宽时三栏。辅助功能字号一律回退单列，优先保证可读性。
private struct HomeLayoutSpec {
    enum Mode {
        case compact
        case twoColumn
        case threeColumn
    }

    /// 单列手机在较矮的可用高度下压缩纵向间距与卡片内边距，避免仅因 20–40pt 溢出就整页回退滚动。
    enum Density {
        case regular
        case compact

        var heroSpacing: CGFloat { self == .compact ? 8 : 10 }
        var moduleRowVerticalPadding: CGFloat { self == .compact ? 4 : 6 }
        var sectionTitleSpacing: CGFloat { self == .compact ? 4 : 6 }
        var sectionCardVerticalPadding: CGFloat { self == .compact ? 10 : 12 }
        var entrySpacing: CGFloat { self == .compact ? 3 : 4 }
        var entryIconMinHeight: CGFloat { self == .compact ? 20 : 22 }
        var entryMinHeight: CGFloat { self == .compact ? 60 : 64 }
    }

    let mode: Mode
    let density: Density
    let horizontalPadding: CGFloat
    let topPadding: CGFloat
    let bottomPadding: CGFloat
    let contentMaxWidth: CGFloat
    let columnSpacing: CGFloat
    let sectionSpacing: CGFloat
    let gridColumnCount: Int

    static func make(
        width: CGFloat,
        height: CGFloat,
        sizeClass: UserInterfaceSizeClass?,
        dynamicTypeSize: DynamicTypeSize
    ) -> HomeLayoutSpec {
        let canUseColumns = sizeClass == .regular && !dynamicTypeSize.isAccessibilitySize
        if canUseColumns && width >= 960 {
            return HomeLayoutSpec(
                mode: .threeColumn,
                density: .regular,
                horizontalPadding: 28,
                topPadding: 12,
                bottomPadding: 12,
                contentMaxWidth: 1180,
                columnSpacing: 16,
                sectionSpacing: 16,
                gridColumnCount: 5
            )
        }
        if canUseColumns && width >= 680 {
            return HomeLayoutSpec(
                mode: .twoColumn,
                density: .regular,
                horizontalPadding: 24,
                topPadding: 12,
                bottomPadding: 12,
                contentMaxWidth: 920,
                columnSpacing: 16,
                sectionSpacing: 16,
                gridColumnCount: 5
            )
        }
        let gridColumnCount: Int
        if dynamicTypeSize.isAccessibilitySize {
            gridColumnCount = 2
        } else if dynamicTypeSize >= .xLarge {
            gridColumnCount = 4
        } else {
            gridColumnCount = 5
        }
        // 扣除固定 Header 的最小高度后估算内容区；只影响单列间距，不改变字号或功能。
        let contentHeight = max(0, height - 56)
        let density: Density = contentHeight < 700 ? .compact : .regular
        return HomeLayoutSpec(
            mode: .compact,
            density: density,
            horizontalPadding: 16,
            topPadding: 8,
            bottomPadding: 12,
            contentMaxWidth: .infinity,
            columnSpacing: 0,
            sectionSpacing: density == .compact ? 10 : 12,
            gridColumnCount: gridColumnCount
        )
    }
}

/// 宽屏左列：把「今日计划」和「本月打卡」按相同高度排布。
/// 有富余高度时平分列高；测量或回退滚动时按两张卡中较高的自然高度对齐，避免内容被压缩裁切。
private struct EqualHeightColumnLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let naturalHeights = subviews.map {
            $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        let tallest = naturalHeights.max() ?? 0
        let totalSpacing = spacing * CGFloat(subviews.count - 1)
        let naturalHeight = tallest * CGFloat(subviews.count) + totalSpacing

        if let proposedHeight = proposal.height, proposedHeight.isFinite {
            let equalHeight = (proposedHeight - totalSpacing) / CGFloat(subviews.count)
            // 只有平分后的高度足以容纳最高卡片时才撑满；否则保留自然高度。
            if equalHeight >= tallest {
                return CGSize(width: width, height: proposedHeight)
            }
        }
        return CGSize(width: width, height: naturalHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard !subviews.isEmpty else { return }
        let count = CGFloat(subviews.count)
        let totalSpacing = spacing * (count - 1)
        let cardHeight = max(0, (bounds.height - totalSpacing) / count)
        for (index, subview) in subviews.enumerated() {
            let y = bounds.minY + CGFloat(index) * (cardHeight + spacing)
            subview.place(
                at: CGPoint(x: bounds.minX, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: cardHeight)
            )
        }
    }
}

/// 入口式首页：固定紧凑页头 + 今日计划主卡 + 打卡日历 + 学习本 / 工具箱两组入口。
/// 内容区按可用宽高自适应：紧凑宽度单列并优先一屏填满；regular 宽度两栏、宽屏三栏；
/// 只有最小内容高度超过可用高度（小屏 / 大字号）时才回退为内容区滚动，Header 始终固定。
struct HomeView: View {
    /// 按钮区渐变蒙版与水印图标所需的最小高度；更矮时整体隐藏，避免越界压到模块行或下一张卡片。
    private static let heroActionDecorMinHeight: CGFloat = 120

    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: RootTabRouter
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var sheetItem: HomeSheet?
    @State private var requiredDashboardHeight: CGFloat = 0

    private enum HomeSheet: Identifiable {
        case settings
        case wordbook
        case grammarBook
        case wrongBook
        case favoriteBook
        case notes
        case search
        case stats
        case examRecords
        case kana
        case sentence

        /// 笔记本内含可推入的手写编辑页，手机端也全屏呈现，避免手写下滑与 sheet 下拉关闭冲突。
        var alwaysFullScreen: Bool {
            if case .notes = self { return true }
            return false
        }

        /// 学习本与工具箱内容信息量较大，iPad 上改为全屏页面，避免默认 form sheet 过小。
        var usesFullScreenOnPad: Bool {
            switch self {
            case .wordbook, .grammarBook, .wrongBook, .favoriteBook, .notes,
                 .search, .stats, .examRecords, .kana, .sentence:
                return true
            case .settings:
                return false
            }
        }

        var id: String {
            switch self {
            case .settings: return "settings"
            case .wordbook: return "wordbook"
            case .grammarBook: return "grammarBook"
            case .wrongBook: return "wrongBook"
            case .favoriteBook: return "favoriteBook"
            case .notes: return "notes"
            case .search: return "search"
            case .stats: return "stats"
            case .examRecords: return "examRecords"
            case .kana: return "kana"
            case .sentence: return "sentence"
            }
        }
    }

    private enum WeekDayStatus: Equatable {
        case done
        case partial
        case none
    }

    private struct WeekDay: Identifiable {
        let id: String
        let weekday: String
        let day: Int
        let isToday: Bool
        let status: WeekDayStatus
    }

    private struct MonthDay: Identifiable {
        let id: String
        let day: Int?
        let isToday: Bool
        let isFuture: Bool
        let status: WeekDayStatus
    }

    private struct MonthSummary {
        let title: String
        let cells: [MonthDay]
    }

    private struct HomeLibraryCounts {
        let starredWords: Int
        let starredGrammar: Int
        let wrong: Int
        let favorites: Int
        let notes: Int
    }

    /// 首页卡片一起消费的数据快照：一次状态评估只查询一次，可见视图与隐藏测量副本共享同一份结果。
    private struct HomeDashboardData {
        let plan: TodayPlanSummary
        let month: MonthSummary
        let weekDays: [WeekDay]
        let counts: HomeLibraryCounts
    }

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月"
        return f
    }()

    var body: some View {
        GeometryReader { proxy in
            let spec = HomeLayoutSpec.make(
                width: proxy.size.width,
                height: proxy.size.height,
                sizeClass: horizontalSizeClass,
                dynamicTypeSize: dynamicTypeSize
            )
            VStack(spacing: 0) {
                header(spec: spec)
                GeometryReader { contentProxy in
                    contentArea(width: contentProxy.size.width, height: contentProxy.size.height, spec: spec)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
        .background(AppBackground())
        .sheet(item: sheetBinding) { item in
            sheetContent(for: item)
        }
        .fullScreenCover(item: fullScreenBinding) { item in
            sheetContent(for: item)
        }
    }

    // MARK: - Content area

    /// Header 固定在顶部；内容区独占剩余高度。正常字号优先用弹性栈填满整屏且不创建 ScrollView；
    /// 只有内容最小高度超过可用高度（小屏、横屏矮窗口、大字号）时才回退到仅内容区滚动。
    private func contentArea(width: CGFloat, height: CGFloat, spec: HomeLayoutSpec) -> some View {
        let contentWidth = min(width, spec.contentMaxWidth)
        let innerWidth = max(0, contentWidth - spec.horizontalPadding * 2)
        let availableHeight = max(0, height - spec.topPadding - spec.bottomPadding)
        // 测量副本已包含上下内边距，因此直接与整个内容区高度比较。
        let fillsHeight = requiredDashboardHeight <= 0 || requiredDashboardHeight <= height + 0.5
        let data = makeDashboardData()

        return ZStack(alignment: .top) {
            if fillsHeight {
                dashboard(spec: spec, fillsHeight: true, data: data)
                    .frame(width: innerWidth, height: availableHeight, alignment: .topLeading)
                    .padding(.top, spec.topPadding)
                    .frame(width: width, height: height, alignment: .top)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    dashboard(spec: spec, fillsHeight: false, data: data)
                        .frame(width: innerWidth, alignment: .leading)
                        .padding(.top, spec.topPadding)
                        .padding(.bottom, spec.bottomPadding)
                        .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: width, height: height)
            }
        }
        .frame(width: width, height: height, alignment: .top)
        .background(alignment: .top) {
            // 隐藏副本只负责测量自然最小高度；按钮不可点、不进入无障碍树。
            dashboard(spec: spec, fillsHeight: false, data: data)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: innerWidth, alignment: .leading)
                .padding(.top, spec.topPadding)
                .padding(.bottom, spec.bottomPadding)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: HomeDashboardHeightKey.self, value: geo.size.height)
                    }
                )
        }
        .onPreferenceChange(HomeDashboardHeightKey.self) { requiredDashboardHeight = $0 }
    }

    @ViewBuilder
    private func dashboard(spec: HomeLayoutSpec, fillsHeight: Bool, data: HomeDashboardData) -> some View {
        VStack(alignment: .leading, spacing: spec.sectionSpacing) {
            switch spec.mode {
            case .compact:
                compactDashboard(spec: spec, fillsHeight: fillsHeight, data: data)
            case .twoColumn:
                twoColumnDashboard(spec: spec, fillsHeight: fillsHeight, data: data)
            case .threeColumn:
                threeColumnDashboard(spec: spec, fillsHeight: fillsHeight, data: data)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
    }

    private func compactDashboard(spec: HomeLayoutSpec, fillsHeight: Bool, data: HomeDashboardData) -> some View {
        VStack(alignment: .leading, spacing: spec.sectionSpacing) {
            heroCard(plan: data.plan, expands: fillsHeight, density: spec.density)
            weekCard(days: data.weekDays)
            booksCard(
                usesList: false,
                fillsHeight: false,
                columnCount: spec.gridColumnCount,
                density: spec.density,
                counts: data.counts
            )
            toolsCard(
                usesList: false,
                fillsHeight: false,
                columnCount: spec.gridColumnCount,
                density: spec.density
            )
        }
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
    }

    private func twoColumnDashboard(spec: HomeLayoutSpec, fillsHeight: Bool, data: HomeDashboardData) -> some View {
        HStack(alignment: .top, spacing: spec.columnSpacing) {
            EqualHeightColumnLayout(spacing: spec.sectionSpacing) {
                heroCard(plan: data.plan, expands: true, density: .regular)
                monthCard(month: data.month, expands: true)
            }
            .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .top)

            VStack(spacing: spec.sectionSpacing) {
                booksCard(usesList: true, fillsHeight: fillsHeight, counts: data.counts)
                toolsCard(usesList: true, fillsHeight: fillsHeight)
            }
            .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .top)
    }

    private func threeColumnDashboard(spec: HomeLayoutSpec, fillsHeight: Bool, data: HomeDashboardData) -> some View {
        HStack(alignment: .top, spacing: spec.columnSpacing) {
            EqualHeightColumnLayout(spacing: spec.sectionSpacing) {
                heroCard(plan: data.plan, expands: true, density: .regular)
                monthCard(month: data.month, expands: true)
            }
            .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .top)

            booksCard(usesList: true, fillsHeight: fillsHeight, counts: data.counts)
                .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .top)

            toolsCard(usesList: true, fillsHeight: fillsHeight)
                .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .top)
    }

    /// 一次状态评估生成一份首页数据快照：避免可见视图和隐藏测量副本各自重复查询/排序。
    private func makeDashboardData() -> HomeDashboardData {
        let month = monthCalendar()
        return HomeDashboardData(
            plan: store.todayPlanSummary(),
            month: month,
            weekDays: weekDays(),
            counts: HomeLibraryCounts(
                starredWords: store.starredWordCount(),
                starredGrammar: store.starredGrammarCount(),
                wrong: store.wrongBookCount(kind: .wrong),
                favorites: store.favoriteCount(),
                notes: store.noteCount()
            )
        )
    }

    /// 笔记本始终全屏；iPad（regular 宽度）上其余学习本 / 工具箱内容也交给全屏页面；
    /// 设置与计划中心仍保留表单弹窗。
    private var sheetBinding: Binding<HomeSheet?> {
        Binding(
            get: {
                guard let sheetItem else { return nil }
                return presentsFullScreen(sheetItem) ? nil : sheetItem
            },
            set: { sheetItem = $0 }
        )
    }

    private var fullScreenBinding: Binding<HomeSheet?> {
        Binding(
            get: {
                guard let sheetItem else { return nil }
                return presentsFullScreen(sheetItem) ? sheetItem : nil
            },
            set: { sheetItem = $0 }
        )
    }

    private func presentsFullScreen(_ item: HomeSheet) -> Bool {
        item.alwaysFullScreen || (horizontalSizeClass == .regular && item.usesFullScreenOnPad)
    }

    // MARK: - Header

    /// 固定紧凑页头：标题、倒计时、设置按钮始终留在顶部，不随内容滚动。
    /// 较大字号时倒计时换到标题下方；原生大标题的滚动收起行为不满足首页固定入口的需求。
    private func header(spec: HomeLayoutSpec) -> some View {
        Group {
            if dynamicTypeSize >= .xxLarge {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .center, spacing: 10) {
                        headerTitle
                        Spacer(minLength: 8)
                        settingsButton
                    }
                    countdownLabel
                }
            } else {
                HStack(alignment: .center, spacing: 10) {
                    headerTitle
                    Spacer(minLength: 8)
                    countdownLabel
                    settingsButton
                }
            }
        }
        .frame(minHeight: 56)
        .padding(.horizontal, spec.horizontalPadding)
        .frame(maxWidth: spec.contentMaxWidth)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            Rectangle()
                .fill(.bar)
                .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.hairline)
                .frame(height: 0.5)
        }
    }

    private var headerTitle: some View {
        Text(dayTitle)
            .font(.title.weight(.bold))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .layoutPriority(1)
    }

    private var countdownLabel: some View {
        Text(jlptCountdownText)
            .font(.footnote.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    private var dayTitle: String { "NihonList" }

    /// 距离下一次 JLPT（每年 7 月、12 月第一个周日）还有多少天。
    private var jlptCountdownText: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let today = calendar.startOfDay(for: Date())
        let currentYear = calendar.component(.year, from: today)
        let examDates: [Date] = [currentYear, currentYear + 1].flatMap { year in
            [7, 12].compactMap { month -> Date? in
                guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return nil }
                let weekday = calendar.component(.weekday, from: first)
                let offset = (1 - weekday + 7) % 7
                return calendar.date(byAdding: .day, value: offset, to: first)
            }
        }
        guard let next = examDates.filter({ $0 >= today }).min() else { return "JLPT 倒计时" }
        let days = calendar.dateComponents([.day], from: today, to: next).day ?? 0
        if days == 0 { return "今日 JLPT 考试" }
        return "距 JLPT \(days) 天"
    }

    private var settingsButton: some View {
        Button {
            sheetItem = .settings
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .homeHeaderGlassCircle(diameter: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("设置")
    }

    // MARK: - 今日计划主卡

    private func heroCard(
        plan: TodayPlanSummary,
        expands: Bool = false,
        density: HomeLayoutSpec.Density = .regular
    ) -> some View {
        let fraction: Double = {
            guard plan.totalTasks > 0 else { return 0 }
            return min(max(Double(plan.completedTasks) / Double(plan.totalTasks), 0), 1)
        }()
        return VStack(alignment: .leading, spacing: density.heroSpacing) {
            heroHeader(plan)
            if plan.hasTasks {
                GrowingProgressBar(
                    fraction: fraction,
                    tint: plan.allDone ? .doneGreen : .brandAccent,
                    height: 6
                )
                VStack(spacing: 0) {
                    if let word = plan.word {
                        moduleRow(title: "单词", module: word, tab: .words, density: density)
                    }
                    if plan.word != nil && plan.grammar != nil {
                        Divider().padding(.leading, 46)
                    }
                    if let grammar = plan.grammar {
                        moduleRow(title: "语法", module: grammar, tab: .grammar, density: density)
                    }
                }
                if let notice = plan.deferredNotice {
                    HStack(spacing: 6) {
                        Image(systemName: "calendar.badge.clock")
                        Text(notice)
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                heroActionArea(plan, expands: expands)
            } else if let notice = plan.deferredNotice {
                GrowingProgressBar(
                    fraction: plan.todayCheckedIn ? 1 : 0,
                    tint: plan.todayCheckedIn ? .doneGreen : .brandAccent,
                    height: 6
                )
                VStack(spacing: 8) {
                    if plan.todayCheckedIn {
                        CompletionStamp()
                        Text("今日计划已完成")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.doneGreen)
                    } else {
                        Image(systemName: "calendar.badge.clock")
                            .font(.title2)
                            .foregroundStyle(Color.brandAccent)
                        Text("今天暂无学习任务")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: expands ? .infinity : nil, alignment: .center)
                .padding(.vertical, 4)
            } else if !plan.hasPlan {
                noPlanContent
            } else {
                emptyPlanContent
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(maxHeight: expands ? .infinity : nil, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.card))
    }

    /// 填满主卡剩余空间，用品牌色渐变、模块水印和行动提示承托操作区，避免大块纯色留白。
    @ViewBuilder
    private func heroActionArea(_ plan: TodayPlanSummary, expands: Bool) -> some View {
        if expands {
            callToAction(plan)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .background {
                    GeometryReader { proxy in
                        if proxy.size.height >= Self.heroActionDecorMinHeight {
                            ZStack(alignment: .topTrailing) {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                Color.brandAccent.opacity(0.10),
                                                Color.brandAccent.opacity(0.025)
                                            ],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                Image(systemName: nextModuleSymbol(plan))
                                    .font(.system(size: 92, weight: .semibold))
                                    .foregroundStyle(Color.brandAccent.opacity(0.08))
                                    .offset(x: 14, y: 14)
                            }
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                }
                .overlay {
                    GeometryReader { proxy in
                        if proxy.size.height >= Self.heroActionDecorMinHeight {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.brandAccent.opacity(0.12), lineWidth: 1)
                                .allowsHitTesting(false)
                        }
                    }
                }
        } else {
            callToAction(plan)
        }
    }

    private func nextModuleSymbol(_ plan: TodayPlanSummary) -> String {
        guard let next = nextModule(plan) else { return "sparkles" }
        switch next.tab {
        case .words: return "character.book.closed"
        case .grammar: return "text.book.closed"
        default: return "sparkles"
        }
    }

    /// 没有任何学习计划时，主卡只显示简洁提示，不展示会让人误以为仍在加载的骨架占位。
    private var noPlanContent: some View {
        Text("暂时没有学习计划")
            .font(.system(size: 15))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 180, maxHeight: .infinity, alignment: .center)
    }

    /// 今日没有学习任务时保持主卡高度，用骨架屏式占位撑起结构：
    /// 进度轨道、两行模块占位和底部按钮占位会随卡片高度一起伸展。
    private var emptyPlanContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Capsule()
                .fill(Color.primary.opacity(0.07))
                .frame(height: 6)

            VStack(spacing: 0) {
                skeletonModuleRow
                Divider()
                    .padding(.leading, 46)
                    .opacity(0.6)
                skeletonModuleRow
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // 主按钮的骨架占位，不使用强调色，避免看起来像可点击按钮。
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.07))
                .frame(maxWidth: .infinity, minHeight: 50)
                .overlay {
                    Capsule()
                        .fill(Color.primary.opacity(0.10))
                        .frame(width: 92, height: 14)
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("今天没有学习任务")
    }

    private var skeletonModuleRow: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color.primary.opacity(0.07))
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 7) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(0.10))
                    .frame(width: 54, height: 14)
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
                    .frame(width: 104, height: 11)
            }
            Spacer(minLength: 8)
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.primary.opacity(0.07))
                .frame(width: 36, height: 12)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 54, maxHeight: .infinity)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func heroHeader(_ plan: TodayPlanSummary) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                heroTitle
                if plan.hasTasks {
                    heroStatus(plan, alignment: .leading)
                }
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                heroTitle
                Spacer(minLength: 4)
                if plan.hasTasks {
                    heroStatus(plan, alignment: .trailing)
                }
            }
        }
    }

    private var heroTitle: some View {
        Text("今日计划")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
    }

    private func heroStatus(_ plan: TodayPlanSummary, alignment: HorizontalAlignment) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                if plan.todayCheckedIn && !plan.allDone {
                    checkedInTodayBadge
                }
                completionCount(plan)
            }
            .fixedSize(horizontal: true, vertical: false)

            VStack(alignment: alignment, spacing: 4) {
                if plan.todayCheckedIn && !plan.allDone {
                    checkedInTodayBadge
                }
                completionCount(plan)
            }
        }
    }

    private var checkedInTodayBadge: some View {
        Text("今日已打卡")
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.doneGreen)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule(style: .continuous).fill(Color.doneGreen.opacity(0.12)))
            .lineLimit(1)
    }

    private func completionCount(_ plan: TodayPlanSummary) -> some View {
        Text("已完成 \(plan.completedTasks) / \(plan.totalTasks) 组")
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    private func moduleRow(
        title: String,
        module: TodayPlanModule,
        tab: RootTab,
        density: HomeLayoutSpec.Density = .regular
    ) -> some View {
        Button {
            router.selection = tab
        } label: {
            HStack(spacing: 12) {
                if module.isDone {
                    CompletionStamp()
                } else {
                    Image(systemName: module.doneTasks > 0 ? "circle.lefthalf.filled" : "circle")
                        .font(.title3)
                        .foregroundStyle(module.doneTasks > 0 ? Color.brandAccent : Color.secondary.opacity(0.6))
                        .frame(minWidth: 34, minHeight: 34)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(module.itemsText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                Text(module.isDone ? "已完成" : (module.doneTasks > 0 ? "进行中" : "待学"))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(module.isDone ? Color.doneGreen : Color.secondary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.secondary.opacity(0.5))
            }
            .padding(.vertical, density.moduleRowVerticalPadding)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func callToAction(_ plan: TodayPlanSummary) -> some View {
        if plan.allDone {
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                CompletionStamp()
                Text("今日计划已完成")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.doneGreen)
                Spacer(minLength: 0)
            }
            .padding(.top, 2)
        } else if let next = nextModule(plan) {
            GlassProminentActionButton(title: "开始学\(next.name)") {
                router.selection = next.tab
            }
            // 主卡通栏时按钮保持舒适宽度并居中。
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func nextModule(_ plan: TodayPlanSummary) -> (tab: RootTab, name: String)? {
        if let word = plan.word, !word.isDone { return (.words, "单词") }
        if let grammar = plan.grammar, !grammar.isDone { return (.grammar, "语法") }
        return nil
    }

    // MARK: - 本月打卡（iPad 横屏与竖屏）

    private var monthColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 0, maximum: .infinity), spacing: 0), count: 7)
    }

    private func monthCard(month: MonthSummary, expands: Bool = false) -> some View {
        let doneCount = month.cells.filter { $0.status == .done }.count
        let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("本月打卡")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(month.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("已打卡 \(doneCount) 天")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            VStack(spacing: 6) {
                HStack(spacing: 0) {
                    ForEach(weekdays, id: \.self) { symbol in
                        Text(symbol)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                LazyVGrid(columns: monthColumns, spacing: 2) {
                    ForEach(month.cells) { cell in
                        monthDayCell(cell, monthTitle: month.title)
                    }
                }
            }
            // 卡片被拉高时让月历在剩余空间内垂直居中。
            .frame(maxHeight: expands ? .infinity : nil, alignment: .center)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(maxHeight: expands ? .infinity : nil, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.card))
    }

    @ViewBuilder
    private func monthDayCell(_ cell: MonthDay, monthTitle: String) -> some View {
        if let day = cell.day {
            VStack(spacing: 0) {
                Text("\(day)")
                    .font(.footnote.weight(cell.isToday ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(cell.isToday ? Color.brandAccent : (cell.isFuture ? Color.secondary.opacity(0.45) : Color.primary))
                    .frame(minWidth: 22, minHeight: 22)
                    .background(
                        Circle()
                            .stroke(Color.brandAccent, lineWidth: 1.5)
                            .opacity(cell.isToday ? 1 : 0)
                    )
                monthMark(for: cell.status)
                    .frame(minHeight: 14)
                    .opacity(cell.isFuture ? 0 : 1)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 37)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(monthDayAccessibilityLabel(cell, monthTitle: monthTitle, day: day))
        } else {
            Color.clear
                .frame(minHeight: 37)
                .accessibilityHidden(true)
        }
    }

    private func monthDayAccessibilityLabel(_ cell: MonthDay, monthTitle: String, day: Int) -> String {
        var label = "\(monthTitle)\(day)日"
        if cell.isToday { label += "，今天" }
        switch cell.status {
        case .done: label += "，已打卡"
        case .partial: label += "，学过未打卡"
        case .none: break
        }
        return label
    }

    @ViewBuilder
    private func monthMark(for status: WeekDayStatus) -> some View {
        switch status {
        case .done:
            Text("済")
                .font(.caption2.weight(.bold))
                .foregroundStyle(Color.brandAccent)
                .frame(minWidth: 14, minHeight: 14)
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(Color.brandAccent, lineWidth: 1)
                )
                .accessibilityLabel("已打卡")
        case .partial:
            Circle()
                .stroke(Color.secondary.opacity(0.55), lineWidth: 1.3)
                .frame(width: 8, height: 8)
                .accessibilityLabel("学过未打卡")
        case .none:
            Color.clear
        }
    }

    private func monthCalendar() -> MonthSummary {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let comps = cal.dateComponents([.year, .month], from: today)
        let first = cal.date(from: comps) ?? today
        let range = cal.range(of: .day, in: .month, for: first) ?? 1..<1
        let weekdayIndex = cal.component(.weekday, from: first) // 1 = 周日
        let leading = (weekdayIndex + 5) % 7 // 周一开头
        var cells: [MonthDay] = []
        for offset in 0..<leading {
            cells.append(MonthDay(id: "lead-\(offset)", day: nil, isToday: false, isFuture: false, status: .none))
        }
        for day in range {
            guard let date = cal.date(byAdding: .day, value: day - 1, to: first) else { continue }
            let key = AppStore.dayKey(date)
            let rec = store.record(key: key)
            let done = store.isPlanCheckedIn(record: rec)
            let future = date > today
            let status: WeekDayStatus = future ? .none : (done ? .done : (rec != nil ? .partial : .none))
            cells.append(MonthDay(
                id: key,
                day: day,
                isToday: cal.isDate(date, inSameDayAs: today),
                isFuture: future,
                status: status
            ))
        }
        while cells.count % 7 != 0 {
            cells.append(MonthDay(id: "tail-\(cells.count)", day: nil, isToday: false, isFuture: false, status: .none))
        }
        return MonthSummary(title: Self.monthFormatter.string(from: first), cells: cells)
    }

    // MARK: - 本周打卡

    private func weekCard(days: [WeekDay]) -> some View {
        let doneCount = days.filter { $0.status == .done }.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("本周打卡")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text("已打卡 \(doneCount) 天")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            weekDaysLayout(days)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.card))
    }

    @ViewBuilder
    private func weekDaysLayout(_ days: [WeekDay]) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            // 辅助功能字号下 7 列会挤到不可读，改为自动换行的网格，卡片随内容增高。
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 8)], spacing: 12) {
                ForEach(days) { day in
                    weekDayCell(day)
                }
            }
        } else {
            HStack(spacing: 0) {
                ForEach(days) { day in
                    weekDayCell(day)
                }
            }
        }
    }

    private func weekDayCell(_ day: WeekDay) -> some View {
        VStack(spacing: 5) {
            Text(day.weekday)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(day.day)")
                .font(.subheadline.weight(day.isToday ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(day.isToday ? Color.brandAccent : Color.primary)
                .frame(minWidth: 30, minHeight: 30)
                .background(
                    Circle()
                        .stroke(Color.brandAccent, lineWidth: 1.5)
                        .opacity(day.isToday ? 1 : 0)
                )
            if day.status != .none {
                weekMark(for: day.status)
                    .frame(minHeight: 18)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func weekMark(for status: WeekDayStatus) -> some View {
        switch status {
        case .done:
            Text("済")
                .font(.caption2.weight(.bold))
                .foregroundStyle(Color.brandAccent)
                .frame(minWidth: 22, minHeight: 22)
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(Color.brandAccent, lineWidth: 1.2)
                )
                .accessibilityLabel("已打卡")
        case .partial:
            Circle()
                .stroke(Color.secondary.opacity(0.55), lineWidth: 1.5)
                .frame(width: 11, height: 11)
                .accessibilityLabel("学过未打卡")
        case .none:
            Color.clear
        }
    }

    private func weekDays() -> [WeekDay] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let weekdayIndex = cal.component(.weekday, from: today) // 1 = 周日
        let daysSinceMonday = (weekdayIndex + 5) % 7
        let monday = cal.date(byAdding: .day, value: -daysSinceMonday, to: today) ?? today
        let symbols = ["一", "二", "三", "四", "五", "六", "日"]
        var out: [WeekDay] = []
        for offset in 0..<7 {
            guard let date = cal.date(byAdding: .day, value: offset, to: monday) else { continue }
            let key = AppStore.dayKey(date)
            let rec = store.record(key: key)
            let done = store.isPlanCheckedIn(record: rec)
            let status: WeekDayStatus
            if done {
                status = .done
            } else if rec != nil {
                status = .partial
            } else {
                status = .none
            }
            out.append(WeekDay(
                id: key,
                weekday: symbols[offset],
                day: cal.component(.day, from: date),
                isToday: cal.isDate(date, inSameDayAs: today),
                status: status
            ))
        }
        return out
    }

    // MARK: - 学习本 / 工具箱入口

    private func gridColumns(_ count: Int) -> [GridItem] {
        Array(
            repeating: GridItem(.flexible(minimum: 0, maximum: .infinity), spacing: 4),
            count: max(1, count)
        )
    }

    @ViewBuilder
    private func booksCard(
        usesList: Bool,
        fillsHeight: Bool,
        columnCount: Int = 5,
        density: HomeLayoutSpec.Density = .regular,
        counts: HomeLibraryCounts
    ) -> some View {
        if usesList {
            wideSectionCard("学习本", fillsHeight: fillsHeight) {
                VStack(spacing: 0) {
                    wideEntry(
                        icon: "character.book.closed",
                        title: "生词本",
                        count: counts.starredWords,
                        unit: "个生词",
                        fillsHeight: fillsHeight
                    ) {
                        sheetItem = .wordbook
                    }
                    wideDivider
                    wideEntry(
                        icon: "text.book.closed",
                        title: "语法本",
                        count: counts.starredGrammar,
                        unit: "条语法",
                        fillsHeight: fillsHeight
                    ) {
                        sheetItem = .grammarBook
                    }
                    wideDivider
                    wideEntry(
                        icon: "bookmark",
                        title: "错题本",
                        count: counts.wrong,
                        unit: "道错题",
                        fillsHeight: fillsHeight
                    ) {
                        sheetItem = .wrongBook
                    }
                    wideDivider
                    wideEntry(
                        icon: "heart",
                        title: "收藏本",
                        count: counts.favorites,
                        unit: "道收藏",
                        fillsHeight: fillsHeight
                    ) {
                        sheetItem = .favoriteBook
                    }
                    wideDivider
                    wideEntry(
                        icon: "note.text",
                        title: "笔记本",
                        count: counts.notes,
                        unit: "篇笔记",
                        fillsHeight: fillsHeight
                    ) {
                        sheetItem = .notes
                    }
                }
            }
        } else {
            sectionCard("学习本", density: density) {
                LazyVGrid(columns: gridColumns(columnCount), spacing: 6) {
                    compactEntry(icon: "character.book.closed", title: "生词本", count: counts.starredWords, unit: "个生词", density: density) {
                        sheetItem = .wordbook
                    }
                    compactEntry(icon: "text.book.closed", title: "语法本", count: counts.starredGrammar, unit: "条语法", density: density) {
                        sheetItem = .grammarBook
                    }
                    compactEntry(icon: "bookmark", title: "错题本", count: counts.wrong, unit: "道错题", density: density) {
                        sheetItem = .wrongBook
                    }
                    compactEntry(icon: "heart", title: "收藏本", count: counts.favorites, unit: "道收藏", density: density) {
                        sheetItem = .favoriteBook
                    }
                    compactEntry(icon: "note.text", title: "笔记本", count: counts.notes, unit: "篇笔记", density: density) {
                        sheetItem = .notes
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func toolsCard(
        usesList: Bool,
        fillsHeight: Bool,
        columnCount: Int = 5,
        density: HomeLayoutSpec.Density = .regular
    ) -> some View {
        if usesList {
            wideSectionCard("工具箱", fillsHeight: fillsHeight) {
                VStack(spacing: 0) {
                    wideEntry(
                        icon: "magnifyingglass",
                        title: "全局搜索",
                        count: nil,
                        unit: nil,
                        fillsHeight: fillsHeight
                    ) {
                        sheetItem = .search
                    }
                    wideDivider
                    wideEntry(
                        icon: "chart.bar",
                        title: "学习统计",
                        count: nil,
                        unit: nil,
                        fillsHeight: fillsHeight
                    ) {
                        sheetItem = .stats
                    }
                    wideDivider
                    wideEntry(
                        icon: "checkmark.seal",
                        title: "真题成绩",
                        count: nil,
                        unit: nil,
                        fillsHeight: fillsHeight
                    ) {
                        sheetItem = .examRecords
                    }
                    wideDivider
                    wideEntry(
                        icon: "a.square",
                        title: "五十音表",
                        count: nil,
                        unit: nil,
                        fillsHeight: fillsHeight
                    ) {
                        sheetItem = .kana
                    }
                    wideDivider
                    wideEntry(
                        icon: "list.bullet.indent",
                        title: "句法解析",
                        count: nil,
                        unit: nil,
                        fillsHeight: fillsHeight
                    ) {
                        sheetItem = .sentence
                    }
                }
            }
        } else {
            sectionCard("工具箱", density: density) {
                LazyVGrid(columns: gridColumns(columnCount), spacing: 6) {
                    compactEntry(icon: "magnifyingglass", title: "全局搜索", count: nil, unit: nil, density: density) {
                        sheetItem = .search
                    }
                    compactEntry(icon: "chart.bar", title: "学习统计", count: nil, unit: nil, density: density) {
                        sheetItem = .stats
                    }
                    compactEntry(icon: "checkmark.seal", title: "真题成绩", count: nil, unit: nil, density: density) {
                        sheetItem = .examRecords
                    }
                    compactEntry(icon: "a.square", title: "五十音表", count: nil, unit: nil, density: density) {
                        sheetItem = .kana
                    }
                    compactEntry(icon: "list.bullet.indent", title: "句法解析", count: nil, unit: nil, density: density) {
                        sheetItem = .sentence
                    }
                }
            }
        }
    }

    private func sectionCard<Content: View>(
        _ title: String,
        density: HomeLayoutSpec.Density = .regular,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: density.sectionTitleSpacing) {
            sectionTitle(title)
            content()
                .padding(.horizontal, 8)
                .padding(.vertical, density.sectionCardVerticalPadding)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.card))
        }
    }

    private func wideSectionCard<Content: View>(
        _ title: String,
        fillsHeight: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 6)
            content()
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.card))
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 6)
    }

    private var wideDivider: some View {
        Divider().padding(.leading, 58)
    }

    private func wideEntry(
        icon: String,
        title: String,
        count: Int?,
        unit: String?,
        fillsHeight: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(Color.brandAccent)
                    .frame(minWidth: 46, minHeight: 46)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(Color.brandAccent.opacity(0.10))
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if let count {
                        Text(libraryCountText(count, unit: unit))
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.secondary.opacity(0.4))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 54, maxHeight: fillsHeight ? .infinity : nil)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil)
        .accessibilityLabel(libraryAccessibilityLabel(title: title, count: count, unit: unit))
    }

    private func compactEntry(
        icon: String,
        title: String,
        count: Int?,
        unit: String?,
        density: HomeLayoutSpec.Density = .regular,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: density.entrySpacing) {
                Image(systemName: icon)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .frame(minHeight: density.entryIconMinHeight)
                Text(title)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let count {
                    Text(libraryCountText(count, unit: unit))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: density.entryMinHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(libraryAccessibilityLabel(title: title, count: count, unit: unit))
    }

    /// 学习本入口的数量文案：0 显示「暂无」，满 1 万用「万」缩写，单位字符间插入 word joiner 防止被拆行。
    private func libraryCountText(_ count: Int, unit: String?) -> String {
        guard count > 0 else { return "暂无" }
        let value = count >= 10_000 ? String(format: "%.1f万", Double(count) / 10_000) : "\(count)"
        guard let unit, !unit.isEmpty else { return value }
        let unbreakableUnit = unit.map { String($0) }.joined(separator: "\u{2060}")
        return "\(value) \(unbreakableUnit)"
    }

    /// 无障碍朗读使用真实数量，不读缩写。
    private func libraryAccessibilityLabel(title: String, count: Int?, unit: String?) -> String {
        guard let count else { return title }
        guard count > 0 else { return "\(title)，暂无" }
        if let unit, !unit.isEmpty { return "\(title)，\(count) \(unit)" }
        return "\(title)，\(count)"
    }

    // MARK: - Sheets

    @ViewBuilder
    private func sheetContent(for item: HomeSheet) -> some View {
        switch item {
        case .settings:
            SettingsView()
        case .wordbook:
            WordbookView()
        case .grammarBook:
            GrammarBookView()
        case .wrongBook:
            WrongBookView(kind: .wrong)
        case .favoriteBook:
            WrongBookView(kind: .favorite)
        case .notes:
            NotesListView()
        case .search:
            StudySearchView()
        case .stats:
            StatsView()
        case .examRecords:
            ExamRecordsView()
        case .kana:
            KanaTableView()
        case .sentence:
            SentenceAnalysisView()
        }
    }
}


private extension View {
    /// 首页固定页头里的 44pt 圆形设置按钮；iOS 26+ 使用系统液态玻璃，旧系统退回卡片语义底色。
    @ViewBuilder
    func homeHeaderGlassCircle(diameter: CGFloat) -> some View {
        if #available(iOS 26.0, *) {
            self
                .padding(16)
                .glassEffect(.regular.interactive(), in: InsetCircle(diameter: diameter))
                .frame(width: diameter, height: diameter)
                .contentShape(Circle())
        } else {
            self
                .background(Circle().fill(Color.card))
                .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        }
    }
}
