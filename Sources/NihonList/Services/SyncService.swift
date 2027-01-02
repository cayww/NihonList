import Foundation
import SwiftUI
import UIKit

/// 一次同步计算开始前的本地快照；用于确认合并/写入期间本地是否又有新改动。
struct SyncLocalSnapshot: Equatable {
    let state: PersistedState
    let settings: AppSettingsSnapshot
    let examAnswers: [String: [String: Int]]
    let examSessions: [String: ExamSessionSnapshot]
    let kanaMistakes: [String: Int]

    func changes(to current: SyncLocalSnapshot) -> SyncLocalChanges {
        SyncLocalChanges(
            stateChanged: state != current.state,
            settingsChanged: settings != current.settings,
            examAnswersChanged: examAnswers != current.examAnswers,
            examSessionsChanged: examSessions != current.examSessions,
            kanaMistakesChanged: kanaMistakes != current.kanaMistakes
        )
    }
}

struct SyncLocalChanges: Equatable {
    let stateChanged: Bool
    let settingsChanged: Bool
    let examAnswersChanged: Bool
    let examSessionsChanged: Bool
    let kanaMistakesChanged: Bool

    var hasAny: Bool {
        stateChanged || settingsChanged || examAnswersChanged || examSessionsChanged || kanaMistakesChanged
    }
}

/// 同步方式：关闭 / WebDAV 服务器。
enum SyncMode: String, Codable, CaseIterable {
    case off
    case webdav
}

/// 多设备同步服务：每台设备独立目录 + 领域文件 + 逻辑版本号 + 条目/字段 LWW；
/// 通过 WebDAV 传输，目录结构为 Devices/<deviceID>/<domain>.json，合并逻辑在 SyncCore。
@MainActor
final class SyncService: ObservableObject {
    static let shared = SyncService()

    @Published private(set) var mode: SyncMode
    @Published private(set) var connected = false
    @Published private(set) var isSyncing = false
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var lastOutcome: String?
    @Published private(set) var errorMessage: String?

    /// WebDAV 配置展示状态（密码只存在钥匙串，这里只暴露是否已保存）。
    @Published private(set) var webdavURL: String = ""
    @Published private(set) var webdavUsername: String = ""
    @Published private(set) var webdavDisplayName: String = ""
    @Published private(set) var hasWebDAVPassword = false

    var enabled: Bool { mode != .off }

    /// 本地改动停止多久后自动上传；前台定期拉取间隔。
    /// 标题等轻量改动不应等待十几秒；前台轮询也需要足够短才能接近实时。
    private let localChangeDebounceNanos: UInt64 = 2_000_000_000
    private let periodicRefreshNanos: UInt64 = 8_000_000_000

    private enum Keys {
        static let mode = "sync.mode"
        static let lastSyncedAt = "sync.lastSyncedAt"
        static let lastOutcome = "sync.lastOutcome"
        static let webdavURL = "sync.webdav.url"
        static let webdavUsername = "sync.webdav.username"
    }

    private let defaults = UserDefaults.standard
    private var connectionGeneration = 0
    private var transport: WebDAVTransport?
    private var provideState: (() -> PersistedState)?
    private var applyState: ((PersistedState, SyncKnownMeta) async -> Void)?
    private var provideSettings: (() -> AppSettingsSnapshot)?
    private var applySettings: ((AppSettingsSnapshot) -> Void)?
    private var provideKanaMistakes: (() -> [String: Int])?
    private var applyKanaMistakes: (([String: Int]) -> Void)?
    private var debounceTask: Task<Void, Never>?
    private var periodicTask: Task<Void, Never>?
    private var manualFollowUpTask: Task<Void, Never>?
    private var pendingSync = false
    /// WebDAV 写入遇到 412 冲突时自动重试的次数，避免持续冲突时死循环。
    private var conflictRetryCount = 0
    /// 服务器返回 429 后的退避窗口，期间周期轮询直接跳过，避免持续加压。
    private var rateLimitUntil: Date?
    private var rateLimitBackoff: TimeInterval = 0
    private var backgroundSyncTask: UIBackgroundTaskIdentifier = .invalid
    private lazy var deviceID: UUID = KeychainStore.syncDeviceID()

    /// 本机同步设备 ID；本地统计贡献用它作为键的一部分。
    var localDeviceID: UUID { deviceID }

    private var deviceName: String {
        UIDevice.current.name
    }

    private init() {
        if let raw = defaults.string(forKey: Keys.mode), let stored = SyncMode(rawValue: raw) {
            mode = stored
        } else {
            mode = .off
        }
        lastSyncedAt = defaults.object(forKey: Keys.lastSyncedAt) as? Date
        lastOutcome = defaults.string(forKey: Keys.lastOutcome)
        let storedURL = defaults.string(forKey: Keys.webdavURL) ?? ""
        let storedUser = defaults.string(forKey: Keys.webdavUsername) ?? ""
        webdavURL = storedURL
        webdavUsername = storedUser
        if let config = WebDAVConfig(url: storedURL, username: storedUser) {
            webdavDisplayName = config.displayName
        }
        hasWebDAVPassword = !(KeychainStore.readWebDAVPassword() ?? "").isEmpty
    }

    func attach(
        provideState: @escaping () -> PersistedState,
        applyState: @escaping (PersistedState, SyncKnownMeta) async -> Void,
        provideSettings: @escaping () -> AppSettingsSnapshot,
        applySettings: @escaping (AppSettingsSnapshot) -> Void,
        provideKanaMistakes: (() -> [String: Int])? = nil,
        applyKanaMistakes: (([String: Int]) -> Void)? = nil
    ) {
        self.provideState = provideState
        self.applyState = applyState
        self.provideSettings = provideSettings
        self.applySettings = applySettings
        self.provideKanaMistakes = provideKanaMistakes
        self.applyKanaMistakes = applyKanaMistakes
    }

    // MARK: - Connection lifecycle

    func start() {
        guard mode != .off else { return }
        if restoreWebDAVConnection() {
            errorMessage = nil
            startPeriodicRefresh()
            triggerImmediateSync()
        } else if errorMessage == nil {
            errorMessage = "请填写 WebDAV 服务器地址、用户名与应用密码。"
        }
    }

