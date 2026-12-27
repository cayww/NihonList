import Foundation

private let userSettingsDefaults = UserDefaults.standard

enum UserSettingsKeys {
    static let displayMode = "settings.displayMode"
    static let singleStyle = "settings.singleStyle"
    static let tapBehavior = "settings.tapBehavior"
    static let grammarDisplayMode = "settings.grammarDisplayMode"
    static let grammarTapBehavior = "settings.grammarTapBehavior"
    static let speechRate = "settings.speechRate"
    static let reminderEnabled = "settings.reminderEnabled"
    static let reminderHour = "settings.reminderHour"
    static let reminderMinute = "settings.reminderMinute"
    static let appBadgeEnabled = "settings.appBadgeEnabled"
    static let dictionaries = "settings.dictionaries"
    static let aiEndpoint = "settings.aiEndpoint"
    static let aiModel = "settings.aiModel"
    static let autoBackupEnabled = "settings.autoBackupEnabled"
    static let playMeaningInDictation = "settings.playMeaningInDictation"
    static let studyModeRaw = "settings.studyModeRaw"
    static let vocabLibraryRaw = "settings.vocabLibraryRaw"
    static let grammarLibraryRaw = "settings.grammarLibraryRaw"
    static let grammarDefaultLevelRaw = "settings.grammarDefaultLevelRaw"
    static let dictationRepeatCount = "settings.dictationRepeatCount"
    static let dictationInterval = "settings.dictationInterval"
    static let dictationAutoNext = "settings.dictationAutoNext"
    static let dictationLoopPlaylist = "settings.dictationLoopPlaylist"
    static let dictationContentModeRaw = "settings.dictationContentModeRaw"
    static let migratedFromSQLiteV2 = "settings.migratedFromSQLite.v2"

    static let allPreferenceKeys: [String] = [
        displayMode, singleStyle, tapBehavior, grammarDisplayMode, grammarTapBehavior,
        speechRate, reminderEnabled, reminderHour, reminderMinute, appBadgeEnabled,
        dictionaries, aiEndpoint, aiModel, autoBackupEnabled,
        playMeaningInDictation, studyModeRaw, vocabLibraryRaw, grammarLibraryRaw, grammarDefaultLevelRaw,
        dictationRepeatCount, dictationInterval, dictationAutoNext, dictationLoopPlaylist, dictationContentModeRaw,
    ]
}

/// 设置页的五类偏好统一存 `UserDefaults`：显示模式 / 点击行为 / 发音 / 提醒 / 词典与 AI / 自动备份。
/// 通过 `AppSettings` 计算属性读取，保持现有 `store.settings` 调用方式不变。
extension AppSettings {
    var displayMode: DisplayMode {
        get {
            guard let raw = userSettingsDefaults.string(forKey: UserSettingsKeys.displayMode),
                  let value = DisplayMode(rawValue: raw) else { return .bilingual }
            return value
        }
        set { userSettingsDefaults.set(newValue.rawValue, forKey: UserSettingsKeys.displayMode) }
    }

    var singleStyle: SingleStyle {
        get {
            guard let raw = userSettingsDefaults.string(forKey: UserSettingsKeys.singleStyle),
                  let value = SingleStyle(rawValue: raw) else { return .slide }
            return value
        }
        set { userSettingsDefaults.set(newValue.rawValue, forKey: UserSettingsKeys.singleStyle) }
    }

    var tapBehavior: TapBehavior {
        get {
            guard let raw = userSettingsDefaults.string(forKey: UserSettingsKeys.tapBehavior),
                  let value = TapBehavior(rawValue: raw) else { return .default }
            return value
        }
        set { userSettingsDefaults.set(newValue.rawValue, forKey: UserSettingsKeys.tapBehavior) }
    }

