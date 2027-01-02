import SwiftUI

/// 随记标签候选：来自其他随记已用过的标签，带使用次数与最近使用时间。
struct NoteTagSuggestion: Identifiable, Hashable {
    let name: String
    let count: Int
    let lastUsed: Date

    var id: String { name.lowercased() }
}

/// 随记标签面板：已选标签 chips、输入框、最近使用与候选列表。
/// 只编辑 `[String]` 标签数组；规范化、保存与同步仍沿用
/// `AppStore.normalizedNoteTags` 与 `NoteEditorView.customTagsText`。
struct NoteTagEditorView: View {
    @Binding var tags: [String]
    let suggestions: [NoteTagSuggestion]

    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var notice: String?
    // 仅 iPad 使用：默认 large 大面板，可下拉到 medium。
    @State private var ipadDetent: PresentationDetent = .large
    @FocusState private var inputFocused: Bool

    private enum SuggestionRow: Identifiable {
        case existing(NoteTagSuggestion)
        case new(String)

        var id: String {
            switch self {
            case .existing(let suggestion): return "existing:\(suggestion.id)"
            case .new(let token): return "new:\(token.lowercased())"
            }
        }
    }

    /// 按设备形态而非窗口宽度区分：iPad 分屏时 horizontalSizeClass 可能是 .compact，
    /// 若据此判成 iPhone 会退回底部半高 sheet；此处要的是「iPad 始终用大面板」。
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    // MARK: - 计算属性

    private var trimmedDraft: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var draftTokens: [String] {
        AppStore.normalizedNoteTags([draft])
    }

    private var isFull: Bool {
        tags.count >= AppStore.noteTagLimit
    }

    private var inputPlaceholder: String {
        isFull ? "已达 \(AppStore.noteTagLimit) 个上限" : "输入标签，回车添加"
    }

    private var recent: [NoteTagSuggestion] {
        Array(
            suggestions
                .filter { !contains(tag: $0.name) }
                .sorted { $0.lastUsed > $1.lastUsed }
                .prefix(8)
        )
    }

