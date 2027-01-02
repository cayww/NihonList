import Foundation
import SwiftUI
import Combine
import os

private let appStoreLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "NihonList",
    category: "AppStore"
)

typealias AppInitialLoadCompletion = @MainActor (PersistedState?, SQLiteDatabase?) async -> Void

/// 以主 actor 引用类型承载启动完成回调，避免闭包参数被后台任务逃逸捕获时的 non-escaping 限制。
@MainActor
final class AppInitialLoadCompletionBox {
    let call: AppInitialLoadCompletion

    init(_ call: @escaping AppInitialLoadCompletion) {
        self.call = call
    }
}

/// Single source of truth for settings, word states, plans and study progress.
/// A plan splits a word book into N word lists; day d learns list d and reviews
/// lists first learned 1/2/4/7/15 days earlier.
@MainActor
final class AppStore: ObservableObject {
    @Published private(set) var state: PersistedState
    /// 启动后台加载（SQLite + 内置词库解码）完成后置为 true；此前界面只显示启动占位。
    @Published private(set) var isReady = false
    @Published var viewDay: Int = 1 {
        didSet {
            // 只要用户主动离开完成提示日（翻页、跳天、提前开始下一天、切换计划），就清除提示卡。
            if viewDay != wordCompletionBannerDay {
                clearWordCompletionBanner()
            }
        }
    }
    @Published private(set) var wordCompletionBannerDay: Int?
    @Published var selectedTaskID: String?
    @Published var grammarViewDay: Int = 1 {
        didSet {
            if grammarViewDay != grammarCompletionBannerDay {
                clearGrammarCompletionBanner()
            }
        }
    }
    @Published private(set) var grammarCompletionBannerDay: Int?
    @Published var grammarSelectedTaskID: String?
    @Published var toast: String? {
        didSet { toastRevision &+= 1 }
    }
    /// 每次写入 toast 都递增（包括重复同一文案），用于让 Toast 重新计时。
    private(set) var toastRevision: UInt64 = 0

    static let reviewOffsets = PlanConfig.defaultReviewOffsets
    /// 首次引导已结束标记（创建计划或跳过都算结束）；与 SetupView / RootView 的 @AppStorage 共用。
    static let setupSkippedKey = "setup.skipped"
    private static let collectionPrefix = "collection:"

    private var database: SQLiteDatabase?
    private var didStartInitialLoad = false
    typealias InitialLoadStarter = @MainActor (AppInitialLoadCompletionBox) -> Void
    private let initialLoadStarter: InitialLoadStarter
    /// 配置读写的 UserDefaults；测试可注入隔离 suite。
    private let settingsDefaults: UserDefaults
    /// 所有落库 / 自动备份写入串行执行，避免主线程被整库重写阻塞，也避免备份并发写同一文件。
    private let saveQueue = DispatchQueue(label: "com.cay.nihonlist.persistence", qos: .utility)
    private var saveTask: Task<Void, Never>?
    private var examAnswersObserver: AnyCancellable?
    private var examSessionsObserver: AnyCancellable?
    private static let examAnswersBackupPendingKey = "autoBackup.examAnswersPending"
    private var examAnswersBackupPending: Bool {
        get { UserDefaults.standard.bool(forKey: Self.examAnswersBackupPendingKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.examAnswersBackupPendingKey) }
    }
    private static let examSessionsBackupPendingKey = "autoBackup.examSessionsPending"
    private var examSessionsBackupPending: Bool {
        get { UserDefaults.standard.bool(forKey: Self.examSessionsBackupPendingKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.examSessionsBackupPendingKey) }
    }
    /// 真题作答变更序号：异步备份完成后，只有序号未变才能清除待备份标记，避免吞掉备份期间的新变更。
    private var examAnswersRevision = 0
    private var examSessionsRevision = 0
    private var lastBadgeCount: Int?

    init(settingsDefaults: UserDefaults = .standard) {
        // 首帧渲染必须保持轻量：数据库、考试存储和词库读取都放到首屏占位出现后再启动。
        self.settingsDefaults = settingsDefaults
        self.state = PersistedState()
        self.initialLoadStarter = { completion in
            // 两个 Store 的初始化器只启动各自的后台读取任务，不在主线程做 I/O。
            _ = ExamProgressStore.shared
            // 触发旧版习题作答 UserDefaults 的一次性迁移，避免重置数据后旧键又被迁回来。
            _ = ExerciseProgressStore.shared
            _ = ExamSessionStore.shared
            Task.detached(priority: .userInitiated) {
                let fm = FileManager.default
                let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
                let dir = base.appendingPathComponent("NihonList", isDirectory: true)
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let database = SQLiteDatabase(url: dir.appendingPathComponent("state.sqlite"))
                let loaded = database.loadState()
                // 首屏只等待数据库与核心词库 / 语法库；搜索索引预热放到 isReady 之后，避免拖长启动占位。
                _ = VocabStore.shared
                _ = GrammarStore.shared
                await completion.call(loaded, database)
                _ = SearchView.allRows
                _ = GrammarLibraryView.allLibraryPoints
                _ = GrammarLibraryView.searchTextCache
                _ = GrammarLibraryView.fuzzyTextCache
            }
        }
    }

    /// 测试可注入启动入口与配置存储，避免触发真实的 SQLite / 词库 / 同步副作用。
    init(initialLoadStarter: @escaping InitialLoadStarter, settingsDefaults: UserDefaults = .standard) {
        self.settingsDefaults = settingsDefaults
        self.state = PersistedState()
        self.initialLoadStarter = initialLoadStarter
    }

    /// 首屏占位出现后启动后台加载，避免启动故事板消失后因同步初始化卡出一段白屏。
    func startInitialLoadIfNeeded() {
        guard !didStartInitialLoad else { return }
        didStartInitialLoad = true
        let completion = AppInitialLoadCompletionBox { [weak self] loaded, database in
            await self?.finishInitialLoad(loaded, database: database)
        }
        initialLoadStarter(completion)
    }

    private func finishInitialLoad(_ loaded: PersistedState?, database: SQLiteDatabase?) async {
        // 练习作答与考试暂停会话的观察器在首屏就绪前安装，避免把初始加载误当成变更。
        await ExamProgressStore.shared.waitForInitialLoad()
        await ExamSessionStore.shared.waitForInitialLoad()
        self.database = database
        state = loaded ?? PersistedState()
        applyLibrarySettings()
        if let p = plan {
            applyDefaultWordViewDay(for: p)
        } else {
            clearWordCompletionBanner(notifySync: false)
        }
        if let g = grammarPlan {
            applyDefaultGrammarViewDay(for: g)
        } else {
            clearGrammarCompletionBanner(notifySync: false)
        }
        observeExamAnswers()
        observeExamSessions()
        SyncService.shared.attach(
            provideState: { [weak self] in self?.state ?? PersistedState() },
            applyState: { [weak self] newState, known in
                await self?.applySyncedStateAndWait(newState, known: known)
            },
            provideSettings: { [weak self] in
                guard let self else { return AppSettings().snapshot }
                return self.settings.snapshot
            },
            applySettings: { [weak self] newSettings in self?.applySyncedSettings(newSettings) },
            provideKanaMistakes: { KanaMistakeStore.shared.counts },
            applyKanaMistakes: { [weak self] counts in
                KanaMistakeStore.shared.replaceAll(counts)
                self?.scheduleSave(notifySync: false, forceBackup: true)
            }
        )
        SyncService.shared.start()
        syncBadgeIfNeeded()
        isReady = true
    }

