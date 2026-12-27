import Foundation
import XCTest
@testable import NihonList

final class SyncCoreTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SyncCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        directory = nil
    }

    func testHasRemoteDeviceEntriesIgnoresOwnDirectoryAndDSStore() {
        let ownID = UUID()
        let remoteID = UUID()
        let own = SyncFileStore.devicesDirectory(in: directory).appendingPathComponent(ownID.uuidString)
        let remote = SyncFileStore.devicesDirectory(in: directory).appendingPathComponent(remoteID.uuidString)
        let dsStore = SyncFileStore.devicesDirectory(in: directory).appendingPathComponent(".DS_Store")

        XCTAssertFalse(SyncFileStore.hasRemoteDeviceEntries([own, dsStore], excludingDeviceID: ownID))
        XCTAssertTrue(SyncFileStore.hasRemoteDeviceEntries([own, dsStore, remote], excludingDeviceID: ownID))
    }

    func testReadAllDomainFilesSingleDeviceReturnsLocalDataWithoutQuietRoundDelay() async throws {
        let ownID = UUID()
        let payload = Data("{\"ok\":true}".utf8)
        let preferencesPayload = Data("{\"displayMode\":\"bilingual\"}".utf8)
        try SyncFileStore.writeDomainData(payload, domain: .meta, in: directory, deviceID: ownID)
        try SyncFileStore.writeDomainData(preferencesPayload, domain: .preferences, in: directory, deviceID: ownID)

        let startedAt = Date()
        let result = try await SyncFileStore.readAllDomainFiles(in: directory, excludingDeviceID: ownID)
        let elapsed = Date().timeIntervalSince(startedAt)

        XCTAssertEqual(result.files[.meta], [payload])
        XCTAssertEqual(result.files[.preferences], [preferencesPayload])
        XCTAssertFalse(result.hasPendingDownloads)
        // 旧实现即使只有本机设备目录也要走 3 轮 quiet-round（约 0.75s），这里守住单设备快速返回。
        XCTAssertLessThan(elapsed, 0.6, "单设备且无远端目录时不应等待多轮 quiet-round")
    }

    func testExamSessionMetaRecordRoundTripsThroughSyncMerge() throws {
        let remoteID = UUID()
        let meta = ExamSessionMeta(
            remainingSeconds: 1500,
            currentQuestionID: "q2",
            scrollRowID: "q-q2",
            expandedCategories: ["grammar", "reading"]
        )
        let revision = SyncRevision(counter: 5, deviceID: remoteID)
        var map = SyncedMap<ExamSessionMeta>()
        map.entries["exam-1"] = SyncedEntry(value: meta, revision: revision)
        let record = SyncRecord(revision: revision, deviceName: "Remote", payload: map)
        let data = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(SyncRecord<SyncedMap<ExamSessionMeta>>.self, from: data)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: UUID(), deviceName: "Local")

        let result = try SyncMergeEngine.mergeCollection(
            domain: .examSessions,
            localItems: [:],
            known: [:],
            records: [decoded],
            clock: clock
        )

        XCTAssertEqual(result.items["exam-1"], meta)
        XCTAssertTrue(result.needsPublish)
        let entry = try XCTUnwrap(result.payload.entries["exam-1"])
        XCTAssertEqual(entry.value, meta)
    }

    func testExamSessionAnswersMergePerQuestionAcrossDevices() throws {
        let remoteID = UUID()
        let localItem = SyncedExamAnswer(examID: "exam-1", questionID: "q1", option: 1)
        let remoteItem = SyncedExamAnswer(examID: "exam-1", questionID: "q2", option: 3)
        let revision = SyncRevision(counter: 5, deviceID: remoteID)
        var map = SyncedMap<SyncedExamAnswer>()
        map.entries[remoteItem.key] = SyncedEntry(value: remoteItem, revision: revision)
        let record = SyncRecord(revision: revision, deviceName: "Remote", payload: map)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: UUID(), deviceName: "Local")

        let result = try SyncMergeEngine.mergeCollection(
            domain: .examSessionAnswers,
            localItems: [localItem.key: localItem],
            known: [:],
            records: [record],
            clock: clock
        )

        XCTAssertEqual(result.items.count, 2)
        XCTAssertEqual(result.items[localItem.key], localItem)
        XCTAssertEqual(result.items[remoteItem.key], remoteItem)
    }

    func testExamSessionAnswerConflictUsesNewerRemoteRevision() throws {
        let localID = UUID()
        let remoteID = UUID()
        let localItem = SyncedExamAnswer(examID: "exam-1", questionID: "q1", option: 1)
        let remoteItem = SyncedExamAnswer(examID: "exam-1", questionID: "q1", option: 2)
        let oldRevision = SyncRevision(counter: 1, deviceID: localID)
        let remoteRevision = SyncRevision(counter: 5, deviceID: remoteID)
        let known = [
            localItem.key: KnownEntry(digest: SyncDigest.hash(localItem), revision: oldRevision)
        ]
        var map = SyncedMap<SyncedExamAnswer>()
        map.entries[remoteItem.key] = SyncedEntry(value: remoteItem, revision: remoteRevision)
        let record = SyncRecord(revision: remoteRevision, deviceName: "Remote", payload: map)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: UUID(), deviceName: "Local")

        let result = try SyncMergeEngine.mergeCollection(
            domain: .examSessionAnswers,
            localItems: [localItem.key: localItem],
            known: known,
            records: [record],
            clock: clock
        )

        XCTAssertEqual(result.items[localItem.key], remoteItem)
        XCTAssertFalse(result.localEdits)
        XCTAssertTrue(result.needsPublish)
    }

    func testExamSessionMetaLocalEditPublishesNewerRevision() throws {
        let localID = UUID()
        let oldMeta = ExamSessionMeta(remainingSeconds: 1200)
        let newMeta = ExamSessionMeta(remainingSeconds: 900, currentQuestionID: "q3")
        let oldRevision = SyncRevision(counter: 1, deviceID: localID)
        let known = [
            "exam-1": KnownEntry(digest: SyncDigest.hash(oldMeta), revision: oldRevision)
        ]
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: localID, deviceName: "Local")
        clock.observe(oldRevision)

        let result = try SyncMergeEngine.mergeCollection(
            domain: .examSessions,
            localItems: ["exam-1": newMeta],
            known: known,
            records: [],
            clock: clock
        )

        XCTAssertTrue(result.localEdits)
        XCTAssertTrue(result.needsPublish)
        XCTAssertEqual(result.items["exam-1"], newMeta)
        let entry = try XCTUnwrap(result.payload.entries["exam-1"])
        XCTAssertEqual(entry.value, newMeta)
        let knownEntry = try XCTUnwrap(result.known["exam-1"])
        XCTAssertEqual(knownEntry.digest, SyncDigest.hash(newMeta))
        XCTAssertGreaterThan(knownEntry.revision.counter, oldRevision.counter)
    }

    func testExpiredRemoteTombstoneDoesNotRemoveLocalItem() throws {
        let localID = UUID()
        let remoteID = UUID()
        let localValue = "v"
        let localRevision = SyncRevision(counter: 1, deviceID: localID)
        let remoteRevision = SyncRevision(counter: 5, deviceID: remoteID)
        let expiredAt = Date().addingTimeInterval(-SyncMergeEngine.tombstoneRetention - 60)
        let known = [
            "k": KnownEntry(digest: SyncDigest.hash(localValue), revision: localRevision)
        ]
        var map = SyncedMap<String>()
        map.entries["k"] = SyncedEntry(value: nil, revision: remoteRevision, deletedAt: expiredAt)
        let record = SyncRecord(revision: remoteRevision, deviceName: "Remote", payload: map)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: localID, deviceName: "Local")

        let result = try SyncMergeEngine.mergeCollection(
            domain: .notes,
            localItems: ["k": localValue],
            known: known,
            records: [record],
            clock: clock
        )

        XCTAssertEqual(result.items["k"], localValue)
        XCTAssertFalse(result.localEdits)
    }

    func testExamSessionMetaDeletionPublishesTombstone() throws {
        let localID = UUID()
        let oldMeta = ExamSessionMeta(remainingSeconds: 1200)
        let oldRevision = SyncRevision(counter: 1, deviceID: localID)
        let known = [
            "exam-1": KnownEntry(digest: SyncDigest.hash(oldMeta), revision: oldRevision)
        ]
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: localID, deviceName: "Local")
        clock.observe(oldRevision)

        let result = try SyncMergeEngine.mergeCollection(
            domain: .examSessions,
            localItems: [:],
            known: known,
            records: [],
            clock: clock
        )

        XCTAssertNil(result.items["exam-1"])
        XCTAssertTrue(result.localEdits)
        XCTAssertTrue(result.needsPublish)
        let tombstone = try XCTUnwrap(result.payload.entries["exam-1"])
        XCTAssertNil(tombstone.value)
        XCTAssertNil(result.known["exam-1"]?.digest)
        XCTAssertNotNil(result.known["exam-1"]?.deletedAt)
    }

    func testPreferencesMergeRemoteFieldsOverrideDefaultsOnFirstConnection() throws {
        let suite = "SyncCoreTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let remoteID = UUID()
        let localID = UUID()
        let clock = SyncRevisionClock(defaults: defaults, deviceID: localID, deviceName: "Local")

        let remoteSuite = "SyncCoreTests-remote-\(UUID().uuidString)"
        let remoteDefaults = try XCTUnwrap(UserDefaults(suiteName: remoteSuite))
        defer { remoteDefaults.removePersistentDomain(forName: remoteSuite) }
        var remote = AppSettings(defaults: remoteDefaults)
        remote.animationsEnabled = false
        remote.displayMode = .japaneseOnly
        remote.speechRate = 1.25

        let revision = SyncRevision(counter: 5, deviceID: remoteID)
        var map = SyncedMap<JSONValue>()
        for (key, value) in SyncSettingsCodec.settingsFields(remote.snapshot) {
            map.entries[key] = SyncedEntry(value: value, revision: revision)
        }
        let record = SyncRecord(revision: revision, deviceName: "Remote", payload: map)

        var local = AppSettings(defaults: defaults)
        local.aiModel = "local-model"

        let result = try SyncMergeEngine.mergePreferences(
            local: local.snapshot,
            known: [:],
            records: [record],
            clock: clock
        )

        XCTAssertEqual(result.settings.displayMode, .japaneseOnly)
        XCTAssertEqual(result.settings.speechRate, 1.25)
        XCTAssertFalse(result.settings.animationsEnabled)
        XCTAssertEqual(result.settings.aiModel, "local-model")
        XCTAssertTrue(result.localEdits)
        XCTAssertTrue(result.needsPublish)
    }

    func testPreferencesMergeLocalChangeWinsOverOlderRemoteRevision() throws {
        let suite = "SyncCoreTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let remoteID = UUID()
        let localID = UUID()
        let clock = SyncRevisionClock(defaults: defaults, deviceID: localID, deviceName: "Local")

        let remoteSuite = "SyncCoreTests-remote-\(UUID().uuidString)"
        let remoteDefaults = try XCTUnwrap(UserDefaults(suiteName: remoteSuite))
        defer { remoteDefaults.removePersistentDomain(forName: remoteSuite) }
        var remote = AppSettings(defaults: remoteDefaults)
        remote.displayMode = .japaneseOnly

        let revision = SyncRevision(counter: 5, deviceID: remoteID)
        var map = SyncedMap<JSONValue>()
        for (key, value) in SyncSettingsCodec.settingsFields(remote.snapshot) {
            map.entries[key] = SyncedEntry(value: value, revision: revision)
        }
        let record = SyncRecord(revision: revision, deviceName: "Remote", payload: map)

        var local = AppSettings(defaults: defaults)
        let first = try SyncMergeEngine.mergePreferences(
            local: local.snapshot,
            known: [:],
            records: [record],
            clock: clock
        )
        XCTAssertEqual(first.settings.displayMode, .japaneseOnly)

        local.displayMode = .chineseOnly
        let second = try SyncMergeEngine.mergePreferences(
            local: local.snapshot,
            known: first.known,
            records: [record],
            clock: clock
        )
        XCTAssertEqual(second.settings.displayMode, .chineseOnly)
        XCTAssertTrue(second.localEdits)
        XCTAssertTrue(second.needsPublish)
    }

    func testSettingsFieldsOnlyPublishesNonDefaultValues() throws {
        let suite = "SyncCoreTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let defaultSettings = AppSettings(defaults: defaults)
        XCTAssertTrue(SyncSettingsCodec.settingsFields(defaultSettings.snapshot).isEmpty)

        var changed = defaultSettings
        changed.displayMode = .japaneseOnly
        changed.aiModel = "local-model"
        let fields = SyncSettingsCodec.settingsFields(changed.snapshot)

        XCTAssertEqual(fields["displayMode"], .string("japaneseOnly"))
        XCTAssertEqual(fields["aiModel"], .string("local-model"))
        XCTAssertNil(fields["animationsEnabled"])
        XCTAssertNil(fields["speechRate"])
    }

    func testSettingsDecodingUsesFactoryDefaults() {
        let settings = SyncSettingsCodec.settings(fromFields: [:])

        XCTAssertEqual(settings.displayMode, .bilingual)
        XCTAssertEqual(settings.speechRate, 0.45, accuracy: 0.0001)
        XCTAssertEqual(settings.aiModel, "deepseek-chat")
    }

    func testPreferencesMergeIgnoresExpiredTombstone() throws {
        let suite = "SyncCoreTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let remoteID = UUID()
        let localID = UUID()
        let clock = SyncRevisionClock(defaults: defaults, deviceID: localID, deviceName: "Local")
        let revision = SyncRevision(counter: 5, deviceID: remoteID)
        let expiredAt = Date().addingTimeInterval(-SyncMergeEngine.tombstoneRetention - 60)

        var map = SyncedMap<JSONValue>()
        map.entries["vocabLibraryRaw"] = SyncedEntry(value: nil, revision: revision, deletedAt: expiredAt)
        let record = SyncRecord(revision: revision, deviceName: "Remote", payload: map)

        var local = AppSettings(defaults: defaults)
        local.vocabLibraryRaw = "extended"
        let localSnapshot = local.snapshot

        let first = try SyncMergeEngine.mergePreferences(
            local: localSnapshot,
            known: [:],
            records: [record],
            clock: clock
        )
        XCTAssertEqual(first.settings.vocabLibraryRaw, "extended")
        XCTAssertTrue(first.localEdits)

        let fieldValue = try XCTUnwrap(SyncSettingsCodec.settingsFields(localSnapshot)["vocabLibraryRaw"])
        let localRevision = SyncRevision(counter: 1, deviceID: localID)
        let known = [
            "vocabLibraryRaw": KnownEntry(digest: SyncDigest.hash(fieldValue), revision: localRevision)
        ]
        let second = try SyncMergeEngine.mergePreferences(
            local: localSnapshot,
            known: known,
            records: [record],
            clock: clock
        )
        XCTAssertEqual(second.settings.vocabLibraryRaw, "extended")
        XCTAssertFalse(second.localEdits)
    }

}