    /// 切换同步方式：已保存的 WebDAV 配置保留；切到 WebDAV 时尝试恢复连接。
    func setMode(_ newMode: SyncMode) {
        if newMode == mode {
            guard newMode != .off, !connected else { return }
            if restoreWebDAVConnection() {
                errorMessage = nil
                startPeriodicRefresh()
                triggerImmediateSync()
            }
            return
        }
        releaseConnection()
        persistMode(newMode)
        errorMessage = nil
        guard newMode != .off else { return }
        if restoreWebDAVConnection() {
            startPeriodicRefresh()
            triggerImmediateSync()
        } else if errorMessage == nil {
            errorMessage = "请填写 WebDAV 服务器地址、用户名与应用密码。"
        }
    }

    /// 保存 WebDAV 配置并立即连接同步；地址或凭据不合法时返回 false 并设置 errorMessage。
    @discardableResult
    func connectWebDAV(url: String, username: String, password: String) -> Bool {
        let config: WebDAVConfig
        do {
            config = try WebDAVConfig.make(url: url, username: username)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "WebDAV 配置无效。"
            return false
        }
        let trimmedPassword = password.trimmingCharacters(in: .whitespacesAndNewlines)
        // 修改配置时密码留空：同主机同账号且安全级别未降级时沿用已保存密码；HTTPS→HTTP、换端口或账号需重新填写。
        let finalPassword = trimmedPassword.isEmpty
            ? (canReuseSavedPassword(for: config) ? (KeychainStore.readWebDAVPassword() ?? "") : "")
            : trimmedPassword
        if !config.username.isEmpty && finalPassword.isEmpty {
            errorMessage = "请填写 WebDAV 应用密码。"
            return false
        }
        releaseConnection()
        defaults.set(config.baseURLString, forKey: Keys.webdavURL)
        defaults.set(config.username, forKey: Keys.webdavUsername)
        KeychainStore.saveWebDAVPassword(finalPassword)
        webdavURL = config.baseURLString
        webdavUsername = config.username
        webdavDisplayName = config.displayName
        hasWebDAVPassword = !finalPassword.isEmpty
        persistMode(.webdav)
        guard restoreWebDAVConnection() else { return false }
        errorMessage = nil
        startPeriodicRefresh()
        triggerImmediateSync()
        return true
    }

    /// 当前输入的地址与用户名是否可安全沿用已保存的 WebDAV 凭据。
    func canReuseSavedPassword(url: String, username: String) -> Bool {
        guard hasWebDAVPassword, let config = try? WebDAVConfig.make(url: url, username: username) else {
            return false
        }
        return canReuseSavedPassword(for: config)
    }

    private func canReuseSavedPassword(for config: WebDAVConfig) -> Bool {
        guard let storedURL = defaults.string(forKey: Keys.webdavURL),
              let storedUser = defaults.string(forKey: Keys.webdavUsername),
              let storedConfig = WebDAVConfig(url: storedURL, username: storedUser) else {
            return false
        }
        return storedConfig.canReusePassword(for: config)
    }

    func disable() {
        releaseConnection()
        persistMode(.off)
        errorMessage = nil
    }

    /// 清除 WebDAV 配置与钥匙串密码；当前若正在使用 WebDAV 则关闭同步。
    func forgetWebDAV() {
        if mode == .webdav {
            releaseConnection()
            persistMode(.off)
        }
        defaults.removeObject(forKey: Keys.webdavURL)
        defaults.removeObject(forKey: Keys.webdavUsername)
        KeychainStore.deleteWebDAVPassword()
        webdavURL = ""
        webdavUsername = ""
        webdavDisplayName = ""
        hasWebDAVPassword = false
        errorMessage = nil
        lastOutcome = nil
        defaults.removeObject(forKey: Keys.lastOutcome)
    }

    private func persistMode(_ newMode: SyncMode) {
        mode = newMode
        defaults.set(newMode.rawValue, forKey: Keys.mode)
    }

    @discardableResult
    private func restoreWebDAVConnection() -> Bool {
        guard let storedURL = defaults.string(forKey: Keys.webdavURL),
              let storedUser = defaults.string(forKey: Keys.webdavUsername),
              let config = WebDAVConfig(url: storedURL, username: storedUser) else {
            connected = false
            return false
        }
        let password = KeychainStore.readWebDAVPassword() ?? ""
        if !config.username.isEmpty && password.isEmpty {
            connected = false
            errorMessage = "请填写 WebDAV 应用密码。"
            return false
        }
        connectionGeneration += 1
        transport = WebDAVTransport(config: config, password: password)
        webdavURL = config.baseURLString
        webdavUsername = config.username
        webdavDisplayName = config.displayName
        hasWebDAVPassword = !password.isEmpty
        connected = true
        errorMessage = nil
        return true
    }

    private func releaseConnection() {
        connectionGeneration += 1
        debounceTask?.cancel(); debounceTask = nil
        periodicTask?.cancel(); periodicTask = nil
        manualFollowUpTask?.cancel(); manualFollowUpTask = nil
        endBackgroundSyncTask()
        transport = nil
        conflictRetryCount = 0
        rateLimitUntil = nil
        rateLimitBackoff = 0
        connected = false
        isSyncing = false
        pendingSync = false
    }

    // MARK: - Lifecycle

    func handleForeground() {
        guard enabled else { return }
        if !connected {
            guard restoreWebDAVConnection() else { return }
        }
        startPeriodicRefresh()
        triggerImmediateSync()
    }

    func handleBackground() {
        periodicTask?.cancel(); periodicTask = nil
        manualFollowUpTask?.cancel(); manualFollowUpTask = nil
        guard enabled, connected else { return }
        debounceTask?.cancel(); debounceTask = nil
        // 进入后台后系统很快挂起进程：申请一小段后台执行时间，尽量让本轮同步的 PUT 完成。
        beginBackgroundSyncTask()
        Task { await self.performSync() }
    }

    private func beginBackgroundSyncTask() {
        guard backgroundSyncTask == .invalid else { return }
        backgroundSyncTask = UIApplication.shared.beginBackgroundTask(withName: "NihonListWebDAVSync") { [weak self] in
            Task { @MainActor in self?.endBackgroundSyncTask() }
        }
    }

