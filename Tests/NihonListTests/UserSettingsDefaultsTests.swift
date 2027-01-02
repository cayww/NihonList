import Foundation
import XCTest
@testable import NihonList

final class UserSettingsDefaultsTests: XCTestCase {
    private func makeDefaults() throws -> (suite: String, defaults: UserDefaults) {
        let suite = "UserSettingsDefaultsTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        return (suite, defaults)
    }

    func testDefaultsIncludeAnimationAndHapticSwitches() throws {
        let (suite, defaults) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)

        XCTAssertTrue(settings.animationsEnabled)
        XCTAssertTrue(settings.hapticFeedbackEnabled)
        XCTAssertEqual(settings.displayMode, .bilingual)
        XCTAssertEqual(settings.speechRate, 0.45, accuracy: 0.0001)
        XCTAssertFalse(settings.appBadgeEnabledValue)
        XCTAssertFalse(settings.reminderEnabled)

        let snapshot = settings.snapshot
        XCTAssertTrue(snapshot.animationsEnabled)
        XCTAssertTrue(snapshot.hapticFeedbackEnabled)
    }

    func testSnapshotRoundTripsThroughApplyToAnotherSuite() throws {
        let (sourceSuite, source) = try makeDefaults()
        defer { source.removePersistentDomain(forName: sourceSuite) }
        let (targetSuite, target) = try makeDefaults()
        defer { target.removePersistentDomain(forName: targetSuite) }

        var settings = AppSettings(defaults: source)
        settings.animationsEnabled = false
        settings.hapticFeedbackEnabled = false
        settings.displayMode = .japaneseOnly
        settings.speechRate = 0.8
        settings.reminderEnabled = true
        settings.reminderHour = 21
        settings.reminderMinute = 15
        settings.appBadgeEnabled = true
        settings.aiEndpoint = "https://example.com"
        settings.aiModel = "test-model"
        settings.autoBackupEnabled = false
        settings.playMeaningInDictation = true
        settings.dictationRepeatCount = 3

        let snapshot = settings.snapshot
        AppSettings.apply(snapshot, defaults: target)

        XCTAssertEqual(AppSettings(defaults: target).snapshot, snapshot)
        XCTAssertFalse(AppSettings(defaults: target).animationsEnabled)
        XCTAssertFalse(AppSettings(defaults: target).hapticFeedbackEnabled)
        XCTAssertEqual(AppSettings(defaults: target).dictationRepeatCount, 3)
    }

    func testResetClearsEveryPreferenceKeyIncludingSwitches() throws {
        let (suite, defaults) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var settings = AppSettings(defaults: defaults)
        settings.animationsEnabled = false
        settings.hapticFeedbackEnabled = false
        settings.displayMode = .chineseOnly
        settings.reminderEnabled = true
        settings.appBadgeEnabled = true
        settings.dictionaries = Array(AppSettings.defaultDictionaries.prefix(1))
        settings.vocabLibraryRaw = "extended"

        UserSettingsDefaults.reset(in: defaults)

        for key in UserSettingsKeys.allPreferenceKeys {
            XCTAssertNil(defaults.object(forKey: key), "重置后不应残留配置键：\(key)")
        }
        let restored = AppSettings(defaults: defaults)
        XCTAssertTrue(restored.animationsEnabled)
        XCTAssertTrue(restored.hapticFeedbackEnabled)
        XCTAssertEqual(restored.displayMode, .bilingual)
        XCTAssertEqual(restored.dictionaries, AppSettings.defaultDictionaries)
    }

    @MainActor
    func testAppStoreUsesInjectedDefaultsForSettings() throws {
        let (suite, defaults) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppStore(initialLoadStarter: { _ in }, settingsDefaults: defaults)

        store.updateSettings { settings in
            settings.animationsEnabled = false
            settings.hapticFeedbackEnabled = false
            settings.displayMode = .chineseOnly
        }

        XCTAssertFalse(store.settings.animationsEnabled)
        XCTAssertFalse(store.settings.hapticFeedbackEnabled)
        XCTAssertEqual(store.settings.displayMode, .chineseOnly)
        XCTAssertFalse(defaults.bool(forKey: UserSettingsKeys.animationsEnabled))
    }

    @MainActor
    func testApplySyncedSettingsWritesInjectedDefaults() throws {
        let (suite, defaults) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppStore(initialLoadStarter: { _ in }, settingsDefaults: defaults)

        var remote = store.settings.snapshot
        remote.animationsEnabled = false
        remote.displayMode = .japaneseOnly
        remote.speechRate = 0.75
        store.applySyncedSettings(remote)

        XCTAssertEqual(store.settings.snapshot, remote)
        XCTAssertFalse(defaults.bool(forKey: UserSettingsKeys.animationsEnabled))
        XCTAssertEqual(defaults.double(forKey: UserSettingsKeys.speechRate), 0.75, accuracy: 0.0001)
    }
}
