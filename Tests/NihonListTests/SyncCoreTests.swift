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
            domain: .noteFields,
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

        let localItems: [String: ExamSessionMeta] = [:]
        let records: [SyncRecord<SyncedMap<ExamSessionMeta>>] = []
        let result = try SyncMergeEngine.mergeCollection(
            domain: .examSessions,
            localItems: localItems,
            known: known,
            records: records,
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

    func testNoteFieldsPreserveRemoteTitleWhenLocalEditsOnlyBody() throws {
        let localID = UUID()
        let remoteID = UUID()
        let oldTime = Date(timeIntervalSince1970: 1_000)
        let editTime = Date(timeIntervalSince1970: 2_000)
        let remoteTime = Date(timeIntervalSince1970: 2_100)

        var oldNote = UserNote(content: "旧正文", createdAt: oldTime, updatedAt: oldTime)
        oldNote.title = "旧标题"
        var localNote = oldNote
        localNote.content = "本地新正文"
        localNote.updatedAt = editTime
        var remoteNote = oldNote
        remoteNote.title = "远端新标题"
        remoteNote.updatedAt = remoteTime

        let oldFields = NoteSyncCodec.items(for: ["custom:1": oldNote])
        let localFields = NoteSyncCodec.items(for: ["custom:1": localNote])
        let remoteFields = NoteSyncCodec.items(for: ["custom:1": remoteNote])
        let oldRevision = SyncRevision(counter: 1, deviceID: localID)
        let known = Dictionary(uniqueKeysWithValues: oldFields.items.map { key, value in
            (key, KnownEntry(digest: SyncDigest.hash(value), revision: oldRevision, editedAt: oldFields.editedAt[key]))
        })

        let remoteRevision = SyncRevision(counter: 5, deviceID: remoteID)
        var map = SyncedMap<JSONValue>()
        // 远端只重新发布了标题和 updatedAt，正文等未改字段保持旧版本与旧时间。
        for (key, value) in oldFields.items {
            map.entries[key] = SyncedEntry(value: value, revision: oldRevision, editedAt: oldFields.editedAt[key])
        }
        for field in [NoteSyncField.title, .updatedAt] {
            let key = NoteSyncCodec.fieldKey(noteKey: "custom:1", field: field)
            map.entries[key] = SyncedEntry(
                value: remoteFields.items[key],
                revision: remoteRevision,
                editedAt: remoteFields.editedAt[key]
            )
        }
        let record = SyncRecord(revision: remoteRevision, deviceName: "Remote", payload: map)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: localID, deviceName: "Local")

        let result = try SyncMergeEngine.mergeCollection(
            domain: .noteFields,
            localItems: localFields.items,
            known: known,
            records: [record],
            clock: clock,
            editedAt: { key, _ in localFields.editedAt[key] }
        )
        let merged = NoteSyncCodec.notes(from: result.items)

        XCTAssertTrue(result.localEdits)
        XCTAssertEqual(merged["custom:1"]?.title, "远端新标题")
        XCTAssertEqual(merged["custom:1"]?.content, "本地新正文")
    }

    func testNoteFieldConflictSameCounterUsesEditTimeInsteadOfDeviceID() throws {
        let sortedIDs = [UUID(), UUID()].sorted { $0.uuidString < $1.uuidString }
        // 本地设备 ID 字典序更大：如果仍按 UUID 兜底，本地旧标题会错误胜出。
        let localID = sortedIDs[1]
        let remoteID = sortedIDs[0]
        let oldTime = Date(timeIntervalSince1970: 1_000)
        let newerTime = Date(timeIntervalSince1970: 2_000)

        var localNote = UserNote(content: "正文", createdAt: oldTime, updatedAt: newerTime)
        localNote.title = "旧标题"
        var remoteNote = localNote
        remoteNote.title = "新标题"
        remoteNote.updatedAt = newerTime.addingTimeInterval(60)

        let localFields = NoteSyncCodec.items(for: ["custom:1": localNote])
        let remoteFields = NoteSyncCodec.items(for: ["custom:1": remoteNote])
        let sharedRevision = SyncRevision(counter: 1, deviceID: localID)
        let known = Dictionary(uniqueKeysWithValues: localFields.items.map { key, value in
            (key, KnownEntry(digest: SyncDigest.hash(value), revision: sharedRevision, editedAt: localFields.editedAt[key]))
        })

        let remoteRevision = SyncRevision(counter: 1, deviceID: remoteID)
        var map = SyncedMap<JSONValue>()
        for (key, value) in remoteFields.items {
            map.entries[key] = SyncedEntry(value: value, revision: remoteRevision, editedAt: remoteFields.editedAt[key])
        }
        let record = SyncRecord(revision: remoteRevision, deviceName: "Remote", payload: map)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: localID, deviceName: "Local")

        let result = try SyncMergeEngine.mergeCollection(
            domain: .noteFields,
            localItems: localFields.items,
            known: known,
            records: [record],
            clock: clock,
            editedAt: { key, _ in localFields.editedAt[key] }
        )
        let merged = NoteSyncCodec.notes(from: result.items)

        XCTAssertEqual(merged["custom:1"]?.title, "新标题")
    }

    func testNoteFieldCodecRoundTripsStructuredFields() throws {
        let created = Date(timeIntervalSince1970: 100)
        let updated = Date(timeIntervalSince1970: 200)
        var note = UserNote(content: "正文", createdAt: created, updatedAt: updated)
        note.title = "标题"
        note.tags = ["日语", "复习"]
        note.isPinned = true
        note.paperStyle = .grid
        note.paperDensity = .wide
        note.inkData = Data([1, 2, 3, 4])
        note.handwritingPageCount = 2
        note.handwritingPageHeight = 900
        note.handwritingOCRText = "识别文本"
        note.handwritingOCRUpdatedAt = updated
        note.handwritingOCRInkHash = HandwritingOCRService.inkHash(for: Data([1, 2, 3, 4]))
        note.handwritingOCRLines = [
            NoteHandwritingLine(text: "一行", page: 1, x: 0.1, y: 0.2, width: 0.3, height: 0.04, confidence: 0.9)
        ]
        note.handwritingOCRStrokeIDs = ["s1"]

        let fields = NoteSyncCodec.items(for: ["custom:2": note])
        let decoded = try XCTUnwrap(NoteSyncCodec.notes(from: fields.items)["custom:2"])

        XCTAssertEqual(decoded, note)
    }

    func testOlderOfflineNoteTitleEditLosesToNewerSyncedTitle() throws {
        let localID = UUID()
        let remoteID = UUID()
        let oldTime = Date(timeIntervalSince1970: 1_000)
        let localTime = Date(timeIntervalSince1970: 2_000)
        let remoteTime = Date(timeIntervalSince1970: 3_000)

        var oldNote = UserNote(content: "正文", createdAt: oldTime, updatedAt: oldTime)
        oldNote.title = "原标题"
        var localNote = oldNote
        localNote.title = "离线旧标题"
        localNote.updatedAt = localTime
        var remoteNote = oldNote
        remoteNote.title = "远端新标题"
        remoteNote.updatedAt = remoteTime

        let oldFields = NoteSyncCodec.items(for: ["custom:1": oldNote])
        let localFields = NoteSyncCodec.items(for: ["custom:1": localNote])
        let remoteFields = NoteSyncCodec.items(for: ["custom:1": remoteNote])
        let oldRevision = SyncRevision(counter: 1, deviceID: localID)
        let known = Dictionary(uniqueKeysWithValues: oldFields.items.map { key, value in
            (key, KnownEntry(digest: SyncDigest.hash(value), revision: oldRevision, editedAt: oldFields.editedAt[key]))
        })
        let remoteRevision = SyncRevision(counter: 5, deviceID: remoteID)
        var map = SyncedMap<JSONValue>()
        for (key, value) in remoteFields.items {
            map.entries[key] = SyncedEntry(value: value, revision: remoteRevision, editedAt: remoteFields.editedAt[key])
        }
        let record = SyncRecord(revision: remoteRevision, deviceName: "Remote", payload: map)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SyncCoreTests-\(UUID().uuidString)"))
        let clock = SyncRevisionClock(defaults: defaults, deviceID: localID, deviceName: "Local")
        // 模拟同一轮同步中其它域已经观察过更高的远端版本：笔记域离线编辑仍只能从自己的 known 基线递增。
        clock.observe(SyncRevision(counter: 50, deviceID: remoteID))

        let result = try SyncMergeEngine.mergeCollection(
            domain: .noteFields,
            localItems: localFields.items,
            known: known,
            records: [record],
            clock: clock,
            editedAt: { key, _ in localFields.editedAt[key] }
        )
        let merged = NoteSyncCodec.notes(from: result.items)

        XCTAssertTrue(result.localEdits)
        XCTAssertEqual(merged["custom:1"]?.title, "远端新标题")
    }

    func testNoteCodecReconcilesOCRFromDifferentInk() throws {
        var note = UserNote(
            content: "正文",
            createdAt: Date(timeIntervalSince1970: 100),
            updatedAt: Date(timeIntervalSince1970: 200)
        )
        note.inkData = Data([1, 2, 3])
        note.handwritingOCRText = "旧墨迹的识别结果"
        note.handwritingOCRInkHash = HandwritingOCRService.inkHash(for: Data([9, 9, 9]))
        note.handwritingOCRUpdatedAt = Date(timeIntervalSince1970: 300)

        let fields = NoteSyncCodec.items(for: ["custom:3": note])
        let fixedNow = Date(timeIntervalSince1970: 777)
        let result = NoteSyncCodec.notesAndReconciliation(from: fields.items, now: fixedNow)
        let decoded = try XCTUnwrap(result.notes["custom:3"])

        XCTAssertTrue(result.reconciled)
        XCTAssertEqual(decoded.inkData, Data([1, 2, 3]))
        XCTAssertNil(decoded.handwritingOCRText)
        XCTAssertNil(decoded.handwritingOCRInkHash)
        XCTAssertNil(decoded.handwritingOCRUpdatedAt)
        XCTAssertEqual(decoded.syncFieldEditedAt?[NoteSyncField.ocrResult.rawValue], fixedNow)
    }

    func testNoteFieldRecordJSONRoundTrip() throws {
        let created = Date(timeIntervalSince1970: 100)
        let updated = Date(timeIntervalSince1970: 200)
        var note = UserNote(content: "正文", createdAt: created, updatedAt: updated)
        note.title = "标题"
        note.tags = ["日语"]
        note.inkData = Data([1, 2, 3, 4])
        note.handwritingPageCount = 2
        note.handwritingPageHeight = 900
        note.handwritingOCRText = "识别文本"
        note.handwritingOCRInkHash = HandwritingOCRService.inkHash(for: Data([1, 2, 3, 4]))
        note.handwritingOCRUpdatedAt = updated

        let fields = NoteSyncCodec.items(for: ["custom:4": note]).items
        let revision = SyncRevision(counter: 1, deviceID: UUID())
        var map = SyncedMap<JSONValue>()
        for (key, value) in fields {
            map.entries[key] = SyncedEntry(value: value, revision: revision, editedAt: updated)
        }
        let record = SyncRecord(revision: revision, deviceName: "Local", payload: map)
        let data = try JSONEncoder().encode(record)
        let decodedRecord = try JSONDecoder().decode(SyncRecord<SyncedMap<JSONValue>>.self, from: data)
        let decodedMap = try XCTUnwrap(decodedRecord.payload)
        let values = decodedMap.entries.compactMapValues(\.value)
        let decoded = try XCTUnwrap(NoteSyncCodec.notes(from: values)["custom:4"])

        XCTAssertEqual(decoded.title, "标题")
        XCTAssertEqual(decoded.tags, ["日语"])
        XCTAssertEqual(decoded.inkData, Data([1, 2, 3, 4]))
        XCTAssertEqual(decoded.handwritingOCRText, "识别文本")
        XCTAssertEqual(decoded.handwritingOCRInkHash, note.handwritingOCRInkHash)
    }

    func testEditingOneNoteFieldKeepsOtherFieldEditTimes() {
        let oldTime = Date(timeIntervalSince1970: 1_000)
        let editTime = Date(timeIntervalSince1970: 2_000)
        var note = UserNote(content: "旧正文", createdAt: oldTime, updatedAt: oldTime)
        note.title = "旧标题"

        note.seedSyncFieldEditedAtIfNeeded()
        note.title = "新标题"
        note.updatedAt = editTime
        note.markSyncFieldsEdited([.title, .updatedAt], at: editTime)
        let fields = NoteSyncCodec.items(for: ["custom:1": note])

        let contentKey = NoteSyncCodec.fieldKey(noteKey: "custom:1", field: .content)
        let titleKey = NoteSyncCodec.fieldKey(noteKey: "custom:1", field: .title)
        XCTAssertEqual(fields.editedAt[contentKey], oldTime)
        XCTAssertEqual(fields.editedAt[titleKey], editTime)
    }


    // MARK: - 审查修复回归测试

    func testLegacyNoteDomainsAreMigratedIntoNoteFieldsV2() throws {
        let localID = UUID()
        let oldID = UUID()
        let noteKey = "custom:legacy-fields"
        let wholeKey = "custom:legacy-whole"
        let t = Date(timeIntervalSince1970: 1_000)
        let ink = Data([1, 2, 3])
        let ocrHash = HandwritingOCRService.inkHash(for: ink)

        func legacyKey(_ field: String) -> String {
            noteKey + "\u{1F}" + field
        }
        let fieldRevision = SyncRevision(counter: 4, deviceID: oldID)
        let fieldEntries: [String: SyncedEntry<JSONValue>] = [
            legacyKey("content"): SyncedEntry(value: .string("旧版字段正文"), revision: fieldRevision, editedAt: t),
            legacyKey("title"): SyncedEntry(value: .string("旧版字段标题"), revision: fieldRevision, editedAt: t),
            legacyKey("updatedAt"): SyncedEntry(value: .double(t.timeIntervalSince1970), revision: fieldRevision, editedAt: t),
            legacyKey("createdAt"): SyncedEntry(value: .double(t.timeIntervalSince1970), revision: fieldRevision, editedAt: t),
            legacyKey("inkData"): SyncedEntry(value: .string(ink.base64EncodedString()), revision: fieldRevision, editedAt: t),
            legacyKey("handwritingPageCount"): SyncedEntry(value: .int(2), revision: fieldRevision, editedAt: t),
            legacyKey("handwritingOCRText"): SyncedEntry(value: .string("旧版识别结果"), revision: fieldRevision, editedAt: t),
            legacyKey("handwritingOCRInkHash"): SyncedEntry(value: .string(ocrHash), revision: fieldRevision, editedAt: t),
        ]
        let fieldRecord = SyncRecord<SyncedMap<JSONValue>>(
            revision: fieldRevision,
            deviceName: "LegacyFields",
            updatedAt: t,
            payload: SyncedMap(entries: fieldEntries)
        )
        var wholeNote = UserNote(content: "旧版整条正文", createdAt: t, updatedAt: t)
        wholeNote.title = "旧版整条标题"
        let wholeRevision = SyncRevision(counter: 3, deviceID: oldID)
        let wholeRecord = SyncRecord<SyncedMap<UserNote>>(
            revision: wholeRevision,
            deviceName: "LegacyWhole",
            updatedAt: t,
            payload: SyncedMap(entries: [
                wholeKey: SyncedEntry(value: wholeNote, revision: wholeRevision, editedAt: t)
            ])
        )

        // 模拟旧版 sync-known 里残留的已知域记录，迁移后应被清理。
        var knownMeta = SyncKnownMeta()
        knownMeta.collections[SyncDomain.legacyNoteFields.rawValue] = ["stale": KnownEntry(digest: "x", revision: fieldRevision)]
        knownMeta.collections[SyncDomain.legacyNotes.rawValue] = ["stale": KnownEntry(digest: "x", revision: wholeRevision)]

        let computation = try SyncService.computeSync(
            local: PersistedState(),
            localSettings: SyncSettingsCodec.defaultSnapshot,
            localExamAnswers: [:],
            localExamSessions: [:],
            rawFiles: [
                .legacyNoteFields: [try JSONEncoder().encode(fieldRecord)],
                .legacyNotes: [try JSONEncoder().encode(wholeRecord)]
            ],
            knownMeta: knownMeta,
            deviceID: localID,
            deviceName: "Local",
            now: t.addingTimeInterval(10)
        )

        let migratedField = try XCTUnwrap(computation.newState.notes?[noteKey])
        XCTAssertEqual(migratedField.content, "旧版字段正文")
        XCTAssertEqual(migratedField.title, "旧版字段标题")
        XCTAssertEqual(migratedField.inkData, ink)
        XCTAssertEqual(migratedField.handwritingPageCount, 2)
        XCTAssertEqual(migratedField.handwritingOCRText, "旧版识别结果")

        let migratedWhole = try XCTUnwrap(computation.newState.notes?[wholeKey])
        XCTAssertEqual(migratedWhole.content, "旧版整条正文")
        XCTAssertEqual(migratedWhole.title, "旧版整条标题")
        XCTAssertNil(computation.known.collections[SyncDomain.legacyNoteFields.rawValue])
        XCTAssertNil(computation.known.collections[SyncDomain.legacyNotes.rawValue])

        let writeData = try XCTUnwrap(computation.writes.first { $0.0 == .noteFields }?.1)
        let record = try JSONDecoder().decode(SyncRecord<SyncedMap<JSONValue>>.self, from: writeData)
        let published = try XCTUnwrap(record.payload)
        XCTAssertEqual(published.entries.count, NoteSyncField.allCases.count * 2)
    }

    func testLegacyWholeNoteMigrationPreservesLocalEditAgainstOldRemoteRevision() throws {
        let localID = UUID()
        let remoteID = UUID()
        let noteKey = "custom:legacy-upgrade-edit"
        let oldTime = Date(timeIntervalSince1970: 1_000)
        let editTime = Date(timeIntervalSince1970: 2_000)

        var oldNote = UserNote(content: "旧正文", createdAt: oldTime, updatedAt: oldTime)
        oldNote.title = "旧标题"
        var localNote = oldNote
        localNote.title = "本机升级后的新标题"
        localNote.updatedAt = editTime

        let legacyRevision = SyncRevision(counter: 10, deviceID: remoteID)
        let legacyRecord = SyncRecord<SyncedMap<UserNote>>(
            revision: legacyRevision,
            deviceName: "OldRemote",
            updatedAt: oldTime,
            payload: SyncedMap(entries: [
                noteKey: SyncedEntry(value: oldNote, revision: legacyRevision, editedAt: oldTime)
            ])
        )
        var knownMeta = SyncKnownMeta()
        knownMeta.collections[SyncDomain.legacyNotes.rawValue] = [
            noteKey: KnownEntry(digest: SyncDigest.hash(oldNote), revision: legacyRevision, editedAt: oldTime)
        ]
        var local = PersistedState()
        local.notes = [noteKey: localNote]

        let computation = try SyncService.computeSync(
            local: local,
            localSettings: SyncSettingsCodec.defaultSnapshot,
            localExamAnswers: [:],
            localExamSessions: [:],
            rawFiles: [.legacyNotes: [try JSONEncoder().encode(legacyRecord)]],
            knownMeta: knownMeta,
            deviceID: localID,
            deviceName: "Local",
            now: editTime.addingTimeInterval(10)
        )

        let merged = try XCTUnwrap(computation.newState.notes?[noteKey])
        XCTAssertEqual(merged.title, "本机升级后的新标题")
        XCTAssertEqual(merged.content, "旧正文")
        let writeData = try XCTUnwrap(computation.writes.first { $0.0 == .noteFields }?.1)
        let written = try JSONDecoder().decode(SyncRecord<SyncedMap<JSONValue>>.self, from: writeData)
        let values = try XCTUnwrap(written.payload).entries.compactMapValues(\.value)
        let published = try XCTUnwrap(NoteSyncCodec.notes(from: values, now: editTime)[noteKey])
        XCTAssertEqual(published.title, "本机升级后的新标题")
        XCTAssertNil(computation.known.collections[SyncDomain.legacyNotes.rawValue])
    }

    func testLegacyNoteDeletedLocallyMigratesAsTombstones() throws {
        let localID = UUID()
        let remoteID = UUID()
        let noteKey = "custom:legacy-upgrade-delete"
        let oldTime = Date(timeIntervalSince1970: 1_000)
        var oldNote = UserNote(content: "旧正文", createdAt: oldTime, updatedAt: oldTime)
        oldNote.title = "旧标题"

        let legacyRevision = SyncRevision(counter: 10, deviceID: remoteID)
        let legacyRecord = SyncRecord<SyncedMap<UserNote>>(
            revision: legacyRevision,
            deviceName: "OldRemote",
            updatedAt: oldTime,
            payload: SyncedMap(entries: [
                noteKey: SyncedEntry(value: oldNote, revision: legacyRevision, editedAt: oldTime)
            ])
        )
        var knownMeta = SyncKnownMeta()
        knownMeta.collections[SyncDomain.legacyNotes.rawValue] = [
            noteKey: KnownEntry(digest: SyncDigest.hash(oldNote), revision: legacyRevision, editedAt: oldTime)
        ]

        let computation = try SyncService.computeSync(
            local: PersistedState(),
            localSettings: SyncSettingsCodec.defaultSnapshot,
            localExamAnswers: [:],
            localExamSessions: [:],
            rawFiles: [.legacyNotes: [try JSONEncoder().encode(legacyRecord)]],
            knownMeta: knownMeta,
            deviceID: localID,
            deviceName: "Local",
            now: oldTime.addingTimeInterval(10)
        )

        XCTAssertNil(computation.newState.notes?[noteKey])
        let writeData = try XCTUnwrap(computation.writes.first { $0.0 == .noteFields }?.1)
        let written = try JSONDecoder().decode(SyncRecord<SyncedMap<JSONValue>>.self, from: writeData)
        let entries = try XCTUnwrap(written.payload).entries
        XCTAssertEqual(entries.count, NoteSyncField.allCases.count)
        XCTAssertTrue(entries.values.allSatisfy { $0.value == nil && $0.deletedAt != nil })
    }

    func testComputeSyncReconciliationRepublishesClearedOCR() throws {
        let localID = UUID()
        let remoteID = UUID()
        let key = "custom:reconcile"
        let t = Date(timeIntervalSince1970: 1_000)
        let localInk = Data([1, 2, 3])
        let remoteInk = Data([9, 9, 9])
        let remoteTime = Date(timeIntervalSince1970: 2_000)
        let fixedNow = Date(timeIntervalSince1970: 3_000)

        var localNote = UserNote(content: "正文", createdAt: t, updatedAt: t)
        localNote.inkData = localInk
        let localFields = NoteSyncCodec.items(for: [key: localNote])
        var knownMap: [String: KnownEntry] = [:]
        for field in NoteSyncField.allCases {
            let fieldKey = NoteSyncCodec.fieldKey(noteKey: key, field: field)
            let revisionCounter: UInt64 = (field == .ocrResult || field == .ocrBaseline) ? 1 : 10
            knownMap[fieldKey] = KnownEntry(
                digest: SyncDigest.hash(localFields.items[fieldKey] ?? .null),
                revision: SyncRevision(counter: revisionCounter, deviceID: localID),
                editedAt: localFields.editedAt[fieldKey]
            )
        }
        var knownMeta = SyncKnownMeta()
        knownMeta.setKnown(knownMap, for: .noteFields)

        var remoteNote = UserNote(content: "正文", createdAt: t, updatedAt: remoteTime)
        remoteNote.inkData = remoteInk
        remoteNote.handwritingOCRText = "旧墨迹的识别结果"
        remoteNote.handwritingOCRInkHash = HandwritingOCRService.inkHash(for: remoteInk)
        remoteNote.handwritingOCRUpdatedAt = remoteTime
        let remoteFields = NoteSyncCodec.items(for: [key: remoteNote])
        var remoteEntries: [String: SyncedEntry<JSONValue>] = [:]
        for field in NoteSyncField.allCases {
            let fieldKey = NoteSyncCodec.fieldKey(noteKey: key, field: field)
            let counter: UInt64
            switch field {
            case .ink: counter = 5
            case .ocrResult: counter = 6
            case .ocrBaseline: counter = 7
            default: counter = 4
            }
            remoteEntries[fieldKey] = SyncedEntry(
                value: remoteFields.items[fieldKey] ?? .null,
                revision: SyncRevision(counter: counter, deviceID: remoteID),
                editedAt: remoteFields.editedAt[fieldKey]
            )
        }
        let recordRevision = SyncRevision(counter: 20, deviceID: remoteID)
        let remoteRecord = SyncRecord<SyncedMap<JSONValue>>(
            revision: recordRevision,
            deviceName: "Remote",
            updatedAt: remoteTime,
            payload: SyncedMap(entries: remoteEntries)
        )
        var local = PersistedState()
        local.notes = [key: localNote]

        let computation = try SyncService.computeSync(
            local: local,
            localSettings: SyncSettingsCodec.defaultSnapshot,
            localExamAnswers: [:],
            localExamSessions: [:],
            rawFiles: [.noteFields: [try JSONEncoder().encode(remoteRecord)]],
            knownMeta: knownMeta,
            deviceID: localID,
            deviceName: "Local",
            now: fixedNow
        )

        let merged = try XCTUnwrap(computation.newState.notes?[key])
        XCTAssertEqual(merged.inkData, localInk)
        XCTAssertNil(merged.handwritingOCRText)
        XCTAssertEqual(merged.syncFieldEditedAt?[NoteSyncField.ocrResult.rawValue], fixedNow)

        let writeData = try XCTUnwrap(computation.writes.first { $0.0 == .noteFields }?.1)
        let written = try JSONDecoder().decode(SyncRecord<SyncedMap<JSONValue>>.self, from: writeData)
        let values = try XCTUnwrap(written.payload).entries.compactMapValues(\.value)
        let published = try XCTUnwrap(NoteSyncCodec.notes(from: values, now: fixedNow)[key])
        XCTAssertNil(published.handwritingOCRText)
        XCTAssertEqual(published.inkData, localInk)
    }

    func testComputeSyncAttachesFieldEditTimesForSubsequentEdits() throws {
        let localID = UUID()
        let remoteID = UUID()
        let key = "custom:timestamps"
        let localTime = Date(timeIntervalSince1970: 1_000)
        let remoteTime = Date(timeIntervalSince1970: 2_000)
        let editTime = Date(timeIntervalSince1970: 3_000)

        var localNote = UserNote(content: "旧正文", createdAt: localTime, updatedAt: localTime)
        localNote.title = "旧标题"
        let localFields = NoteSyncCodec.items(for: [key: localNote])
        var knownMap: [String: KnownEntry] = [:]
        for field in NoteSyncField.allCases {
            let fieldKey = NoteSyncCodec.fieldKey(noteKey: key, field: field)
            knownMap[fieldKey] = KnownEntry(
                digest: SyncDigest.hash(localFields.items[fieldKey] ?? .null),
                revision: SyncRevision(counter: 10, deviceID: localID),
                editedAt: localFields.editedAt[fieldKey]
            )
        }
        var knownMeta = SyncKnownMeta()
        knownMeta.setKnown(knownMap, for: .noteFields)

        var remoteNote = localNote
        remoteNote.title = "远端新标题"
        remoteNote.updatedAt = remoteTime
        let remoteFields = NoteSyncCodec.items(for: [key: remoteNote])
        var remoteEntries: [String: SyncedEntry<JSONValue>] = [:]
        for field in NoteSyncField.allCases {
            let fieldKey = NoteSyncCodec.fieldKey(noteKey: key, field: field)
            let isTitleChange = field == .title || field == .updatedAt
            remoteEntries[fieldKey] = SyncedEntry(
                value: remoteFields.items[fieldKey] ?? .null,
                revision: SyncRevision(counter: isTitleChange ? 20 : 1, deviceID: remoteID),
                editedAt: remoteFields.editedAt[fieldKey]
            )
        }
        let record = SyncRecord<SyncedMap<JSONValue>>(
            revision: SyncRevision(counter: 20, deviceID: remoteID),
            deviceName: "Remote",
            updatedAt: remoteTime,
            payload: SyncedMap(entries: remoteEntries)
        )
        var local = PersistedState()
        local.notes = [key: localNote]

        let computation = try SyncService.computeSync(
            local: local,
            localSettings: SyncSettingsCodec.defaultSnapshot,
            localExamAnswers: [:],
            localExamSessions: [:],
            rawFiles: [.noteFields: [try JSONEncoder().encode(record)]],
            knownMeta: knownMeta,
            deviceID: localID,
            deviceName: "Local",
            now: remoteTime.addingTimeInterval(10)
        )

        var merged = try XCTUnwrap(computation.newState.notes?[key])
        XCTAssertEqual(merged.title, "远端新标题")
        XCTAssertEqual(merged.syncFieldEditedAt?[NoteSyncField.title.rawValue], remoteTime)

        merged.seedSyncFieldEditedAtIfNeeded()
        merged.content = "本地新正文"
        merged.updatedAt = editTime
        merged.markSyncFieldsEdited([.content, .updatedAt], at: editTime)
        let fields = NoteSyncCodec.items(for: [key: merged])
        let titleKey = NoteSyncCodec.fieldKey(noteKey: key, field: .title)
        let contentKey = NoteSyncCodec.fieldKey(noteKey: key, field: .content)
        XCTAssertEqual(fields.editedAt[titleKey], remoteTime)
        XCTAssertEqual(fields.editedAt[contentKey], editTime)
    }

    func testLocalSnapshotDetectsEachKindOfChange() {
        let base = SyncLocalSnapshot(
            state: PersistedState(),
            settings: SyncSettingsCodec.defaultSnapshot,
            examAnswers: [:],
            examSessions: [:]
        )
        XCTAssertFalse(base.changes(to: base).hasAny)

        var state = PersistedState()
        state.studyLog["2026-12-27"] = StudyDayRecord(learned: 1)
        let stateChanges = base.changes(to: SyncLocalSnapshot(
            state: state, settings: base.settings, examAnswers: [:], examSessions: [:]
        ))
        XCTAssertTrue(stateChanges.stateChanged)
        XCTAssertFalse(stateChanges.settingsChanged)
        XCTAssertTrue(stateChanges.hasAny)

        var settings = base.settings
        settings.animationsEnabled.toggle()
        let settingsChanges = base.changes(to: SyncLocalSnapshot(
            state: base.state, settings: settings, examAnswers: [:], examSessions: [:]
        ))
        XCTAssertTrue(settingsChanges.settingsChanged)
        XCTAssertFalse(settingsChanges.stateChanged)
        XCTAssertTrue(settingsChanges.hasAny)

        let answerChanges = base.changes(to: SyncLocalSnapshot(
            state: base.state, settings: base.settings, examAnswers: ["exam": ["q1": 1]], examSessions: [:]
        ))
        XCTAssertTrue(answerChanges.examAnswersChanged)
        XCTAssertFalse(answerChanges.examSessionsChanged)
        XCTAssertTrue(answerChanges.hasAny)

        let sessionChanges = base.changes(to: SyncLocalSnapshot(
            state: base.state,
            settings: base.settings,
            examAnswers: [:],
            examSessions: ["exam": ExamSessionSnapshot(answers: [:], remainingSeconds: 60)]
        ))
        XCTAssertTrue(sessionChanges.examSessionsChanged)
        XCTAssertFalse(sessionChanges.examAnswersChanged)
        XCTAssertTrue(sessionChanges.hasAny)
    }
}