    private func endBackgroundSyncTask() {
        guard backgroundSyncTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundSyncTask)
        backgroundSyncTask = .invalid
    }

    private func startPeriodicRefresh() {
        periodicTask?.cancel()
        let interval = periodicRefreshNanos
        periodicTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: interval)
                guard let self, !Task.isCancelled else { return }
                if self.enabled, self.connected {
                    await self.performSync()
                } else if !self.enabled {
                    return
                }
            }
        }
    }

    // MARK: - Sync scheduling

    /// 本地数据变化后延迟推送：持续学习期间反复改动会不断重置计时，停顿后再合并上传一次。
    func scheduleSync() {
        guard enabled, connected else { return }
        debounceTask?.cancel()
        let delay = localChangeDebounceNanos
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else { return }
            await self?.performSync()
        }
    }

    /// 连接、回到前台等场景立即同步一次（不经过本地改动防抖）。
    private func triggerImmediateSync() {
        guard enabled, connected else { return }
        debounceTask?.cancel(); debounceTask = nil
        Task { await self.performSync() }
    }

    /// 设置页「立即同步」。
    func syncNow() {
        guard enabled else { return }
        if !connected {
            guard restoreWebDAVConnection() else { return }
        }
        // 手动同步视为用户主动重试，立即清掉 429 退避窗口。
        rateLimitUntil = nil
        rateLimitBackoff = 0
        startPeriodicRefresh()
        triggerImmediateSync()
        scheduleManualSyncFollowUp()
    }

    /// 手动同步通常是在等另一台设备刚发布的更新：完成一次后隔一小段时间强制补跑一轮。
    private func scheduleManualSyncFollowUp() {
        manualFollowUpTask?.cancel()
        manualFollowUpTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled, let self else { return }
            guard self.enabled, self.connected else { return }
            if self.isSyncing {
                self.pendingSync = true
            } else {
                await self.performSync()
            }
        }
    }

    // MARK: - Sync

    private func performSync() async {
        guard enabled, connected, let transport else {
            endBackgroundSyncTask()
            return
        }
        if let until = rateLimitUntil, Date() < until {
            endBackgroundSyncTask()
            return
        }
        if isSyncing {
            pendingSync = true
            return
        }
        isSyncing = true
        let gen = connectionGeneration

        do {
            let deviceID = self.deviceID
            let raw = try await Task.detached(priority: .utility) {
                (
                    try await transport.readAll(),
                    SyncFileStore.loadKnownMeta()
                )
            }.value
            guard gen == connectionGeneration, enabled, connected else {
                finishSyncAttempt(generation: gen)
                return
            }
            guard let provideState, let provideSettings else {
                finishSyncAttempt(generation: gen)
                return
            }
            // PersistedState / 配置只在主线程读取一次快照；解码、逐条 SHA256 合并、生成待写入数据
            // 全部放到后台，避免上万条词状态合并卡住主线程。
            let local = provideState()
            let localSettings = provideSettings()
            let localExamAnswers = ExamProgressStore.shared.answers
            let localExamSessions = ExamSessionStore.shared.sessions
            let localKanaMistakes = provideKanaMistakes?() ?? [:]
            let localSnapshot = SyncLocalSnapshot(
                state: local,
                settings: localSettings,
                examAnswers: localExamAnswers,
                examSessions: localExamSessions,
                kanaMistakes: localKanaMistakes
            )
            let deviceName = self.deviceName
            let rawFiles = raw.0
            let knownMeta = raw.1
            let computation = try await Task.detached(priority: .utility) {
                try Self.computeSync(
                    local: local,
                    localSettings: localSettings,
                    localExamAnswers: localExamAnswers,
                    localExamSessions: localExamSessions,
                    localKanaMistakes: localKanaMistakes,
                    remoteFiles: rawFiles,
                    knownMeta: knownMeta,
                    deviceID: deviceID,
                    deviceName: deviceName
                )
            }.value
            guard gen == connectionGeneration, enabled, connected else {
                finishSyncAttempt(generation: gen)
                return
            }

            // 合并计算完成后、写回同步文件前再次确认本地快照没有变化。
            // 如果用户刚好在这段时间编辑，丢弃旧快照并立即基于最新状态重算，避免把过期标题发布出去。
            let currentSnapshot = {
                SyncLocalSnapshot(
                    state: provideState(),
                    settings: provideSettings(),
                    examAnswers: ExamProgressStore.shared.answers,
                    examSessions: ExamSessionStore.shared.sessions,
                    kanaMistakes: self.provideKanaMistakes?() ?? [:]
                )
            }
            let changesBeforeWrite = localSnapshot.changes(to: currentSnapshot())
            if changesBeforeWrite.hasAny {
                pendingSync = true
                finishSyncAttempt(generation: gen)
                return
            }

            // WebDAV 的 PUT 返回即落盘，无需等待后台上传。
            if !computation.writes.isEmpty {
                let writes = computation.writes
                try await Task.detached(priority: .utility) {
                    for (domain, data) in writes {
                        try await transport.write(data: data, domain: domain, deviceID: deviceID)
                    }
                }.value
                guard gen == connectionGeneration, enabled, connected else {
                    finishSyncAttempt(generation: gen)
                    return
                }
            }

            // 写入期间用户可能继续编辑：有更新时保留本机更改，立即补跑一轮同步再合并。
            let changesAfterUpload = localSnapshot.changes(to: currentSnapshot())
            let stateChangedDuringSync = changesAfterUpload.stateChanged
            let settingsChangedDuringSync = changesAfterUpload.settingsChanged
            let examAnswersChangedDuringSync = changesAfterUpload.examAnswersChanged
            let examSessionsChangedDuringSync = changesAfterUpload.examSessionsChanged
            let kanaMistakesChangedDuringSync = changesAfterUpload.kanaMistakesChanged
            if changesAfterUpload.hasAny {
                pendingSync = true
            }
            if !settingsChangedDuringSync, computation.newSettings != localSettings {
                applySettings?(computation.newSettings)
            }
            if !examAnswersChangedDuringSync, computation.newExamAnswers != localExamAnswers {
                ExamProgressStore.shared.replaceAll(computation.newExamAnswers)
            }
            if !examSessionsChangedDuringSync, computation.newExamSessions != localExamSessions {
                ExamSessionStore.shared.applySynced(computation.newExamSessions)
            }
            if !kanaMistakesChangedDuringSync, computation.newKanaMistakes != localKanaMistakes {
                applyKanaMistakes?(computation.newKanaMistakes)
            }

            // 状态与 known 必须在同一个串行落盘闭包里成对写入：任何一侧单独落盘后崩溃，
            // 都会让「版本号 ↔ 内容」错配，下一轮用旧版本配对新内容发布，导致两台设备长期不一致。
            // 本机在合并期间又有改动时，本次结果不应用、known 保持旧值，避免未合并的远端条目被误判为删除。
            if !stateChangedDuringSync, !settingsChangedDuringSync, !examAnswersChangedDuringSync, !examSessionsChangedDuringSync, !kanaMistakesChangedDuringSync {
                if computation.newExamSessions != localExamSessions {
                    ExamSessionStore.shared.flushSynchronously()
                }
                // 仅在状态或 known 有实际变化时才触发落盘，避免无变更轮询每轮重写整个 SQLite 与备份。
                // 必须等待状态与 known 在同一串行队列里落盘完成，否则下一轮同步可能读到旧 known。
                if computation.newState != local || computation.known != knownMeta {
                    await applyState?(computation.newState, computation.known)
                }
            }
            guard gen == connectionGeneration, enabled, connected else {
                finishSyncAttempt(generation: gen)
                return
            }

            errorMessage = nil
            conflictRetryCount = 0
            rateLimitUntil = nil
            rateLimitBackoff = 0
            let now = Date()
            lastSyncedAt = now
            defaults.set(now, forKey: Keys.lastSyncedAt)
            lastOutcome = computation.outcome
            defaults.set(computation.outcome, forKey: Keys.lastOutcome)
        } catch WebDAVError.preconditionFailed where gen == connectionGeneration {
            // 远端同一文件已有本机未知的版本（412）：传输层已清掉对应缓存，立即重跑一轮重新读取合并。
            conflictRetryCount += 1
            if conflictRetryCount <= 2 {
                pendingSync = true
            } else {
                conflictRetryCount = 0
                handleSyncError(WebDAVError.preconditionFailed)
            }
        } catch {
            guard gen == connectionGeneration else {
                finishSyncAttempt(generation: gen)
                return
            }
            handleSyncError(error)
        }

        finishSyncAttempt(generation: gen)
    }

    /// 一次同步尝试结束：释放 isSyncing；期间累积的改动请求立即补跑一次，不再等下一个防抖/轮询周期。
    /// 旧连接的同步任务晚返回时不能清掉新连接的同步状态。
    private func finishSyncAttempt(generation: Int) {
        guard generation == connectionGeneration else { return }
        isSyncing = false
        if pendingSync {
            pendingSync = false
            Task { await self.performSync() }
        } else {
            endBackgroundSyncTask()
        }
    }

    /// 纯计算阶段（后台线程）：解码各设备领域文件 → 条目/字段 LWW 合并 → 生成待发布的领域文件与新的 known 元数据。
    /// 只使用传入的快照，不触碰主线程状态。
    struct SyncComputation {
        let newState: PersistedState
        let newSettings: AppSettingsSnapshot
        let newExamAnswers: [String: [String: Int]]
        let newExamSessions: [String: ExamSessionSnapshot]
        let newKanaMistakes: [String: Int]
        let writes: [(SyncDomain, Data)]
        let known: SyncKnownMeta
        let outcome: String
        /// 被跳过的损坏/无法解析的远端文件（`设备目录/领域文件名`），非空时 outcome 会附带提示。
        let skippedFiles: [String]
    }

    nonisolated static func computeSync(
        local: PersistedState,
        localSettings: AppSettingsSnapshot,
        localExamAnswers: [String: [String: Int]],
        localExamSessions: [String: ExamSessionSnapshot],
        localKanaMistakes: [String: Int] = [:],
        rawFiles: [SyncDomain: [Data]],
        knownMeta: SyncKnownMeta,
        deviceID: UUID,
        deviceName: String,
        now: Date = Date(),
        clockDefaults: UserDefaults = .standard
    ) throws -> SyncComputation {
        let remoteFiles = rawFiles.mapValues { files in
            files.enumerated().map { SyncRemoteFile(deviceID: "remote-\($0.offset)", data: $0.element) }
        }
        return try computeSync(
            local: local,
            localSettings: localSettings,
            localExamAnswers: localExamAnswers,
            localExamSessions: localExamSessions,
            localKanaMistakes: localKanaMistakes,
            remoteFiles: remoteFiles,
            knownMeta: knownMeta,
            deviceID: deviceID,
            deviceName: deviceName,
            now: now,
            clockDefaults: clockDefaults
        )
    }

    nonisolated static func computeSync(
        local: PersistedState,
        localSettings: AppSettingsSnapshot,
        localExamAnswers: [String: [String: Int]],
        localExamSessions: [String: ExamSessionSnapshot],
        localKanaMistakes: [String: Int] = [:],
        remoteFiles: [SyncDomain: [SyncRemoteFile]],
        knownMeta: SyncKnownMeta,
        deviceID: UUID,
        deviceName: String,
        now: Date = Date(),
        clockDefaults: UserDefaults = .standard
    ) throws -> SyncComputation {
        let clock = SyncRevisionClock(defaults: clockDefaults, deviceID: deviceID, deviceName: deviceName)
        defer { clock.persistCounter() }

        /// 统一本轮同步的时间基准：墓碑的 deletedAt/editedAt 必须和业务注入的字段编辑时间同源，
        /// 否则逻辑版本碰撞时墓碑会凭真实墙钟压过测试/离线注入的较晚编辑。
        func mergeCollection<Value: Codable & Equatable>(
            domain: SyncDomain,
            localItems: [String: Value],
            known: [String: KnownEntry],
            records: [SyncRecord<SyncedMap<Value>>],
            clock: SyncRevisionClock,
            editedAt: ((String, Value) -> Date?)? = nil,
            trackConflicts: Bool = false
        ) throws -> CollectionMergeResult<Value> {
            try SyncMergeEngine.mergeCollection(
                domain: domain,
                localItems: localItems,
                known: known,
                records: records,
                clock: clock,
                editedAt: editedAt,
                trackConflicts: trackConflicts,
                now: now
            )
        }

        struct EnvelopeProbe: Decodable {
            let schemaVersion: Int
        }
        var skippedFiles: [String] = []

        func decodeMap<T: Codable & Equatable>(_ domain: SyncDomain, _ type: T.Type) throws -> [SyncRecord<SyncedMap<T>>] {
            guard let files = remoteFiles[domain] else { return [] }
            var records: [SyncRecord<SyncedMap<T>>] = []
            for file in files {
                // 先判断版本：新版本文件必须明确提示升级，不能被当作损坏文件静默跳过。
                if let probe = try? JSONDecoder().decode(EnvelopeProbe.self, from: file.data),
                   probe.schemaVersion > 1 {
                    throw SyncFileError.corrupt("同步文件版本较新，请先更新 App。")
                }
                do {
                    records.append(try JSONDecoder().decode(SyncRecord<SyncedMap<T>>.self, from: file.data))
                } catch {
                    // 单台设备某个领域文件损坏（例如上传中断留下截断 JSON）时只跳过该文件；
                    // 若损坏的是本机自己的文件且本机该领域非空，本轮会因缺少本机记录而重新发布覆盖修复。
                    skippedFiles.append("\(file.deviceID)/\(domain.fileName)")
                }
            }
            return records
        }

        let state = local
        let preferenceRecords = try decodeMap(.preferences, JSONValue.self)
        let wordStateFieldRecords = try decodeMap(.wordStateFields, JSONValue.self)
        let grammarStateFieldRecords = try decodeMap(.grammarStateFields, JSONValue.self)
        let wordPlanRecords = try decodeMap(.wordPlans, PlanProgress.self)
        let wordPlanItemRecords = try decodeMap(.wordPlanItems, JSONValue.self)
        let grammarPlanRecords = try decodeMap(.grammarPlans, GrammarPlanProgress.self)
        let grammarPlanItemRecords = try decodeMap(.grammarPlanItems, JSONValue.self)
        let studyContributionRecords = try decodeMap(.studyLogContributions, StudyDayRecord.self)
        let aiRecords = try decodeMap(.aiExplanations, AIExplanation.self)
        let wrongBookFieldRecords = try decodeMap(.wrongBookFields, JSONValue.self)
        let noteFieldRecords = try decodeMap(.noteFields, JSONValue.self)
        let sentenceRecords = try decodeMap(.sentenceAnalyses, SentenceAnalysisRecord.self)
        let examRecordRecords = try decodeMap(.examRecords, ExamRecord.self)
        let studySessionRecords = try decodeMap(.studySessions, StudySession.self)
        let quizBucketContributionRecords = try decodeMap(.quizBucketContributions, QuizBucket.self)
        let examAnswerRecords = try decodeMap(.examAnswers, SyncedExamAnswer.self)
        let examSessionRecords = try decodeMap(.examSessions, ExamSessionMeta.self)
        let examSessionAnswerRecords = try decodeMap(.examSessionAnswers, SyncedExamAnswer.self)
        let kanaMistakeRecords = try decodeMap(.kanaMistakes, Int.self)
        let metaRecords = try decodeMap(.meta, String.self)

        func hasEntries<T: Codable & Equatable>(_ records: [SyncRecord<SyncedMap<T>>]) -> Bool {
            records.contains { !($0.payload?.entries.isEmpty ?? true) }
        }
        let hadRemoteEntries = hasEntries(preferenceRecords) || hasEntries(wordStateFieldRecords) || hasEntries(grammarStateFieldRecords)
            || hasEntries(wordPlanRecords) || hasEntries(wordPlanItemRecords) || hasEntries(grammarPlanRecords) || hasEntries(grammarPlanItemRecords) || hasEntries(studyContributionRecords)
            || hasEntries(aiRecords) || hasEntries(wrongBookFieldRecords) || hasEntries(noteFieldRecords)
            || hasEntries(sentenceRecords) || hasEntries(examRecordRecords) || hasEntries(studySessionRecords)
            || hasEntries(quizBucketContributionRecords) || hasEntries(examAnswerRecords)
            || hasEntries(examSessionRecords) || hasEntries(examSessionAnswerRecords)
            || hasEntries(kanaMistakeRecords) || hasEntries(metaRecords)

        let preferences = try SyncMergeEngine.mergePreferences(
            local: localSettings,
            known: knownMeta.preferences,
            records: preferenceRecords,
            clock: clock
        )
        // 单词 / 语法状态按字段合并：自定义释义、收藏、掌握与不熟次数各自独立裁决。
        let wordStateFields = try mergeCollection(
            domain: .wordStateFields,
            localItems: WordStateSyncCodec.items(for: state.wordStates),
            known: knownMeta.known(for: .wordStateFields),
            records: wordStateFieldRecords,
            clock: clock
        )
        let mergedWordStates = WordStateSyncCodec.states(from: wordStateFields.items)
        let grammarStateFields = try mergeCollection(
            domain: .grammarStateFields,
            localItems: GrammarStateSyncCodec.items(for: state.grammarStates ?? [:]),
            known: knownMeta.known(for: .grammarStateFields),
            records: grammarStateFieldRecords,
            clock: clock
        )
        let mergedGrammarStates = GrammarStateSyncCodec.states(from: grammarStateFields.items)
        let wordPlans = try mergeCollection(domain: .wordPlans, localItems: state.plans, known: knownMeta.known(for: .wordPlans), records: wordPlanRecords, clock: clock)
        // 计划进度按单个任务 / 单词拆条合并，同日不同任务或同词单不同单词不会互相覆盖。
        let wordPlanItems = try mergeCollection(
            domain: .wordPlanItems,
            localItems: PlanItemCodec.items(for: state.plans),
            known: knownMeta.known(for: .wordPlanItems),
            records: wordPlanItemRecords,
            clock: clock
        )
        let mergedPlans = PlanItemCodec.apply(to: wordPlans.items, items: wordPlanItems.items)
        let grammarPlans = try mergeCollection(domain: .grammarPlans, localItems: state.grammarPlans ?? [:], known: knownMeta.known(for: .grammarPlans), records: grammarPlanRecords, clock: clock)
        let grammarPlanItems = try mergeCollection(
            domain: .grammarPlanItems,
            localItems: PlanItemCodec.grammarItems(for: state.grammarPlans ?? [:]),
            known: knownMeta.known(for: .grammarPlanItems),
            records: grammarPlanItemRecords,
            clock: clock
        )
        let mergedGrammarPlans = PlanItemCodec.applyGrammar(to: grammarPlans.items, items: grammarPlanItems.items)
        // 学习统计按「日期 + 设备」贡献合并后求和，避免多设备同日学习互相覆盖。
        let studyContributions = try mergeCollection(
            domain: .studyLogContributions,
            localItems: StudyLogContributionCodec.localContributions(for: state, deviceID: deviceID),
            known: knownMeta.known(for: .studyLogContributions),
            records: studyContributionRecords,
            clock: clock
        )
        let mergedStudyLog = StudyLogContributionCodec.aggregated(studyContributions.items)
        let ai = try mergeCollection(domain: .aiExplanations, localItems: state.aiExplanations ?? [:], known: knownMeta.known(for: .aiExplanations), records: aiRecords, clock: clock)
        // 错题本把题目内容、错题身份、收藏状态拆开合并，避免同一题的两个状态互相覆盖。
        let wrongBook = try mergeCollection(
            domain: .wrongBookFields,
            localItems: WrongBookSyncCodec.items(for: state.wrongBook ?? []),
            known: knownMeta.known(for: .wrongBookFields),
            records: wrongBookFieldRecords,
            clock: clock
        )
        let mergedWrongBook = WrongBookSyncCodec.entries(from: wrongBook.items)
        // 笔记域按字段独立做合并：标题、正文、墨迹、OCR 结果与基线都是独立原子字段。
        // 离线旧编辑因为同步前分配的版本较低会自然落败，不依赖各设备墙钟。
        let localNoteFields = NoteSyncCodec.items(for: state.notes ?? [:])
        let knownNoteFields = knownMeta.known(for: .noteFields)
        // 首次出现且值为 .null 的字段不参与发布，避免空字段在两台设备间无谓抬版本、来回覆盖；
        // 清空已有字段时由 mergeCollection 的缺失键墓碑逻辑负责传播。
        let localNoteItems = localNoteFields.items.filter { key, value in
            if case .null = value { return knownNoteFields[key]?.digest != nil }
            return true
        }
        var noteFields = try mergeCollection(
            domain: .noteFields,
            localItems: localNoteItems,
            known: knownNoteFields,
            records: noteFieldRecords,
            clock: clock,
            editedAt: { key, _ in localNoteFields.editedAt[key] },
            trackConflicts: true
        )
        let noteFieldConflicts = noteFields.conflicts
        let noteReconciliation = NoteSyncCodec.notesAndReconciliation(from: noteFields.items, now: now)
        var mergedNotes = noteReconciliation.notes
        if noteReconciliation.reconciled {
            // 远端 OCR 结果与当前获胜墨迹不匹配时，按清除后的笔记重新发布一次，
            // 避免把无效的「新墨迹 + 旧 OCR」组合继续写回自己的领域文件。
            let reconciledLocalFields = NoteSyncCodec.items(for: mergedNotes)
            noteFields = try mergeCollection(
                domain: .noteFields,
                localItems: reconciledLocalFields.items,
                known: noteFields.known,
                records: noteFieldRecords,
                clock: clock,
                editedAt: { key, _ in reconciledLocalFields.editedAt[key] }
            )
            mergedNotes = NoteSyncCodec.notes(from: noteFields.items, now: now)
        }
        // 同一篇笔记的正文或墨迹在两边都改过时，LWW 胜者保留在原笔记，败出版本另存为冲突副本。
        // 副本键由败出版本内容确定性生成，即使两台设备同时判出同一个败者也不会重复生成副本。
        let conflictCopies = Self.makeNoteConflictCopies(
            conflicts: noteFieldConflicts,
            localNoteItems: localNoteFields.items,
            remoteRecords: noteFieldRecords,
            now: now
        )
        var addedConflictCopy = false
        for (key, note) in conflictCopies where mergedNotes[key] == nil {
            mergedNotes[key] = note
            addedConflictCopy = true
        }
        if addedConflictCopy {
            let copyFields = NoteSyncCodec.items(for: mergedNotes)
            let knownBeforeCopies = noteFields.known
            let copyItems = copyFields.items.filter { key, value in
                if case .null = value { return knownBeforeCopies[key]?.digest != nil }
                return true
            }
            noteFields = try mergeCollection(
                domain: .noteFields,
                localItems: copyItems,
                known: knownBeforeCopies,
                records: noteFieldRecords,
                clock: clock,
                editedAt: { key, _ in copyFields.editedAt[key] }
            )
            mergedNotes = NoteSyncCodec.notes(from: noteFields.items, now: now)
        }
        NoteSyncCodec.attachFieldEditedAt(from: noteFields.known, to: &mergedNotes)
        let sentences = try mergeCollection(domain: .sentenceAnalyses, localItems: state.sentenceAnalyses ?? [:], known: knownMeta.known(for: .sentenceAnalyses), records: sentenceRecords, clock: clock)
        let examRecords = try mergeCollection(
            domain: .examRecords,
            localItems: Dictionary((state.examRecords ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
            known: knownMeta.known(for: .examRecords),
            records: examRecordRecords,
            clock: clock
        )
        let studySessions = try mergeCollection(
            domain: .studySessions,
            localItems: Dictionary((state.studySessions ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
            known: knownMeta.known(for: .studySessions),
            records: studySessionRecords,
            clock: clock
        )
        // 测试强弱项按「统计桶 + 设备」贡献合并后求和。
        let quizBucketContributions = try mergeCollection(
            domain: .quizBucketContributions,
            localItems: QuizBucketContributionCodec.localContributions(for: state, deviceID: deviceID),
            known: knownMeta.known(for: .quizBucketContributions),
            records: quizBucketContributionRecords,
            clock: clock
        )
        let mergedQuizBuckets = QuizBucketContributionCodec.aggregated(quizBucketContributions.items)
        var localExamAnswerItems: [String: SyncedExamAnswer] = [:]
        for (examID, questionMap) in localExamAnswers {
            for (questionID, option) in questionMap {
                let item = SyncedExamAnswer(examID: examID, questionID: questionID, option: option)
                localExamAnswerItems[item.key] = item
            }
        }
        let examAnswers = try mergeCollection(
            domain: .examAnswers,
            localItems: localExamAnswerItems,
            known: knownMeta.known(for: .examAnswers),
            records: examAnswerRecords,
            clock: clock
        )
        var localExamSessionItems: [String: ExamSessionMeta] = [:]
        var localExamSessionAnswerItems: [String: SyncedExamAnswer] = [:]
        for (examID, snapshot) in localExamSessions {
            localExamSessionItems[examID] = snapshot.meta
            for (questionID, option) in snapshot.answers {
                let item = SyncedExamAnswer(examID: examID, questionID: questionID, option: option)
                localExamSessionAnswerItems[item.key] = item
            }
        }
        let examSessions = try mergeCollection(
            domain: .examSessions,
            localItems: localExamSessionItems,
            known: knownMeta.known(for: .examSessions),
            records: examSessionRecords,
            clock: clock
        )
        let examSessionAnswers = try mergeCollection(
            domain: .examSessionAnswers,
            localItems: localExamSessionAnswerItems,
            known: knownMeta.known(for: .examSessionAnswers),
            records: examSessionAnswerRecords,
            clock: clock
        )
        // 五十音错题按每个假名的计数做条目级 LWW：多设备同时练习同一假名时，
        // 以版本较新的设备计数为准，不做跨设备求和/相减，保证结果确定且不会在设备间无限漂移。
        let kanaMistakes = try mergeCollection(
            domain: .kanaMistakes,
            localItems: localKanaMistakes.filter { $0.value > 0 },
            known: knownMeta.known(for: .kanaMistakes),
            records: kanaMistakeRecords,
            clock: clock
        )
        var localMetaItems: [String: String] = [:]
        if let v = state.lastLevelRaw { localMetaItems["lastLevelRaw"] = v }
        if let v = state.grammarLastKeyRaw { localMetaItems["grammarLastKeyRaw"] = v }
        // 完成提示卡随 meta 域同步：两台设备在完成当天都停在「提前开始下一天」提示卡。
        if let v = state.wordCompletionBannerRaw { localMetaItems["wordCompletionBanner"] = v }
        if let v = state.grammarCompletionBannerRaw { localMetaItems["grammarCompletionBanner"] = v }
        let meta = try mergeCollection(domain: .meta, localItems: localMetaItems, known: knownMeta.known(for: .meta), records: metaRecords, clock: clock)

        var newState = state
        newState.wordStates = mergedWordStates
        newState.grammarStates = mergedGrammarStates.isEmpty ? nil : mergedGrammarStates
        newState.plans = mergedPlans
        newState.grammarPlans = mergedGrammarPlans
        newState.studyLog = mergedStudyLog
        newState.studyLogContributions = studyContributions.items.isEmpty ? nil : studyContributions.items
        newState.aiExplanations = ai.items
        newState.wrongBook = mergedWrongBook.isEmpty ? nil : mergedWrongBook.values.sorted { $0.addedAt > $1.addedAt }
        newState.notes = mergedNotes.isEmpty ? nil : mergedNotes
        newState.sentenceAnalyses = sentences.items.isEmpty ? nil : sentences.items
        newState.examRecords = examRecords.items.isEmpty ? nil : examRecords.items.values.sorted { $0.finishedAt > $1.finishedAt }
        newState.studySessions = studySessions.items.isEmpty ? nil : studySessions.items.values.sorted { $0.startedAt < $1.startedAt }
        newState.quizBuckets = mergedQuizBuckets.isEmpty ? nil : mergedQuizBuckets
        newState.quizBucketContributions = quizBucketContributions.items.isEmpty ? nil : quizBucketContributions.items
        newState.lastLevelRaw = meta.items["lastLevelRaw"]
        newState.grammarLastKeyRaw = meta.items["grammarLastKeyRaw"]
        newState.wordCompletionBannerRaw = meta.items["wordCompletionBanner"]
        newState.grammarCompletionBannerRaw = meta.items["grammarCompletionBanner"]
        var newExamAnswers: [String: [String: Int]] = [:]
        for item in examAnswers.items.values {
            newExamAnswers[item.examID, default: [:]][item.questionID] = item.option
        }
        var sessionAnswersByExam: [String: [String: Int]] = [:]
        for item in examSessionAnswers.items.values {
            sessionAnswersByExam[item.examID, default: [:]][item.questionID] = item.option
        }
        var newExamSessions: [String: ExamSessionSnapshot] = [:]
        for (examID, sessionMeta) in examSessions.items {
            newExamSessions[examID] = ExamSessionSnapshot(meta: sessionMeta, answers: sessionAnswersByExam[examID] ?? [:])
        }
        let newKanaMistakes = kanaMistakes.items.filter { $0.value > 0 }

        let anyLocalEdits = preferences.localEdits || wordStateFields.localEdits || grammarStateFields.localEdits || wordPlans.localEdits || wordPlanItems.localEdits
            || grammarPlans.localEdits || grammarPlanItems.localEdits || studyContributions.localEdits
            || ai.localEdits || wrongBook.localEdits || noteFields.localEdits || sentences.localEdits
            || examRecords.localEdits || studySessions.localEdits || quizBucketContributions.localEdits
            || examAnswers.localEdits || examSessions.localEdits || examSessionAnswers.localEdits
            || kanaMistakes.localEdits || meta.localEdits
        let anyApplied = newState != local
            || preferences.settings != localSettings
            || newExamAnswers != localExamAnswers
            || newExamSessions != localExamSessions
            || newKanaMistakes != localKanaMistakes

        var writes: [(SyncDomain, Data)] = []
        func appendWrite<T: Codable>(_ domain: SyncDomain, _ payload: SyncedMap<T>, _ needsPublish: Bool) throws {
            guard needsPublish, !payload.entries.isEmpty else { return }
            let record = try clock.makeRecord(payload)
            writes.append((domain, try JSONEncoder().encode(record)))
        }
        try appendWrite(.preferences, preferences.payload, preferences.needsPublish)
        try appendWrite(.wordStateFields, wordStateFields.payload, wordStateFields.needsPublish)
        try appendWrite(.grammarStateFields, grammarStateFields.payload, grammarStateFields.needsPublish)
        try appendWrite(.wordPlans, wordPlans.payload, wordPlans.needsPublish)
        try appendWrite(.wordPlanItems, wordPlanItems.payload, wordPlanItems.needsPublish)
        try appendWrite(.grammarPlans, grammarPlans.payload, grammarPlans.needsPublish)
        try appendWrite(.grammarPlanItems, grammarPlanItems.payload, grammarPlanItems.needsPublish)
        try appendWrite(.studyLogContributions, studyContributions.payload, studyContributions.needsPublish)
        try appendWrite(.aiExplanations, ai.payload, ai.needsPublish)
        try appendWrite(.wrongBookFields, wrongBook.payload, wrongBook.needsPublish)
        try appendWrite(.noteFields, noteFields.payload, noteFields.needsPublish)
        try appendWrite(.sentenceAnalyses, sentences.payload, sentences.needsPublish)
        try appendWrite(.examRecords, examRecords.payload, examRecords.needsPublish)
        try appendWrite(.studySessions, studySessions.payload, studySessions.needsPublish)
        try appendWrite(.quizBucketContributions, quizBucketContributions.payload, quizBucketContributions.needsPublish)
        try appendWrite(.examAnswers, examAnswers.payload, examAnswers.needsPublish)
        try appendWrite(.examSessions, examSessions.payload, examSessions.needsPublish)
        try appendWrite(.examSessionAnswers, examSessionAnswers.payload, examSessionAnswers.needsPublish)
        try appendWrite(.kanaMistakes, kanaMistakes.payload, kanaMistakes.needsPublish)
        try appendWrite(.meta, meta.payload, meta.needsPublish)

        var newKnown = knownMeta
        newKnown.preferences = preferences.known
        newKnown.setKnown(wordStateFields.known, for: .wordStateFields)
        newKnown.setKnown(grammarStateFields.known, for: .grammarStateFields)
        newKnown.setKnown(wordPlans.known, for: .wordPlans)
        newKnown.setKnown(wordPlanItems.known, for: .wordPlanItems)
        newKnown.setKnown(grammarPlans.known, for: .grammarPlans)
        newKnown.setKnown(grammarPlanItems.known, for: .grammarPlanItems)
        newKnown.setKnown(studyContributions.known, for: .studyLogContributions)
        newKnown.setKnown(ai.known, for: .aiExplanations)
        newKnown.setKnown(wrongBook.known, for: .wrongBookFields)
        newKnown.setKnown(noteFields.known, for: .noteFields)
        newKnown.setKnown(sentences.known, for: .sentenceAnalyses)
        newKnown.setKnown(examRecords.known, for: .examRecords)
        newKnown.setKnown(studySessions.known, for: .studySessions)
        newKnown.setKnown(quizBucketContributions.known, for: .quizBucketContributions)
        newKnown.setKnown(examAnswers.known, for: .examAnswers)
        newKnown.setKnown(examSessions.known, for: .examSessions)
        newKnown.setKnown(examSessionAnswers.known, for: .examSessionAnswers)
        newKnown.setKnown(kanaMistakes.known, for: .kanaMistakes)
        newKnown.setKnown(meta.known, for: .meta)

        let isFirstSync = knownMeta.isEmpty
        let baseOutcome: String
        if anyLocalEdits && anyApplied {
            baseOutcome = "已合并并上传"
        } else if anyLocalEdits {
            baseOutcome = (isFirstSync && !hadRemoteEntries) ? "已上传本机数据" : "已上传本机更改"
        } else if anyApplied {
            baseOutcome = (isFirstSync && hadRemoteEntries) ? "已加载云端数据" : "已加载云端更新"
        } else {
            baseOutcome = "已同步"
        }
        let outcome = skippedFiles.isEmpty
            ? baseOutcome
            : "\(baseOutcome)（已跳过 \(skippedFiles.count) 个损坏文件）"
        return SyncComputation(
            newState: newState,
            newSettings: preferences.settings,
            newExamAnswers: newExamAnswers,
            newExamSessions: newExamSessions,
            newKanaMistakes: newKanaMistakes,
            writes: writes,
            known: newKnown,
            outcome: outcome,
            skippedFiles: skippedFiles
        )
    }

    /// 把笔记字段冲突中的败出版本整理成独立随记。只处理正文与墨迹；
    /// 标题、标签等低风险字段仍按字段 LWW 合并，不触发副本。
    private nonisolated static func makeNoteConflictCopies(
        conflicts: [CollectionConflict],
        localNoteItems: [String: JSONValue],
        remoteRecords: [SyncRecord<SyncedMap<JSONValue>>],
        now: Date
    ) -> [String: UserNote] {
        var copies: [String: UserNote] = [:]
        for conflict in conflicts {
            guard let parsed = NoteSyncCodec.splitKey(conflict.key),
                  parsed.field == .content || parsed.field == .ink else { continue }

            let rawLoserFields: [String: JSONValue]
            if conflict.localWins {
                // 远端败出：优先从条目作者设备记录还原；若作者记录缺失或未包含该字段，再退回实际读到该条目的设备记录。
                func losingFields(in record: SyncRecord<SyncedMap<JSONValue>>) -> [String: JSONValue]? {
                    guard let payload = record.payload else { return nil }
                    var fields: [String: JSONValue] = [:]
                    for (key, entry) in payload.entries {
                        guard let value = entry.value,
                              let field = NoteSyncCodec.splitKey(key),
                              field.noteKey == parsed.noteKey else { continue }
                        fields[key] = value
                    }
                    return fields[conflict.key] != nil ? fields : nil
                }
                let authorRecord = remoteRecords
                    .filter { $0.id == conflict.loserDeviceID }
                    .max(by: { $0.revision < $1.revision })
                let fallbackRecord = conflict.fallbackRecordID.flatMap { recordID in
                    remoteRecords
                        .filter { $0.id == recordID }
                        .max(by: { $0.revision < $1.revision })
                }
                if let record = authorRecord, let fields = losingFields(in: record) {
                    rawLoserFields = fields
                } else if let record = fallbackRecord, let fields = losingFields(in: record) {
                    rawLoserFields = fields
                } else {
                    continue
                }
            } else {
                // 本机败出：使用本机当前这份笔记作为副本来源。
                rawLoserFields = localNoteItems.filter { key, _ in
                    NoteSyncCodec.splitKey(key)?.noteKey == parsed.noteKey
                }
            }

            guard let loser = NoteSyncCodec.notes(from: rawLoserFields, now: now)[parsed.noteKey] else { continue }
            let normalizedFields = NoteSyncCodec.items(for: [parsed.noteKey: loser]).items
            let copyKey = NoteSyncCodec.conflictCopyKey(
                noteKey: parsed.noteKey,
                loserDeviceID: conflict.loserDeviceID,
                fields: normalizedFields
            )
            guard copies[copyKey] == nil else { continue }

            let originalTitle = loser.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedDeviceName = conflict.loserDeviceName.trimmingCharacters(in: .whitespacesAndNewlines)
            let deviceLabel = trimmedDeviceName.isEmpty ? "另一台设备" : trimmedDeviceName
            let suffix = "（来自\(deviceLabel)的冲突副本）"
            let baseLimit = max(1, UserNote.titleMaxLength - suffix.count)
            let baseTitle = originalTitle.isEmpty ? "笔记" : String(originalTitle.prefix(baseLimit))

            var copy = loser
            copy.title = UserNote.normalizedTitle(baseTitle + suffix)
            copy.createdAt = now
            copy.updatedAt = now
            copy.isPinned = nil
            copy.syncFieldEditedAt = nil
            copy.seedSyncFieldEditedAtIfNeeded()
            copies[copyKey] = copy
        }
        return copies
    }

    private func handleSyncError(_ error: Error) {
        if let webdavError = error as? WebDAVError {
            switch webdavError {
            case .unauthorized, .forbidden:
                // 凭据/权限错误重试不会成功：停止轮询并退回编辑态，保留已保存配置方便用户直接修改。
                errorMessage = webdavError.errorDescription ?? "WebDAV 认证失败。"
                releaseConnection()
                return
            case .rateLimited:
                rateLimitBackoff = min(max(rateLimitBackoff * 2, 15), 300)
                rateLimitUntil = Date().addingTimeInterval(rateLimitBackoff)
            default:
                break
            }
        }
        if let fileError = error as? SyncFileError {
            switch fileError {
            case .corrupt(let message):
                errorMessage = message
            }
        } else if let localized = error as? LocalizedError, let description = localized.errorDescription {
            errorMessage = description
        } else {
            errorMessage = "同步失败：\(error.localizedDescription)"
        }
    }
}
