import Foundation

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
    /// 沿用已有的 AppStorage 键名，避免升级后丢失用户当前的界面开关。
    static let animationsEnabled = "animationsEnabled"
    static let hapticFeedbackEnabled = "hapticFeedbackEnabled"

    static let allPreferenceKeys: [String] = [
        displayMode, singleStyle, tapBehavior, grammarDisplayMode, grammarTapBehavior,
        speechRate, reminderEnabled, reminderHour, reminderMinute, appBadgeEnabled,
        dictionaries, aiEndpoint, aiModel, autoBackupEnabled,
        playMeaningInDictation, studyModeRaw, vocabLibraryRaw, grammarLibraryRaw, grammarDefaultLevelRaw,
        dictationRepeatCount, dictationInterval, dictationAutoNext, dictationLoopPlaylist, dictationContentModeRaw,
        animationsEnabled, hapticFeedbackEnabled,
    ]
}

/// 应用全部配置项统一存 `UserDefaults`：显示与点击、发音、提醒与角标、词典与 AI、自动备份、学习模式/词库、听写与释义偏好。
/// 通过 `AppSettings` 计算属性读取，保持现有 `store.settings` 调用方式不变。
extension AppSettings {
    var animationsEnabled: Bool {
        get { defaults.object(forKey: UserSettingsKeys.animationsEnabled) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserSettingsKeys.animationsEnabled) }
    }

    var hapticFeedbackEnabled: Bool {
        get { defaults.object(forKey: UserSettingsKeys.hapticFeedbackEnabled) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserSettingsKeys.hapticFeedbackEnabled) }
    }

    var displayMode: DisplayMode {
        get {
            guard let raw = defaults.string(forKey: UserSettingsKeys.displayMode),
                  let value = DisplayMode(rawValue: raw) else { return .bilingual }
            return value
        }
        set { defaults.set(newValue.rawValue, forKey: UserSettingsKeys.displayMode) }
    }

    var singleStyle: SingleStyle {
        get {
            guard let raw = defaults.string(forKey: UserSettingsKeys.singleStyle),
                  let value = SingleStyle(rawValue: raw) else { return .slide }
            return value
        }
        set { defaults.set(newValue.rawValue, forKey: UserSettingsKeys.singleStyle) }
    }

    var tapBehavior: TapBehavior {
        get {
            guard let raw = defaults.string(forKey: UserSettingsKeys.tapBehavior),
                  let value = TapBehavior(rawValue: raw) else { return .default }
            return value
        }
        set { defaults.set(newValue.rawValue, forKey: UserSettingsKeys.tapBehavior) }
    }

    var grammarDisplayModeRaw: String? {
        get { defaults.string(forKey: UserSettingsKeys.grammarDisplayMode) }
        set {
            if let newValue {
                defaults.set(newValue, forKey: UserSettingsKeys.grammarDisplayMode)
            } else {
                defaults.removeObject(forKey: UserSettingsKeys.grammarDisplayMode)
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
        get { defaults.string(forKey: UserSettingsKeys.grammarTapBehavior) }
        set {
            if let newValue {
                defaults.set(newValue, forKey: UserSettingsKeys.grammarTapBehavior)
            } else {
                defaults.removeObject(forKey: UserSettingsKeys.grammarTapBehavior)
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
            defaults.object(forKey: UserSettingsKeys.speechRate) == nil
                ? 0.45
                : defaults.double(forKey: UserSettingsKeys.speechRate)
        }
        set { defaults.set(newValue, forKey: UserSettingsKeys.speechRate) }
    }

    var reminderEnabled: Bool {
        get { defaults.object(forKey: UserSettingsKeys.reminderEnabled) as? Bool ?? false }
        set { defaults.set(newValue, forKey: UserSettingsKeys.reminderEnabled) }
    }

    var reminderHour: Int {
        get {
            defaults.object(forKey: UserSettingsKeys.reminderHour) == nil
                ? 20
                : defaults.integer(forKey: UserSettingsKeys.reminderHour)
        }
        set { defaults.set(newValue, forKey: UserSettingsKeys.reminderHour) }
    }

    var reminderMinute: Int {
        get {
            defaults.object(forKey: UserSettingsKeys.reminderMinute) == nil
                ? 0
                : defaults.integer(forKey: UserSettingsKeys.reminderMinute)
        }
        set { defaults.set(newValue, forKey: UserSettingsKeys.reminderMinute) }
    }

    var appBadgeEnabled: Bool? {
        get { defaults.object(forKey: UserSettingsKeys.appBadgeEnabled) as? Bool }
        set {
            if let newValue {
                defaults.set(newValue, forKey: UserSettingsKeys.appBadgeEnabled)
            } else {
                defaults.removeObject(forKey: UserSettingsKeys.appBadgeEnabled)
            }
        }
    }

    var appBadgeEnabledValue: Bool { appBadgeEnabled ?? false }

    var dictionaries: [OnlineDictionary] {
        get {
            guard let data = defaults.data(forKey: UserSettingsKeys.dictionaries),
                  let value = try? JSONDecoder().decode([OnlineDictionary].self, from: data) else {
                return Self.defaultDictionaries
            }
            return value
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: UserSettingsKeys.dictionaries)
        }
    }

    var aiEndpoint: String {
        get {
            defaults.string(forKey: UserSettingsKeys.aiEndpoint)
                ?? "https://api.deepseek.com/chat/completions"
        }
        set { defaults.set(newValue, forKey: UserSettingsKeys.aiEndpoint) }
    }

    var aiModel: String {
        get { defaults.string(forKey: UserSettingsKeys.aiModel) ?? "deepseek-chat" }
        set { defaults.set(newValue, forKey: UserSettingsKeys.aiModel) }
    }

    var autoBackupEnabled: Bool {
        get { defaults.object(forKey: UserSettingsKeys.autoBackupEnabled) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserSettingsKeys.autoBackupEnabled) }
    }

    var playMeaningInDictation: Bool {
        get { defaults.object(forKey: UserSettingsKeys.playMeaningInDictation) as? Bool ?? false }
        set { defaults.set(newValue, forKey: UserSettingsKeys.playMeaningInDictation) }
    }

    private func optionalString(_ key: String) -> String? {
        defaults.string(forKey: key)
    }

    private func setOptionalString(_ value: String?, forKey key: String) {
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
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
        get { defaults.object(forKey: UserSettingsKeys.dictationRepeatCount) as? Int }
        set {
            if let newValue {
                defaults.set(newValue, forKey: UserSettingsKeys.dictationRepeatCount)
            } else {
                defaults.removeObject(forKey: UserSettingsKeys.dictationRepeatCount)
            }
        }
    }

    var dictationInterval: Double? {
        get { defaults.object(forKey: UserSettingsKeys.dictationInterval) as? Double }
        set {
            if let newValue {
                defaults.set(newValue, forKey: UserSettingsKeys.dictationInterval)
            } else {
                defaults.removeObject(forKey: UserSettingsKeys.dictationInterval)
            }
        }
    }

    var dictationAutoNext: Bool? {
        get { defaults.object(forKey: UserSettingsKeys.dictationAutoNext) as? Bool }
        set {
            if let newValue {
                defaults.set(newValue, forKey: UserSettingsKeys.dictationAutoNext)
            } else {
                defaults.removeObject(forKey: UserSettingsKeys.dictationAutoNext)
            }
        }
    }

    var dictationLoopPlaylist: Bool? {
        get { defaults.object(forKey: UserSettingsKeys.dictationLoopPlaylist) as? Bool }
        set {
            if let newValue {
                defaults.set(newValue, forKey: UserSettingsKeys.dictationLoopPlaylist)
            } else {
                defaults.removeObject(forKey: UserSettingsKeys.dictationLoopPlaylist)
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
    static func reset(in defaults: UserDefaults = .standard) {
        for key in UserSettingsKeys.allPreferenceKeys {
            defaults.removeObject(forKey: key)
        }
    }
}

/// 备份导出 / 导入使用的完整配置快照（配置本身持久化在 UserDefaults）。
struct AppSettingsSnapshot: Codable, Equatable {
    /// 后加字段用可选类型并在应用时回退默认值，确保旧版本备份中的配置快照仍能解码。
    var animationsEnabled: Bool?
    var hapticFeedbackEnabled: Bool?
    var displayMode: DisplayMode
    var singleStyle: SingleStyle
    var tapBehavior: TapBehavior
    var grammarDisplayModeRaw: String?
    var grammarTapBehaviorRaw: String?
    var speechRate: Double
    var reminderEnabled: Bool
    var reminderHour: Int
    var reminderMinute: Int
    var appBadgeEnabled: Bool?
    var dictionaries: [OnlineDictionary]
    var aiEndpoint: String
    var aiModel: String
    var autoBackupEnabled: Bool
    var playMeaningInDictation: Bool
    var studyModeRaw: String?
    var vocabLibraryRaw: String?
    var grammarLibraryRaw: String?
    var grammarDefaultLevelRaw: String?
    var dictationRepeatCount: Int?
    var dictationInterval: Double?
    var dictationAutoNext: Bool?
    var dictationLoopPlaylist: Bool?
    var dictationContentModeRaw: String?

    init(settings: AppSettings) {
        animationsEnabled = settings.animationsEnabled
        hapticFeedbackEnabled = settings.hapticFeedbackEnabled
        displayMode = settings.displayMode
        singleStyle = settings.singleStyle
        tapBehavior = settings.tapBehavior
        grammarDisplayModeRaw = settings.grammarDisplayModeRaw
        grammarTapBehaviorRaw = settings.grammarTapBehaviorRaw
        speechRate = settings.speechRate
        reminderEnabled = settings.reminderEnabled
        reminderHour = settings.reminderHour
        reminderMinute = settings.reminderMinute
        appBadgeEnabled = settings.appBadgeEnabled
        dictionaries = settings.dictionaries
        aiEndpoint = settings.aiEndpoint
        aiModel = settings.aiModel
        autoBackupEnabled = settings.autoBackupEnabled
        playMeaningInDictation = settings.playMeaningInDictation
        studyModeRaw = settings.studyModeRaw
        vocabLibraryRaw = settings.vocabLibraryRaw
        grammarLibraryRaw = settings.grammarLibraryRaw
        grammarDefaultLevelRaw = settings.grammarDefaultLevelRaw
        dictationRepeatCount = settings.dictationRepeatCount
        dictationInterval = settings.dictationInterval
        dictationAutoNext = settings.dictationAutoNext
        dictationLoopPlaylist = settings.dictationLoopPlaylist
        dictationContentModeRaw = settings.dictationContentModeRaw
    }
}

extension AppSettings {
    var snapshot: AppSettingsSnapshot { AppSettingsSnapshot(settings: self) }

    static func apply(_ snapshot: AppSettingsSnapshot, defaults: UserDefaults = .standard) {
        var settings = AppSettings(defaults: defaults)
        settings.animationsEnabled = snapshot.animationsEnabled ?? true
        settings.hapticFeedbackEnabled = snapshot.hapticFeedbackEnabled ?? true
        settings.displayMode = snapshot.displayMode
        settings.singleStyle = snapshot.singleStyle
        settings.tapBehavior = snapshot.tapBehavior
        settings.grammarDisplayModeRaw = snapshot.grammarDisplayModeRaw
        settings.grammarTapBehaviorRaw = snapshot.grammarTapBehaviorRaw
        settings.speechRate = snapshot.speechRate
        settings.reminderEnabled = snapshot.reminderEnabled
        settings.reminderHour = snapshot.reminderHour
        settings.reminderMinute = snapshot.reminderMinute
        settings.appBadgeEnabled = snapshot.appBadgeEnabled
        settings.dictionaries = snapshot.dictionaries
        settings.aiEndpoint = snapshot.aiEndpoint
        settings.aiModel = snapshot.aiModel
        settings.autoBackupEnabled = snapshot.autoBackupEnabled
        settings.playMeaningInDictation = snapshot.playMeaningInDictation
        settings.studyModeRaw = snapshot.studyModeRaw
        settings.vocabLibraryRaw = snapshot.vocabLibraryRaw
        settings.grammarLibraryRaw = snapshot.grammarLibraryRaw
        settings.grammarDefaultLevelRaw = snapshot.grammarDefaultLevelRaw
        settings.dictationRepeatCount = snapshot.dictationRepeatCount
        settings.dictationInterval = snapshot.dictationInterval
        settings.dictationAutoNext = snapshot.dictationAutoNext
        settings.dictationLoopPlaylist = snapshot.dictationLoopPlaylist
        settings.dictationContentModeRaw = snapshot.dictationContentModeRaw
        _ = settings
    }
}