    var grammarDisplayModeRaw: String? {
        get { userSettingsDefaults.string(forKey: UserSettingsKeys.grammarDisplayMode) }
        set {
            if let newValue {
                userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.grammarDisplayMode)
            } else {
                userSettingsDefaults.removeObject(forKey: UserSettingsKeys.grammarDisplayMode)
            }
        }
    }

    var grammarDisplayMode: DisplayMode {
        if let raw = grammarDisplayModeRaw, let mode = DisplayMode(rawValue: raw) {
            return mode
        }
        return .bilingual
    }

    var grammarTapBehaviorRaw: String? {
        get { userSettingsDefaults.string(forKey: UserSettingsKeys.grammarTapBehavior) }
        set {
            if let newValue {
                userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.grammarTapBehavior)
            } else {
                userSettingsDefaults.removeObject(forKey: UserSettingsKeys.grammarTapBehavior)
            }
        }
    }

    var grammarTapBehavior: GrammarTapBehavior {
        if let raw = grammarTapBehaviorRaw, let behavior = GrammarTapBehavior(rawValue: raw) {
            return behavior
        }
        return .default
    }

    var speechRate: Double {
        get {
            userSettingsDefaults.object(forKey: UserSettingsKeys.speechRate) == nil
                ? 0.45
                : userSettingsDefaults.double(forKey: UserSettingsKeys.speechRate)
        }
        set { userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.speechRate) }
    }

    var reminderEnabled: Bool {
        get { userSettingsDefaults.object(forKey: UserSettingsKeys.reminderEnabled) as? Bool ?? false }
        set { userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.reminderEnabled) }
    }

    var reminderHour: Int {
        get {
            userSettingsDefaults.object(forKey: UserSettingsKeys.reminderHour) == nil
                ? 20
                : userSettingsDefaults.integer(forKey: UserSettingsKeys.reminderHour)
        }
        set { userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.reminderHour) }
    }

    var reminderMinute: Int {
        get {
            userSettingsDefaults.object(forKey: UserSettingsKeys.reminderMinute) == nil
                ? 0
                : userSettingsDefaults.integer(forKey: UserSettingsKeys.reminderMinute)
        }
        set { userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.reminderMinute) }
    }

    var appBadgeEnabled: Bool? {
        get { userSettingsDefaults.object(forKey: UserSettingsKeys.appBadgeEnabled) as? Bool }
        set {
            if let newValue {
                userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.appBadgeEnabled)
            } else {
                userSettingsDefaults.removeObject(forKey: UserSettingsKeys.appBadgeEnabled)
            }
        }
    }

    var appBadgeEnabledValue: Bool { appBadgeEnabled ?? false }

    var dictionaries: [OnlineDictionary] {
        get {
            guard let data = userSettingsDefaults.data(forKey: UserSettingsKeys.dictionaries),
                  let value = try? JSONDecoder().decode([OnlineDictionary].self, from: data) else {
                return Self.defaultDictionaries
            }
            return value
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            userSettingsDefaults.set(data, forKey: UserSettingsKeys.dictionaries)
        }
    }

    var aiEndpoint: String {
        get {
            userSettingsDefaults.string(forKey: UserSettingsKeys.aiEndpoint)
                ?? "https://api.deepseek.com/chat/completions"
        }
        set { userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.aiEndpoint) }
    }

    var aiModel: String {
        get { userSettingsDefaults.string(forKey: UserSettingsKeys.aiModel) ?? "deepseek-chat" }
        set { userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.aiModel) }
    }

    var autoBackupEnabled: Bool {
        get { userSettingsDefaults.object(forKey: UserSettingsKeys.autoBackupEnabled) as? Bool ?? true }
        set { userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.autoBackupEnabled) }
    }

    var playMeaningInDictation: Bool {
        get { userSettingsDefaults.object(forKey: UserSettingsKeys.playMeaningInDictation) as? Bool ?? false }
        set { userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.playMeaningInDictation) }
    }

    private func optionalString(_ key: String) -> String? {
        userSettingsDefaults.string(forKey: key)
    }

    private func setOptionalString(_ value: String?, forKey key: String) {
        if let value {
            userSettingsDefaults.set(value, forKey: key)
        } else {
            userSettingsDefaults.removeObject(forKey: key)
        }
    }

    var studyModeRaw: String? {
        get { optionalString(UserSettingsKeys.studyModeRaw) }
        set { setOptionalString(newValue, forKey: UserSettingsKeys.studyModeRaw) }
    }

    var vocabLibraryRaw: String? {
        get { optionalString(UserSettingsKeys.vocabLibraryRaw) }
        set { setOptionalString(newValue, forKey: UserSettingsKeys.vocabLibraryRaw) }
    }

    var grammarLibraryRaw: String? {
        get { optionalString(UserSettingsKeys.grammarLibraryRaw) }
        set { setOptionalString(newValue, forKey: UserSettingsKeys.grammarLibraryRaw) }
    }

    var grammarDefaultLevelRaw: String? {
        get { optionalString(UserSettingsKeys.grammarDefaultLevelRaw) }
        set { setOptionalString(newValue, forKey: UserSettingsKeys.grammarDefaultLevelRaw) }
    }

    var dictationRepeatCount: Int? {
        get { userSettingsDefaults.object(forKey: UserSettingsKeys.dictationRepeatCount) as? Int }
        set {
            if let newValue {
                userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.dictationRepeatCount)
            } else {
                userSettingsDefaults.removeObject(forKey: UserSettingsKeys.dictationRepeatCount)
            }
        }
    }

    var dictationInterval: Double? {
        get { userSettingsDefaults.object(forKey: UserSettingsKeys.dictationInterval) as? Double }
        set {
            if let newValue {
                userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.dictationInterval)
            } else {
                userSettingsDefaults.removeObject(forKey: UserSettingsKeys.dictationInterval)
            }
        }
    }

    var dictationAutoNext: Bool? {
        get { userSettingsDefaults.object(forKey: UserSettingsKeys.dictationAutoNext) as? Bool }
        set {
            if let newValue {
                userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.dictationAutoNext)
            } else {
                userSettingsDefaults.removeObject(forKey: UserSettingsKeys.dictationAutoNext)
            }
        }
    }

    var dictationLoopPlaylist: Bool? {
        get { userSettingsDefaults.object(forKey: UserSettingsKeys.dictationLoopPlaylist) as? Bool }
        set {
            if let newValue {
                userSettingsDefaults.set(newValue, forKey: UserSettingsKeys.dictationLoopPlaylist)
            } else {
                userSettingsDefaults.removeObject(forKey: UserSettingsKeys.dictationLoopPlaylist)
            }
        }
    }

    var dictationContentModeRaw: String? {
        get { optionalString(UserSettingsKeys.dictationContentModeRaw) }
        set { setOptionalString(newValue, forKey: UserSettingsKeys.dictationContentModeRaw) }
    }
}

