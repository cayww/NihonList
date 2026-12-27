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
    static let migratedFromSQLite = "settings.migratedFromSQLite"

    static let allPreferenceKeys: [String] = [
        displayMode, singleStyle, tapBehavior, grammarDisplayMode, grammarTapBehavior,
        speechRate, reminderEnabled, reminderHour, reminderMinute, appBadgeEnabled,
        dictionaries, aiEndpoint, aiModel, autoBackupEnabled,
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
}

enum UserSettingsMigration {
    /// 将旧版 SQLite settings JSON 中的界面偏好迁移到 UserDefaults，只执行一次。
    static func migrateIfNeeded(fromLegacySettingsJSON json: String) {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: UserSettingsKeys.migratedFromSQLite) else { return }
        guard let data = json.data(using: .utf8),
              let legacy = try? JSONDecoder().decode(LegacyAppSettings.self, from: data) else { return }

        if let value = legacy.displayMode {
            defaults.set(value.rawValue, forKey: UserSettingsKeys.displayMode)
        }
        if let value = legacy.singleStyle {
            defaults.set(value.rawValue, forKey: UserSettingsKeys.singleStyle)
        }
        if let value = legacy.tapBehavior {
            defaults.set(value.rawValue, forKey: UserSettingsKeys.tapBehavior)
        }
        if let value = legacy.grammarDisplayModeRaw {
            defaults.set(value, forKey: UserSettingsKeys.grammarDisplayMode)
        }
        if let value = legacy.grammarTapBehaviorRaw {
            defaults.set(value, forKey: UserSettingsKeys.grammarTapBehavior)
        }
        if let value = legacy.speechRate {
            defaults.set(value, forKey: UserSettingsKeys.speechRate)
        }
        if let value = legacy.reminderEnabled {
            defaults.set(value, forKey: UserSettingsKeys.reminderEnabled)
        }
        if let value = legacy.reminderHour {
            defaults.set(value, forKey: UserSettingsKeys.reminderHour)
        }
        if let value = legacy.reminderMinute {
            defaults.set(value, forKey: UserSettingsKeys.reminderMinute)
        }
        if let value = legacy.appBadgeEnabled {
            defaults.set(value, forKey: UserSettingsKeys.appBadgeEnabled)
        }
        if let value = legacy.dictionaries,
           let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: UserSettingsKeys.dictionaries)
        }
        if let value = legacy.aiEndpoint {
            defaults.set(value, forKey: UserSettingsKeys.aiEndpoint)
        }
        if let value = legacy.aiModel {
            defaults.set(value, forKey: UserSettingsKeys.aiModel)
        }
        if let value = legacy.autoBackupEnabled {
            defaults.set(value, forKey: UserSettingsKeys.autoBackupEnabled)
        }
        defaults.set(true, forKey: UserSettingsKeys.migratedFromSQLite)
    }
}
