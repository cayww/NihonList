import SwiftUI

/// 个人笔记编辑器：新增笔记直接进入编辑；已有笔记有文字时默认进入 Markdown 只读预览，
/// 纯手写或空笔记直接进入编辑。编辑状态统一管理 Markdown 文字与 Apple Pencil 手写两种输入，
/// 离开页面或点「完成」自动保存；文字与手写都为空时删除笔记。
struct NoteEditorView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    let noteKey: String
    let title: String
    let subtitle: String?
    /// 从题目卡片进入时带入当前选择的选项，供上下文标出作答。
    let selectedOverride: Int?
    /// 由 NavigationLink 推入时由外层 NavigationStack 提供导航栏，避免嵌套 NavigationStack。
    let embeddedInNavigation: Bool

    @State private var text: String
    @State private var customTitle: String
    @State private var tagsText: String
    @State private var customFolder: String
    @State private var paperStyle: NotePaperStyle
    @State private var isPinned: Bool
    @StateObject private var ink: NoteInkStore
    @StateObject private var markdownController = MarkdownTextController()
    @State private var exportFile: NoteExportFile?
    /// 本机缺少试卷缓存时自动从 R2 补全，成功后发布 revision 驱动这里重算题目上下文。
    @ObservedObject private var noteContextLoader = NoteContextLoader.shared
    /// 顶层只有预览 / 编辑两种状态；编辑时再选择文字或手写输入。
    @State private var isEditing: Bool
    @State private var editMode: NoteEditMode
    @State private var showDeleteConfirm = false
    @State private var showClearInkConfirm = false
    @State private var isDeleted = false
    @State private var contextExpanded = true
    @State private var showContextMaterial = false
    @State private var showContextAnalysis = false
    /// 题目上下文内容的实际高度：用来把展开区限制在可用高度内并改为内部滚动，顶部「收起」始终固定可见。
    @State private var contextContentHeight: CGFloat = 0
    @State private var showAudioScript = false
    @State private var clipPlayer = ExamAudioPlayer()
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
        initialFolder: String = "",
        initialPaperStyle: NotePaperStyle = .blank,
        selectedOverride: Int? = nil,
        embeddedInNavigation: Bool = false
    ) {
        self.noteKey = noteKey
        self.title = title
        self.subtitle = subtitle
        self.selectedOverride = selectedOverride
        self.embeddedInNavigation = embeddedInNavigation
        _text = State(initialValue: initialText)
        _customTitle = State(initialValue: initialTitle)
        _tagsText = State(initialValue: initialTags.joined(separator: " "))
        _customFolder = State(initialValue: initialFolder)
        _paperStyle = State(initialValue: initialPaperStyle)
        _isPinned = State(initialValue: initialPinned)
        _ink = StateObject(wrappedValue: NoteInkStore(data: initialInkData))
        let hasText = !initialText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasInk = !initialInkData.isEmpty
        // 只有「已有文字内容」时才默认进入只读排版预览；纯手写、仅标题与空笔记直接编辑。
        _isEditing = State(initialValue: !hasText)
        _editMode = State(initialValue: hasInk && !hasText ? .ink : .text)
    }

    private var isCustomNote: Bool {
        NoteKey.isCustom(noteKey)
    }

    private var cleanCustomTitle: String {
        customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var parsedTags: [String] {
        AppStore.normalizedNoteTags([tagsText])
    }

    private var cleanCustomFolder: String {
        customFolder.trimmingCharacters(in: .whitespacesAndNewlines)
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
            if !cleanCustomTitle.isEmpty { return cleanCustomTitle }
            let firstLine = text
                .split(whereSeparator: \.isNewline)
                .map(String.init)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? ""
            return firstLine.isEmpty ? "未命名笔记" : String(firstLine.prefix(30))
        }
        if let ctx = questionContext {
            return ctx.questionNumber.map { "\(ctx.examTitle) · 第 \($0) 题" } ?? ctx.examTitle
        }
        return title
    }

    private var displaySubtitle: String? {
        if isCustomNote {
            var parts: [String] = []
            if !cleanCustomFolder.isEmpty {
                parts.append("分组：\(cleanCustomFolder)")
            }
            let tags = parsedTags
            if !tags.isEmpty {
                parts.append(tags.map { "#\($0)" }.joined(separator: " "))
            }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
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
            guard !isCustomNote else { return }
            noteContextLoader.prepare(noteKey: noteKey, store: store)
        }
        .presentationDragIndicator(.visible)
    }

    private var content: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                if let ctx = questionContext {
                    questionContextCard(ctx, maxContentHeight: contextMaxHeight(for: geo.size.height))
                }
                editorArea
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppBackground())
        .navigationTitle(isCustomNote ? "自定义笔记" : "笔记本")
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
        .sheet(item: $exportFile) { file in
            NoteShareSheet(items: [file.url])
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
                    MarkdownContentView(source: text)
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
                VStack(alignment: .leading, spacing: 2) {
                    Text("含手写内容")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.primary)
                    Text("去手写查看，可缩放与翻页")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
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

    private var editorHint: String {
        guard isEditing else { return "Markdown 排版预览 · 只读" }
        return editMode == .text ? "支持 Markdown · 离开时自动保存" : "手写 · 离开时自动保存"
    }

    private var editorHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    if isCustomNote && isEditing {
                        TextField("标题", text: $customTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.primary)
                            .textFieldStyle(.plain)
                            .submitLabel(.done)
                            .accessibilityLabel("笔记标题")
                        TextField("添加标签，用空格分隔", text: $tagsText)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .textFieldStyle(.plain)
                            .submitLabel(.done)
                            .accessibilityLabel("笔记标签")
                        TextField("分组（可选）", text: $customFolder)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .textFieldStyle(.plain)
                            .submitLabel(.done)
                            .accessibilityLabel("笔记分组")
                    } else {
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
                }
                Spacer(minLength: 8)
                if isEditing {
                    Picker("编辑方式", selection: $editMode) {
                        ForEach(NoteEditMode.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 124)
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
            HStack(spacing: 8) {
                Text(editorHint)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 8)
                if isCustomNote && isEditing && editMode == .ink {
                    paperStyleMenu
                }
                if isEditing && editMode == .ink {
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
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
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
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                Capsule().fill(Color.brandAccent.opacity(0.12))
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("加一页手写画布")
                    .accessibilityHint("在下方追加一页并滚动过去")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppBackground())
    }

    private var paperStyleMenu: some View {
        Menu {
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
        } label: {
            Label(paperStyle.title, systemImage: paperStyle.systemImage)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.primary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.softFill))
        }
        .accessibilityLabel("纸张样式：\(paperStyle.title)")
        .accessibilityHint("选择手写纸张背景")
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
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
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
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let tr = ctx.materialTranslation, !tr.isEmpty {
                    Text("译文")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                    Text(tr)
                        .font(.system(size: 13))
                        .lineSpacing(5)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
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
            HandwritingCanvasView(ink: ink, paperStyle: paperStyle)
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

    private func save() {
        guard !isDeleted else { return }
        ink.syncFromCanvas()
        let inkData: Data? = ink.data.isEmpty ? nil : ink.data
        if isCustomNote {
            store.setCustomNote(
                key: noteKey,
                title: customTitle,
                content: text,
                inkData: inkData,
                tags: parsedTags,
                isPinned: isPinned,
                folder: customFolder,
                paperStyle: paperStyle
            )
        } else {
            store.setNote(text, inkData: inkData, for: noteKey)
        }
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
            paperStyle: paperStyle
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
        tagsText = ""
        customFolder = ""
        paperStyle = .blank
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

    var navigationTitle: String {
        switch self {
        case .all: return "笔记本"
        case .word: return "单词笔记本"
        case .grammar: return "语法笔记本"
        case .exam: return "真题笔记本"
        }
    }

    var fixedSource: NotesSourceFilter? {
        switch self {
        case .all: return nil
        case .word: return .word
        case .grammar: return .grammar
        case .exam: return .exam
        }
    }

    var emptyTitle: String {
        switch self {
        case .all: return "笔记本为空"
        case .word: return "单词笔记本为空"
        case .grammar: return "语法笔记本为空"
        case .exam: return "真题笔记本为空"
        }
    }
}

enum NotesSourceFilter: String, CaseIterable, Identifiable {
    case all
    case word
    case grammar
    case exam
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .word: return "单词"
        case .grammar: return "语法"
        case .exam: return "真题"
        case .custom: return "自定义"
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
    @State private var folderFilter: CustomFolderFilter = .all
    @State private var availableTags: [TagSummary] = []
    @State private var availableFolders: [String] = []
    @State private var hasUnfolderedCustom = false

    private enum CustomFolderFilter: Hashable {
        case all
        case ungrouped
        case named(String)

        var title: String {
            switch self {
            case .all: return "全部分组"
            case .ungrouped: return "未分组"
            case .named(let folder): return folder
            }
        }

        var isActive: Bool {
            if case .all = self { return false }
            return true
        }

        /// 当前筛选到具体分组时，新建笔记默认带入该分组。
        var presetFolder: String {
            if case .named(let folder) = self { return folder }
            return ""
        }
    }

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
            .onChange(of: folderFilter) { _, _ in applyFilter() }
            .onChange(of: sourceFilter) { _, newValue in
                if newValue != .all && newValue != .custom {
                    selectedTag = nil
                    folderFilter = .all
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
                        .accessibilityLabel("新建自定义笔记")
                    }
                    Button("完成") { dismiss() }
                }
            }
            .navigationDestination(isPresented: $showNewCustomNote) {
                if let noteKey = newCustomNoteKey {
                    NoteEditorView(
                        noteKey: noteKey,
                        title: "",
                        initialFolder: folderFilter.presetFolder,
                        embeddedInNavigation: true
                    )
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    /// 真题笔记本（或全部笔记本筛选到真题来源）按试卷分组展示。
    private var groupsExamNotes: Bool {
        scope == .exam || (scope == .all && sourceFilter == .exam)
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
                initialTags: item.note.tags ?? [],
                initialPinned: item.note.isPinned == true,
                initialFolder: item.note.folder ?? "",
                initialPaperStyle: item.note.paperStyle ?? .blank,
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
        guard scope == .all, sourceFilter == .all || sourceFilter == .custom else { return false }
        guard cachedNotes.contains(where: { $0.source == .custom }) else { return false }
        return !availableTags.isEmpty || !availableFolders.isEmpty || hasUnfolderedCustom
    }

    private var customFilterBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !availableFolders.isEmpty || hasUnfolderedCustom {
                HStack(spacing: 8) {
                    Menu {
                        Button {
                            folderFilter = .all
                            ToolHaptic.tap()
                        } label: {
                            if folderFilter == .all {
                                Label("全部分组", systemImage: "checkmark")
                            } else {
                                Text("全部分组")
                            }
                        }
                        if hasUnfolderedCustom {
                            Button {
                                folderFilter = .ungrouped
                                ToolHaptic.tap()
                            } label: {
                                if folderFilter == .ungrouped {
                                    Label("未分组", systemImage: "checkmark")
                                } else {
                                    Text("未分组")
                                }
                            }
                        }
                        ForEach(availableFolders, id: \.self) { folder in
                            Button {
                                folderFilter = .named(folder)
                                ToolHaptic.tap()
                            } label: {
                                if folderFilter == .named(folder) {
                                    Label(folder, systemImage: "checkmark")
                                } else {
                                    Text(folder)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "folder")
                            Text(folderFilter.title)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(folderFilter.isActive ? .brandAccent : .primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule().fill(
                                folderFilter.isActive ? Color.brandAccent.opacity(0.12) : Color.softFill
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("分组筛选：\(folderFilter.title)")
                    if folderFilter.isActive {
                        Button("清除") {
                            folderFilter = .all
                            ToolHaptic.tap()
                        }
                        .font(.system(size: 12))
                        .foregroundColor(.brandAccent)
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
            }
            if !availableTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        tagChip(title: "全部标签", count: nil, isSelected: selectedTag == nil) {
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
            }
        }
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    private func tagChip(
        title: String,
        count: Int?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                if let count {
                    Text("\(count)")
                        .opacity(0.72)
                }
            }
            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
            .foregroundColor(isSelected ? .white : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule().fill(isSelected ? Color.brandAccent : Color.softFill)
            )
        }
        .buttonStyle(.plain)
    }

    private func isSelected(tag: String) -> Bool {
        guard let selectedTag else { return false }
        return selectedTag.caseInsensitiveCompare(tag) == .orderedSame
    }

    private var emptyTitle: String {
        let filteredSourceEmpty = scope == .all && sourceFilter != .all
        return filteredSourceEmpty ? "\(sourceFilter.title)笔记为空" : scope.emptyTitle
    }

    private var emptyMessage: String {
        if scope == .all && sourceFilter == .custom {
            return "点右上角按钮，新建一条自定义笔记。"
        }
        let filteredSourceEmpty = scope == .all && sourceFilter != .all
        return filteredSourceEmpty
            ? "在对应的单词、语法或真题里写下笔记后，会出现在这里。"
            : "在单词、语法或真题里写下的笔记，或新建的自定义笔记，会汇总到这里。"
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
            if item.source == .exam || item.source == .custom, !item.subtitle.isEmpty {
                Text(item.subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            if item.note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(item.note.hasInk ? "手写笔记" : (item.source == .custom ? "暂无正文" : "手写笔记"))
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            } else {
                Text(item.note.content)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }

    private func rebuildBase() {
        cachedNotes = store.allNotes().map { entry in
            let info = title(for: entry.key, note: entry.note)
            let inkTag = entry.note.hasInk ? "手写" : ""
            let tagText = (entry.note.tags ?? []).joined(separator: " ")
            let folderText = entry.note.folder ?? ""
            let text = SearchTextNormalizer.normalize("\(entry.note.content) \(inkTag) \(tagText) \(folderText) \(entry.key) \(info.title) \(info.subtitle) \(info.kind)")
            return NoteListItem(
                key: entry.key,
                note: entry.note,
                kind: info.kind,
                title: info.title,
                subtitle: info.subtitle,
                source: source(for: entry.key),
                searchText: text,
                examGroupID: info.examGroupID,
                examGroupTitle: info.examGroupTitle,
                questionNumber: info.questionNumber
            )
        }
        rebuildCustomFilters()
        applyFilter()
        // 真题笔记缺少本机试卷缓存时（例如由另一台设备经 iCloud 同步而来），后台补全后重建。
        noteContextLoader.prepare(keys: cachedNotes.filter { $0.source == .exam }.map(\.key), store: store)
    }

    private func rebuildCustomFilters() {
        var tagCounts: [String: (name: String, count: Int)] = [:]
        var folders = Set<String>()
        var hasUngrouped = false
        for item in cachedNotes where item.source == .custom {
            let folder = (item.note.folder ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if folder.isEmpty {
                hasUngrouped = true
            } else {
                folders.insert(folder)
            }
            for tag in item.note.tags ?? [] {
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
        availableFolders = folders.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        hasUnfolderedCustom = hasUngrouped
        if let selectedTag, !availableTags.contains(where: { $0.name.caseInsensitiveCompare(selectedTag) == .orderedSame }) {
            self.selectedTag = nil
        }
        if case .named(let folder) = folderFilter, !availableFolders.contains(folder) {
            folderFilter = .all
        }
    }

    private func applyFilter() {
        let source = scope.fixedSource ?? sourceFilter
        let baseScoped = source == .all
            ? cachedNotes
            : cachedNotes.filter { $0.source == source }
        scopedCount = baseScoped.count
        var scoped = baseScoped
        let customFilterActive = scope == .all && (source == .all || source == .custom)
        if customFilterActive {
            if let selectedTag {
                let needle = selectedTag.lowercased()
                scoped = scoped.filter { item in
                    guard item.source == .custom else { return false }
                    return (item.note.tags ?? []).contains { $0.lowercased() == needle }
                }
            }
            switch folderFilter {
            case .all:
                break
            case .ungrouped:
                scoped = scoped.filter { item in
                    guard item.source == .custom else { return false }
                    return (item.note.folder ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
            case .named(let folder):
                scoped = scoped.filter { item in
                    guard item.source == .custom else { return false }
                    return (item.note.folder ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == folder
                }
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
                toks.allSatisfy { item.searchText.contains($0) }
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
            var parts: [String] = []
            let folder = (note.folder ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !folder.isEmpty {
                parts.append("分组：\(folder)")
            }
            let tags = (note.tags ?? []).map { "#\($0)" }.joined(separator: " ")
            if !tags.isEmpty {
                parts.append(tags)
            }
            return NoteTitleInfo(
                kind: "自定义",
                title: note.displayTitle,
                subtitle: parts.joined(separator: " · "),
                examGroupID: nil,
                examGroupTitle: nil,
                questionNumber: nil
            )
        }
        let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
        let kind = parts.first ?? ""
        let id = parts.count > 1 ? parts[1] : ""
        switch kind {
        case "word":
            let w = VocabStore.shared.wordInAnyLibrary(id)
            return NoteTitleInfo(
                kind: "单词",
                title: w?.w ?? id,
                subtitle: w?.m ?? "",
                examGroupID: nil,
                examGroupTitle: nil,
                questionNumber: nil
            )
        case "grammar":
            let g = GrammarStore.shared.point(id: id)
            return NoteTitleInfo(
                kind: "语法",
                title: g?.pattern ?? id,
                subtitle: g?.displayMeaning ?? "",
                examGroupID: nil,
                examGroupTitle: nil,
                questionNumber: nil
            )
        case "exam":
            let parsed = ExamNoteResolver.parseKey(key)
            if let info = ExamNoteResolver.resolve(noteKey: key, store: store) {
                let title = info.questionNumber.map { "第 \($0) 题 · \(info.examTitle)" } ?? info.examTitle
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
                title: "真题题目",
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