    /// 真题练习作答变化后也走统一保存链路：写入 SQLite、自动备份并触发同步。
    private func observeExamAnswers() {
        guard examAnswersObserver == nil else { return }
        examAnswersObserver = ExamProgressStore.shared.$answers
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.examAnswersBackupPending = true
                    self.examAnswersRevision += 1
                    self.scheduleSave()
                }
            }
    }

    /// 考试暂停会话变化后走统一保存链路，让自动备份及时包含最新的暂停进度。
    private func observeExamSessions() {
        guard examSessionsObserver == nil else { return }
        examSessionsObserver = ExamSessionStore.shared.$sessions
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.examSessionsBackupPending = true
                    self.examSessionsRevision += 1
                    self.scheduleSave()
                }
            }
    }

    // MARK: Persistence

    private func scheduleSave(notifySync: Bool = true, forceBackup: Bool = false) {
        syncBadgeIfNeeded()
        saveTask?.cancel()
        let snapshot = state
        // 取消检查与入队必须留在同一 MainActor 任务里：detached 任务通过检查后
        // 还可能晚回到主线程，把已被 applySyncedState 取消的旧快照排在合并结果之后落盘。
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            self?.enqueueSave(snapshot, notifySync: notifySync, forceBackup: forceBackup)
        }
    }

    /// 将写入排进串行落库队列：SQLite 全量重写与自动备份都在后台队列执行，主线程只做入队。
    private func enqueueSave(_ snapshot: PersistedState, notifySync: Bool, forceBackup: Bool = false) {
        guard let database else {
            appStoreLogger.warning("数据库尚未就绪，忽略本次保存请求")
            return
        }
        let autoBackupEnabled = settings.autoBackupEnabled
        let settingsSnapshot = settings.snapshot
        let examAnswers = ExamProgressStore.shared.answers
        let examSessions = ExamSessionStore.shared.sessions
        let kanaMistakes = KanaMistakeStore.shared.counts
        // 自动备份关闭时保留该标记，否则本次真题作答 / 考试会话变化会被普通保存静默吞掉，
        // 之后重新打开自动备份也不会立即刷新当日备份。
        let forceExamAnswers = examAnswersBackupPending
        let forceExamSessions = examSessionsBackupPending
        let shouldForceBackup = forceBackup || forceExamAnswers || forceExamSessions
        let answersRevision = examAnswersRevision
        let sessionsRevision = examSessionsRevision
        saveQueue.async { [weak self] in
            database.saveState(snapshot)
            let archive = BackupArchive(
                state: snapshot,
                examAnswers: examAnswers,
                examSessions: examSessions,
                settings: settingsSnapshot,
                kanaMistakes: kanaMistakes
            )
            if let data = try? JSONEncoder().encode(archive) {
                AutoBackup.shared.backupIfNeeded(data: data, enabled: autoBackupEnabled, force: shouldForceBackup)
                if shouldForceBackup, autoBackupEnabled {
                    DispatchQueue.main.async {
                        guard let self else { return }
                        if forceExamAnswers, self.examAnswersRevision == answersRevision {
                            self.examAnswersBackupPending = false
                        }
                        if forceExamSessions, self.examSessionsRevision == sessionsRevision {
                            self.examSessionsBackupPending = false
                        }
                    }
                }
            }
            if notifySync {
                DispatchQueue.main.async {
                    SyncService.shared.scheduleSync()
                }
            }
        }
    }

    func saveNow(notifySync: Bool = true, forceBackup: Bool = false) {
        saveTask?.cancel()
        // 先确保考试暂停会话文件落到磁盘，再排入存档队列，避免进入后台 / 强杀时缺失最近快照。
        ExamSessionStore.shared.flushSynchronously()
        let snapshot = state
        enqueueSave(snapshot, notifySync: notifySync, forceBackup: forceBackup)
        syncBadgeIfNeeded()
    }

    /// 设置页通过 `@AppStorage` 直接写入的两个开关变化后调用：刷新界面并触发自动备份与同步。
    func settingsDidChange() {
        objectWillChange.send()
        scheduleSave()
    }

    /// 五十音错题计数变化后刷新自动备份并参与云端同步。
    func kanaMistakesDidChange() {
        scheduleSave(forceBackup: true)
    }

    /// 等待已排队的落库与备份全部完成（导出 / 恢复等需要确保落盘的异步场景）。
    func saveNowAndWait(notifySync: Bool = true) async {
        saveNow(notifySync: notifySync)
        await withCheckedContinuation { continuation in
            saveQueue.async { continuation.resume() }
        }
        await AutoBackup.shared.flush()
    }

    /// 应用同步合并后的配置：刷新界面、同步提醒/角标/词库等副作用，并仅写入本机。
    func applySyncedSettings(_ newSettings: AppSettingsSnapshot) {
        guard newSettings != settings.snapshot else { return }
        AppSettings.apply(newSettings, defaults: settingsDefaults)
        objectWillChange.send()
        applySettingsSideEffects()
        scheduleSave(notifySync: false, forceBackup: true)
    }

    /// 配置变化后的统一运行时副作用：当前词库、每日提醒与桌面角标。
    private func applySettingsSideEffects() {
        applyLibrarySettings()
        let s = settings
        NotificationService.shared.sync(enabled: s.reminderEnabled, hour: s.reminderHour, minute: s.reminderMinute)
        syncAppBadge(requestPermission: true)
    }

    /// 应用同步合并后的状态：更新界面并仅写入本机，不触发再次同步。
    /// `known` 与 `newState` 在同一个 saveQueue 闭包中连续落盘，保证版本号与状态不会单侧提交。
    /// 返回值表示是否已将落盘任务排入 saveQueue（database 不可用时为 false）。
    @discardableResult
    func applySyncedState(_ newState: PersistedState, known: SyncKnownMeta? = nil) -> Bool {
        // 取消挂起中的防抖保存：它捕获的旧 state 快照如果晚于本方法落盘，会把刚合并的远端数据覆盖回旧值。
        saveTask?.cancel()
        let stateChanged = newState != state
        if stateChanged {
            state = newState
            applyLibrarySettings()
            if let p = plan {
                applyDefaultWordViewDay(for: p)
            } else {
                clearWordCompletionBanner(notifySync: false)
                viewDay = 1
            }
            selectedTaskID = nil
            if let g = grammarPlan {
                applyDefaultGrammarViewDay(for: g)
            } else {
                clearGrammarCompletionBanner(notifySync: false)
                grammarViewDay = 1
            }
            grammarSelectedTaskID = nil
            syncBadgeIfNeeded()
        }
        guard let database else {
            appStoreLogger.warning("数据库尚未就绪，同步状态未落盘")
            return false
        }
        let snapshot = state
        let autoBackupEnabled = settings.autoBackupEnabled
        let settingsSnapshot = settings.snapshot
        let examAnswers = ExamProgressStore.shared.answers
        let examSessions = ExamSessionStore.shared.sessions
        let kanaMistakes = KanaMistakeStore.shared.counts
        saveQueue.async {
            if stateChanged {
                database.saveState(snapshot)
            }
            if let known {
                do {
                    try SyncFileStore.saveKnownMeta(known)
                } catch {
                    appStoreLogger.error("同步 known 元数据写入失败：\(error.localizedDescription, privacy: .public)")
                }
            }
            guard stateChanged else { return }
            let archive = BackupArchive(
                state: snapshot,
                examAnswers: examAnswers,
                examSessions: examSessions,
                settings: settingsSnapshot,
                kanaMistakes: kanaMistakes
            )
            if let data = try? JSONEncoder().encode(archive) {
                AutoBackup.shared.backupIfNeeded(data: data, enabled: autoBackupEnabled, force: true)
            }
        }
        return true
    }

    /// 应用同步结果并等待状态 / known 落盘完成后再返回，供 SyncService 在下一轮同步开始前调用。
    func applySyncedStateAndWait(_ newState: PersistedState, known: SyncKnownMeta) async {
        guard applySyncedState(newState, known: known) else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            saveQueue.async { continuation.resume() }
        }
        await AutoBackup.shared.flush()
    }

    // MARK: AI explanation cache

    private func aiCacheKey(_ kind: AIExplanationKind, id: String) -> String {
        "\(kind.rawValue):\(id)"
    }

    /// 读取已保存的 AI 释义；未生成过返回 nil。
    func cachedAIExplanation(kind: AIExplanationKind, id: String) -> String? {
        state.aiExplanations?[aiCacheKey(kind, id: id)]?.content
    }

    /// 保存 AI 释义：首次生成写入，重新生成覆盖内容（保留首次生成时间）。
    func saveAIExplanation(kind: AIExplanationKind, id: String, content: String) {
        let key = aiCacheKey(kind, id: id)
        var map = state.aiExplanations ?? [:]
        let now = Date()
        let provider = settings.aiProvider
        let model = settings.aiModel
        map[key] = AIExplanation(
            content: content,
            provider: provider.rawValue,
            model: model,
            createdAt: map[key]?.createdAt ?? now,
            updatedAt: now
        )
        state.aiExplanations = map
        saveNow()
    }

    // MARK: 句子结构解析记录

    /// 全部解析记录，按最近更新倒序。
    func sentenceAnalyses() -> [SentenceAnalysisRecord] {
        (state.sentenceAnalyses ?? [:]).values.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// 取某一句的历史解析记录（键为去掉首尾空白的原句）。
    func sentenceAnalysis(for sentence: String) -> SentenceAnalysisRecord? {
        state.sentenceAnalyses?[sentence.trimmingCharacters(in: .whitespacesAndNewlines)]
    }

    /// 保存 / 覆盖一句的解析记录；保留首次解析时间。
    func saveSentenceAnalysis(sentence: String, reference: String, result: String) {
        let key = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var map = state.sentenceAnalyses ?? [:]
        let now = Date()
        map[key] = SentenceAnalysisRecord(
            sentence: key,
            reference: reference.trimmingCharacters(in: .whitespacesAndNewlines),
            result: result,
            createdAt: map[key]?.createdAt ?? now,
            updatedAt: now
        )
        state.sentenceAnalyses = map
        saveNow()
    }

    /// 删除一条解析记录。
    func deleteSentenceAnalysis(sentence: String) {
        let key = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var map = state.sentenceAnalyses, map[key] != nil else { return }
        map.removeValue(forKey: key)
        state.sentenceAnalyses = map.isEmpty ? nil : map
        saveNow()
    }

    /// 清空全部句子结构解析记录。
    func clearSentenceAnalyses() {
        guard state.sentenceAnalyses != nil else { return }
        state.sentenceAnalyses = nil
        saveNow()
    }

    // MARK: 错题本

    /// 全部错题 / 收藏条目，按加入时间倒序。
    func wrongBookEntries() -> [WrongBookEntry] {
        (state.wrongBook ?? []).sorted { $0.addedAt > $1.addedAt }
    }

    /// 按 id 查找单条错题 / 收藏，避免为单条查询触发全量排序。
    func wrongBookEntry(id: String) -> WrongBookEntry? {
        state.wrongBook?.first { $0.id == id }
    }

    /// 是否作为错题收录（纯收藏条目不算错题）。
    func isInWrongBook(_ id: String) -> Bool {
        state.wrongBook?.contains { $0.id == id && $0.source != "收藏" } ?? false
    }

    func addWrongBook(_ entry: WrongBookEntry) {
        addWrongBooks([entry])
    }

    /// 批量加入错题本：只在最后更新一次状态并调度一次保存，避免评卷一键归集时逐题刷新界面。
    func addWrongBooks(_ entries: [WrongBookEntry]) {
        guard !entries.isEmpty else { return }
        var list = state.wrongBook ?? []
        var indexByID: [String: Int] = [:]
        indexByID.reserveCapacity(list.count)
        for (index, item) in list.enumerated() {
            indexByID[item.id] = index
        }
        var newEntries: [WrongBookEntry] = []
        var seenNewIDs: Set<String> = []
        var changed = false
        for entry in entries {
            if let idx = indexByID[entry.id] {
                var updated = list[idx]
                // 已是收藏条目：补上错题来源，同时保留收藏标记。
                updated.source = entry.source
                updated.selectedIndex = entry.selectedIndex
                updated.isFavorite = updated.isFavorite || entry.isFavorite
                if updated != list[idx] {
                    list[idx] = updated
                    changed = true
                }
            } else if seenNewIDs.insert(entry.id).inserted {
                newEntries.append(entry)
                changed = true
            }
        }
        if !newEntries.isEmpty {
            // 新条目倒序插入队首，保持批内顺序与逐条加入一致。
            list.insert(contentsOf: newEntries.reversed(), at: 0)
        }
        guard changed else { return }
        state.wrongBook = list
        scheduleSave()
    }

    func removeWrongBook(id: String) {
        guard var list = state.wrongBook, list.contains(where: { $0.id == id }) else { return }
        list.removeAll { $0.id == id }
        state.wrongBook = list
        scheduleSave()
    }

    func toggleWrongBook(_ entry: WrongBookEntry) {
        if isInWrongBook(entry.id) {
            removeWrongBookKeepingFavorite(id: entry.id)
        } else {
            addWrongBook(entry)
        }
    }

    func clearWrongBook() {
        guard state.wrongBook != nil else { return }
        state.wrongBook = nil
        scheduleSave()
    }

    /// 只清空错题本：保留纯收藏条目；同时被收藏的错题去掉错题身份后留在收藏本。
    func clearWrongBookOnly() {
        guard let list = state.wrongBook, !list.isEmpty else { return }
        var kept: [WrongBookEntry] = []
        for var entry in list {
            if entry.source == "收藏" {
                kept.append(entry)
            } else if entry.isFavorite {
                entry.source = "收藏"
                entry.selectedIndex = nil
                kept.append(entry)
            }
        }
        state.wrongBook = kept.isEmpty ? nil : kept
        scheduleSave()
    }

    /// 只清空收藏本：保留错题条目；纯收藏条目移除。
    func clearFavoritesOnly() {
        guard let list = state.wrongBook, !list.isEmpty else { return }
        var kept: [WrongBookEntry] = []
        for var entry in list {
            guard entry.isFavorite else {
                kept.append(entry)
                continue
            }
            entry.isFavorite = false
            if entry.source != "收藏" { kept.append(entry) }
        }
        state.wrongBook = kept.isEmpty ? nil : kept
        scheduleSave()
    }

    // MARK: 收藏题目（与错题本共用条目，isFavorite 标记；做对想回看的题也能单独收藏）

    func wrongBookEntries(kind: WrongBookKind) -> [WrongBookEntry] {
        let list = state.wrongBook ?? []
        let filtered: [WrongBookEntry]
        switch kind {
        case .wrong: filtered = list.filter { $0.source != "收藏" }
        case .favorite: filtered = list.filter { $0.isFavorite }
        }
        return filtered.sorted { $0.addedAt > $1.addedAt }
    }

    /// 只统计数量，不为了计数触发全量排序。
    func wrongBookCount(kind: WrongBookKind) -> Int {
        let list = state.wrongBook ?? []
        switch kind {
        case .wrong: return list.reduce(0) { $0 + ($1.source != "收藏" ? 1 : 0) }
        case .favorite: return list.reduce(0) { $0 + ($1.isFavorite ? 1 : 0) }
        }
    }

    func isFavorite(_ id: String) -> Bool {
        state.wrongBook?.first { $0.id == id && $0.isFavorite } != nil
    }

    func favoriteCount() -> Int {
        (state.wrongBook ?? []).filter { $0.isFavorite }.count
    }

    /// 收藏 / 取消收藏。若该题已是错题，则只切换收藏标记，保留错题来源；
    /// 若从未收录，则新建一条 source="收藏" 的条目。
    func toggleFavorite(_ entry: WrongBookEntry) {
        var list = state.wrongBook ?? []
        if let idx = list.firstIndex(where: { $0.id == entry.id }) {
            let favorite = !list[idx].isFavorite
            list[idx].isFavorite = favorite
            if !favorite && list[idx].source == "收藏" {
                list.remove(at: idx)
            }
            state.wrongBook = list.isEmpty ? nil : list
            scheduleSave()
            return
        }
        var added = entry
        added.isFavorite = true
        added.source = "收藏"
        list.insert(added, at: 0)
        state.wrongBook = list
        scheduleSave()
    }

    /// 移出错题本时：纯收藏条目直接移除；错题且被收藏的只去掉错题身份、保留在收藏；否则移除条目。
    func removeWrongBookKeepingFavorite(id: String) {
        guard var list = state.wrongBook, let idx = list.firstIndex(where: { $0.id == id }) else { return }
        let entry = list[idx]
        if entry.source == "收藏" {
            list.remove(at: idx)
        } else if entry.isFavorite {
            list[idx].source = "收藏"
            list[idx].selectedIndex = nil
        } else {
            list.remove(at: idx)
        }
        state.wrongBook = list.isEmpty ? nil : list
        scheduleSave()
    }

    // MARK: 个人笔记

    func note(for key: String) -> String {
        state.notes?[key]?.content ?? ""
    }

    /// 已保存的手写墨迹；没有手写返回空 Data。
    func noteInk(for key: String) -> Data {
        state.notes?[key]?.inkData ?? Data()
    }

    /// 文字、手写或随记标题任一非空都算有笔记。
    func hasNote(for key: String) -> Bool {
        guard let note = state.notes?[key] else { return false }
        let title = note.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !title.isEmpty
            || note.hasInk
    }

    /// 保存笔记：文字与手写都为空时删除条目；内容未变化时直接返回，避免无修改退出也刷新更新时间。
    /// 纸张样式、线距与手写页数对单词 / 语法 / 题目等关联笔记同样生效；未传入时沿用已保存的设置。
    /// 返回操作后该键是否仍存在已保存笔记，供编辑器区分本地清空与远端删除。
    @discardableResult
    func setNote(
        _ content: String,
        inkData: Data? = nil,
        for key: String,
        paperStyle: NotePaperStyle? = nil,
        paperDensity: NotePaperDensity? = nil,
        handwritingPageCount: Int? = nil,
        handwritingPageHeight: Double? = nil
    ) -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let ink = (inkData?.isEmpty ?? true) ? nil : inkData
        var map = state.notes ?? [:]
        if trimmed.isEmpty && ink == nil {
            if map.removeValue(forKey: key) != nil {
                state.notes = map.isEmpty ? nil : map
                scheduleSave()
            }
            return false
        }
        let existing = map[key]
        let existingInk = existing?.hasInk == true ? existing?.inkData : nil
        let targetPaperStyle = paperStyle ?? existing?.paperStyle ?? .blank
        let targetPaperDensity = paperDensity ?? existing?.paperDensity ?? .standard
        let targetPageCount: Int? = ink == nil
            ? nil
            : max(handwritingPageCount ?? existing?.handwritingPageCount ?? 1, 1)
        let targetPageHeight: Double? = {
            guard ink != nil else { return nil }
            guard let value = handwritingPageHeight ?? existing?.handwritingPageHeight,
                  value.isFinite, value > 1 else { return nil }
            return value
        }()
        if let existing {
            let existingPaperStyle = existing.paperStyle ?? .blank
            let existingPaperDensity = existing.paperDensity ?? .standard
            if existing.content == content,
               existingInk == ink,
               existingPaperStyle == targetPaperStyle,
               existingPaperDensity == targetPaperDensity,
               existing.handwritingPageCount == targetPageCount,
               existing.handwritingPageHeight == targetPageHeight {
                return true
            }
        }
        let now = Date()
        var updated = existing ?? UserNote(content: content, createdAt: now, updatedAt: now)
        updated.seedSyncFieldEditedAtIfNeeded()
        updated.content = content
        updated.updatedAt = now
        updated.inkData = ink
        updated.paperStyle = targetPaperStyle == .blank ? nil : targetPaperStyle
        updated.paperDensity = targetPaperDensity == .standard ? nil : targetPaperDensity
        updated.handwritingPageCount = targetPageCount
        updated.handwritingPageHeight = targetPageHeight
        var changedFields: [NoteSyncField] = [.updatedAt]
        if existing?.content != content { changedFields.append(.content) }
        if existing?.paperStyle != updated.paperStyle { changedFields.append(.paperStyle) }
        if existing?.paperDensity != updated.paperDensity { changedFields.append(.paperDensity) }
        if existing?.inkData != updated.inkData
            || existing?.handwritingPageCount != targetPageCount
            || existing?.handwritingPageHeight != targetPageHeight {
            changedFields.append(.ink)
        }
        if existingInk != ink {
            if ink == nil {
                updated.clearHandwritingOCR()
            } else {
                updated.captureHandwritingOCRBaselineForEdit()
            }
            changedFields.append(contentsOf: [.ocrResult, .ocrBaseline])
        }
        updated.markSyncFieldsEdited(changedFields, at: now)
        map[key] = updated
        state.notes = map.isEmpty ? nil : map
        scheduleSave()
        return true
    }

    /// 保存随记：标题、标签与置顶状态随同一条 `UserNote` 进入现有 SQLite / 备份 / 云端同步。
    /// 标题、正文与手写都为空时删除条目（仅剩标签或置顶不单独保留）。
    /// 返回操作后该键是否仍存在已保存笔记，供编辑器区分本地清空与远端删除。
    @discardableResult
    func setCustomNote(
        key: String,
        title: String,
        content: String,
        inkData: Data?,
        tags: [String],
        isPinned: Bool,
        paperStyle: NotePaperStyle,
        paperDensity: NotePaperDensity = .standard,
        handwritingPageCount: Int? = nil,
        handwritingPageHeight: Double? = nil
    ) -> Bool {
        let cleanTitle = UserNote.normalizedTitle(title)
        let cleanContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let ink = (inkData?.isEmpty ?? true) ? nil : inkData
        let cleanTags = Self.normalizedNoteTags(tags)
        var map = state.notes ?? [:]
        if cleanTitle.isEmpty && cleanContent.isEmpty && ink == nil {
            if map.removeValue(forKey: key) != nil {
                state.notes = map.isEmpty ? nil : map
                scheduleSave()
            }
            return false
        }
        let existing = map[key]
        let existingInk = existing?.hasInk == true ? existing?.inkData : nil
        let targetPageCount: Int? = ink == nil
            ? nil
            : max(handwritingPageCount ?? existing?.handwritingPageCount ?? 1, 1)
        let targetPageHeight: Double? = {
            guard ink != nil else { return nil }
            guard let value = handwritingPageHeight ?? existing?.handwritingPageHeight,
                  value.isFinite, value > 1 else { return nil }
            return value
        }()
        if let existing {
            let existingPinned = existing.isPinned ?? false
            let existingTags = existing.effectiveTags
            let existingPaperStyle = existing.paperStyle ?? .blank
            let existingPaperDensity = existing.paperDensity ?? .standard
            if (existing.title ?? "") == cleanTitle,
               existing.content == content,
               existingInk == ink,
               existingPinned == isPinned,
               existingTags == cleanTags,
               existingPaperStyle == paperStyle,
               existingPaperDensity == paperDensity,
               existing.handwritingPageCount == targetPageCount,
               existing.handwritingPageHeight == targetPageHeight {
                return true
            }
        }
        let now = Date()
        var updated = existing ?? UserNote(content: content, createdAt: now, updatedAt: now)
        updated.seedSyncFieldEditedAtIfNeeded()
        updated.title = cleanTitle.isEmpty ? nil : cleanTitle
        updated.content = content
        updated.updatedAt = now
        updated.inkData = ink
        updated.isPinned = isPinned ? true : nil
        updated.tags = cleanTags.isEmpty ? nil : cleanTags
        updated.paperStyle = paperStyle == .blank ? nil : paperStyle
        updated.paperDensity = paperDensity == .standard ? nil : paperDensity
        updated.handwritingPageCount = targetPageCount
        updated.handwritingPageHeight = targetPageHeight
        var changedFields: [NoteSyncField] = [.updatedAt]
        if existing?.title != updated.title { changedFields.append(.title) }
        if existing?.content != content { changedFields.append(.content) }
        if existing?.tags != updated.tags { changedFields.append(.tags) }
        if existing?.isPinned != updated.isPinned { changedFields.append(.isPinned) }
        if existing?.paperStyle != updated.paperStyle { changedFields.append(.paperStyle) }
        if existing?.paperDensity != updated.paperDensity { changedFields.append(.paperDensity) }
        if existing?.inkData != updated.inkData
            || existing?.handwritingPageCount != targetPageCount
            || existing?.handwritingPageHeight != targetPageHeight {
            changedFields.append(.ink)
        }
        if existingInk != ink {
            if ink == nil {
                updated.clearHandwritingOCR()
            } else {
                updated.captureHandwritingOCRBaselineForEdit()
            }
            changedFields.append(contentsOf: [.ocrResult, .ocrBaseline])
        }
        updated.markSyncFieldsEdited(changedFields, at: now)
        map[key] = updated
        state.notes = map.isEmpty ? nil : map
        scheduleSave()
        return true
    }

    /// 随记标签上限与单个标签长度上限；标签面板与规范化共用，避免两处口径漂移。
    static let noteTagLimit = 10
    static let noteTagLengthLimit = 16

    /// 标签规范化：去首尾空白与 #、按空白/逗号/顿号拆分、去重并保持原顺序；最多保留 10 个、每个最多 16 字。
    static func normalizedNoteTags(_ rawTags: [String]) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",，、#"))
        for raw in rawTags {
            for piece in raw.components(separatedBy: separators) {
                let tag = String(piece.trimmingCharacters(in: .whitespacesAndNewlines).prefix(noteTagLengthLimit))
                guard !tag.isEmpty else { continue }
                let folded = tag.lowercased()
                guard seen.insert(folded).inserted else { continue }
                result.append(tag)
                if result.count >= noteTagLimit { return result }
            }
        }
        return result
    }

    func allNotes() -> [(key: String, note: UserNote)] {
        (state.notes ?? [:]).map { ($0.key, $0.value) }
            .sorted { $0.note.updatedAt > $1.note.updatedAt }
    }

    /// 只统计笔记数量，不触发列表排序。
    func noteCount() -> Int {
        state.notes?.count ?? 0
    }

    /// 回写后台手写识别结果。只有当前墨迹哈希仍与识别时一致才写入，避免旧任务覆盖新笔迹。
    /// 不改变笔记的 `updatedAt`，避免识别完成把笔记顶到列表最前面。
    func applyHandwritingOCRResult(_ result: HandwritingOCRResult, for key: String) {
        guard var map = state.notes,
              var note = map[key],
              let ink = note.inkData,
              !ink.isEmpty,
              HandwritingOCRService.inkHash(for: ink) == result.inkHash else {
            return
        }
        // 已同步来的更新版本识别结果不能被本机较旧引擎迟到的任务覆盖。
        if let existingVersion = note.handwritingOCRVersion,
           existingVersion > result.version,
           note.handwritingOCRInkHash == result.inkHash {
            return
        }
        // 用户手动校正过的同墨迹识别结果优先级最高；强制重识别会先清掉校正标记。
        if note.handwritingOCRUserCorrected == true,
           note.handwritingOCRInkHash == result.inkHash {
            return
        }
        // 同版本下，比当前 OCR 更新更早的迟到任务不能覆盖新内容。
        if note.handwritingOCRInkHash == result.inkHash,
           note.handwritingOCRVersion == result.version,
           let existingUpdatedAt = note.handwritingOCRUpdatedAt,
           existingUpdatedAt > result.recognizedAt {
            return
        }
        let hasBaseline = note.handwritingOCRBaselineText != nil
            || note.handwritingOCRBaselineLines != nil
            || note.handwritingOCRBaselineStrokeIDs != nil
            || note.handwritingOCRBaselineVersion != nil
        if note.handwritingOCRInkHash == result.inkHash,
           note.handwritingOCRVersion == result.version,
           note.handwritingOCRText == result.text,
           note.handwritingOCRIndexText == result.indexText,
           note.handwritingOCRLines == result.lines,
           !hasBaseline {
            return
        }
        note.seedSyncFieldEditedAtIfNeeded()
        note.handwritingOCRText = result.text
        note.handwritingOCRIndexText = result.indexText
        note.handwritingOCRLines = result.lines
        note.handwritingOCRStrokeIDs = result.strokeIDs
        note.handwritingOCRInkHash = result.inkHash
        note.handwritingOCRVersion = result.version
        note.handwritingOCRUpdatedAt = result.recognizedAt
        note.handwritingOCRBaselineText = nil
        note.handwritingOCRBaselineLines = nil
        note.handwritingOCRBaselineStrokeIDs = nil
        note.handwritingOCRBaselineVersion = nil
        note.handwritingOCRUserCorrected = nil
        note.markSyncFieldsEdited([.ocrResult, .ocrBaseline, .ocrUserCorrected], at: result.recognizedAt)
        map[key] = note
        state.notes = map
        scheduleSave()
    }

    /// 写回用户对识别结果的手动校正。保留墨迹哈希和识别版本，避免后台扫描把校正覆盖掉；
    /// 墨迹以后发生变化时仍会由 `clearHandwritingOCR()` 一并清理。
    func applyHandwritingOCRCorrection(
        text: String,
        lines: [NoteHandwritingLine]?,
        for key: String
    ) {
        guard var map = state.notes,
              var note = map[key],
              note.hasInk else {
            return
        }
        note.seedSyncFieldEditedAtIfNeeded()
        let now = Date()
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let lines {
            let cleanedLines = lines.compactMap { raw -> NoteHandwritingLine? in
                var line = raw
                let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                line.text = trimmed
                return line
            }
            note.handwritingOCRLines = cleanedLines
            note.handwritingOCRText = cleanedLines.map(\.text).joined(separator: "\n")
        } else {
            note.handwritingOCRText = trimmedText
        }
        // 旧候选文本可能仍包含被用户纠正掉的错误写法，保留它会绕过手动校正继续命中。
        note.handwritingOCRIndexText = nil
        note.handwritingOCRUpdatedAt = now
        note.handwritingOCRBaselineText = nil
        note.handwritingOCRBaselineLines = nil
        note.handwritingOCRBaselineStrokeIDs = nil
        note.handwritingOCRBaselineVersion = nil
        note.handwritingOCRUserCorrected = true
        note.markSyncFieldsEdited([.ocrResult, .ocrBaseline, .ocrUserCorrected], at: now)
        map[key] = note
        state.notes = map
        scheduleSave()
    }

    /// 丢弃当前识别结果和稳定基线，让整篇墨迹按最新引擎完整重识别一次。
    /// 用于旧结果本身不准确、希望接受新识别结果的场景。
    func resetHandwritingOCRForFreshRecognition(for key: String) {
        guard var map = state.notes,
              var note = map[key],
              note.hasInk else {
            return
        }
        note.seedSyncFieldEditedAtIfNeeded()
        let resetAt = Date()
        note.clearHandwritingOCR()
        note.markSyncFieldsEdited([.ocrResult, .ocrBaseline, .ocrUserCorrected], at: resetAt)
        map[key] = note
        state.notes = map
        scheduleSave()
    }

    /// 清空笔记本（全部文字与手写笔记）。
    func clearAllNotes() {
        guard state.notes != nil else { return }
        state.notes = nil
        scheduleSave()
    }

    // MARK: 学习会话时长

    private var studySessionStart: Date? = nil

    func beginStudySession() {
        guard studySessionStart == nil else { return }
        studySessionStart = Date()
    }

    /// 结束当前前台会话，时长 >= 15 秒才计入，避免短暂切屏误记。
    func endStudySession() {
        guard let start = studySessionStart else { return }
        studySessionStart = nil
        let end = Date()
        let seconds = Int(end.timeIntervalSince(start))
        guard seconds >= 15 else { return }
        var list = state.studySessions ?? []
        list.append(StudySession(
            id: UUID().uuidString,
            startedAt: start,
            endedAt: end,
            durationSeconds: seconds,
            kind: "study"
        ))
        // 只保留最近 1000 段会话
        if list.count > 1000 { list = Array(list.suffix(1000)) }
        state.studySessions = list
        // 退到后台/切走时立即落盘，避免延迟写入被系统挂起
        saveNow(notifySync: false)
    }

    /// 指定日期（dayKey）的学习时长（秒）。
    func studySeconds(dayKey: String) -> Int {
        (state.studySessions ?? []).reduce(0) { total, s in
            total + (Self.dayKey(s.startedAt) == dayKey ? s.durationSeconds : 0)
        }
    }

    /// 最近 N 天（含今天）的每日学习时长（秒），键为 dayKey。
    func studySecondsByDay(lastDays: Int) -> [String: Int] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let start = cal.date(byAdding: .day, value: -(lastDays - 1), to: today) ?? today
        var out: [String: Int] = [:]
        for s in (state.studySessions ?? []) where s.startedAt >= start {
            let key = Self.dayKey(s.startedAt)
            out[key, default: 0] += s.durationSeconds
        }
        return out
    }

    func totalStudySeconds() -> Int {
        (state.studySessions ?? []).reduce(0) { $0 + $1.durationSeconds }
    }

    // MARK: 考试记录

    func examRecords() -> [ExamRecord] {
        (state.examRecords ?? []).sorted { $0.finishedAt > $1.finishedAt }
    }

    func addExamRecord(_ record: ExamRecord) {
        var list = state.examRecords ?? []
        list.insert(record, at: 0)
        // 只保留最近 200 条，避免状态文件无限增长
        if list.count > 200 { list = Array(list.prefix(200)) }
        state.examRecords = list
        scheduleSave()
    }

    func clearExamRecords() {
        guard state.examRecords != nil else { return }
        state.examRecords = nil
        scheduleSave()
    }

    // MARK: Backup (export / import)

    /// 导出全部数据（学习状态、练习作答、考试会话、五十音错题与 UserDefaults 配置）为 JSON。
    func exportBackup() -> Data? {
        // 导出直接编码内存中的最新快照，不等待磁盘队列；这里仅顺带安排一次本地保存与自动备份，
        // 并明确不触发 WebDAV 同步。
        saveNow(notifySync: false)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let archive = BackupArchive(
            state: state,
            examAnswers: ExamProgressStore.shared.answers,
            examSessions: ExamSessionStore.shared.sessions,
            settings: settings.snapshot,
            kanaMistakes: KanaMistakeStore.shared.counts
        )
        return try? encoder.encode(archive)
    }

    /// 从备份 JSON 恢复全部数据；文件损坏或版本不兼容时不改动现有数据。
    func importBackup(from data: Data, notifySync: Bool = true) -> BackupImportResult {
        let decoded: BackupArchive
        do {
            decoded = try JSONDecoder().decode(BackupArchive.self, from: data)
        } catch let error as BackupArchiveError {
            return error == .unsupportedVersion ? .unsupportedVersion : .invalid
        } catch {
            return .invalid
        }
        AppSettings.apply(decoded.settings, defaults: settingsDefaults)
        objectWillChange.send()
        state = decoded.state
        ExamProgressStore.shared.replaceAll(decoded.examAnswers)
        ExamSessionStore.shared.replaceAll(decoded.examSessions)
        KanaMistakeStore.shared.replaceAll(decoded.kanaMistakes ?? [:])
        applySettingsSideEffects()
        if let p = plan {
            applyDefaultWordViewDay(for: p)
        } else {
            clearWordCompletionBanner(notifySync: false)
            viewDay = 1
        }
        selectedTaskID = nil
        if let g = grammarPlan {
            applyDefaultGrammarViewDay(for: g)
        } else {
            clearGrammarCompletionBanner(notifySync: false)
            grammarViewDay = 1
        }
        grammarSelectedTaskID = nil
        saveNow(notifySync: notifySync, forceBackup: true)
        return .success
    }

    // MARK: Library context

    var vocabLibrary: VocabLibrary { settings.vocabLibrary }
    var grammarLibrary: GrammarLibrary { settings.grammarLibrary }

    static func library(forPlanKey key: String) -> VocabLibrary {
        VocabLibrary.allCases.first { key.hasPrefix($0.planKeyPrefix) } ?? .standard
    }

    static func grammarLibrary(forPlanKey key: String) -> GrammarLibrary {
        GrammarLibrary.allCases.first { key.hasPrefix($0.planKeyPrefix) } ?? .standard
    }

    static func levelPlanKey(level: JLPTLevel, library: VocabLibrary) -> String {
        let suffix = level == .unleveled ? "未分级" : level.rawValue
        return library.planKeyPrefix + suffix
    }

    static func parseLevelPlanKey(_ key: String) -> (library: VocabLibrary, level: JLPTLevel)? {
        let library = Self.library(forPlanKey: key)
        let prefix = library.planKeyPrefix
        guard key.hasPrefix(prefix) else { return nil }
        let rest = String(key.dropFirst(prefix.count))
        let raw = rest == "未分级" ? "" : rest
        guard let level = JLPTLevel(rawValue: raw) else { return nil }
        return (library, level)
    }

    static func collectionPlanKey(collectionID: String, library: VocabLibrary) -> String {
        library.planKeyPrefix + collectionPrefix + collectionID
    }

    static func grammarCollectionPlanKey(collectionID: String, library: GrammarLibrary) -> String {
        library.planKeyPrefix + collectionPrefix + collectionID
    }

    func grammarLevelKey(_ level: String) -> String {
        grammarLibrary.planKeyPrefix + level
    }

    func grammarCollectionKey(_ collectionID: String) -> String {
        Self.grammarCollectionPlanKey(collectionID: collectionID, library: grammarLibrary)
    }

    /// 依据设置同步两个内置库的当前版本，并清理与当前词库/语法库不匹配的当前计划指针。
    private func applySelectedVocabLibrary(_ library: VocabLibrary) {
        updateSettings { $0.vocabLibraryRaw = library == .standard ? nil : library.rawValue }
        VocabStore.shared.selectLibrary(library)
    }

    private func applySelectedGrammarLibrary(_ library: GrammarLibrary) {
        updateSettings { $0.grammarLibraryRaw = library == .standard ? nil : library.rawValue }
        GrammarStore.shared.selectLibrary(library)
    }

    /// Align active library with current plan.
    private func applyLibrarySettings() {
        if let raw = state.lastLevelRaw, state.plans[raw] == nil {
            state.lastLevelRaw = nil
        }
        if let raw = state.grammarLastKeyRaw, (state.grammarPlans ?? [:])[raw] == nil {
            state.grammarLastKeyRaw = nil
        }
        if let raw = state.lastLevelRaw {
            applySelectedVocabLibrary(Self.library(forPlanKey: raw))
        } else {
            VocabStore.shared.selectLibrary(vocabLibrary)
        }
        if let raw = state.grammarLastKeyRaw {
            applySelectedGrammarLibrary(Self.grammarLibrary(forPlanKey: raw))
        } else {
            GrammarStore.shared.selectLibrary(grammarLibrary)
        }
    }


    // MARK: Plan access

    var activeLevel: JLPTLevel? {
        guard let key = activePlanKey, let parsed = Self.parseLevelPlanKey(key) else { return nil }
        return parsed.level
    }

    var activeCollectionID: String? {
        guard let key = activePlanKey else { return nil }
        let library = Self.library(forPlanKey: key)
        let prefix = library.planKeyPrefix + Self.collectionPrefix
        guard key.hasPrefix(prefix) else { return nil }
        let id = String(key.dropFirst(prefix.count))
        return VocabStore.shared.collection(id: id, library: library) != nil ? id : nil
    }

    var activeCollection: VocabCollection? {
        guard let id = activeCollectionID, let key = activePlanKey else { return nil }
        return VocabStore.shared.collection(id: id, library: Self.library(forPlanKey: key))
    }

    var activeTitle: String {
        if let collection = activeCollection { return collection.name }
        return activeLevel?.title ?? "—"
    }

    /// 当前计划来源说明，如「标准词库 · 精选合集」「扩展词库 · 词书」「扩展词库 · JLPT 分级」。
    var activeSourceNote: String {
        guard let p = plan else { return "" }
        return sourceNote(for: p.config)
    }

    func sourceNote(for config: PlanConfig) -> String {
        let library = config.library
        if let collectionID = config.collectionID,
           let collection = VocabStore.shared.collection(id: collectionID, library: library) {
            let kind = collection.id.hasPrefix("book:") ? "扩展词书" : (library == .standard ? "精选合集" : "词书")
            return "\(library.title) · \(kind)"
        }
        return "\(library.title) · JLPT 分级"
    }

    var activePlanKey: String? {
        guard let raw = state.lastLevelRaw, state.plans[raw] != nil else { return nil }
        return raw
    }

    var plan: PlanProgress? {
        guard let key = activePlanKey else { return nil }
        return state.plans[key]
    }

    func plan(for level: JLPTLevel, library: VocabLibrary? = nil) -> PlanProgress? {
        let lib = library ?? vocabLibrary
        return state.plans[Self.levelPlanKey(level: level, library: lib)]
    }

    func plan(forCollection collectionID: String, library: VocabLibrary? = nil) -> PlanProgress? {
        let lib = library ?? vocabLibrary
        return state.plans[Self.collectionPlanKey(collectionID: collectionID, library: lib)]
    }

    func planKey(for config: PlanConfig) -> String {
        let library = config.library
        if let collectionID = config.collectionID {
            return Self.collectionPlanKey(collectionID: collectionID, library: library)
        }
        return Self.levelPlanKey(level: config.level, library: library)
    }

    func planTitle(for config: PlanConfig) -> String {
        if let collectionID = config.collectionID,
           let collection = VocabStore.shared.collection(id: collectionID, library: config.library) {
            return collection.name
        }
        return config.level.title
    }

    /// 计划库中的单词计划条目：跨标准 / 扩展两套词库与全部词书合集。切换不会删除其他计划。
    struct WordPlanEntry: Identifiable {
        let key: String
        let title: String
        let subtitle: String
        let plan: PlanProgress
        let order: Int
        var id: String { key }
        var wordCount: Int { plan.lists.reduce(0) { $0 + $1.count } }
    }

    func wordPlanEntries() -> [WordPlanEntry] {
        var entries: [WordPlanEntry] = []
        for (libIndex, library) in VocabLibrary.allCases.enumerated() {
            let base = libIndex * 1000
            for (idx, level) in library.levels.enumerated() {
                let key = Self.levelPlanKey(level: level, library: library)
                if let p = state.plans[key] {
                    let subtitle = level == .unleveled
                        ? "\(library.title) · 其他词汇"
                        : "\(library.title) · JLPT 分级"
                    entries.append(WordPlanEntry(key: key, title: level.title, subtitle: subtitle, plan: p, order: base + idx))
                }
            }
            for (idx, collection) in VocabStore.shared.collections(for: library).enumerated() {
                let key = Self.collectionPlanKey(collectionID: collection.id, library: library)
                if let p = state.plans[key] {
                    let kind = collection.id.hasPrefix("book:") ? "扩展词书" : (library == .standard ? "精选合集" : "词书")
                    let subtitle = "\(library.title) · \(kind)"
                    entries.append(WordPlanEntry(key: key, title: collection.name, subtitle: subtitle, plan: p, order: base + 100 + idx))
                }
            }
        }
        return entries.sorted { $0.order < $1.order }
    }

    /// 计划是否被延后到未来某天开始（如「明天开始」）。
    func isPlanDeferred(startDate: String?) -> Bool {
        guard let startDate, !startDate.isEmpty else { return false }
        return startDate > Self.dayKey()
    }

    /// 今天该模块是否已经完成打卡。
    func hasCheckedInToday(for subject: PlanSubject) -> Bool {
        let rec = state.studyLog[Self.dayKey()]
        switch subject {
        case .words: return rec?.wordCheckedIn == true
        case .grammar: return rec?.grammarCheckedIn == true
        }
    }

    /// 指定计划今天是否已经完成过打卡（同一天先后打卡多个计划时按计划键区分）。
    func isPlanCompletedToday(subject: PlanSubject, key: String) -> Bool {
        let rec = state.studyLog[Self.dayKey()]
        switch subject {
        case .words:
            guard let rec, rec.wordCheckedIn else { return false }
            return rec.wordCheckedPlanKeys.contains(key)
        case .grammar:
            guard let rec, rec.grammarCheckedIn else { return false }
            return rec.grammarCheckedPlanKeys.contains(key)
        }
    }

    // MARK: 打卡完成提示卡（显式状态，随 PersistedState 同步）
    // 完成当天时 currentDay 会提前推进并同步；提示卡也须同步，否则另一台设备
    // 收到 currentDay=N+1 后直接显示下一天词单，跳过「提前开始下一天」提示。

    private func encodedBanner(planKey: String, day: Int) -> String {
        "\(planKey)\n\(Self.dayKey())\n\(day)"
    }

    private func decodedBanner(raw: String?, planKey: String?) -> Int? {
        guard let planKey, let raw else { return nil }
        let parts = raw.components(separatedBy: "\n")
        guard parts.count == 3, parts[0] == planKey, parts[1] == Self.dayKey(),
              let day = Int(parts[2]), day >= 1 else { return nil }
        return day
    }

    private func restoreWordCompletionBanner(for p: PlanProgress, planKey: String?) -> Int? {
        let current = min(max(1, p.currentDay), maxDay(p))
        guard let day = decodedBanner(raw: state.wordCompletionBannerRaw, planKey: planKey),
              day == current || day == current - 1,
              dayComplete(day) else { return nil }
        return day
    }

    private func restoreGrammarCompletionBanner(for p: GrammarPlanProgress, planKey: String?) -> Int? {
        let current = min(max(1, p.currentDay), grammarMaxDay(p))
        guard let day = decodedBanner(raw: state.grammarCompletionBannerRaw, planKey: planKey),
              day == current || day == current - 1,
              grammarDayComplete(day) else { return nil }
        return day
    }

    /// 设置默认浏览天；若该计划今天刚完成打卡且用户尚未主动离开完成卡，则恢复到完成提示日。
    private func applyDefaultWordViewDay(for p: PlanProgress) {
        let key = planKey(for: p.config)
        let restored = restoreWordCompletionBanner(for: p, planKey: key)
        wordCompletionBannerDay = restored
        if restored == nil {
            state.wordCompletionBannerRaw = nil
        }
        viewDay = restored ?? min(max(1, p.currentDay), maxDay(p))
    }

    private func applyDefaultGrammarViewDay(for p: GrammarPlanProgress) {
        let restored = restoreGrammarCompletionBanner(for: p, planKey: grammarActiveKey)
        grammarCompletionBannerDay = restored
        if restored == nil {
            state.grammarCompletionBannerRaw = nil
        }
        grammarViewDay = restored ?? min(max(1, p.currentDay), grammarMaxDay(p))
    }

    private func showWordCompletionBanner(day: Int, planKey: String) {
        wordCompletionBannerDay = day
        state.wordCompletionBannerRaw = encodedBanner(planKey: planKey, day: day)
    }

    private func showGrammarCompletionBanner(day: Int, planKey: String) {
        grammarCompletionBannerDay = day
        state.grammarCompletionBannerRaw = encodedBanner(planKey: planKey, day: day)
    }

    private func clearWordCompletionBanner(notifySync: Bool = true) {
        wordCompletionBannerDay = nil
        guard state.wordCompletionBannerRaw != nil else { return }
        state.wordCompletionBannerRaw = nil
        if notifySync { scheduleSave() }
    }

    private func clearGrammarCompletionBanner(notifySync: Bool = true) {
        grammarCompletionBannerDay = nil
        guard state.grammarCompletionBannerRaw != nil else { return }
        state.grammarCompletionBannerRaw = nil
        if notifySync { scheduleSave() }
    }

    /// 切换单词计划（保留所有计划的原有数据），并同步浏览词库为该计划所属库。目标计划不存在时返回 false。
    /// - Parameter deferToTomorrow: 今天已打卡后切换计划时，选择把目标计划延后到明天开始。
    @discardableResult
    func switchWordPlan(key: String, deferToTomorrow: Bool = false) -> Bool {
        guard var p = state.plans[key] else { return false }
        if deferToTomorrow {
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            p.startDate = Self.dayKey(tomorrow)
        } else if let start = p.startDate, start > Self.dayKey() {
            // 用户选择「今天先学新计划」或直接切回计划时，取消之前设置的延后开始。
            p.startDate = nil
        }
        state.plans[key] = p
        state.lastLevelRaw = key
        applySelectedVocabLibrary(Self.library(forPlanKey: key))
        if deferToTomorrow {
            clearWordCompletionBanner()
            viewDay = 1
        } else {
            applyDefaultWordViewDay(for: p)
        }
        selectedTaskID = nil
        saveNow()
        return true
    }

    private func markWordPlanCheckedInToday(_ key: String?) {
        guard let key else { return }
        updateStudyLog { rec in
            if !rec.wordCheckedPlanKeys.contains(key) { rec.wordCheckedPlanKeys.append(key) }
        }
    }

    private func markGrammarPlanCheckedInToday(_ key: String?) {
        guard let key else { return }
        updateStudyLog { rec in
            if !rec.grammarCheckedPlanKeys.contains(key) { rec.grammarCheckedPlanKeys.append(key) }
        }
    }

    /// 删除计划库中的指定单词计划；删除当前计划时自动切到最近创建的其他计划（可跨库）。
    func deleteWordPlan(key: String) {
        guard state.plans[key] != nil else { return }
        state.plans.removeValue(forKey: key)
        if state.lastLevelRaw == key {
            if let next = state.plans.max(by: { $0.value.config.createdAt < $1.value.config.createdAt }) {
                state.lastLevelRaw = next.key
                applySelectedVocabLibrary(Self.library(forPlanKey: next.key))
                applyDefaultWordViewDay(for: next.value)
            } else {
                state.lastLevelRaw = nil
                clearWordCompletionBanner()
                viewDay = 1
            }
            selectedTaskID = nil
        }
        saveNow()
    }

    func maxDay(_ p: PlanProgress) -> Int {
        p.lists.count + (p.config.effectiveReviewOffsets.max() ?? 15)
    }

    var settings: AppSettings { AppSettings(defaults: settingsDefaults) }

    func updateSettings(_ body: (inout AppSettings) -> Void) {
        let before = settings.snapshot
        var s = settings
        body(&s)
        let after = s.snapshot
        guard after != before else { return }
        // 所有配置项由 AppSettings 的 UserDefaults 计算属性即时落盘；有实际变化时通知界面，
        // 并走统一保存链路，让自动备份与云端同步都拿到最新配置。
        objectWillChange.send()
        scheduleSave()
    }

    // MARK: Word lookup / states

    func word(_ id: String) -> VocabWord? {
        VocabStore.shared.wordInAnyLibrary(id)
    }

    func hardness(_ id: String) -> Int { state.wordStates[id]?.hardness ?? 0 }

    func meaning(for word: VocabWord) -> String {
        if let override = state.wordStates[word.id]?.meaningOverride, !override.isEmpty { return override }
        return word.m
    }

    func isStarred(_ id: String) -> Bool { state.wordStates[id]?.starredAt != nil }

    private func updateWordState(_ id: String, _ body: (inout WordState) -> Void) {
        var s = state.wordStates[id] ?? WordState()
        body(&s)
        state.wordStates[id] = s
        scheduleSave()
    }

    func addHardness(_ id: String) { updateWordState(id) { $0.hardness += 1 } }

    func decreaseHardness(_ id: String) { updateWordState(id) { $0.hardness = max(0, $0.hardness - 1) } }

    func star(_ word: VocabWord) {
        guard state.wordStates[word.id]?.starredAt == nil else { return }
        updateWordState(word.id) { $0.starredAt = Date() }
    }

    func unstar(_ word: VocabWord) {
        updateWordState(word.id) { s in
            s.starredAt = nil
            s.meaningOverride = nil
        }
    }

    func setMeaning(for word: VocabWord, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = VocabStore.shared.word(word.id)?.m ?? word.m
        updateWordState(word.id) { s in
            s.meaningOverride = (trimmed.isEmpty || trimmed == base) ? nil : trimmed
        }
    }

    /// 生词本：全部已收藏单词，按加入时间倒序。
    func starredWords() -> [VocabWord] {
        var items: [(VocabWord, Date)] = []
        for (id, s) in state.wordStates {
            guard s.starredAt != nil else { continue }
            if let w = word(id) { items.append((w, s.starredAt ?? Date.distantPast)) }
        }
        items.sort { $0.1 > $1.1 }
        return items.map { $0.0 }
    }

    /// 只统计生词本数量，不排序也不构建中间数组。
    func starredWordCount() -> Int {
        var count = 0
        for (id, s) in state.wordStates where s.starredAt != nil {
            if word(id) != nil { count += 1 }
        }
        return count
    }

    // MARK: Creating plans

    @discardableResult
    func startPlan(level: JLPTLevel, totalLists: Int, sequential: Bool, reviewOffsets: [Int]? = nil, library: VocabLibrary? = nil) -> Bool {
        let lib = library ?? vocabLibrary
        return makePlan(
            words: VocabStore.shared.words(for: level, library: lib),
            level: level,
            collectionID: nil,
            totalLists: totalLists,
            sequential: sequential,
            reviewOffsets: reviewOffsets,
            library: lib
        )
    }

    /// 用词书 / 精选合集创建（或重开）单词计划；其他计划原样保留。
    @discardableResult
    func startCollectionPlan(collectionID: String, totalLists: Int = 15, sequential: Bool = false, reviewOffsets: [Int]? = nil, library: VocabLibrary? = nil) -> Bool {
        let lib = library ?? vocabLibrary
        guard let collection = VocabStore.shared.collection(id: collectionID, library: lib) else { return false }
        let words = VocabStore.shared.words(in: collection, library: lib)
        return makePlan(
            words: words,
            level: .n5,
            collectionID: collectionID,
            totalLists: totalLists,
            sequential: sequential,
            reviewOffsets: reviewOffsets,
            library: lib
        )
    }

    /// 从统一来源选项创建计划：自动切换到该来源所属词库，并进入对应学习模式。
    /// 当天已打卡后选择「明天开始」时，把新计划的 startDate 设为明天。
    @discardableResult
    func startPlan(
        from source: PlanSourceOption,
        totalLists: Int,
        sequential: Bool,
        reviewOffsets: [Int]?,
        deferToTomorrow: Bool = false
    ) -> Bool {
        let ok: Bool
        switch source.subject {
        case .words:
            updateSettings { $0.studyModeRaw = StudyMode.words.rawValue }
            let lib = VocabLibrary(rawValue: source.libraryRaw) ?? .standard
            switch source.kind {
            case .level(let raw):
                guard let level = JLPTLevel(rawValue: raw) else { return false }
                ok = startPlan(level: level, totalLists: totalLists, sequential: sequential, reviewOffsets: reviewOffsets, library: lib)
            case .collection(let id):
                ok = startCollectionPlan(collectionID: id, totalLists: totalLists, sequential: sequential, reviewOffsets: reviewOffsets, library: lib)
            }
        case .grammar:
            updateSettings { $0.studyModeRaw = StudyMode.grammar.rawValue }
            let lib = GrammarLibrary(rawValue: source.libraryRaw) ?? .standard
            switch source.kind {
            case .level(let level):
                ok = startGrammarPlan(level: level, totalLists: totalLists, sequential: sequential, reviewOffsets: reviewOffsets, library: lib)
            case .collection(let id):
                ok = startGrammarCollectionPlan(collectionID: id, totalLists: totalLists, sequential: sequential, reviewOffsets: reviewOffsets, library: lib)
            }
        }
        guard ok, deferToTomorrow else { return ok }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let startDate = Self.dayKey(tomorrow)
        switch source.subject {
        case .words:
            if let key = activePlanKey, var p = state.plans[key] {
                p.startDate = startDate
                state.plans[key] = p
            }
        case .grammar:
            if let key = grammarActiveKey, var dict = state.grammarPlans, var p = dict[key] {
                p.startDate = startDate
                dict[key] = p
                state.grammarPlans = dict
            }
        }
        saveNow()
        return ok
    }

    private func makePlan(
        words all: [VocabWord],
        level: JLPTLevel,
        collectionID: String? = nil,
        totalLists: Int,
        sequential: Bool,
        reviewOffsets: [Int]?,
        library: VocabLibrary
    ) -> Bool {
        guard !all.isEmpty else { return false }
        let now = Date()
        let seed = UInt64(now.timeIntervalSince1970 * 1000) ^ UInt64.random(in: 0...UInt64.max)
        let ordered: [VocabWord]
        if sequential {
            ordered = all.sorted { $0.k.localizedStandardCompare($1.k) == .orderedAscending }
        } else {
            var rng = SeededRNG(state: seed)
            ordered = all.shuffled(using: &rng)
        }
        let n = max(1, min(totalLists, ordered.count))
        var lists: [[String]] = []
        var cursor = 0
        for size in PlanPartition.balancedSizes(total: ordered.count, listCount: n) {
            let next = min(cursor + size, ordered.count)
            lists.append(ordered[cursor..<next].map { $0.id })
            cursor = next
        }
        var config = PlanConfig(level: level, totalLists: n, sequential: sequential, seed: seed, createdAt: now)
        config.collectionID = collectionID
        config.libraryRaw = library == .extended ? VocabLibrary.extended.rawValue : nil
        if let reviewOffsets, !reviewOffsets.isEmpty {
            config.customReviewOffsets = reviewOffsets
        }
        let p = PlanProgress(
            config: config,
            lists: lists,
            dayDone: [:],
            known: [:],
            currentDay: 1,
            sortMode: .initial,
            shuffleSeed: seed &+ 0x517CC1B727220A95
        )
        let key = planKey(for: config)
        state.plans[key] = p
        state.lastLevelRaw = key
        applySelectedVocabLibrary(library)
        clearWordCompletionBanner()
        viewDay = 1
        selectedTaskID = nil
        saveNow()
        return true
    }

    func switchLevel(_ level: JLPTLevel) {
        let key = Self.levelPlanKey(level: level, library: vocabLibrary)
        if state.plans[key] != nil {
            _ = switchWordPlan(key: key)
        }
    }

    func switchCollection(_ collectionID: String) {
        guard VocabStore.shared.collection(id: collectionID) != nil else { return }
        let key = Self.collectionPlanKey(collectionID: collectionID, library: vocabLibrary)
        if state.plans[key] != nil {
            _ = switchWordPlan(key: key)
        }
    }

    func restartCurrentPlan() {
        guard let p = plan else { return }
        let lib = p.config.library
        if let collectionID = p.config.collectionID {
            startCollectionPlan(
                collectionID: collectionID,
                totalLists: p.config.totalLists,
                sequential: p.config.sequential,
                reviewOffsets: p.config.customReviewOffsets,
                library: lib
            )
        } else {
            startPlan(
                level: p.config.level,
                totalLists: p.config.totalLists,
                sequential: p.config.sequential,
                reviewOffsets: p.config.customReviewOffsets,
                library: lib
            )
        }
    }

    /// 清除当前单词计划；若计划库中还有其他计划（可跨库）则自动切换过去。
    func clearCurrentPlan() {
        guard let p = plan else { return }
        let key = planKey(for: p.config)
        state.plans.removeValue(forKey: key)
        if let next = state.plans.max(by: { $0.value.config.createdAt < $1.value.config.createdAt }) {
            state.lastLevelRaw = next.key
            applySelectedVocabLibrary(Self.library(forPlanKey: next.key))
            applyDefaultWordViewDay(for: next.value)
        } else {
            state.lastLevelRaw = nil
            clearWordCompletionBanner()
            viewDay = 1
        }
        selectedTaskID = nil
        saveNow()
    }

    /// 清除单词掌握记录（各计划中标记为已掌握的词单列表），保留生词本、不熟程度与计划进度。
    func clearMasteredWords() {
        var changed = false
        for key in state.plans.keys {
            guard var p = state.plans[key], !p.known.isEmpty else { continue }
            p.known = [:]
            state.plans[key] = p
            changed = true
        }
        if changed { scheduleSave() }
    }

    /// 清空生词本：取消全部星标并恢复被改写释义；保留已掌握记录与不熟程度。
    func clearWordbook() {
        var states = state.wordStates
        for (id, var s) in states {
            guard s.starredAt != nil || s.meaningOverride != nil else { continue }
            s.starredAt = nil
            s.meaningOverride = nil
            states[id] = s
        }
        state.wordStates = states
        scheduleSave()
    }

    func clearWordRecords() {
        state.wordStates = [:]
        for key in state.plans.keys {
            guard var p = state.plans[key] else { continue }
            p.known = [:]
            state.plans[key] = p
        }
        scheduleSave()
    }

    func resetAllData() {
        state = PersistedState()
        clearWordCompletionBanner()
        clearGrammarCompletionBanner()
        viewDay = 1
        selectedTaskID = nil
        grammarViewDay = 1
        grammarSelectedTaskID = nil
        ExamProgressStore.shared.resetAll()
        ExamSessionStore.shared.removeAll()
        KanaMistakeStore.shared.clear()
        UserDefaults.standard.removeObject(forKey: Self.setupSkippedKey)
        UserSettingsDefaults.reset(in: settingsDefaults)
        objectWillChange.send()
        applySettingsSideEffects()
        saveNow(forceBackup: true)
    }

    // MARK: Plan schedule (Day1 + reviews at +1, +2, +4, +7, +15)

    func tasks(forDay day: Int) -> [StudyTask] {
        guard let p = plan, day >= 1 else { return [] }
        let done = Set(p.dayDone[String(day)] ?? [])
        var result: [StudyTask] = []
        if day <= p.lists.count, !p.lists[day - 1].isEmpty {
            result.append(StudyTask(id: "n", kind: .learn, listIndex: day - 1, done: done.contains("n")))
        }
        for offset in p.config.effectiveReviewOffsets {
            let listNumber = day - offset
            guard listNumber >= 1, listNumber <= p.lists.count, !p.lists[listNumber - 1].isEmpty else { continue }
            let key = "r-\(listNumber)"
            result.append(StudyTask(id: key, kind: .review, listIndex: listNumber - 1, done: done.contains(key)))
        }
        return result
    }

    var tasksForViewDay: [StudyTask] { tasks(forDay: viewDay) }

    var currentTask: StudyTask? {
        let list = tasksForViewDay
        if let id = selectedTaskID, let t = list.first(where: { $0.id == id }) { return t }
        return list.first
    }

    /// 今日学习计划：按计划进度整理当日要新学 / 复习的单词与语法任务。
    /// 当天任务全部完成后用今日打卡记录定位刚完成的那一天；若已手动进入下一天，则向前回看。
    func todayPlanSummary() -> TodayPlanSummary {
        let rec = record(key: Self.dayKey())
        let wordDeferred = isPlanDeferred(startDate: plan?.startDate)
        let grammarDeferred = isPlanDeferred(startDate: grammarPlan?.startDate)
        var word: TodayPlanModule?
        if let p = plan, !wordDeferred {
            let activeKey = activePlanKey
            let checkedForPlan: Bool = {
                guard let rec, rec.wordCheckedIn, let activeKey else { return false }
                return rec.wordCheckedPlanKeys.contains(activeKey)
            }()
            word = todayPlanModule(
                checkedToday: checkedForPlan,
                currentDay: p.currentDay,
                tasks: { day in
                    tasks(forDay: day).map { (listIndex: $0.listIndex, kind: $0.kind, done: $0.done) }
                },
                itemCount: { idx in
                    (idx >= 0 && idx < p.lists.count) ? p.lists[idx].count : 0
                },
                unit: "词"
            )
        }
        var grammar: TodayPlanModule?
        if let p = grammarPlan, !grammarDeferred {
            let activeKey = grammarActiveKey
            let checkedForPlan: Bool = {
                guard let rec, rec.grammarCheckedIn, let activeKey else { return false }
                return rec.grammarCheckedPlanKeys.contains(activeKey)
            }()
            grammar = todayPlanModule(
                checkedToday: checkedForPlan,
                currentDay: p.currentDay,
                tasks: { day in
                    grammarTasks(forDay: day).map { (listIndex: $0.listIndex, kind: $0.kind, done: $0.done) }
                },
                itemCount: { idx in
                    (idx >= 0 && idx < p.lists.count) ? p.lists[idx].count : 0
                },
                unit: "条"
            )
        }
        let notice: String?
        switch (wordDeferred, grammarDeferred) {
        case (true, true): notice = "新计划明天开始"
        case (true, false): notice = "单词新计划明天开始"
        case (false, true): notice = "语法新计划明天开始"
        case (false, false): notice = nil
        }
        let checkedInToday = rec.map { isPlanCheckedIn(record: $0) } ?? false
        return TodayPlanSummary(
            word: word,
            grammar: grammar,
            todayCheckedIn: checkedInToday,
            deferredNotice: notice,
            hasPlan: plan != nil || grammarPlan != nil
        )
    }

    private func todayPlanModule(
        checkedToday: Bool,
        currentDay: Int,
        tasks: (Int) -> [(listIndex: Int, kind: TaskKind, done: Bool)],
        itemCount: (Int) -> Int,
        unit: String
    ) -> TodayPlanModule? {
        var day = currentDay
        if checkedToday {
            // 找到今天刚完成的计划天。
            for candidate in stride(from: currentDay, through: 1, by: -1) {
                let list = tasks(candidate)
                if !list.isEmpty && list.allSatisfy({ $0.done }) {
                    day = candidate
                    break
                }
            }
        }
        let list = tasks(day)
        guard !list.isEmpty else { return nil }
        var newItems = 0
        var reviewItems = 0
        for t in list {
            let c = itemCount(t.listIndex)
            if t.kind == .learn { newItems += c } else { reviewItems += c }
        }
        return TodayPlanModule(
            totalTasks: list.count,
            doneTasks: list.filter { $0.done }.count,
            newItems: newItems,
            reviewItems: reviewItems,
            unit: unit
        )
    }

    func select(_ task: StudyTask) {
        selectedTaskID = task.id
    }

    func dayComplete(_ day: Int) -> Bool {
        let list = tasks(forDay: day)
        return !list.isEmpty && list.allSatisfy { $0.done }
    }

    /// 当前是否正显示刚完成当天的提示卡（显式状态，只在打卡完成后进入；手动翻页 / 跳天即退出）。
    var isViewingCompletedWordDay: Bool {
        guard let bannerDay = wordCompletionBannerDay, viewDay == bannerDay,
              !isPlanDeferred(startDate: plan?.startDate) else { return false }
        return true
    }

    /// 进入下一天后尚未开始新一天任务，用于提示「下面是下一天的内容」。
    var isViewingNextWordDay: Bool {
        guard let p = plan, viewDay == p.currentDay, p.currentDay > 1 else { return false }
        guard dayComplete(p.currentDay - 1) else { return false }
        return (p.dayDone[String(p.currentDay)] ?? []).isEmpty
    }

    var canGoNextDay: Bool {
        guard let p = plan else { return false }
        // 回看已完成的历史天时，允许向后翻回 currentDay。
        if viewDay < p.currentDay { return true }
        return viewDay == p.currentDay && dayComplete(p.currentDay) && p.currentDay < maxDay(p)
    }

    func goNextDay() {
        guard let p = plan else { return }
        if viewDay < p.currentDay {
            viewDay += 1
            selectedTaskID = nil
            return
        }
        guard canGoNextDay else { return }
        var np = p
        np.currentDay += 1
        state.plans[planKey(for: p.config)] = np
        viewDay = np.currentDay
        selectedTaskID = nil
        scheduleSave()
    }

    func goPrevDay() {
        guard viewDay > 1 else { return }
        viewDay -= 1
        selectedTaskID = nil
    }

    /// Day labels in the plan table are tappable for completed / current days.
    func canJump(to day: Int) -> Bool {
        guard let p = plan else { return false }
        return day >= 1 && day <= p.currentDay && day <= maxDay(p)
    }

    func jump(to day: Int) {
        guard canJump(to: day) else { return }
        viewDay = day
        selectedTaskID = nil
    }

    func checkIn(_ task: StudyTask) {
        // 延后到明天开始的计划今天不能打卡，避免把今天的记录记到尚未开始的新计划上。
        guard var p = plan, !isPlanDeferred(startDate: p.startDate) else { return }
        let day = viewDay
        var done = p.dayDone[String(day)] ?? []
        let newlyDone = !done.contains(task.id)
        if newlyDone {
            done.append(task.id)
            let count = (task.listIndex >= 0 && task.listIndex < p.lists.count) ? p.lists[task.listIndex].count : 0
            recordStudy(kind: task.kind, wordCount: count)
        }
        p.dayDone[String(day)] = done
        state.plans[planKey(for: p.config)] = p
        // 打卡成功要求当天全部词单任务（新学 + 当天所有复习）都完成，只完成其中一项不算打卡。
        let allDone = tasks(forDay: day).allSatisfy { $0.done }
        if allDone {
            markWordCheckedIn()
            if day == p.currentDay {
                if day < maxDay(p) {
                    var np = p
                    np.currentDay += 1
                    state.plans[planKey(for: p.config)] = np
                }
                // 进度提前推进（最后一天除外），但先切到完成提示状态再赋 viewDay，避免 didSet 清掉提示。
                showWordCompletionBanner(day: day, planKey: planKey(for: p.config))
                viewDay = day
                selectedTaskID = nil
            }
            if day == maxDay(p) {
                toast = "本日打卡成功，已完成全部学习计划"
            } else {
                toast = "本日打卡成功"
            }
        }
        refreshPlanCheckedIn()
        scheduleSave()
    }

    /// 当天计划是否全部完成：真题记录不计入计划打卡。
    func isPlanCheckedIn(record rec: StudyDayRecord?) -> Bool {
        rec?.planCheckedIn == true
    }

    /// 每次完成计划内任务后刷新当天的整体打卡状态：只有当天计划里的所有模块都完成才算打卡。
    private func refreshPlanCheckedIn() {
        let summary = todayPlanSummary()
        let modules = [summary.word, summary.grammar].compactMap { $0 }
        guard !modules.isEmpty else { return }
        if modules.allSatisfy({ $0.isDone }) {
            updateStudyLog { rec in
                rec.planCheckedIn = true
            }
        }
    }

    // MARK: Study log (calendar / stats)

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayKey(_ date: Date = Date()) -> String {
        dayFormatter.string(from: date)
    }

    func record(key: String) -> StudyDayRecord? {
        state.studyLog[key]
    }

    /// 首次使用贡献模型时，把本机已有统计视为本机贡献，避免本机历史数据在升级后消失。
    private func seedStudyLogContributionsIfNeeded() {
        guard state.studyLogContributions == nil else { return }
        let deviceID = SyncService.shared.localDeviceID
        var map: [String: StudyDayRecord] = [:]
        for (day, record) in state.studyLog {
            map[StudyLogContributionCodec.key(day: day, deviceID: deviceID)] = record
        }
        state.studyLogContributions = map
    }

    private func seedQuizBucketContributionsIfNeeded() {
        guard state.quizBucketContributions == nil else { return }
        let deviceID = SyncService.shared.localDeviceID
        var map: [String: QuizBucket] = [:]
        for (bucketKey, bucket) in state.quizBuckets ?? [:] {
            map[QuizBucketContributionCodec.key(bucketKey: bucketKey, deviceID: deviceID)] = bucket
        }
        state.quizBucketContributions = map
    }

    /// 同时更新聚合统计与本机设备贡献，保证同步时另一台设备的贡献不会被整条覆盖。
    private func updateStudyLog(day: String? = nil, _ body: (inout StudyDayRecord) -> Void) {
        let resolvedDay = day ?? Self.dayKey()
        seedStudyLogContributionsIfNeeded()
        var record = state.studyLog[resolvedDay] ?? StudyDayRecord()
        body(&record)
        state.studyLog[resolvedDay] = record
        let key = StudyLogContributionCodec.key(day: resolvedDay, deviceID: SyncService.shared.localDeviceID)
        var contributions = state.studyLogContributions ?? [:]
        var own = contributions[key] ?? StudyDayRecord()
        body(&own)
        contributions[key] = own
        state.studyLogContributions = contributions
    }

    private func updateQuizBucket(_ bucketKey: String, _ body: (inout QuizBucket) -> Void) {
        seedQuizBucketContributionsIfNeeded()
        var buckets = state.quizBuckets ?? [:]
        var bucket = buckets[bucketKey] ?? QuizBucket()
        body(&bucket)
        buckets[bucketKey] = bucket
        state.quizBuckets = buckets
        let key = QuizBucketContributionCodec.key(bucketKey: bucketKey, deviceID: SyncService.shared.localDeviceID)
        var contributions = state.quizBucketContributions ?? [:]
        var own = contributions[key] ?? QuizBucket()
        body(&own)
        contributions[key] = own
        state.quizBucketContributions = contributions
    }

    private func recordStudy(kind: TaskKind, wordCount: Int) {
        updateStudyLog { rec in
            if kind == .learn { rec.learned += wordCount } else { rec.reviewed += wordCount }
        }
    }

    /// 当天单词计划的全部任务完成后，标记今日打卡成功。
    private func markWordCheckedIn() {
        updateStudyLog { rec in
            rec.wordCheckedIn = true
        }
        markWordPlanCheckedInToday(activePlanKey)
    }

    /// 测试结果：对错计数，并自动调整「不会程度」。
    func recordQuizAnswer(wordID: String, correct: Bool) {
        updateStudyLog { rec in
            rec.quizTotal += 1
            rec.wordQuizTotal += 1
            if correct {
                rec.quizCorrect += 1
                rec.wordQuizCorrect += 1
            }
        }
        let level = VocabStore.shared.wordInAnyLibrary(wordID)?.l ?? ""
        recordQuizBucket(kind: "word", level: level, correct: correct)
        adjustHardness(wordID: wordID, by: correct ? -1 : 1)
    }

    /// 习题练习：单独记录习题分项，不并入真题考试或单词/语法测试统计。
    func recordExerciseAnswer(correct: Bool) {
        updateStudyLog { rec in
            rec.exerciseTotal = (rec.exerciseTotal ?? 0) + 1
            if correct {
                rec.exerciseCorrect = (rec.exerciseCorrect ?? 0) + 1
            }
        }
    }

    /// 语法强化测试：与单词测试共用总统计并分别记录分项，按对错调整不熟次数。
    func recordGrammarQuizAnswer(pointID: String, correct: Bool) {
        updateStudyLog { rec in
            rec.quizTotal += 1
            rec.grammarQuizTotal += 1
            if correct {
                rec.quizCorrect += 1
                rec.grammarQuizCorrect += 1
            }
        }
        let level = GrammarStore.shared.point(id: pointID)?.level ?? ""
        recordQuizBucket(kind: "grammar", level: level, correct: correct)
        updateGrammarState(pointID) { state in
            state.hardness = max(0, state.hardness + (correct ? -1 : 1))
        }
    }

    private func recordQuizBucket(kind: String, level: String, correct: Bool) {
        let trimmed = level.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.isEmpty ? "未分级" : trimmed
        let key = "\(kind):\(normalized)"
        updateQuizBucket(key) { bucket in
            bucket.total += 1
            if correct { bucket.correct += 1 }
        }
    }

    func quizBuckets() -> [String: QuizBucket] { state.quizBuckets ?? [:] }

    func adjustHardness(wordID: String, by delta: Int) {
        guard delta != 0 else { return }
        updateWordState(wordID) { s in
            s.hardness = max(0, s.hardness + delta)
        }
    }

    func completedDayCount() -> Int {
        guard let p = plan else { return 0 }
        var n = 0
        for d in 1...max(maxDay(p), 1) where dayComplete(d) { n += 1 }
        return n
    }

    // MARK: 已掌握列表 (per list) and 不会程度

    func knownIDs(listIndex: Int) -> [String] {
        plan?.known[String(listIndex)] ?? []
    }

    func knownWords(listIndex: Int) -> [VocabWord] {
        knownIDs(listIndex: listIndex).compactMap { word($0) }
    }

    /// 当前计划所有词单中已掌握的单词 id 集合（全词库搜索统计与筛选使用）。
    func knownWordIDs() -> Set<String> {
        guard let p = plan else { return [] }
        var ids = Set<String>()
        for list in p.known.values {
            ids.formUnion(list)
        }
        return ids
    }

    func markKnown(wordID: String, listIndex: Int) {
        guard var p = plan else { return }
        var arr = p.known[String(listIndex)] ?? []
        arr.removeAll { $0 == wordID }
        arr.insert(wordID, at: 0)
        p.known[String(listIndex)] = arr
        state.plans[planKey(for: p.config)] = p
        // 标记掌握后自动移出生词本，避免已掌握单词仍留在复习清单里。
        if var wordState = state.wordStates[wordID], wordState.starredAt != nil {
            wordState.starredAt = nil
            wordState.meaningOverride = nil
            state.wordStates[wordID] = wordState
        }
        scheduleSave()
    }

    func restoreKnown(wordID: String, listIndex: Int) {
        guard var p = plan else { return }
        var arr = p.known[String(listIndex)] ?? []
        arr.removeAll { $0 == wordID }
        p.known[String(listIndex)] = arr
        state.plans[planKey(for: p.config)] = p
        scheduleSave()
    }

    /// 当前计划中包含该已掌握单词的词单下标（用于搜索 / 词典页取消掌握）。
    func knownListIndex(for wordID: String) -> Int? {
        guard let p = plan else { return nil }
        for (key, ids) in p.known where ids.contains(wordID) {
            if let idx = Int(key) { return idx }
        }
        return nil
    }

    /// 取消已掌握（恢复到对应词单）。
    func cancelKnown(wordID: String) {
        guard let idx = knownListIndex(for: wordID) else { return }
        restoreKnown(wordID: wordID, listIndex: idx)
    }

    func clearHardness(listIndex: Int) {
        guard let p = plan, listIndex >= 0, listIndex < p.lists.count else { return }
        for id in p.lists[listIndex] {
            if var s = state.wordStates[id] {
                s.hardness = 0
                state.wordStates[id] = s
            }
        }
        scheduleSave()
    }

    // MARK: Sorting

    func setSortMode(_ mode: SortMode) {
        guard var p = plan else { return }
        p.sortMode = mode
        if mode == .random {
            p.shuffleSeed = p.shuffleSeed &+ 0x9E3779B97F4A7C15
        }
        state.plans[planKey(for: p.config)] = p
        scheduleSave()
    }

    func visibleWords(forList listIndex: Int) -> [VocabWord] {
        guard let p = plan, listIndex >= 0, listIndex < p.lists.count else { return [] }
        let words = p.lists[listIndex].compactMap { word($0) }
        return Self.orderedWords(
            words,
            knownIDs: Set(p.known[String(listIndex)] ?? []),
            sortMode: p.sortMode,
            shuffleSeed: p.shuffleSeed,
            hardness: { hardness($0) }
        )
    }

    /// 先对完整词单排序再过滤已掌握：随机打乱依赖数组长度，若先过滤，移除一个词会让后续所有词序重排。
    static func orderedWords(
        _ words: [VocabWord],
        knownIDs: Set<String>,
        sortMode: SortMode,
        shuffleSeed: UInt64,
        hardness: (String) -> Int
    ) -> [VocabWord] {
        var arr = words
        switch sortMode {
        case .initial:
            break
        case .frequency:
            let indexed = Array(arr.enumerated())
            arr = indexed.sorted { a, b in
                let fa = a.element.fr ?? Int.max
                let fb = b.element.fr ?? Int.max
                if fa != fb { return fa < fb }
                return a.offset < b.offset
            }.map { $0.element }
        case .alphabetical:
            arr.sort { $0.k.localizedStandardCompare($1.k) == .orderedAscending }
        case .random:
            var rng = SeededRNG(state: shuffleSeed)
            arr = arr.shuffled(using: &rng)
        case .hardFirst:
            let indexed = Array(arr.enumerated())
            arr = indexed.sorted { a, b in
                let ha = hardness(a.element.id)
                let hb = hardness(b.element.id)
                if ha != hb { return ha > hb }
                return a.offset < b.offset
            }.map { $0.element }
        }
        return arr.filter { !knownIDs.contains($0.id) }
    }

    // MARK: Helpers

    func planSummary() -> String {
        guard let p = plan else { return "" }
        let count = p.lists.reduce(0) { $0 + $1.count }
        return "\(planTitle(for: p.config)) · \(count) 词 · \(p.config.sequential ? "正序版" : "乱序版") · \(p.lists.count) 个词单"
    }

    // MARK: Grammar progress

    func grammarState(_ id: String) -> GrammarState {
        state.grammarStates?[id] ?? GrammarState()
    }

    func toggleGrammarMastered(_ id: String) {
        var dict = state.grammarStates ?? [:]
        var item = dict[id] ?? GrammarState()
        item.mastered.toggle()
        dict[id] = item
        state.grammarStates = dict
        scheduleSave()
    }

    func toggleGrammarStarred(_ id: String) {
        var dict = state.grammarStates ?? [:]
        var item = dict[id] ?? GrammarState()
        item.starred.toggle()
        item.starredAt = item.starred ? Date() : nil
        if !item.starred {
            item.meaningOverride = nil
        }
        dict[id] = item
        state.grammarStates = dict
        scheduleSave()
    }

    /// 练习中答对后移出语法本；重复调用保持幂等，不会把已移出的语法重新加入。
    func unstarGrammar(_ id: String) {
        guard state.grammarStates?[id]?.starred == true else { return }
        updateGrammarState(id) { item in
            item.starred = false
            item.starredAt = nil
            item.meaningOverride = nil
        }
    }

    /// 语法当前展示的中文含义：优先使用用户编辑后的含义，否则回退语法库默认释义。
    func grammarMeaning(for point: GrammarPoint) -> String {
        if let override = state.grammarStates?[point.id]?.meaningOverride, !override.isEmpty {
            return override
        }
        return point.displayMeaning
    }

    /// 保存语法自定义含义；清空或与默认值一致时恢复默认含义。
    func setGrammarMeaning(for point: GrammarPoint, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = GrammarStore.shared.pointInAnyLibrary(point.id)?.displayMeaning ?? point.displayMeaning
        updateGrammarState(point.id) { item in
            item.meaningOverride = (trimmed.isEmpty || trimmed == base) ? nil : trimmed
        }
    }

    func grammarHardness(_ id: String) -> Int {
        state.grammarStates?[id]?.hardness ?? 0
    }

    private func updateGrammarState(_ id: String, _ body: (inout GrammarState) -> Void) {
        var dict = state.grammarStates ?? [:]
        var item = dict[id] ?? GrammarState()
        body(&item)
        dict[id] = item
        state.grammarStates = dict
        scheduleSave()
    }

    func addGrammarHardness(_ id: String) {
        updateGrammarState(id) { $0.hardness += 1 }
    }

    func decreaseGrammarHardness(_ id: String) {
        updateGrammarState(id) { $0.hardness = max(0, $0.hardness - 1) }
    }

    func starredGrammarPoints() -> [GrammarPoint] {
        let map = state.grammarStates ?? [:]
        let all = GrammarStore.shared.allItemsAcrossLibraries
        let order = Dictionary(all.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        return all
            .filter { map[$0.id]?.starred ?? false }
            .sorted { lhs, rhs in
                let l = map[lhs.id]?.starredAt ?? .distantPast
                let r = map[rhs.id]?.starredAt ?? .distantPast
                if l != r { return l > r }
                return (order[lhs.id] ?? 0) < (order[rhs.id] ?? 0)
            }
    }

    func masteredGrammarCount(level: String? = nil) -> Int {
        let map = state.grammarStates ?? [:]
        if let level {
            return GrammarStore.shared.points(level: level).reduce(0) { $0 + ((map[$1.id]?.mastered ?? false) ? 1 : 0) }
        }
        return map.values.reduce(0) { $0 + ($1.mastered ? 1 : 0) }
    }

    func starredGrammarCount() -> Int {
        let map = state.grammarStates ?? [:]
        return map.values.reduce(0) { $0 + ($1.starred ? 1 : 0) }
    }

    func clearGrammarProgress() {
        guard state.grammarStates != nil else { return }
        state.grammarStates = nil
        scheduleSave()
    }

    /// 只清除语法掌握记录，保留语法本与不熟次数。
    func clearMasteredGrammar() {
        guard var map = state.grammarStates else { return }
        for (id, var s) in map where s.mastered {
            s.mastered = false
            map[id] = s
        }
        state.grammarStates = map
        scheduleSave()
    }

    /// 只清空语法本（取消全部语法星标），保留掌握记录与不熟次数。
    func clearGrammarBook() {
        guard var map = state.grammarStates else { return }
        for (id, var s) in map where s.starred {
            s.starred = false
            map[id] = s
        }
        state.grammarStates = map
        scheduleSave()
    }

    // MARK: Grammar plan (forgetting curve: day 1 learn + reviews at +1/+2/+4/+7/+15)

    static func grammarPlanKey(for config: GrammarPlanConfig) -> String {
        let library: GrammarLibrary
        if let raw = config.libraryRaw, let lib = GrammarLibrary(rawValue: raw) {
            library = lib
        } else {
            library = .standard
        }
        if let collectionID = config.collectionID {
            return grammarCollectionPlanKey(collectionID: collectionID, library: library)
        }
        return library.planKeyPrefix + config.level
    }

    var grammarPlans: [String: GrammarPlanProgress] { state.grammarPlans ?? [:] }

    var grammarActiveKey: String? {
        let plans = grammarPlans
        if let raw = state.grammarLastKeyRaw, plans[raw] != nil {
            return raw
        }
        return plans.max { $0.value.config.createdAt < $1.value.config.createdAt }?.key
    }

    /// 当前激活的语法计划对应的 JLPT 级别（合集计划或无级别返回 nil）；键可跨标准 / 扩展库。
    var grammarActiveLevel: String? {
        guard let key = grammarActiveKey else { return nil }
        let library = Self.grammarLibrary(forPlanKey: key)
        let prefix = library.planKeyPrefix
        guard key.hasPrefix(prefix) else { return nil }
        let rest = String(key.dropFirst(prefix.count))
        if rest.hasPrefix(Self.collectionPrefix) { return nil }
        return GrammarStore.shared.levels.contains(rest) ? rest : nil
    }

    var grammarPlan: GrammarPlanProgress? {
        guard let key = grammarActiveKey else { return nil }
        return state.grammarPlans?[key]
    }

    func grammarPlan(forKey key: String) -> GrammarPlanProgress? { state.grammarPlans?[key] }

    func grammarPlan(forCollection collectionID: String, library: GrammarLibrary? = nil) -> GrammarPlanProgress? {
        let lib = library ?? grammarLibrary
        return grammarPlan(forKey: Self.grammarCollectionPlanKey(collectionID: collectionID, library: lib))
    }

    func grammarPlanTitle(for config: GrammarPlanConfig) -> String {
        let lib = GrammarLibrary(rawValue: config.libraryRaw ?? "") ?? .standard
        if let collectionID = config.collectionID,
           let collection = GrammarStore.shared.collection(id: collectionID, library: lib) {
            return collection.name
        }
        return config.level == GrammarStore.unleveledTag ? "其他语法" : "语法 \(config.level)"
    }

    /// 当前语法计划来源说明。
    var grammarActiveSourceNote: String {
        guard let p = grammarPlan else { return "" }
        return grammarSourceNote(for: p.config)
    }

    func grammarSourceNote(for config: GrammarPlanConfig) -> String {
        let lib = GrammarLibrary(rawValue: config.libraryRaw ?? "") ?? .standard
        if let collectionID = config.collectionID,
           let collection = GrammarStore.shared.collection(id: collectionID, library: lib) {
            let kind = collection.id.hasPrefix("book:") ? "扩展词书" : (lib == .standard ? "精选合集" : "词书")
            return "\(lib.title) · \(kind)"
        }
        return "\(lib.title) · JLPT 分级"
    }

    struct GrammarPlanEntry: Identifiable {
        let key: String
        let title: String
        let subtitle: String
        let plan: GrammarPlanProgress
        let order: Int
        var id: String { key }
        var pointCount: Int { plan.lists.reduce(0) { $0 + $1.count } }
    }

    /// 计划库中的语法计划条目：跨标准 / 扩展两套语法库与全部词书合集。
    func grammarPlanEntries() -> [GrammarPlanEntry] {
        var entries: [GrammarPlanEntry] = []
        for (libIndex, library) in GrammarLibrary.allCases.enumerated() {
            let base = libIndex * 1000
            for (idx, level) in library.levels.enumerated() {
                let key = library.planKeyPrefix + level
                if let p = grammarPlans[key] {
                    let title = level == GrammarStore.unleveledTag ? "其他语法" : "语法 \(level)"
                    let subtitle = "\(library.title) · JLPT 分级"
                    entries.append(GrammarPlanEntry(key: key, title: title, subtitle: subtitle, plan: p, order: base + idx))
                }
            }
            for (idx, collection) in GrammarStore.shared.collections(for: library).enumerated() {
                let key = Self.grammarCollectionPlanKey(collectionID: collection.id, library: library)
                if let p = grammarPlans[key] {
                    let kind = collection.id.hasPrefix("book:") ? "扩展词书" : (library == .standard ? "精选合集" : "词书")
                    let subtitle = "\(library.title) · \(kind)"
                    entries.append(GrammarPlanEntry(key: key, title: collection.name, subtitle: subtitle, plan: p, order: base + 100 + idx))
                }
            }
        }
        return entries.sorted { $0.order < $1.order }
    }

    private func storeGrammarPlan(_ p: GrammarPlanProgress, key: String) {
        var dict = state.grammarPlans ?? [:]
        dict[key] = p
        state.grammarPlans = dict
        state.grammarLastKeyRaw = key
    }

    func switchGrammarPlan(key: String, deferToTomorrow: Bool = false) {
        guard var p = grammarPlans[key] else { return }
        if deferToTomorrow {
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            p.startDate = Self.dayKey(tomorrow)
        } else if let start = p.startDate, start > Self.dayKey() {
            p.startDate = nil
        }
        var dict = state.grammarPlans ?? [:]
        dict[key] = p
        state.grammarPlans = dict
        state.grammarLastKeyRaw = key
        applySelectedGrammarLibrary(Self.grammarLibrary(forPlanKey: key))
        if deferToTomorrow {
            clearGrammarCompletionBanner()
            grammarViewDay = 1
        } else {
            applyDefaultGrammarViewDay(for: p)
        }
        grammarSelectedTaskID = nil
        saveNow()
    }

    /// 删除指定语法计划；删除当前计划时自动切到最近创建的其他计划（可跨库）。
    func deleteGrammarPlan(key: String) {
        guard var dict = state.grammarPlans, dict[key] != nil else { return }
        dict.removeValue(forKey: key)
        state.grammarPlans = dict
        if state.grammarLastKeyRaw == key { state.grammarLastKeyRaw = nil }
        if let next = dict.max(by: { $0.value.config.createdAt < $1.value.config.createdAt }) {
            state.grammarLastKeyRaw = next.key
            applySelectedGrammarLibrary(Self.grammarLibrary(forPlanKey: next.key))
        }
        if let active = grammarPlan {
            applyDefaultGrammarViewDay(for: active)
        } else {
            clearGrammarCompletionBanner()
            grammarViewDay = 1
        }
        grammarSelectedTaskID = nil
        saveNow()
    }

    func grammarMaxDay(_ p: GrammarPlanProgress) -> Int {
        p.lists.count + (p.config.effectiveReviewOffsets.max() ?? 15)
    }

    @discardableResult
    func startGrammarPlan(level: String, totalLists: Int, sequential: Bool, reviewOffsets: [Int]? = nil, library: GrammarLibrary? = nil) -> Bool {
        let lib = library ?? grammarLibrary
        return makeGrammarPlan(
            points: GrammarStore.shared.points(level: level, library: lib),
            level: level,
            collectionID: nil,
            totalLists: totalLists,
            sequential: sequential,
            reviewOffsets: reviewOffsets,
            library: lib
        )
    }

    /// 用语法合集 / 词书创建（或重开）语法计划；其他计划原样保留。
    @discardableResult
    func startGrammarCollectionPlan(collectionID: String, totalLists: Int = 15, sequential: Bool = false, reviewOffsets: [Int]? = nil, library: GrammarLibrary? = nil) -> Bool {
        let lib = library ?? grammarLibrary
        guard let collection = GrammarStore.shared.collection(id: collectionID, library: lib) else { return false }
        let points = GrammarStore.shared.points(ids: collection.ids, library: lib)
        return makeGrammarPlan(
            points: points,
            level: GrammarStore.allLevelTag,
            collectionID: collectionID,
            totalLists: totalLists,
            sequential: sequential,
            reviewOffsets: reviewOffsets,
            library: lib
        )
    }

    private func makeGrammarPlan(
        points all: [GrammarPoint],
        level: String,
        collectionID: String?,
        totalLists: Int,
        sequential: Bool,
        reviewOffsets: [Int]?,
        library: GrammarLibrary
    ) -> Bool {
        guard !all.isEmpty else { return false }
        let now = Date()
        let seed = UInt64(now.timeIntervalSince1970 * 1000) ^ UInt64.random(in: 0...UInt64.max)
        let ordered: [GrammarPoint]
        if sequential {
            ordered = all
        } else {
            var rng = SeededRNG(state: seed)
            ordered = all.shuffled(using: &rng)
        }
        let n = max(1, min(totalLists, ordered.count))
        var lists: [[String]] = []
        var cursor = 0
        for size in PlanPartition.balancedSizes(total: ordered.count, listCount: n) {
            let next = min(cursor + size, ordered.count)
            lists.append(ordered[cursor..<next].map { $0.id })
            cursor = next
        }
        var config = GrammarPlanConfig(
            level: level,
            totalLists: n,
            sequential: sequential,
            seed: seed,
            createdAt: now
        )
        config.collectionID = collectionID
        config.libraryRaw = library == .extended ? GrammarLibrary.extended.rawValue : nil
        if let reviewOffsets, !reviewOffsets.isEmpty {
            config.customReviewOffsets = reviewOffsets
        }
        let plan = GrammarPlanProgress(
            config: config,
            lists: lists,
            dayDone: [:],
            currentDay: 1,
            sortMode: .initial,
            shuffleSeed: seed &+ 0x517CC1B727220A95
        )
        storeGrammarPlan(plan, key: Self.grammarPlanKey(for: config))
        applySelectedGrammarLibrary(library)
        clearGrammarCompletionBanner()
        grammarViewDay = 1
        grammarSelectedTaskID = nil
        saveNow()
        return true
    }

    func restartGrammarPlan() {
        guard let p = grammarPlan else { return }
        let lib = GrammarLibrary(rawValue: p.config.libraryRaw ?? "") ?? .standard
        if let collectionID = p.config.collectionID {
            startGrammarCollectionPlan(
                collectionID: collectionID,
                totalLists: p.config.totalLists,
                sequential: p.config.sequential,
                reviewOffsets: p.config.customReviewOffsets,
                library: lib
            )
        } else {
            startGrammarPlan(
                level: p.config.level,
                totalLists: p.config.totalLists,
                sequential: p.config.sequential,
                reviewOffsets: p.config.customReviewOffsets,
                library: lib
            )
        }
    }

    /// 清除当前语法计划；其他语法计划保留，并自动切到最近创建的计划。
    func clearGrammarPlan() {
        guard let key = grammarActiveKey else { return }
        deleteGrammarPlan(key: key)
    }

    func grammarTasks(forDay day: Int) -> [GrammarTask] {
        guard let p = grammarPlan, day >= 1 else { return [] }
        let done = Set(p.dayDone[String(day)] ?? [])
        var result: [GrammarTask] = []
        if day <= p.lists.count, !p.lists[day - 1].isEmpty {
            result.append(GrammarTask(id: "n", kind: .learn, listIndex: day - 1, done: done.contains("n")))
        }
        for offset in p.config.effectiveReviewOffsets {
            let listNumber = day - offset
            guard listNumber >= 1, listNumber <= p.lists.count, !p.lists[listNumber - 1].isEmpty else { continue }
            let key = "r-\(listNumber)"
            result.append(GrammarTask(id: key, kind: .review, listIndex: listNumber - 1, done: done.contains(key)))
        }
        return result
    }

    var grammarTasksForViewDay: [GrammarTask] { grammarTasks(forDay: grammarViewDay) }

    var currentGrammarTask: GrammarTask? {
        let list = grammarTasksForViewDay
        if let id = grammarSelectedTaskID, let task = list.first(where: { $0.id == id }) { return task }
        return list.first
    }

    func selectGrammarTask(_ task: GrammarTask) {
        grammarSelectedTaskID = task.id
    }

    var grammarSortMode: SortMode {
        grammarPlan?.sortMode ?? .initial
    }

    func setGrammarSortMode(_ mode: SortMode) {
        guard var p = grammarPlan, let key = grammarActiveKey else { return }
        p.sortMode = mode
        if mode == .random {
            p.shuffleSeed = p.shuffleSeed &+ 0x9E3779B97F4A7C15
        }
        storeGrammarPlan(p, key: key)
        scheduleSave()
    }

    /// 当前语法任务的可见条目，按「初始 / 句型 / 随机 / 不熟优先」排序。
    func grammarVisiblePoints(for task: GrammarTask) -> [GrammarPoint] {
        guard let p = grammarPlan, task.listIndex >= 0, task.listIndex < p.lists.count else { return [] }
        var arr = p.lists[task.listIndex].compactMap { GrammarStore.shared.point(id: $0) }
        switch p.sortMode {
        case .initial, .frequency:
            // 语法没有词频数据，按词频排序时保持初始顺序
            break
        case .alphabetical:
            arr.sort { $0.pattern.localizedStandardCompare($1.pattern) == .orderedAscending }
        case .random:
            var rng = SeededRNG(state: p.shuffleSeed)
            arr = arr.shuffled(using: &rng)
        case .hardFirst:
            let indexed = Array(arr.enumerated())
            arr = indexed.sorted { a, b in
                let ha = grammarHardness(a.element.id)
                let hb = grammarHardness(b.element.id)
                if ha != hb { return ha > hb }
                return a.offset < b.offset
            }.map { $0.element }
        }
        return arr
    }

    func grammarDayComplete(_ day: Int) -> Bool {
        let list = grammarTasks(forDay: day)
        return !list.isEmpty && list.allSatisfy { $0.done }
    }

    /// 语法页对应提示：当前是否正显示刚完成当天的完成卡（显式状态，翻页 / 跳天即退出）。
    var isViewingCompletedGrammarDay: Bool {
        guard let bannerDay = grammarCompletionBannerDay, grammarViewDay == bannerDay,
              !isPlanDeferred(startDate: grammarPlan?.startDate) else { return false }
        return true
    }

    var isViewingNextGrammarDay: Bool {
        guard let p = grammarPlan, grammarViewDay == p.currentDay, p.currentDay > 1 else { return false }
        guard grammarDayComplete(p.currentDay - 1) else { return false }
        return (p.dayDone[String(p.currentDay)] ?? []).isEmpty
    }

    var canGoNextGrammarDay: Bool {
        guard let p = grammarPlan else { return false }
        // 回看已完成的历史天时，允许向后翻回 currentDay。
        if grammarViewDay < p.currentDay { return true }
        return grammarViewDay == p.currentDay
            && grammarDayComplete(p.currentDay)
            && p.currentDay < grammarMaxDay(p)
    }

    func goNextGrammarDay() {
        guard let p = grammarPlan else { return }
        if grammarViewDay < p.currentDay {
            grammarViewDay += 1
            grammarSelectedTaskID = nil
            return
        }
        guard let key = grammarActiveKey, canGoNextGrammarDay else { return }
        var np = p
        np.currentDay += 1
        storeGrammarPlan(np, key: key)
        grammarViewDay = np.currentDay
        grammarSelectedTaskID = nil
        scheduleSave()
    }

    func goPrevGrammarDay() {
        guard grammarViewDay > 1 else { return }
        grammarViewDay -= 1
        grammarSelectedTaskID = nil
    }

    func grammarCanJump(to day: Int) -> Bool {
        guard let p = grammarPlan else { return false }
        return day >= 1 && day <= p.currentDay && day <= grammarMaxDay(p)
    }

    func grammarJump(to day: Int) {
        guard grammarCanJump(to: day) else { return }
        grammarViewDay = day
        grammarSelectedTaskID = nil
    }

    func grammarCompletedDayCount() -> Int {
        guard let p = grammarPlan else { return 0 }
        var count = 0
        for day in 1...max(grammarMaxDay(p), 1) where grammarDayComplete(day) {
            count += 1
        }
        return count
    }

    func grammarPlanSummary() -> String {
        guard let p = grammarPlan else { return "" }
        let total = p.lists.reduce(0) { $0 + $1.count }
        return "\(grammarPlanTitle(for: p.config)) · \(total) 条 · \(p.config.sequential ? "正序版" : "乱序版") · \(p.lists.count) 组"
    }

    func checkInGrammar(_ task: GrammarTask) {
        // 延后到明天开始的计划今天不能打卡，避免把今天的记录记到尚未开始的新计划上。
        guard var p = grammarPlan, let planKey = grammarActiveKey, !isPlanDeferred(startDate: p.startDate) else { return }
        let day = grammarViewDay
        var done = p.dayDone[String(day)] ?? []
        let newlyDone = !done.contains(task.id)
        if newlyDone {
            done.append(task.id)
            let count = (task.listIndex >= 0 && task.listIndex < p.lists.count) ? p.lists[task.listIndex].count : 0
            recordGrammarStudy(kind: task.kind, count: count)
        }
        p.dayDone[String(day)] = done
        storeGrammarPlan(p, key: planKey)
        // 与记单词一致：当天全部语法任务（新学 + 当天所有复习）都完成才算打卡成功。
        let allDone = grammarTasks(forDay: day).allSatisfy { $0.done }
        if allDone {
            markGrammarCheckedIn()
            if day == p.currentDay {
                if day < grammarMaxDay(p) {
                    var np = p
                    np.currentDay += 1
                    storeGrammarPlan(np, key: planKey)
                }
                showGrammarCompletionBanner(day: day, planKey: planKey)
                grammarViewDay = day
                grammarSelectedTaskID = nil
            }
            if day == grammarMaxDay(p) {
                toast = "本日打卡成功，已完成全部语法计划"
            } else {
                toast = "本日打卡成功"
            }
        }
        refreshPlanCheckedIn()
        scheduleSave()
    }

    private func recordGrammarStudy(kind: TaskKind, count: Int) {
        updateStudyLog { rec in
            if kind == .learn {
                rec.grammarLearned += count
            } else {
                rec.grammarReviewed += count
            }
        }
    }

    /// 当天语法计划的全部任务完成后，标记今日打卡成功。
    private func markGrammarCheckedIn() {
        updateStudyLog { rec in
            rec.grammarCheckedIn = true
        }
        markGrammarPlanCheckedInToday(grammarActiveKey)
    }

    // MARK: - 桌面角标

    /// 今日剩余学习任务组数；全部完成后为 0。
    private var remainingTaskGroupCount: Int {
        let summary = todayPlanSummary()
        return summary.hasTasks ? max(0, summary.totalTasks - summary.completedTasks) : 0
    }

    /// 状态变化后仅在剩余任务数变化时刷新角标。
    private func syncBadgeIfNeeded() {
        guard lastBadgeCount != remainingTaskGroupCount else { return }
        syncAppBadge()
    }

    /// 同步桌面角标：数字为今日剩余学习任务组数，全部完成后自动清零。
    func syncAppBadge(requestPermission: Bool = false, completion: ((Bool) -> Void)? = nil) {
        let remaining = remainingTaskGroupCount
        lastBadgeCount = remaining
        let enabled = settings.appBadgeEnabledValue
        NotificationService.shared.updateBadge(
            count: remaining,
            enabled: enabled,
            requestAuthorization: requestPermission
        ) { granted in
            DispatchQueue.main.async { completion?(granted) }
        }
    }

    func setAppBadgeEnabled(_ enabled: Bool, completion: ((Bool) -> Void)? = nil) {
        updateSettings { $0.appBadgeEnabled = enabled }
        if enabled {
            syncAppBadge(requestPermission: true, completion: completion)
        } else {
            syncAppBadge(requestPermission: false, completion: completion)
        }
    }

}
