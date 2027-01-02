import SwiftUI
import Combine

/// 个人笔记编辑器：新增笔记直接进入编辑；已有笔记有文字时默认进入 Markdown 只读预览，
/// 纯手写或空笔记直接进入编辑。编辑状态统一管理 Markdown 文字与 Apple Pencil 手写两种输入，
/// 离开页面或点「完成」自动保存；文字与手写都为空时删除笔记。
struct NoteEditorView: View {
    /// 手写工具栏统一控件高度：搜索图标与标签、纸张、页数胶囊同高，避免首次落笔时标题栏增高导致画布抖动。
    private static let headerControlHeight: CGFloat = 28
    /// 标签胶囊最大宽度：展示尽可能多的标签，同时避免大屏被无限拉长。
    private static let tagFieldMaxWidth: CGFloat = 420
    /// 手写工具栏完整展开所需的最小页面宽度：窄分屏、小窗口或 iPhone 一律收进单个工具图标。
    private static let inlineInkToolsMinWidth: CGFloat = 700

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }
    /// 按实际可用宽度决定手写工具栏展开还是折叠，不再只看 size class。
    private var usesInlineInkTools: Bool { editorHeaderWidth >= Self.inlineInkToolsMinWidth }

    let noteKey: String
    let title: String
    let subtitle: String?
    /// 从题目卡片进入时带入当前选择的选项，供上下文标出作答。
    let selectedOverride: Int?
    /// 由 NavigationLink 推入时由外层 NavigationStack 提供导航栏，避免嵌套 NavigationStack。
    let embeddedInNavigation: Bool

    @State private var text: String
    @State private var customTitle: String
    @State private var customTagsText: String
    @State private var paperStyle: NotePaperStyle
    @State private var paperDensity: NotePaperDensity
    @State private var isPinned: Bool
    @StateObject private var ink: NoteInkStore
    @StateObject private var markdownController = MarkdownTextController()
    @State private var exportFile: NoteExportFile?
    /// 本机缺少试卷缓存时自动从 R2 补全，成功后发布 revision 驱动这里重算题目上下文。
    @ObservedObject private var noteContextLoader = NoteContextLoader.shared
    /// 顶层只有预览 / 编辑两种状态；编辑时再选择文字或手写输入。
    @State private var isEditing: Bool
    @State private var editMode: NoteEditMode
    @State private var showHandwritingSearch: Bool
    @State private var handwritingSearchQuery: String
    @State private var handwritingMatchIndex = 0
    @State private var showDeleteConfirm = false
    @State private var showRemoteDeletedNotice = false
    @State private var showClearInkConfirm = false
    @State private var showHandwritingCorrection = false
    @State private var showTagEditor = false
    @State private var isDeleted = false
    /// 当前编辑器是否已经有落盘过的笔记实体，只有它才可能被另一台设备删除。
    @State private var hadPersistedNote: Bool
    /// 本机主动清空内容导致条目自动删除，不应误报为远端删除。
    @State private var locallyClearedEmptyNote = false
    @FocusState private var titleFocused: Bool
    /// 是否有尚未保存到 AppStore 的本地修改，用于防抖自动保存与避免覆盖远端新内容。
    @State private var hasLocalEdits = false
    @State private var lastSavedText: String
    @State private var lastSavedTitle: String
    @State private var lastSavedTagsText: String
    @State private var lastSavedPinned: Bool
    @State private var lastSavedPaperStyle: NotePaperStyle
    @State private var lastSavedPaperDensity: NotePaperDensity
    @State private var contextExpanded = false
    @State private var showContextMaterial = false
    @State private var showContextAnalysis = false
    /// 题目上下文内容的实际高度：用来把展开区限制在可用高度内并改为内部滚动，顶部「收起」始终固定可见。
    @State private var contextContentHeight: CGFloat = 0
    @State private var showAudioScript = false
    @State private var clipPlayer = ExamAudioPlayer()
    @State private var editorHeaderWidth: CGFloat = 0
    // 片段缓存只在 ExamClipPlayerView 内部观察，这里仅传引用。
    private var clipCache: ExamClipCache { ExamClipCache.shared }

    init(
        noteKey: String,
        title: String,
        subtitle: String? = nil,
        initialText: String = "",
        initialInkData: Data = Data(),
        initialTitle: String = "",
        initialTags: [String] = [],
        initialPinned: Bool = false,
        initialPaperStyle: NotePaperStyle = .blank,
        initialPaperDensity: NotePaperDensity = .standard,
        initialHandwritingPageCount: Int = 1,
        initialHandwritingPageHeight: Double? = nil,
        initialHandwritingSearchQuery: String = "",
        selectedOverride: Int? = nil,
        embeddedInNavigation: Bool = false
    ) {
        self.noteKey = noteKey
        self.title = title
        self.subtitle = subtitle
        self.selectedOverride = selectedOverride
        self.embeddedInNavigation = embeddedInNavigation
        let hasText = !initialText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let normalizedInk = NoteInkStore.normalizedInkData(initialInkData)
        let hasInk = !normalizedInk.isEmpty
        let searchQuery = initialHandwritingSearchQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let hasHandwritingSearch = hasInk && !searchQuery.isEmpty
        let initiallyHasNote = hasText || hasInk
            || !initialTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        _hadPersistedNote = State(initialValue: initiallyHasNote)
        _text = State(initialValue: initialText)
        _customTitle = State(initialValue: initialTitle)
        _customTagsText = State(initialValue: initialTags.joined(separator: " "))
        _lastSavedText = State(initialValue: initialText)
        _lastSavedTitle = State(initialValue: initialTitle)
        _lastSavedTagsText = State(initialValue: initialTags.joined(separator: " "))
        _lastSavedPinned = State(initialValue: initialPinned)
        _lastSavedPaperStyle = State(initialValue: initialPaperStyle)
        _lastSavedPaperDensity = State(initialValue: initialPaperDensity)
        _paperStyle = State(initialValue: initialPaperStyle)
        _paperDensity = State(initialValue: initialPaperDensity)
        _isPinned = State(initialValue: initialPinned)
        _ink = StateObject(wrappedValue: NoteInkStore(
            data: normalizedInk,
            pageCount: hasInk ? initialHandwritingPageCount : 1,
            pageHeight: hasInk ? initialHandwritingPageHeight : nil
        ))
        // 从手写搜索结果进入时直接定位到手写模式；否则沿用文字优先、纯手写直接编辑的规则。
        _isEditing = State(initialValue: hasHandwritingSearch || !hasText)
        _editMode = State(initialValue: hasHandwritingSearch ? .ink : (hasInk && !hasText ? .ink : .text))
        _showHandwritingSearch = State(initialValue: hasHandwritingSearch)
        _handwritingSearchQuery = State(initialValue: hasHandwritingSearch ? searchQuery : "")
    }

    private var isCustomNote: Bool {
        NoteKey.isCustom(noteKey)
    }

    private var cleanCustomTitle: String {
        customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var parsedTags: [String] {
        AppStore.normalizedNoteTags([customTagsText])
    }

    /// 标签面板直接读写 `customTagsText`，保存、自动保存与云端同步逻辑保持不变。
    private var tagBinding: Binding<[String]> {
        Binding(
            get: { parsedTags },
            set: { newTags in
                let text = AppStore.normalizedNoteTags(newTags).joined(separator: " ")
                if text != customTagsText { customTagsText = text }
            }
        )
    }

    /// 其他随记用过的标签，按使用次数与最近使用时间排；供标签面板的「最近使用 / 所有标签 / 输入匹配」使用。
    private var tagSuggestions: [NoteTagSuggestion] {
        var buckets: [String: (name: String, count: Int, lastUsed: Date)] = [:]
        for (key, note) in store.state.notes ?? [:] where NoteKey.isCustom(key) && key != noteKey {
            for tag in note.effectiveTags {
                let folded = tag.lowercased()
                if let existing = buckets[folded] {
                    buckets[folded] = (existing.name, existing.count + 1, max(existing.lastUsed, note.updatedAt))
                } else {
                    buckets[folded] = (tag, 1, note.updatedAt)
                }
            }
        }
        return buckets.values.map { NoteTagSuggestion(name: $0.name, count: $0.count, lastUsed: $0.lastUsed) }
    }

    /// 没有本地修改时，编辑页状态的规范化签名；用于判断远端刷新和元数据防抖保存是否需要执行。
    private func metadataSignature(
        title: String,
        tags: String,
        pinned: Bool,
        paperStyle: NotePaperStyle,
        paperDensity: NotePaperDensity
    ) -> String {
        "\(title)|\(tags)|\(pinned ? 1 : 0)|\(paperStyle.rawValue)|\(paperDensity.rawValue)"
    }

    private var currentMetadataSignature: String {
        metadataSignature(
            title: customTitle,
            tags: customTagsText,
            pinned: isPinned,
            paperStyle: paperStyle,
            paperDensity: paperDensity
        )
    }

    private var savedMetadataSignature: String {
        metadataSignature(
            title: lastSavedTitle,
            tags: lastSavedTagsText,
            pinned: lastSavedPinned,
            paperStyle: lastSavedPaperStyle,
            paperDensity: lastSavedPaperDensity
        )
    }

    private var hasTextContent: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasAnyContent: Bool {
        hasTextContent || !ink.isEmpty || (isCustomNote && !cleanCustomTitle.isEmpty)
    }

    private var questionContext: ExamNoteContext? {
        guard !isCustomNote else { return nil }
        return ExamNoteResolver.resolveContext(
            noteKey: noteKey,
            store: store,
            selectedOverride: selectedOverride
        )
    }

    private var displayTitle: String {
        if isCustomNote {
            let clean = UserNote.normalizedTitle(customTitle)
            if !clean.isEmpty { return clean }
            return autoTitle
        }
        if let ctx = questionContext {
            return ctx.questionNumber.map { "\(ctx.examTitle) · 第 \($0) 题" } ?? ctx.examTitle
        }
        return title
    }

    /// 自动标题使用的手写识别文本：墨迹刚修改时当前结果会暂存到基线并清空，
    /// 继续沿用基线可以避免每次落笔都让标题提示和按钮闪一下，等新识别结果回来再替换。
    private var handwritingTitleOCRText: String? {
        let note = store.state.notes?[noteKey]
        return note?.handwritingOCRText ?? note?.handwritingOCRBaselineText
    }

    /// 标题为空时实际显示的自动标题：正文首行 → 手写识别文本首行 →「手写笔记 · 月日」→「未命名笔记」。
    private var autoTitle: String {
        let stored = store.state.notes?[noteKey]
        return UserNote.autoTitle(
            content: text,
            handwritingOCRText: handwritingTitleOCRText,
            hasInk: stored?.hasInk == true || !ink.isEmpty,
            createdAt: stored?.createdAt ?? Date()
        )
    }

    /// 可写进标题的自动标题候选（正文首行或手写识别首行）；只有「未命名笔记」这类兜底时返回 nil。
    private var autoTitleCandidate: String? {
        if let fromContent = UserNote.derivedTitleCandidate(from: text) { return fromContent }
        if let ocr = handwritingTitleOCRText,
           let fromOCR = UserNote.derivedTitleCandidate(from: ocr) {
            return fromOCR
        }
        return nil
    }

    private var titlePlaceholder: String {
        if let candidate = autoTitleCandidate { return "自动标题：\(candidate)" }
        return "标题（可选）"
    }

    /// 非随记的单词笔记：按 `word:<id>` 从任一内置词库取回完整词条。
    private var wordReference: VocabWord? {
        let key = NoteKey.baseKey(noteKey)
        guard !isCustomNote, key.hasPrefix("word:") else { return nil }
        return store.word(String(key.dropFirst("word:".count)))
    }

    /// 非随记的语法笔记：按 `grammar:<id>` 从任一内置语法库取回完整语法点。
    private var grammarReference: GrammarPoint? {
        let key = NoteKey.baseKey(noteKey)
        guard !isCustomNote, key.hasPrefix("grammar:") else { return nil }
        return GrammarStore.shared.pointInAnyLibrary(String(key.dropFirst("grammar:".count)))
    }

    private var displaySubtitle: String? {
        if isCustomNote {
            let tags = parsedTags
            return tags.isEmpty ? nil : tags.map { "#\($0)" }.joined(separator: " ")
        }
        if let word = wordReference {
            return store.meaning(for: word)
        }
        if let point = grammarReference {
            return store.grammarMeaning(for: point)
        }
        if let ctx = questionContext {
            let parts = [ctx.examTag.map { "JLPT \($0)" }, ctx.categoryTitle]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
            if !parts.isEmpty { return parts.joined(separator: " · ") }
        }
        return subtitle
    }

    var body: some View {
        Group {
            if embeddedInNavigation {
                content
            } else {
                NavigationStack { content }
            }
        }
        .onDisappear {
            save()
            clipPlayer.stop()
        }
        .task(id: noteKey) {
            HandwritingOCRService.shared.scheduleRecognition(for: noteKey, store: store)
            guard !isCustomNote else { return }
            noteContextLoader.prepare(noteKey: noteKey, store: store)
        }
        .presentationDragIndicator(.visible)
        .onChange(of: text) { _, newValue in
            if newValue != lastSavedText { hasLocalEdits = true }
        }
        .onChange(of: customTitle) { _, newValue in
            if newValue != lastSavedTitle { hasLocalEdits = true }
        }
        .onChange(of: customTagsText) { _, newValue in
            if newValue != lastSavedTagsText { hasLocalEdits = true }
        }
        .onChange(of: isPinned) { _, newValue in
            if newValue != lastSavedPinned { hasLocalEdits = true }
        }
        .onChange(of: paperStyle) { _, newValue in
            if newValue != lastSavedPaperStyle { hasLocalEdits = true }
        }
        .onChange(of: paperDensity) { _, newValue in
            if newValue != lastSavedPaperDensity { hasLocalEdits = true }
        }
        .onReceive(ink.didChange) { _ in
            hasLocalEdits = true
        }
        // 文字停顿 0.7 秒自动保存，避免平板上还在编辑页时远端只看到上一次较短的旧版本。
        .task(id: text) {
            guard isEditing, text != lastSavedText else { return }
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled, hasLocalEdits else { return }
            save()
        }
        // 标题、标签、置顶与纸张设置同样防抖自动保存；不再只有在退出或进后台时才落盘。
        .task(id: currentMetadataSignature) {
            guard isEditing, currentMetadataSignature != savedMetadataSignature else { return }
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled, hasLocalEdits else { return }
            save()
        }
        // 手写落笔或新增页后同样防抖自动保存；didChange 不经过 @Published，不会每次抬笔都重绘整页。
        .onReceive(ink.didChange.debounce(for: .milliseconds(1200), scheduler: DispatchQueue.main)) { _ in
            guard isEditing, hasLocalEdits else { return }
            save()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            save()
            store.saveNow(notifySync: false)
            SyncService.shared.handleBackground()
        }
        // 编辑过程中收到云端远端更新：本地没有未保存修改时刷新页面，避免把旧内容写回覆盖新版本。
        // 墨迹、页数与纸张状态也必须一起刷新；否则用户随后只改文字也会把旧墨迹整篇写回。
        .onChange(of: store.state.notes?[noteKey]) { _, note in
            handleRemoteNoteChange(note)
        }
        .onChange(of: handwritingSearchQuery) { _, _ in
            handwritingMatchIndex = 0
        }
        .onChange(of: handwritingSearchMatches.count) { _, count in
            if count == 0 {
                handwritingMatchIndex = 0
            } else if handwritingMatchIndex >= count {
                handwritingMatchIndex = count - 1
            }
        }
    }

    private var content: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                if let ctx = questionContext {
                    questionContextCard(ctx, maxContentHeight: contextMaxHeight(for: geo.size.height))
                } else if let word = wordReference {
                    WordNoteReferenceCard(
                        word: word,
                        meaning: store.meaning(for: word),
                        maxContentHeight: contextMaxHeight(for: geo.size.height)
                    )
                } else if let point = grammarReference {
                    GrammarNoteReferenceCard(
                        point: point,
                        meaningOverride: store.state.grammarStates?[point.id]?.meaningOverride,
                        maxContentHeight: contextMaxHeight(for: geo.size.height)
                    )
                }
                editorArea
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppBackground())
        .navigationTitle(isCustomNote ? "随记" : "笔记本")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if isEditing {
                    if hasTextContent {
                        Button("预览") {
                            // 切到预览前同步最新墨迹，避免刚写的最后一笔还没被防抖任务落盘。
                            ink.syncFromCanvas()
                            isEditing = false
                        }
                    }
                } else {
                    Button("编辑") {
                        isEditing = true
                    }
                }
                Button("完成") {
                    save()
                    dismiss()
                }
                if hasAnyContent || store.hasNote(for: noteKey) {
                    Menu {
                        if isCustomNote {
                            Button {
                                isPinned.toggle()
                                ToolHaptic.tap()
                            } label: {
                                Label(isPinned ? "取消置顶" : "置顶", systemImage: isPinned ? "pin.slash" : "pin")
                            }
                        }
                        Button {
                            exportMarkdown()
                        } label: {
                            Label("分享 Markdown", systemImage: "doc.text")
                        }
                        Button {
                            exportPDF()
                        } label: {
                            Label("分享 PDF", systemImage: "doc.richtext")
                        }
                        if !ink.isEmpty {
                            Button {
                                showHandwritingCorrection = true
                            } label: {
                                Label("校正手写识别", systemImage: "character.cursor.ibeam")
                            }
                        }
                        if !ink.isEmpty {
                            Button(role: .destructive) {
                                showClearInkConfirm = true
                            } label: {
                                Label("清空手写", systemImage: "eraser")
                            }
                        }
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("删除笔记", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("更多")
                }
            }
        }
        .safeAreaInset(edge: .top) {
            editorHeader
        }
        .alert("清空手写", isPresented: $showClearInkConfirm) {
            Button("清空", role: .destructive) {
                ink.clear()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清除这条笔记里的全部手写笔迹，文字不受影响。")
        }
        .alert("删除笔记", isPresented: $showDeleteConfirm) {
            Button("删除", role: .destructive) {
                deleteNote()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后不可恢复。")
        }
        .alert("笔记已在另一台设备删除", isPresented: $showRemoteDeletedNotice) {
            Button("知道了", role: .cancel) {
                dismiss()
            }
        } message: {
            Text("这篇笔记已在其他设备上删除，当前改动不会保存。")
        }
        .sheet(item: $exportFile) { file in
            NoteShareSheet(items: [file.url])
        }
        .sheet(isPresented: $showHandwritingCorrection) {
            HandwritingOCRCorrectionSheet(noteKey: noteKey)
        }
        .sheet(isPresented: $showTagEditor) {
            NoteTagEditorView(tags: tagBinding, suggestions: tagSuggestions)
        }
    }

    /// 题目上下文最多占可用高度的 42%（下限 180、上限 420），长听力原文 / 材料只在卡片内部滚动。
    private func contextMaxHeight(for availableHeight: CGFloat) -> CGFloat {
        min(max(availableHeight * 0.42, 180), 420)
    }

    @ViewBuilder
    private var editorArea: some View {
        if !isEditing {
            notePreview
        } else if editMode == .ink {
            inkCanvas
        } else {
            VStack(spacing: 0) {
                MarkdownFormattingBar(controller: markdownController)
                MarkdownTextEditor(text: $text, controller: markdownController)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// 只读排版预览：仅渲染 Markdown 文字；手写保持在已支持缩放的手写编辑态查看。
    private var notePreview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if hasTextContent {
                    MarkdownContentView(source: text, onToggleTask: toggleTaskInPreview)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(isCustomNote ? "（暂无正文）" : "（暂无笔记）")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                }
                if !ink.isEmpty {
                    handwritingPreviewEntry
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 预览里不铺开不可缩放的手写长图，只给出回到手写编辑态的入口。
    private var handwritingPreviewEntry: some View {
        Button {
            editMode = .ink
            isEditing = true
            ToolHaptic.tap()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "pencil.tip")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.brandAccent)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.brandAccent.opacity(0.12)))
                Text("含手写内容")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.softFill)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("查看手写内容")
        .accessibilityHint("切回手写编辑模式，可缩放与翻页查看")
    }

    private var tagSummary: String {
        guard !parsedTags.isEmpty else { return "标签" }
        return parsedTags.map { "#\($0)" }.joined(separator: " ")
    }

    private var tagField: some View {
        Button {
            ToolHaptic.tap()
            showTagEditor = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "tag")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(parsedTags.isEmpty ? Color.secondary : Color.brandAccent)
                Text(tagSummary)
                    .font(.system(size: 12))
                    .foregroundColor(parsedTags.isEmpty ? Color.secondary : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 9)
            .frame(minWidth: 92, maxWidth: Self.tagFieldMaxWidth, minHeight: Self.headerControlHeight, maxHeight: Self.headerControlHeight, alignment: .leading)
            .background(Capsule().fill(Color.softFill))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(parsedTags.isEmpty ? "添加标签" : "标签：\(parsedTags.joined(separator: "、"))")
        .accessibilityHint("打开标签面板")
    }

    private var editorHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isCustomNote && isEditing {
                customTitleRow
            } else {
                displayHeaderRow
            }
            if isEditing && isCustomNote {
                HStack(spacing: 8) {
                    tagField
                        // 先按内容（上限 tagFieldMaxWidth）给标签胶囊分配宽度，Spacer 只吃剩余空间。
                        .layoutPriority(1)
                    Spacer(minLength: 8)
                    editModeControls
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(2)
                }
            }
            if isEditing && editMode == .ink && showHandwritingSearch {
                handwritingSearchBar
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppBackground())
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: EditorHeaderWidthKey.self, value: proxy.size.width)
            }
        )
        .onPreferenceChange(EditorHeaderWidthKey.self) { width in
            if abs(width - editorHeaderWidth) > 0.5 {
                editorHeaderWidth = width
            }
        }
        // 标题、标签等头部信息与下方正文之间加分隔线，层次更清楚。
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    /// 编辑方式切换与其左侧的手写工具：宽度不足时收成单个工具图标，避免控件被压缩截断。
    private var editModeControls: some View {
        HStack(spacing: 8) {
            if isEditing && editMode == .ink {
                if usesInlineInkTools {
                    HStack(spacing: 8) { inkTools }
                } else {
                    inkToolsMenu
                }
            }
            editModePicker
        }
    }

    /// 非编辑态或关联笔记的标题行：显示标题（+ 标签副标题），右侧为编辑方式或预览标记。
    private var displayHeaderRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if isCustomNote && isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 11))
                            .foregroundColor(.brandAccent)
                            .accessibilityLabel("已置顶")
                    }
                    Text(displayTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                }
                if let subtitle = displaySubtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isEditing {
                editModeControls
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
            } else {
                Text("Markdown 预览")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.softFill))
                    .accessibilityLabel("Markdown 排版预览，只读")
            }
        }
    }

    /// 随记编辑态的标题行：独占一整行；占位提示显示自动标题，非空时可一键清空，空标题且正文有内容时可一键填入首行。
    private var customTitleRow: some View {
        HStack(alignment: .center, spacing: 8) {
            TextField(titlePlaceholder, text: $customTitle)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.primary)
                .textFieldStyle(.plain)
                .submitLabel(.done)
                .lineLimit(1)
                .focused($titleFocused)
                .onSubmit { commitTitleEditing() }
                .onChange(of: customTitle) { _, newValue in
                    handleTitleChange(newValue)
                }
                .accessibilityLabel("笔记标题")
                .accessibilityHint("留空时自动使用正文首行作标题")
            if !customTitle.isEmpty {
                Button {
                    customTitle = ""
                    titleFocused = true
                    ToolHaptic.tap()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空标题")
                .accessibilityHint("清空后使用自动标题")
            } else if let candidate = autoTitleCandidate {
                let fromContent = UserNote.derivedTitleCandidate(from: text) != nil
                Button {
                    adoptAutoTitle(candidate)
                } label: {
                    Text(fromContent ? "用首行" : "用识别文本")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.brandAccent)
                        .padding(.horizontal, 9)
                        .frame(height: Self.headerControlHeight)
                        .background(Capsule().fill(Color.brandAccent.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(fromContent ? "用正文首行作标题" : "用手写识别文本作标题")
                .accessibilityHint("把自动标题填入标题输入框，之后仍可修改")
            }
        }
        .frame(minHeight: Self.headerControlHeight)
        .onChange(of: titleFocused) { _, focused in
            if !focused { commitTitleEditing() }
        }
    }

    private var editModePicker: some View {
        Picker("编辑方式", selection: $editMode) {
            ForEach(NoteEditMode.allCases) { item in
                Text(item.title).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .frame(width: 124)
    }

    /// iPhone 手写模式的折叠工具菜单：搜索手写内容、纸张样式、页码与加页统一收进一个图标。
    private var inkToolsMenu: some View {
        Menu {
            if !ink.isEmpty {
                Button {
                    showHandwritingSearch.toggle()
                    if !showHandwritingSearch {
                        handwritingSearchQuery = ""
                    }
                    ToolHaptic.tap()
                } label: {
                    Label(showHandwritingSearch ? "关闭手写搜索" : "搜索手写内容", systemImage: "magnifyingglass")
                }
            }
            Menu {
                Section("纸张") {
                    ForEach(NotePaperStyle.allCases) { style in
                        Button {
                            paperStyle = style
                            ToolHaptic.tap()
                        } label: {
                            if style == paperStyle {
                                Label(style.title, systemImage: "checkmark")
                            } else {
                                Label(style.title, systemImage: style.systemImage)
                            }
                        }
                    }
                }
                if paperStyle != .blank {
                    Section("线距") {
                        ForEach(NotePaperDensity.allCases) { density in
                            Button {
                                paperDensity = density
                                ToolHaptic.tap()
                            } label: {
                                if density == paperDensity {
                                    Label(density.title, systemImage: "checkmark")
                                } else {
                                    Text(density.title)
                                }
                            }
                        }
                    }
                }
            } label: {
                Label("纸张样式 · \(paperStyle.title)", systemImage: paperStyle.systemImage)
            }
            Menu {
                ForEach(1...max(ink.totalPages, 1), id: \.self) { page in
                    Button {
                        ink.goToPage(page)
                        ToolHaptic.tap()
                    } label: {
                        if page == ink.currentPage {
                            Label("第 \(page) 页", systemImage: "checkmark")
                        } else {
                            Text("第 \(page) 页")
                        }
                    }
                }
            } label: {
                Label("页码 · 第 \(ink.currentPage)/\(ink.totalPages) 页", systemImage: "number")
            }
            Button {
                ink.resetZoom()
                ToolHaptic.tap()
            } label: {
                Label("还原缩放", systemImage: "arrow.counterclockwise")
            }
            Button {
                ink.addPage()
                ToolHaptic.tap()
            } label: {
                Label("加一页", systemImage: "plus")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(showHandwritingSearch ? .brandAccent : .primary)
                .frame(width: Self.headerControlHeight, height: Self.headerControlHeight)
                .background(Circle().fill(Color.softFill))
        }
        .accessibilityLabel("手写工具")
        .accessibilityValue("纸张\(paperStyle.title)，第 \(ink.currentPage) 页，共 \(ink.totalPages) 页")
    }

    /// 手写模式工具：搜索手写内容、纸张样式、翻页与加页；iPad 展开在编辑方式切换左侧，iPhone 收进工具菜单。
    @ViewBuilder
    private var inkTools: some View {
        if !ink.isEmpty {
            Button {
                showHandwritingSearch.toggle()
                if !showHandwritingSearch {
                    handwritingSearchQuery = ""
                }
                ToolHaptic.tap()
            } label: {
                Image(systemName: showHandwritingSearch ? "magnifyingglass.circle.fill" : "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(showHandwritingSearch ? .brandAccent : .primary)
                    .frame(width: Self.headerControlHeight, height: Self.headerControlHeight)
                    .background(Circle().fill(Color.softFill))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("搜索手写内容")
            .accessibilityHint("在当前笔记的手写识别文本中查找并定位")
        }
        paperStyleMenu
        Menu {
            Menu {
                ForEach(1...max(ink.totalPages, 1), id: \.self) { page in
                    Button {
                        ink.goToPage(page)
                        ToolHaptic.tap()
                    } label: {
                        if page == ink.currentPage {
                            Label("第 \(page) 页", systemImage: "checkmark")
                        } else {
                            Text("第 \(page) 页")
                        }
                    }
                }
            } label: {
                Label("跳转页码 · 第 \(ink.currentPage)/\(ink.totalPages) 页", systemImage: "number")
            }
            Button {
                ink.resetZoom()
                ToolHaptic.tap()
            } label: {
                Label("还原缩放", systemImage: "arrow.counterclockwise")
            }
        } label: {
            Text("\(ink.currentPage)/\(ink.totalPages) 页")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.primary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 8)
                .frame(height: Self.headerControlHeight)
                .background(Capsule().fill(Color.softFill))
        }
        .accessibilityLabel("第 \(ink.currentPage) 页，共 \(ink.totalPages) 页")
        .accessibilityHint("可跳转页面或还原缩放")

        Button {
            ink.addPage()
            ToolHaptic.tap()
        } label: {
            Label("加一页", systemImage: "plus")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.brandAccent)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 8)
                .frame(height: Self.headerControlHeight)
                .background(
                    Capsule().fill(Color.brandAccent.opacity(0.12))
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("加一页手写画布")
        .accessibilityHint("在下方追加一页并滚动过去")
    }

    /// 输入时的轻量规范化：折叠换行、按统一上限截断；不在这里去首尾空白，避免打断正在输入的词间空格。
    private func handleTitleChange(_ value: String) {
        var cleaned = value
        if cleaned.contains("\n") || cleaned.contains("\r") {
            cleaned = cleaned
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
        }
        if cleaned.count > UserNote.titleMaxLength {
            cleaned = String(cleaned.prefix(UserNote.titleMaxLength))
        }
        if cleaned != customTitle {
            customTitle = cleaned
        }
    }

    /// 回车或失焦时统一清洗标题（空白折叠、去首尾空白、截断）并收起键盘。
    private func commitTitleEditing() {
        let cleaned = UserNote.normalizedTitle(customTitle)
        if cleaned != customTitle {
            customTitle = cleaned
        }
        if titleFocused {
            titleFocused = false
        }
    }

    private func adoptAutoTitle(_ title: String) {
        customTitle = title
        titleFocused = true
        ToolHaptic.tap()
    }

    private var handwritingSearchBar: some View {
        let matches = handwritingSearchMatches
        let count = matches.count
        let index = count > 0 ? min(max(handwritingMatchIndex, 0), count - 1) : 0
        let trimmedQuery = handwritingSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let status: String
        if trimmedQuery.isEmpty {
            status = ""
        } else if count > 0 {
            status = "\(index + 1)/\(count)"
        } else if ink.hasLocalInkChanges {
            status = "保存后更新"
        } else if isHandwritingOCRFresh {
            status = "无匹配"
        } else {
            status = "识别中"
        }
        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary)
            TextField("搜索本条手写内容", text: $handwritingSearchQuery)
                .font(.system(size: 13))
                .foregroundColor(.primary)
                .textFieldStyle(.plain)
                .submitLabel(.search)
                .onSubmit { advanceHandwritingMatch(step: 1) }
                .accessibilityLabel("搜索手写内容")
            if !status.isEmpty {
                Text(status)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(count > 0 ? .brandAccent : .secondary)
                    .monospacedDigit()
            }
            if count > 0 {
                Button {
                    advanceHandwritingMatch(step: -1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundColor(.primary)
                .accessibilityLabel("上一处手写匹配")

                Button {
                    advanceHandwritingMatch(step: 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundColor(.primary)
                .accessibilityLabel("下一处手写匹配")
            }
            Button {
                showHandwritingSearch = false
                handwritingSearchQuery = ""
                ToolHaptic.tap()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭手写搜索")
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(Capsule().fill(Color.softFill))
    }

    /// 已保存的 OCR 结果是否仍对应当前画布墨迹；本地有未保存修改时旧坐标不可再用于定位。
    private var isHandwritingOCRFresh: Bool {
        guard !ink.hasLocalInkChanges,
              let inkHash = ink.inkHash,
              let note = store.state.notes?[noteKey],
              note.handwritingOCRInkHash == inkHash,
              note.handwritingOCRUserCorrected == true
                || (note.handwritingOCRVersion ?? 0) >= HandwritingOCRService.recognitionVersion else {
            return false
        }
        return true
    }

    private var handwritingSearchMatches: [NoteHandwritingLine] {
        guard isHandwritingOCRFresh else { return [] }
        let lines = store.state.notes?[noteKey]?.handwritingOCRLines ?? []
        return HandwritingOCRSearch.matchingLines(in: lines, query: handwritingSearchQuery)
    }

    private var hasHandwritingOCROutput: Bool {
        store.state.notes?[noteKey]?.handwritingOCRText != nil
    }

    private var currentHandwritingHighlightRect: CGRect? {
        guard isEditing, editMode == .ink, !ink.data.isEmpty, isHandwritingOCRFresh else { return nil }
        let matches = handwritingSearchMatches
        guard !matches.isEmpty else { return nil }
        let index = min(max(handwritingMatchIndex, 0), matches.count - 1)
        guard let layout = HandwritingImageRenderer.layout(
            data: ink.data,
            width: HandwritingOCRService.renderWidth
        ) else { return nil }
        let rect = layout.drawingRect(for: matches[index])
        return rect.insetBy(dx: -8, dy: -5)
    }

    private func advanceHandwritingMatch(step: Int) {
        let matches = handwritingSearchMatches
        guard !matches.isEmpty else { return }
        let current = min(max(handwritingMatchIndex, 0), matches.count - 1)
        handwritingMatchIndex = (current + step + matches.count) % matches.count
        ToolHaptic.tap()
    }

    private var paperStyleMenu: some View {
        Menu {
            Section("纸张") {
                ForEach(NotePaperStyle.allCases) { style in
                    Button {
                        paperStyle = style
                        ToolHaptic.tap()
                    } label: {
                        if style == paperStyle {
                            Label(style.title, systemImage: "checkmark")
                        } else {
                            Label(style.title, systemImage: style.systemImage)
                        }
                    }
                }
            }
            if paperStyle != .blank {
                Section("线距") {
                    ForEach(NotePaperDensity.allCases) { density in
                        Button {
                            paperDensity = density
                            ToolHaptic.tap()
                        } label: {
                            if density == paperDensity {
                                Label(density.title, systemImage: "checkmark")
                            } else {
                                Text(density.title)
                            }
                        }
                    }
                }
            }
        } label: {
            Label(paperStyle.title, systemImage: paperStyle.systemImage)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.primary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 8)
                .frame(height: Self.headerControlHeight)
                .background(Capsule().fill(Color.softFill))
        }
        .accessibilityLabel(paperStyle == .blank ? "纸张样式：空白" : "纸张样式：\(paperStyle.title)，\(paperDensity.accessibilityTitle)")
        .accessibilityHint("选择手写纸张样式与线距")
    }

    // MARK: - 题目上下文（像错题详情一样带题干、材料、选项与解析）

    private var audioExam: ExamIndexEntry? {
        guard let parsed = ExamNoteResolver.parseKey(noteKey) else { return nil }
        return ExamStore.shared.allExams.first {
            ($0.examID ?? "") == parsed.examID || $0.key == parsed.examID
        }
    }

    private func audioContext(for ctx: ExamNoteContext) -> (exam: ExamIndexEntry, materialID: String, subtitleHTML: String)? {
        guard ctx.isListening,
              let materialID = ctx.audioMaterialID, !materialID.isEmpty,
              let exam = audioExam else { return nil }
        return (exam, materialID, ctx.audioSubtitleHTML ?? "")
    }

    /// 「题目」卡片：标题栏固定在上方，「收起 / 展开」始终可点；
    /// 展开后的长内容（听力原文、译文、选项、解析）限制高度并在卡片内滚动，不再把按钮顶出屏幕。
    private func questionContextCard(_ ctx: ExamNoteContext, maxContentHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(motionAllowed ? MotionSpec.quick : nil) {
                    contextExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                    Text("题目")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.primary)
                    Spacer(minLength: 8)
                    Text(contextExpanded ? "收起" : "展开")
                        .font(.system(size: 13))
                        .foregroundColor(.brandAccent)
                    Image(systemName: contextExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if contextExpanded {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 10) {
                        if let audio = audioContext(for: ctx) {
                            ExamClipPlayerView(
                                exam: audio.exam,
                                materialID: audio.materialID,
                                subtitleHTML: audio.subtitleHTML,
                                clipCache: clipCache,
                                player: clipPlayer,
                                onWillPlay: {},
                                showScript: $showAudioScript
                            )
                            .padding(.horizontal, -10)
                        }
                        contextStem(ctx)
                        if let material = ctx.material, !material.isEmpty {
                            contextMaterial(ctx, material: material)
                        } else if let tr = ctx.materialTranslation, !tr.isEmpty {
                            contextMaterial(ctx, material: nil)
                        }
                        if !ctx.options.isEmpty {
                            contextOptions(ctx)
                        }
                        if let analysis = ctx.analysis, !analysis.isEmpty {
                            DisclosureGroup(isExpanded: $showContextAnalysis) {
                                Text(analysis)
                                    .font(.system(size: 14))
                                    .lineSpacing(4)
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.leading)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, 8)
                            } label: {
                                Text("解析")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(.primary)
                            }
                            .tint(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(key: ContextContentHeightKey.self, value: proxy.size.height)
                        }
                    )
                }
                .frame(height: min(max(contextContentHeight, 1), maxContentHeight))
                .onPreferenceChange(ContextContentHeightKey.self) { newHeight in
                    contextContentHeight = newHeight
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private func contextStem(_ ctx: ExamNoteContext) -> some View {
        let trimmed = ctx.stem.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            Text(ctx.isListening ? "（听力题，题干为音频，原文见材料与译文）" : "（请根据材料作答）")
                .font(.system(size: 14))
                .foregroundColor(.secondary)
        } else {
            Text(examAttributedText(ctx.stemMarkup ?? trimmed))
                .font(.system(size: 15))
                .lineSpacing(4)
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func contextMaterial(_ ctx: ExamNoteContext, material: String?) -> some View {
        DisclosureGroup(isExpanded: $showContextMaterial) {
            VStack(alignment: .leading, spacing: 8) {
                if let material, !material.isEmpty {
                    let attributedMaterial = ctx.materialMarkup.map { examAttributedText($0) }
                        ?? AttributedString(material)
                    Text(attributedMaterial)
                        .font(.system(size: 14))
                        .lineSpacing(5)
                        .foregroundColor(.primary)
                        .multilineTextAlignment(.leading)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let tr = ctx.materialTranslation, !tr.isEmpty {
                    Text("译文")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                    Text(tr)
                        .font(.system(size: 13))
                        .lineSpacing(5)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.leading)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
        } label: {
            Text("材料与译文")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.primary)
        }
        .tint(.secondary)
    }

    private func contextOptions(_ ctx: ExamNoteContext) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(ctx.options.indices, id: \.self) { idx in
                let isCorrect = idx == ctx.correctIndex
                let isSelectedWrong = idx == ctx.selectedIndex && !isCorrect
                let markupSource = ctx.optionsMarkup
                let markup = idx < markupSource.count ? markupSource[idx] : ctx.options[idx]
                HStack(alignment: .top, spacing: 8) {
                    Text("\(idx + 1)")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(width: 16, alignment: .leading)
                    Text(ctx.options[idx].isEmpty ? AttributedString("—") : examAttributedText(markup, singleLine: true))
                        .font(.system(size: 14))
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if isCorrect {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.doneGreen)
                    } else if isSelectedWrong {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.brandAccent)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isCorrect ? Color.doneGreen.opacity(0.12) : (isSelectedWrong ? Color.brandAccent.opacity(0.10) : Color.softFill)))
            }
        }
    }

    private var inkCanvas: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white)
            HandwritingCanvasView(
                ink: ink,
                paperStyle: paperStyle,
                paperDensity: paperDensity,
                initialPageCount: ink.totalPages,
                initialPageHeight: ink.logicalPageHeight,
                highlightRect: currentHandwritingHighlightRect
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 预览态直接勾选 / 取消待办：改写对应 `- [ ]` / `- [x]` 行并立即落盘保存。
    private func toggleTaskInPreview(_ taskIndex: Int) {
        let updated = MarkdownBlockParser.togglingTask(in: text, taskIndex: taskIndex)
        guard updated != text else { return }
        text = updated
        hasLocalEdits = true
        ToolHaptic.tap()
        save()
    }

    /// 响应另一台设备同步过来的笔记变更：删除优先（阻断保存并关闭），其余字段在无本地编辑时刷新页面。
    private func handleRemoteNoteChange(_ note: UserNote?) {
        if note == nil {
            // 本机主动删除时 deleteNote() 已置 isDeleted，避免误报为远端删除。
            guard !isDeleted, !locallyClearedEmptyNote else { return }
            // 新建笔记尚未落盘时没有可被远端删除的实体；同时避免 SwiftUI 复用页面状态或
            // 保存空内容自动删除条目时误弹「另一台设备删除」。
            guard hadPersistedNote else { return }
            isDeleted = true
            showRemoteDeletedNotice = true
            return
        }
        guard let note else { return }
        hadPersistedNote = true
        locallyClearedEmptyNote = false
        guard !hasLocalEdits else { return }
        lastSavedText = note.content
        if note.content != text { text = note.content }

        let remoteTitle = note.title ?? ""
        lastSavedTitle = remoteTitle
        if remoteTitle != customTitle { customTitle = remoteTitle }

        let remoteTags = note.effectiveTags.joined(separator: " ")
        lastSavedTagsText = remoteTags
        if remoteTags != customTagsText { customTagsText = remoteTags }

        let remotePinned = note.isPinned == true
        lastSavedPinned = remotePinned
        if remotePinned != isPinned { isPinned = remotePinned }

        let remotePaperStyle = note.paperStyle ?? .blank
        lastSavedPaperStyle = remotePaperStyle
        if remotePaperStyle != paperStyle { paperStyle = remotePaperStyle }

        let remotePaperDensity = note.paperDensity ?? .standard
        lastSavedPaperDensity = remotePaperDensity
        if remotePaperDensity != paperDensity { paperDensity = remotePaperDensity }

        let remoteInk = NoteInkStore.normalizedInkData(note.inkData ?? Data())
        let remotePages = remoteInk.isEmpty ? 1 : max(note.handwritingPageCount ?? 1, 1)
        let remotePageHeight = note.handwritingPageHeight
        if remoteInk != ink.data
            || remotePages != ink.totalPages
            || (remotePageHeight != nil && remotePageHeight != ink.logicalPageHeight) {
            ink.replaceFromRemote(data: remoteInk, pageCount: remotePages, pageHeight: remotePageHeight)
        }
    }

    private func save() {
        guard !isDeleted else { return }
        let canvasChanged = ink.syncFromCanvas()
        let localInkChanged = canvasChanged || ink.hasLocalInkChanges

        // 即使自动保存已经落盘，退出时仍检查一次 OCR，保证新墨迹一定会被重新识别。
        guard hasLocalEdits || localInkChanged else {
            HandwritingOCRService.shared.scheduleRecognition(for: noteKey, store: store)
            return
        }

        let current = store.state.notes?[noteKey]
        let localTextChanged = text != lastSavedText
        let localTitleChanged = customTitle != lastSavedTitle
        let localTagsChanged = customTagsText != lastSavedTagsText
        let localPinnedChanged = isPinned != lastSavedPinned
        let localPaperStyleChanged = paperStyle != lastSavedPaperStyle
        let localPaperDensityChanged = paperDensity != lastSavedPaperDensity

        // 只采用本地真正修改过的字段；未修改字段沿用 AppStore 最新值，避免并发远端更新被旧状态覆盖。
        let targetText = localTextChanged ? text : (current?.content ?? text)
        let targetPaperStyle = localPaperStyleChanged ? paperStyle : (current?.paperStyle ?? paperStyle)
        let targetPaperDensity = localPaperDensityChanged ? paperDensity : (current?.paperDensity ?? paperDensity)
        let targetPinned = localPinnedChanged ? isPinned : (current?.isPinned == true)

        let targetTitle = isCustomNote
            ? (localTitleChanged ? customTitle : (current?.title ?? customTitle))
            : customTitle
        let targetTagsText: String
        let targetTags: [String]
        if isCustomNote {
            let savedNormalizedTags = AppStore.normalizedNoteTags([lastSavedTagsText])
            let currentTags = current?.effectiveTags ?? savedNormalizedTags
            if localTagsChanged {
                targetTagsText = customTagsText
            } else if currentTags != savedNormalizedTags {
                targetTagsText = currentTags.joined(separator: " ")
            } else {
                // 远端没有改标签时保留用户当前输入的原始格式（例如 # 前缀与分隔符）。
                targetTagsText = customTagsText
            }
            targetTags = AppStore.normalizedNoteTags([targetTagsText])
        } else {
            targetTagsText = customTagsText
            targetTags = []
        }

        let targetInkData: Data?
        let targetPageCount: Int?
        let targetPageHeight: Double?
        if localInkChanged {
            targetInkData = ink.persistedInkData
            targetPageCount = ink.persistedPageCount
            targetPageHeight = ink.persistedPageHeight
        } else {
            targetInkData = current?.hasInk == true ? current?.inkData : nil
            if targetInkData != nil {
                targetPageCount = max(ink.totalPages, current?.handwritingPageCount ?? 1)
                targetPageHeight = current?.handwritingPageHeight ?? ink.persistedPageHeight
            } else {
                targetPageCount = nil
                targetPageHeight = nil
            }
        }

        let noteExistsAfterSave: Bool
        if isCustomNote {
            noteExistsAfterSave = store.setCustomNote(
                key: noteKey,
                title: targetTitle,
                content: targetText,
                inkData: targetInkData,
                tags: targetTags,
                isPinned: targetPinned,
                paperStyle: targetPaperStyle,
                paperDensity: targetPaperDensity,
                handwritingPageCount: targetPageCount,
                handwritingPageHeight: targetPageHeight
            )
        } else {
            noteExistsAfterSave = store.setNote(
                targetText,
                inkData: targetInkData,
                for: noteKey,
                paperStyle: targetPaperStyle,
                paperDensity: targetPaperDensity,
                handwritingPageCount: targetPageCount,
                handwritingPageHeight: targetPageHeight
            )
        }
        if noteExistsAfterSave {
            locallyClearedEmptyNote = false
            hadPersistedNote = true
        } else {
            locallyClearedEmptyNote = true
            hadPersistedNote = false
        }

        if text != targetText { text = targetText }
        if customTitle != targetTitle { customTitle = targetTitle }
        if customTagsText != targetTagsText { customTagsText = targetTagsText }
        if isPinned != targetPinned { isPinned = targetPinned }
        if paperStyle != targetPaperStyle { paperStyle = targetPaperStyle }
        if paperDensity != targetPaperDensity { paperDensity = targetPaperDensity }
        lastSavedText = targetText
        lastSavedTitle = targetTitle
        lastSavedTagsText = targetTagsText
        lastSavedPinned = targetPinned
        lastSavedPaperStyle = targetPaperStyle
        lastSavedPaperDensity = targetPaperDensity

        if localInkChanged {
            ink.markSaved()
        } else if (targetInkData ?? Data()) != ink.data {
            ink.replaceFromRemote(
                data: targetInkData ?? Data(),
                pageCount: targetPageCount ?? 1,
                pageHeight: targetPageHeight
            )
        }
        hasLocalEdits = false
        HandwritingOCRService.shared.scheduleRecognition(for: noteKey, store: store)
    }

    private func exportMarkdown() {
        let markdown = NoteExportService.markdownString(
            title: displayTitle,
            subtitle: displaySubtitle,
            body: text
        )
        guard let data = markdown.data(using: .utf8),
              let url = NoteExportService.makeTemporaryFile(
                  fileName: displayTitle,
                  fileExtension: "md",
                  data: data
              ) else { return }
        exportFile = NoteExportFile(url: url)
    }

    private func exportPDF() {
        ink.syncFromCanvas()
        guard let data = NoteExportService.pdfData(
            title: displayTitle,
            subtitle: displaySubtitle,
            body: text,
            inkData: ink.data,
            paperStyle: paperStyle,
            paperDensity: paperDensity
        ), let url = NoteExportService.makeTemporaryFile(
            fileName: displayTitle,
            fileExtension: "pdf",
            data: data
        ) else { return }
        exportFile = NoteExportFile(url: url)
    }

    private func deleteNote() {
        isDeleted = true
        store.setNote("", inkData: nil, for: noteKey)
        text = ""
        customTitle = ""
        customTagsText = ""
        paperStyle = .blank
        paperDensity = .standard
        isPinned = false
        dismiss()
    }
}

/// 记录「题目」上下文展开内容的实际高度，用于把外层滚动区限制在可用高度内。
private struct ContextContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// 记录笔记页头实际可用宽度，用于决定手写工具栏展开还是折叠。
private struct EditorHeaderWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private enum NoteEditMode: String, CaseIterable, Identifiable {
    case text
    case ink

    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: return "文字"
        case .ink: return "手写"
        }
    }
}

/// 笔记本的入口范围：首页看全部，单词页 / 语法页 / 真题页只看各自内容。
enum NotesScope {
    case all
    case word
    case grammar
    case exam
    case exercise

    var navigationTitle: String {
        switch self {
        case .all: return "笔记本"
        case .word: return "单词笔记本"
        case .grammar: return "语法笔记本"
        case .exam: return "真题笔记本"
        case .exercise: return "习题笔记本"
        }
    }

    var fixedSource: NotesSourceFilter? {
        switch self {
        case .all: return nil
        case .word: return .word
        case .grammar: return .grammar
        case .exam: return .exam
        case .exercise: return .exercise
        }
    }

    var emptyTitle: String {
        switch self {
        case .all: return "笔记本为空"
        case .word: return "单词笔记本为空"
        case .grammar: return "语法笔记本为空"
        case .exam: return "真题笔记本为空"
        case .exercise: return "习题笔记本为空"
        }
    }
}

enum NotesSourceFilter: String, CaseIterable, Identifiable {
    case all
    case word
    case grammar
    case exam
    case exercise
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .word: return "单词"
        case .grammar: return "语法"
        case .exam: return "真题"
        case .exercise: return "习题"
        case .custom: return "随记"
        }
    }
}

/// 笔记列表：支持按来源筛选、搜索、左滑删除并跳转编辑。
/// 列表行模型与搜索文本只在笔记数据变化时重算；切换搜索 / 筛选只做轻量过滤。
struct NotesListView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Namespace private var tagChipNamespace
    /// 同步自其他设备、本机缺试卷缓存的真题笔记会自动补全后重建列表行。
    @ObservedObject private var noteContextLoader = NoteContextLoader.shared

    let scope: NotesScope
    @State private var query = ""
    @State private var settledQuery = ""
    @State private var sourceFilter: NotesSourceFilter = .all

    @State private var cachedNotes: [NoteListItem] = []
    @State private var items: [NoteListItem] = []
    @State private var examGroups: [NoteExamGroup] = []
    @State private var expandedExamGroupIDs: Set<String> = []
    @State private var scopedCount = 0
    @State private var newCustomNoteKey: String?
    @State private var showNewCustomNote = false
    @State private var selectedTag: String?
    @State private var availableTags: [TagSummary] = []

    private struct TagSummary: Identifiable {
        let name: String
        let count: Int
        var id: String { name.lowercased() }
    }

    fileprivate struct NoteListItem: Identifiable {
        let key: String
        let note: UserNote
        let kind: String
        let title: String
        let subtitle: String
        let contentPreview: String
        let source: NotesSourceFilter
        let searchText: String
        let examGroupID: String?
        let examGroupTitle: String?
        let questionNumber: Int?
        var id: String { key }
    }

    private struct NoteExamGroup: Identifiable {
        let id: String
        let title: String
        let items: [NoteListItem]
    }

    init(scope: NotesScope = .all) {
        self.scope = scope
    }

    private var wideLayout: Bool { horizontalSizeClass == .regular }
    private let wideContentMaxWidth: CGFloat = PadContentWidth.regular

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if scope == .all {
                    sourcePicker
                }
                if showsCustomFilterBar {
                    customFilterBar
                }
                if wideLayout && scopedCount == 0 {
                    BookEmptyCard(
                        icon: "note.text",
                        title: emptyTitle,
                        message: emptyMessage
                    )
                } else {
                    List {
                        if scopedCount == 0 {
                            emptyRow
                        } else if items.isEmpty {
                            noMatchRow
                        } else if groupsExamNotes {
                            ForEach(examGroups) { group in
                                let isExpanded = expandedExamGroupIDs.contains(group.id)
                                Section {
                                    Button {
                                        toggleExamGroup(group.id)
                                    } label: {
                                        NoteExamGroupHeader(
                                            title: group.title,
                                            count: group.items.count,
                                            isExpanded: isExpanded
                                        )
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                                    .listRowSeparator(.hidden)
                                    .accessibilityLabel("\(group.title)，\(group.items.count) 条笔记")
                                    .accessibilityHint(isExpanded ? "收起笔记" : "展开笔记")
                                    if isExpanded {
                                        ForEach(group.items) { item in
                                            noteLinkRow(item)
                                        }
                                    }
                                }
                            }
                        } else {
                            ForEach(items) { item in
                                noteLinkRow(item)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .frame(maxWidth: wideLayout ? wideContentMaxWidth : .infinity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBackground())
            .navigationTitle(scope.navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "搜索笔记")
            .onAppear {
                rebuildBase()
                applyFilter()
            }
            .onChange(of: store.state.notes) { _, _ in rebuildBase() }
            .onChange(of: store.state.wrongBook) { _, _ in rebuildBase() }
            .onChange(of: noteContextLoader.revision) { _, _ in rebuildBase() }
            .onChange(of: settledQuery) { _, _ in applyFilter() }
            .onChange(of: selectedTag) { _, _ in applyFilter() }
            .onChange(of: sourceFilter) { _, newValue in
                if newValue != .custom {
                    selectedTag = nil
                }
                applyFilter()
            }
            .onDebouncedSearch(query) { value in settledQuery = value }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if scope == .all {
                        Button {
                            createCustomNote()
                        } label: {
                            Image(systemName: "square.and.pencil")
                        }
                        .accessibilityLabel("新建随记")
                    }
                    Button("完成") { dismiss() }
                }
            }
            .navigationDestination(isPresented: $showNewCustomNote) {
                if let noteKey = newCustomNoteKey {
                    NoteEditorView(
                        noteKey: noteKey,
                        title: "",
                        initialTags: selectedTag.map { [$0] } ?? [],
                        embeddedInNavigation: true
                    )
                    .id(noteKey)
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    /// 真题 / 习题笔记本（或全部笔记本筛选到题库来源）按试卷或级别分组展示。
    private var groupsExamNotes: Bool {
        switch scope {
        case .exam, .exercise:
            return true
        case .all:
            return sourceFilter == .exam || sourceFilter == .exercise
        default:
            return false
        }
    }

    private func toggleExamGroup(_ id: String) {
        let willExpand = !expandedExamGroupIDs.contains(id)
        withAnimation(motionAllowed ? MotionSpec.state : nil) {
            if willExpand {
                expandedExamGroupIDs.insert(id)
            } else {
                expandedExamGroupIDs.remove(id)
            }
        }
        ToolHaptic.tap()
    }

    private func createCustomNote() {
        newCustomNoteKey = NoteKey.newCustomKey()
        showNewCustomNote = true
        ToolHaptic.tap()
    }

    private func noteLinkRow(_ item: NoteListItem) -> some View {
        NavigationLink {
            NoteEditorView(
                noteKey: item.key,
                title: item.title,
                subtitle: item.subtitle,
                initialText: item.note.content,
                initialInkData: item.note.inkData ?? Data(),
                initialTitle: item.note.title ?? "",
                initialTags: item.note.effectiveTags,
                initialPinned: item.note.isPinned == true,
                initialPaperStyle: item.note.paperStyle ?? .blank,
                initialPaperDensity: item.note.paperDensity ?? .standard,
                initialHandwritingPageCount: item.note.handwritingPageCount ?? 1,
                initialHandwritingPageHeight: item.note.handwritingPageHeight,
                initialHandwritingSearchQuery: handwritingMatchPreview(for: item) != nil ? settledQuery : "",
                embeddedInNavigation: true
            )
        } label: {
            noteRow(item)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                store.setNote("", inkData: nil, for: item.key)
                ToolHaptic.tap()
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private var sourcePicker: some View {
        Picker("笔记来源", selection: $sourceFilter) {
            ForEach(NotesSourceFilter.allCases) { source in
                Text(source.title).tag(source)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private var showsCustomFilterBar: Bool {
        scope == .all && sourceFilter == .custom && !availableTags.isEmpty
    }

    /// 标签筛选条：点一下即按标签过滤，再点一次取消；标签按使用数量排序并显示笔记数。
    private var customFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                tagChip(title: "全部", count: nil, isSelected: selectedTag == nil) {
                    selectedTag = nil
                    ToolHaptic.tap()
                }
                ForEach(availableTags) { tag in
                    let selected = isSelected(tag: tag.name)
                    tagChip(title: "#\(tag.name)", count: tag.count, isSelected: selected) {
                        selectedTag = selected ? nil : tag.name
                        ToolHaptic.tap()
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 2)
        .padding(.bottom, 6)
    }

    private func tagChip(
        title: String,
        count: Int?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            withAnimation(motionAllowed ? MotionSpec.selection : nil) {
                action()
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .lineLimit(1)
                if let count {
                    Text("\(count)")
                        .opacity(0.72)
                }
            }
            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
            .foregroundColor(isSelected ? .white : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                if isSelected {
                    Capsule()
                        .fill(Color.brandAccent)
                        .matchedGeometryEffect(id: "selectedNoteTagChip", in: tagChipNamespace)
                } else {
                    Capsule().fill(Color.softFill)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count.map { "\(title)，\($0) 篇笔记" } ?? title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func isSelected(tag: String) -> Bool {
        guard let selectedTag else { return false }
        return selectedTag.caseInsensitiveCompare(tag) == .orderedSame
    }

    private var emptyTitle: String {
        if scope == .all && sourceFilter == .custom {
            return "还没有随记"
        }
        let filteredSourceEmpty = scope == .all && sourceFilter != .all
        return filteredSourceEmpty ? "\(sourceFilter.title)笔记为空" : scope.emptyTitle
    }

    private var emptyMessage: String {
        if scope == .all && sourceFilter == .custom {
            return "点右上角按钮，新建一条随记。"
        }
        let filteredSourceEmpty = scope == .all && sourceFilter != .all
        return filteredSourceEmpty
            ? "在对应的单词、语法或题库里写下笔记后，会出现在这里。"
            : "在单词、语法或题库里写下的笔记，或新建的随记，会汇总到这里。"
    }

    private var emptyRow: some View {
        VStack(spacing: 10) {
            Image(systemName: "note.text")
                .font(.system(size: 30))
                .foregroundColor(.secondary)
            Text(emptyTitle)
                .font(.system(size: 15))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .listRowSeparator(.hidden)
    }

    private var noMatchRow: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 30))
                .foregroundColor(.secondary)
            Text("没有匹配的笔记")
                .font(.system(size: 15))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .listRowSeparator(.hidden)
    }

    private func noteRow(_ item: NoteListItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(item.kind)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.brandAccent)
                Text(item.title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                if item.note.isPinned == true {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.brandAccent)
                        .accessibilityLabel("已置顶")
                }
                if item.note.hasInk {
                    Image(systemName: "pencil.tip")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .accessibilityLabel("含手写")
                }
                Spacer(minLength: 8)
            }
            if item.source == .custom, !item.note.effectiveTags.isEmpty {
                noteTagBadges(item.note.effectiveTags)
            }
            if (item.source == .exam || item.source == .exercise), !item.subtitle.isEmpty {
                Text(item.subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            if item.contentPreview.isEmpty {
                Text(item.note.hasInk ? "手写笔记" : (item.source == .custom ? "暂无正文" : "手写笔记"))
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            } else {
                Text(item.contentPreview)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            if let handwritingPreview = handwritingMatchPreview(for: item) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "pencil.tip")
                        .font(.system(size: 11))
                        .foregroundColor(.brandAccent)
                    Text(MatchText.highlighted(
                        "手写命中：\(handwritingPreview)",
                        tokens: SearchIndex.tokens(from: settledQuery)
                    ))
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// 当前搜索词命中手写识别文本时，返回用于列表提示的简短 OCR 摘要。
    /// 主识别文本没命中但候选命中时，摘要展示真正命中的候选，避免让人误以为搜错了。
    private func handwritingMatchPreview(for item: NoteListItem) -> String? {
        let tokens = SearchIndex.tokens(from: settledQuery)
        guard !tokens.isEmpty,
              let raw = item.note.handwritingSearchText,
              HandwritingOCRSearch.matchesText(raw, tokens: tokens) else {
            return nil
        }
        let candidates = item.note.handwritingSearchCandidates
        let matched = candidates.first { candidate in
            HandwritingOCRSearch.matchesText(candidate, tokens: tokens)
        } ?? item.note.handwritingOCRText ?? raw
        let compact = matched.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !compact.isEmpty else { return nil }
        return compact.count > 80 ? String(compact.prefix(80)) + "…" : compact
    }

    /// 列表卡片里的标签胶囊：最多显示前三个，超出用 +N 收起，避免撑高行高。
    private func noteTagBadges(_ tags: [String]) -> some View {
        HStack(spacing: 5) {
            ForEach(Array(tags.prefix(3).enumerated()), id: \.offset) { _, tag in
                Text("#\(tag)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.brandAccent)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.brandAccent.opacity(0.10)))
            }
            if tags.count > 3 {
                Text("+\(tags.count - 3)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.softFill))
            }
            Spacer(minLength: 0)
        }
    }

    private func rebuildBase() {
        cachedNotes = store.allNotes().map { entry in
            let info = title(for: entry.key, note: entry.note)
            let inkTag = entry.note.hasInk ? "手写" : ""
            let tagText = entry.note.effectiveTags.map { "#\($0)" }.joined(separator: " ")
            let handwritingText = entry.note.handwritingSearchText ?? ""
            let text = SearchTextNormalizer.normalize("\(entry.note.content) \(handwritingText) \(inkTag) \(tagText) \(entry.key) \(info.title) \(info.subtitle) \(info.kind)")
            return NoteListItem(
                key: entry.key,
                note: entry.note,
                kind: info.kind,
                title: info.title,
                subtitle: info.subtitle,
                contentPreview: UserNote.plainText(from: entry.note.content, limit: 160),
                source: source(for: entry.key),
                searchText: text,
                examGroupID: info.examGroupID,
                examGroupTitle: info.examGroupTitle,
                questionNumber: info.questionNumber
            )
        }
        rebuildCustomFilters()
        applyFilter()
        // 真题笔记缺少本机试卷缓存时（例如由另一台设备经云端同步而来），后台补全后重建。
        noteContextLoader.prepare(keys: cachedNotes.filter { $0.source == .exam }.map(\.key), store: store)
    }

    private func rebuildCustomFilters() {
        var tagCounts: [String: (name: String, count: Int)] = [:]
        for item in cachedNotes where item.source == .custom {
            for tag in item.note.effectiveTags {
                let key = tag.lowercased()
                if let existing = tagCounts[key] {
                    tagCounts[key] = (existing.name, existing.count + 1)
                } else {
                    tagCounts[key] = (tag, 1)
                }
            }
        }
        availableTags = tagCounts.values
            .map { TagSummary(name: $0.name, count: $0.count) }
            .sorted { a, b in
                if a.count != b.count { return a.count > b.count }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        if let selectedTag,
           !availableTags.contains(where: { $0.name.caseInsensitiveCompare(selectedTag) == .orderedSame }) {
            self.selectedTag = nil
        }
    }

    private func applyFilter() {
        let source = scope.fixedSource ?? sourceFilter
        let baseScoped = source == .all
            ? cachedNotes
            : cachedNotes.filter { $0.source == source }
        scopedCount = baseScoped.count
        var scoped = baseScoped
        let customFilterActive = scope == .all && source == .custom
        if customFilterActive, let selectedTag {
            let needle = selectedTag.lowercased()
            scoped = scoped.filter { item in
                guard item.source == .custom else { return false }
                return item.note.effectiveTags.contains { $0.lowercased() == needle }
            }
        }
        // 置顶优先，其余保持按最近更新时间倒序。
        let ordered = scoped.sorted { a, b in
            let aPinned = a.note.isPinned == true
            let bPinned = b.note.isPinned == true
            if aPinned != bPinned { return aPinned }
            return a.note.updatedAt > b.note.updatedAt
        }
        let toks = SearchIndex.tokens(from: settledQuery)
        if toks.isEmpty {
            items = ordered
        } else {
            items = ordered.filter { item in
                if toks.allSatisfy({ item.searchText.contains($0) }) { return true }
                guard let handwritingText = item.note.handwritingSearchText else { return false }
                return HandwritingOCRSearch.matchesText(handwritingText, tokens: toks)
            }
        }
        examGroups = groupsExamNotes ? makeExamGroups(items) : []
    }

    /// 真题笔记按试卷分组：组顺序跟随最近更新时间，组内按题号升序。
    private func makeExamGroups(_ list: [NoteListItem]) -> [NoteExamGroup] {
        var order: [String] = []
        var buckets: [String: [NoteListItem]] = [:]
        for item in list {
            let key = item.examGroupID ?? "unknown"
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(item)
        }
        return order.compactMap { key in
            guard let groupItems = buckets[key], let first = groupItems.first else { return nil }
            let title = first.examGroupTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let sorted = groupItems.sorted { a, b in
                let na = a.questionNumber ?? Int.max
                let nb = b.questionNumber ?? Int.max
                if na != nb { return na < nb }
                return a.note.updatedAt > b.note.updatedAt
            }
            return NoteExamGroup(
                id: key,
                title: title.isEmpty ? "未知试卷" : title,
                items: sorted
            )
        }
    }

    private func source(for key: String) -> NotesSourceFilter {
        if NoteKey.isCustom(key) { return .custom }
        if key.hasPrefix("word:") { return .word }
        if key.hasPrefix("grammar:") { return .grammar }
        if key.hasPrefix("exam:") { return .exam }
        if key.hasPrefix("exercise:") { return .exercise }
        return .all
    }

    private struct NoteTitleInfo {
        let kind: String
        let title: String
        let subtitle: String
        let examGroupID: String?
        let examGroupTitle: String?
        let questionNumber: Int?
    }

    private func title(for key: String, note: UserNote) -> NoteTitleInfo {
        if NoteKey.isCustom(key) {
            return NoteTitleInfo(
                kind: "随记",
                title: note.displayTitle,
                subtitle: "",
                examGroupID: nil,
                examGroupTitle: nil,
                questionNumber: nil
            )
        }
        let baseKey = NoteKey.baseKey(key)
        let conflictTag = NoteKey.isConflictCopy(key) ? "（冲突副本）" : ""
        let parts = baseKey.split(separator: ":", maxSplits: 1).map(String.init)
        let kind = parts.first ?? ""
        let id = parts.count > 1 ? parts[1] : ""
        switch kind {
        case "word":
            let w = VocabStore.shared.wordInAnyLibrary(id)
            return NoteTitleInfo(
                kind: "单词",
                title: (w?.w ?? id) + conflictTag,
                subtitle: w.map { store.meaning(for: $0) } ?? "",
                examGroupID: nil,
                examGroupTitle: nil,
                questionNumber: nil
            )
        case "grammar":
            let g = GrammarStore.shared.pointInAnyLibrary(id)
            return NoteTitleInfo(
                kind: "语法",
                title: (g?.pattern ?? id) + conflictTag,
                subtitle: g.map { store.grammarMeaning(for: $0) } ?? "",
                examGroupID: nil,
                examGroupTitle: nil,
                questionNumber: nil
            )
        case "exercise":
            if let question = ExerciseBank.shared.question(id: id) {
                return NoteTitleInfo(
                    kind: "习题",
                    title: "\(question.level) · \(question.exerciseType.title)" + conflictTag,
                    subtitle: question.displayPrompt,
                    examGroupID: "exercise:\(question.level)",
                    examGroupTitle: "\(question.level) · 习题",
                    questionNumber: nil
                )
            }
            return NoteTitleInfo(
                kind: "习题",
                title: "习题" + conflictTag,
                subtitle: "",
                examGroupID: "exercise",
                examGroupTitle: "习题",
                questionNumber: nil
            )
        case "exam":
            let parsed = ExamNoteResolver.parseKey(key)
            if let info = ExamNoteResolver.resolve(noteKey: key, store: store) {
                let title = (info.questionNumber.map { "第 \($0) 题 · \(info.examTitle)" } ?? info.examTitle) + conflictTag
                let subtitle = [info.categoryTitle, info.stem]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                return NoteTitleInfo(
                    kind: "真题",
                    title: title,
                    subtitle: subtitle,
                    examGroupID: parsed?.examID,
                    examGroupTitle: info.examTitle,
                    questionNumber: info.questionNumber
                )
            }
            return NoteTitleInfo(
                kind: "真题",
                title: "真题题目" + conflictTag,
                subtitle: "",
                examGroupID: parsed?.examID,
                examGroupTitle: "真题题目",
                questionNumber: nil
            )
        default:
            return NoteTitleInfo(
                kind: "笔记",
                title: id,
                subtitle: "",
                examGroupID: nil,
                examGroupTitle: nil,
                questionNumber: nil
            )
        }
    }
}

private struct NoteExamGroupHeader: View {
    let title: String
    let count: Int
    let isExpanded: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.primary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text("\(count) 条")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
        }
        .textCase(nil)
    }
}