    private var allSorted: [NoteTagSuggestion] {
        suggestions
            .filter { !contains(tag: $0.name) }
            .sorted { a, b in
                if a.count != b.count { return a.count > b.count }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
    }

    private var matches: [NoteTagSuggestion] {
        let query = trimmedDraft.lowercased()
        guard !query.isEmpty else { return [] }
        return allSorted
            .filter { $0.name.lowercased().contains(query) }
            .sorted { a, b in
                let aPrefix = a.name.lowercased().hasPrefix(query)
                let bPrefix = b.name.lowercased().hasPrefix(query)
                if aPrefix != bPrefix { return aPrefix }
                if a.count != b.count { return a.count > b.count }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
    }

    private var newDraftTokens: [String] {
        let existingNames = Set(suggestions.map { $0.name.lowercased() })
        return draftTokens.filter { token in
            !contains(tag: token) && !existingNames.contains(token.lowercased())
        }
    }

    private var matchingRows: [SuggestionRow] {
        matches.map { SuggestionRow.existing($0) } + newDraftTokens.map { SuggestionRow.new($0) }
    }

    private var containedDraftToken: String? {
        draftTokens.first { contains(tag: $0) }
    }

    // MARK: - 视图

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    selectedSection
                    inputSection
                    suggestionSection
                    rulesFooter
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppBackground())
            .navigationTitle("标签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { finish() }
                }
            }
        }
        // presentation 修饰器必须挂在 sheet 根视图（NavigationStack 外）才会首帧生效；
        // 挂在 NavigationStack 内部会经 preference 冒泡延迟一帧应用 detents，触发「先 large 再缩到 medium」。
        // iPhone 用静态单档位 .medium（不带 selection 绑定），从底部一次到位；
        // iPad 屏幕高、medium 偏矮，默认 large 大面板并保留下拉到 medium 的能力。
        .modifier(TagSheetDetents(isPad: isPad, ipadDetent: $ipadDetent))
        .presentationDragIndicator(.visible)
        // iOS 26 非全高 sheet 使用 Liquid Glass 底材，底部安全区会透出灰色；显式铺成页面底色保持一致。
        .presentationBackground(Color(.systemGroupedBackground))
        // 下滑关闭等不经过「完成」按钮的场景，也先提交输入框里的草稿标签。
        .onDisappear { commitDraft() }
    }

    @ViewBuilder
    private var selectedSection: some View {
        if !tags.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("已选标签")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.secondary)
                    Spacer(minLength: 8)
                    Text("\(tags.count)/\(AppStore.noteTagLimit)")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundColor(isFull ? Color.brandAccent : Color.secondary)
                }
                NoteTagFlowLayout(spacing: 8) {
                    ForEach(tags, id: \.self) { tag in
                        selectedChip(tag)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.card)
            )
        }
    }

    private func selectedChip(_ tag: String) -> some View {
        Button {
            remove(tag)
        } label: {
            HStack(spacing: 5) {
                Text("#\(tag)")
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundColor(.brandAccent)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.brandAccent.opacity(0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("移除 #\(tag)")
    }

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "number")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)
                TextField(inputPlaceholder, text: $draft)
                    .font(.system(size: 15))
                    .foregroundColor(.primary)
                    .textFieldStyle(.plain)
                    .focused($inputFocused)
                    .submitLabel(.done)
                    .disabled(isFull)
                    .onSubmit { commitDraft() }
                if !draft.isEmpty {
                    Button {
                        draft = ""
                        notice = nil
                        inputFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空输入")
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 42)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.softFill)
            )
            .onChange(of: draft) { _, newValue in
                handleDraftChange(newValue)
            }

            if let notice {
                Text(notice)
                    .font(.system(size: 12))
                    .foregroundColor(.brandAccent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var suggestionSection: some View {
        if trimmedDraft.isEmpty {
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    sectionHeader("最近使用")
                    NoteTagFlowLayout(spacing: 8) {
                        ForEach(recent) { suggestion in
                            Button {
                                add(suggestion.name)
                            } label: {
                                suggestionChip(suggestion.name)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("添加 #\(suggestion.name)")
                        }
                    }
                }
            }
            if !allSorted.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    sectionHeader("所有标签")
                    VStack(spacing: 0) {
                        ForEach(Array(allSorted.enumerated()), id: \.element.id) { index, suggestion in
                            if index > 0 {
                                Divider().padding(.leading, 2)
                            }
                            suggestionRow(suggestion)
                        }
                    }
                    .padding(.horizontal, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.card)
                    )
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                sectionHeader("匹配标签")
                if matchingRows.isEmpty {
                    if let duplicate = containedDraftToken {
                        Text("#\(duplicate) 已经添加过了")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .padding(.vertical, 4)
                    }
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(matchingRows.enumerated()), id: \.element.id) { index, row in
                            if index > 0 {
                                Divider().padding(.leading, 2)
                            }
                            switch row {
                            case .existing(let suggestion):
                                suggestionRow(suggestion)
                            case .new(let token):
                                newTagRow(token)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.card)
                    )
                }
            }
        }
    }

    private func suggestionRow(_ suggestion: NoteTagSuggestion) -> some View {
        Button {
            add(suggestion.name)
            if !draft.isEmpty { draft = "" }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle")
                    .font(.system(size: 15))
                    .foregroundColor(.brandAccent)
                Text("#\(suggestion.name)")
                    .font(.system(size: 15))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(suggestion.count) 次")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("添加 #\(suggestion.name)，已使用 \(suggestion.count) 次")
    }

    private func newTagRow(_ token: String) -> some View {
        Button {
            add(token)
            if !draft.isEmpty { draft = "" }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 15))
                    .foregroundColor(.brandAccent)
                Text("新建 #\(token)")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("新标签")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("新建标签 #\(token)")
    }

    private func suggestionChip(_ name: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "plus")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.secondary)
            Text("#\(name)")
                .font(.system(size: 14))
                .foregroundColor(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Capsule().fill(Color.softFill))
        .contentShape(Capsule())
    }

    private var rulesFooter: some View {
        Text("回车添加；空格、逗号、顿号可分隔多个，最多 \(AppStore.noteTagLimit) 个，每个最多 \(AppStore.noteTagLengthLimit) 字。")
            .font(.system(size: 12))
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(.secondary)
    }

    // MARK: - 标签操作

    private func contains(tag: String) -> Bool {
        tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    /// 新增标签时优先沿用已有标签的原始大小写，避免出现仅大小写不同的重复标签。
    private func canonicalName(for token: String) -> String {
        if let existed = suggestions.first(where: { $0.name.caseInsensitiveCompare(token) == .orderedSame }) {
            return existed.name
        }
        if let selected = tags.first(where: { $0.caseInsensitiveCompare(token) == .orderedSame }) {
            return selected
        }
        return token
    }

    private func add(_ raw: String) {
        guard let token = AppStore.normalizedNoteTags([raw]).first else { return }
        let name = canonicalName(for: token)
        if contains(tag: name) {
            notice = "#\(name) 已经添加过了"
            return
        }
        guard tags.count < AppStore.noteTagLimit else {
            notice = "最多添加 \(AppStore.noteTagLimit) 个标签"
            return
        }
        tags.append(name)
        notice = nil
        ToolHaptic.tap()
    }

    /// 点「完成」时先提交输入框草稿，只有草稿全部处理完才关闭，避免达到上限时提示看不到且草稿丢失。
    private func finish() {
        if commitDraft() {
            dismiss()
        }
    }

    /// 提交输入框草稿；返回 false 表示仍有因达到上限未加入的标签，调用方应留在当前页面。
    @discardableResult
    private func commitDraft() -> Bool {
        let tokens = draftTokens
        guard !tokens.isEmpty else {
            draft = ""
            return true
        }
        var nextTags = tags
        var duplicates: [String] = []
        var overflow: [String] = []
        for (index, token) in tokens.enumerated() {
            let name = canonicalName(for: token)
            if nextTags.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                duplicates.append(name)
                continue
            }
            guard nextTags.count < AppStore.noteTagLimit else {
                overflow = Array(tokens[index...])
                break
            }
            nextTags.append(name)
        }
        if nextTags != tags {
            tags = nextTags
        }
        draft = overflow.joined(separator: " ")
        if !overflow.isEmpty {
            notice = "最多添加 \(AppStore.noteTagLimit) 个标签"
            return false
        }
        if let duplicate = duplicates.first {
            notice = "#\(duplicate) 已经添加过了"
        } else {
            notice = nil
            ToolHaptic.tap()
        }
        return true
    }

    private func remove(_ tag: String) {
        tags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
        notice = nil
        ToolHaptic.tap()
    }

    /// 逗号、顿号、换行即时提交；空格不即时提交，避免与中文输入法选字冲突。
    private func handleDraftChange(_ value: String) {
        if !value.isEmpty, notice != nil {
            notice = nil
        }
        guard value.contains(where: { ",，、\n".contains($0) }) else { return }
        commitDraft()
    }
}

/// 标签 chips 自动换行布局。
private struct NoteTagFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var rowWidth: CGFloat = 0
        var widestRow: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                widestRow = max(widestRow, rowWidth)
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
                rowWidth = 0
            }
            rowWidth = x + size.width
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        widestRow = max(widestRow, rowWidth)
        let height = subviews.isEmpty ? 0 : y + rowHeight
        let width = maxWidth.isFinite ? maxWidth : widestRow
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// 标签弹窗档位：iPhone 用静态单档位 .medium（无 selection 绑定，避免 iOS 26 首帧先 large 再收缩）；
/// iPad 默认 large 大面板并保留下拉到 medium。须挂在 sheet 根视图上才能首帧生效。
private struct TagSheetDetents: ViewModifier {
    let isPad: Bool
    @Binding var ipadDetent: PresentationDetent

    func body(content: Content) -> some View {
        if isPad {
            // 仅 iPad 保留 selection 绑定：目标档位就是默认的 .large，不存在「先 large 再缩到 medium」，
            // 因此不会触发 iPhone 上那个问题；切勿把这个带 selection 的重载推广到 iPhone。
            content.presentationDetents([.medium, .large], selection: $ipadDetent)
        } else {
            content.presentationDetents([.medium])
        }
    }
}