/// 清理「重置全部数据」时需要恢复默认值的 UserDefaults 偏好。
enum UserSettingsDefaults {
    static func reset() {
        for key in UserSettingsKeys.allPreferenceKeys {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

/// 旧版存在 SQLite `settings` 表的配置快照，用于升级后一次性迁移到 `UserDefaults`。
private struct LegacyAppSettings: Decodable {
    var displayMode: DisplayMode?
    var singleStyle: SingleStyle?
    var tapBehavior: TapBehavior?
    var grammarDisplayModeRaw: String?
    var grammarTapBehaviorRaw: String?
    var speechRate: Double?
    var reminderEnabled: Bool?
    var reminderHour: Int?
    var reminderMinute: Int?
    var appBadgeEnabled: Bool?
    var dictionaries: [OnlineDictionary]?
    var aiEndpoint: String?
    var aiModel: String?
    var autoBackupEnabled: Bool?
    var playMeaningInDictation: Bool?
    var studyModeRaw: String?
    var vocabLibraryRaw: String?
    var grammarLibraryRaw: String?
    var grammarDefaultLevelRaw: String?
    var dictationRepeatCount: Int?
    var dictationInterval: Double?
    var dictationAutoNext: Bool?
    var dictationLoopPlaylist: Bool?
    var dictationContentModeRaw: String?
}

enum UserSettingsMigration {
    /// 将旧版 SQLite settings JSON 中的所有配置迁移到 UserDefaults，只执行一次。
    /// 已存在同名的 UserDefaults 键时保留当前值，避免覆盖用户在新版中已修改的偏好。
    static func migrateIfNeeded(fromLegacySettingsJSON json: String) {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: UserSettingsKeys.migratedFromSQLiteV2) else { return }
        guard let data = json.data(using: .utf8),
              let legacy = try? JSONDecoder().decode(LegacyAppSettings.self, from: data) else { return }

        func migrate(_ value: Any?, forKey key: String) {
            guard defaults.object(forKey: key) == nil, let value else { return }
            defaults.set(value, forKey: key)
        }

        migrate(legacy.displayMode?.rawValue, forKey: UserSettingsKeys.displayMode)
        migrate(legacy.singleStyle?.rawValue, forKey: UserSettingsKeys.singleStyle)
        migrate(legacy.tapBehavior?.rawValue, forKey: UserSettingsKeys.tapBehavior)
        migrate(legacy.grammarDisplayModeRaw, forKey: UserSettingsKeys.grammarDisplayMode)
        migrate(legacy.grammarTapBehaviorRaw, forKey: UserSettingsKeys.grammarTapBehavior)
        migrate(legacy.speechRate, forKey: UserSettingsKeys.speechRate)
        migrate(legacy.reminderEnabled, forKey: UserSettingsKeys.reminderEnabled)
        migrate(legacy.reminderHour, forKey: UserSettingsKeys.reminderHour)
        migrate(legacy.reminderMinute, forKey: UserSettingsKeys.reminderMinute)
        migrate(legacy.appBadgeEnabled, forKey: UserSettingsKeys.appBadgeEnabled)
        if let dictionaries = legacy.dictionaries,
           let data = try? JSONEncoder().encode(dictionaries),
           defaults.object(forKey: UserSettingsKeys.dictionaries) == nil {
            defaults.set(data, forKey: UserSettingsKeys.dictionaries)
        }
        migrate(legacy.aiEndpoint, forKey: UserSettingsKeys.aiEndpoint)
        migrate(legacy.aiModel, forKey: UserSettingsKeys.aiModel)
        migrate(legacy.autoBackupEnabled, forKey: UserSettingsKeys.autoBackupEnabled)
        migrate(legacy.playMeaningInDictation, forKey: UserSettingsKeys.playMeaningInDictation)
        migrate(legacy.studyModeRaw, forKey: UserSettingsKeys.studyModeRaw)
        migrate(legacy.vocabLibraryRaw, forKey: UserSettingsKeys.vocabLibraryRaw)
        migrate(legacy.grammarLibraryRaw, forKey: UserSettingsKeys.grammarLibraryRaw)
        migrate(legacy.grammarDefaultLevelRaw, forKey: UserSettingsKeys.grammarDefaultLevelRaw)
        migrate(legacy.dictationRepeatCount, forKey: UserSettingsKeys.dictationRepeatCount)
        migrate(legacy.dictationInterval, forKey: UserSettingsKeys.dictationInterval)
        migrate(legacy.dictationAutoNext, forKey: UserSettingsKeys.dictationAutoNext)
        migrate(legacy.dictationLoopPlaylist, forKey: UserSettingsKeys.dictationLoopPlaylist)
        migrate(legacy.dictationContentModeRaw, forKey: UserSettingsKeys.dictationContentModeRaw)
        defaults.set(true, forKey: UserSettingsKeys.migratedFromSQLiteV2)
    }
}
