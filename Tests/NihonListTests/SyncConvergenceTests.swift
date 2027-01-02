import XCTest
@testable import NihonList

/// 双设备文件同步收敛测试：两台各自持有状态、known 与领域文件，多轮交换验证最终一致。
final class SyncConvergenceTests: XCTestCase {
    private final class Device {
        let id: UUID
        let defaults: UserDefaults
        let suiteName: String
        var state: PersistedState
        var known: SyncKnownMeta
        /// 本设备已发布的领域文件（其他设备会读到）。
        var files: [SyncDomain: [Data]] = [:]

        init(id: UUID, suite: String) {
            self.id = id
            self.suiteName = suite
            self.defaults = UserDefaults(suiteName: suite) ?? .standard
            self.state = PersistedState()
            self.known = SyncKnownMeta()
        }

        func sync(with peers: [Device], now: Date) throws {
            var rawFiles: [SyncDomain: [Data]] = [:]
            for peer in peers {
                for (domain, dataList) in peer.files {
                    rawFiles[domain, default: []].append(contentsOf: dataList)
                }
            }
            // 让本机新编辑立即落盘后再参与合并，模拟 AppStore.applySyncedState + saveKnownMeta
            let computation = try SyncService.computeSync(
                local: state,
                localSettings: SyncSettingsCodec.defaultSnapshot,
                localExamAnswers: [:],
                localExamSessions: [:],
                rawFiles: rawFiles,
                knownMeta: known,
                deviceID: id,
                deviceName: "Device-\(id.uuidString.prefix(4))",
                now: now,
                clockDefaults: defaults
            )
            state = computation.newState
            known = computation.known
            for (domain, data) in computation.writes {
                files[domain] = [data]
            }
        }

        func sync(with peer: Device, now: Date) throws {
            try sync(with: [peer], now: now)
        }
    }

    private func makeDevice(_ label: String) -> Device {
        let suite = "SyncConvergenceTests-\(label)-\(UUID().uuidString)"
        let device = Device(id: UUID(), suite: suite)
        addTeardownBlock {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }
        return device
    }

    func testConcurrentPlanProgressMergesInsteadOfOverwriting() throws {
        let a = makeDevice("A")
        let b = makeDevice("B")
        let base = Date(timeIntervalSince1970: 1_000)

        let config = PlanConfig(level: .n5, totalLists: 10, sequential: false, seed: 1, createdAt: base)
        let progress = PlanProgress(
            config: config,
            lists: (0..<10).map { idx in ["w-\(idx)-0", "w-\(idx)-1"] },
            dayDone: [:],
            known: [:],
            currentDay: 1,
            sortMode: .initial,
            shuffleSeed: 1
        )
        a.state.plans = ["standard:N5": progress]
        b.state.plans = ["standard:N5": progress]

        // 设备 A 完成第 1 天、掌握词单 0 的第一个词；设备 B 掌握词单 1 的第一个词
        a.state.plans["standard:N5"]?.dayDone["1"] = ["n"]
        a.state.plans["standard:N5"]?.known["0"] = ["w-0-0"]
        b.state.plans["standard:N5"]?.known["1"] = ["w-1-0"]

        try a.sync(with: b, now: base.addingTimeInterval(10))
        try b.sync(with: a, now: base.addingTimeInterval(11))
        try a.sync(with: b, now: base.addingTimeInterval(12))
        try b.sync(with: a, now: base.addingTimeInterval(13))

        let pa = a.state.plans["standard:N5"]
        let pb = b.state.plans["standard:N5"]
        XCTAssertEqual(pa, pb)
        XCTAssertEqual(pa?.dayDone["1"], ["n"])
        XCTAssertEqual(pa?.known["0"], ["w-0-0"])
        XCTAssertEqual(pa?.known["1"], ["w-1-0"])
    }

    func testInkAndNoteFieldsConvergeAcrossDevices() throws {
        let a = makeDevice("A")
        let b = makeDevice("B")
        let base = Date(timeIntervalSince1970: 2_000)

        var noteA = UserNote(content: "正文 A", createdAt: base, updatedAt: base)
        noteA.inkData = Data([1, 2, 3, 4])
        noteA.handwritingPageCount = 1
        var noteB = noteA
        noteB.title = "标题 B"

        a.state.notes = ["custom:1": noteA]
        b.state.notes = ["custom:1": noteB]

        try a.sync(with: b, now: base.addingTimeInterval(10))
        try b.sync(with: a, now: base.addingTimeInterval(11))
        try a.sync(with: b, now: base.addingTimeInterval(12))
        try b.sync(with: a, now: base.addingTimeInterval(13))

        let na = a.state.notes?["custom:1"]
        let nb = b.state.notes?["custom:1"]
        XCTAssertEqual(na, nb)
        XCTAssertEqual(na?.inkData, Data([1, 2, 3, 4]))
        XCTAssertEqual(na?.content, "正文 A")
        XCTAssertEqual(na?.title, "标题 B")
    }

    func testConcurrentNoteContentEditCreatesConflictCopyInsteadOfLosingEdit() throws {
        let a = makeDevice("CA")
        let b = makeDevice("CB")
        let base = Date(timeIntervalSince1970: 3_500)
        let key = "custom:1"
        let original = UserNote(content: "1", createdAt: base, updatedAt: base)
        a.state.notes = [key: original]
        b.state.notes = [key: original]

        // 两台先完成初始同步，建立共同基线。
        for i in 0..<2 {
            try a.sync(with: b, now: base.addingTimeInterval(Double(i * 4 + 1)))
            try b.sync(with: a, now: base.addingTimeInterval(Double(i * 4 + 2)))
        }

        // B 断开期间，A 把正文改成「1\n2」并同步上去。
        var aNote = try XCTUnwrap(a.state.notes?[key])
        aNote.content = "1\n2"
        aNote.updatedAt = base.addingTimeInterval(20)
        aNote.markSyncFieldsEdited([.content, .updatedAt], at: base.addingTimeInterval(20))
        var aNotes = try XCTUnwrap(a.state.notes)
        aNotes[key] = aNote
        a.state.notes = aNotes
        try a.sync(with: b, now: base.addingTimeInterval(21))

        // B 离线把同一篇改成「1\n3」，恢复同步后 LWW 由 B 获胜，但 A 的版本应保留为冲突副本。
        var bNote = try XCTUnwrap(b.state.notes?[key])
        bNote.content = "1\n3"
        bNote.updatedAt = base.addingTimeInterval(30)
        bNote.markSyncFieldsEdited([.content, .updatedAt], at: base.addingTimeInterval(30))
        var bNotes = try XCTUnwrap(b.state.notes)
        bNotes[key] = bNote
        b.state.notes = bNotes
        try b.sync(with: a, now: base.addingTimeInterval(31))

        XCTAssertEqual(b.state.notes?[key]?.content, "1\n3")
        XCTAssertEqual(b.state.notes?.count, 2)
        let bCopy = try XCTUnwrap(b.state.notes?.values.first(where: { $0.content == "1\n2" }))
        XCTAssertTrue(bCopy.title?.contains("冲突副本") == true)

        // A 再同步拿到胜出版本和冲突副本；继续同步不会重复生成副本。
        try a.sync(with: b, now: base.addingTimeInterval(32))
        try b.sync(with: a, now: base.addingTimeInterval(33))
        XCTAssertEqual(a.state.notes?[key]?.content, "1\n3")
        XCTAssertEqual(a.state.notes?.count, 2)
        XCTAssertEqual(b.state.notes?.count, 2)
        XCTAssertEqual(
            a.state.notes?.values.first(where: { $0.content == "1\n2" })?.title,
            bCopy.title
        )
    }

    func testLosingLocalNoteEditAlsoBecomesConflictCopy() throws {
        let a = makeDevice("LA")
        let b = makeDevice("LB")
        let base = Date(timeIntervalSince1970: 3_800)
        let key = "custom:1"
        let original = UserNote(content: "1", createdAt: base, updatedAt: base)
        a.state.notes = [key: original]
        b.state.notes = [key: original]

        for i in 0..<2 {
            try a.sync(with: b, now: base.addingTimeInterval(Double(i * 4 + 1)))
            try b.sync(with: a, now: base.addingTimeInterval(Double(i * 4 + 2)))
        }

        // A 先离线修改但没有同步；B 修改得更晚并先同步成功。
        var aNote = try XCTUnwrap(a.state.notes?[key])
        aNote.content = "1\n2"
        aNote.updatedAt = base.addingTimeInterval(20)
        aNote.markSyncFieldsEdited([.content, .updatedAt], at: base.addingTimeInterval(20))
        var aNotes = try XCTUnwrap(a.state.notes)
        aNotes[key] = aNote
        a.state.notes = aNotes

        var bNote = try XCTUnwrap(b.state.notes?[key])
        bNote.content = "1\n3"
        bNote.updatedAt = base.addingTimeInterval(30)
        bNote.markSyncFieldsEdited([.content, .updatedAt], at: base.addingTimeInterval(30))
        var bNotes = try XCTUnwrap(b.state.notes)
        bNotes[key] = bNote
        b.state.notes = bNotes
        try b.sync(with: a, now: base.addingTimeInterval(31))

        // A 再同步时本地版本落败，应把自己的版本另存为冲突副本。
        try a.sync(with: b, now: base.addingTimeInterval(32))
        XCTAssertEqual(a.state.notes?[key]?.content, "1\n3")
        XCTAssertEqual(a.state.notes?.count, 2)
        let copy = try XCTUnwrap(a.state.notes?.values.first(where: { $0.content == "1\n2" }))
        XCTAssertTrue(copy.title?.contains("冲突副本") == true)
        XCTAssertTrue(copy.title?.contains("Device-") == true)

        try b.sync(with: a, now: base.addingTimeInterval(33))
        XCTAssertEqual(b.state.notes?.count, 2)
        XCTAssertEqual(
            b.state.notes?.values.first(where: { $0.content == "1\n2" })?.title,
            copy.title
        )
    }

    func testSingleSideNoteEditDoesNotCreateConflictCopy() throws {
        let a = makeDevice("SA")
        let b = makeDevice("SB")
        let base = Date(timeIntervalSince1970: 3_900)
        let key = "custom:single-side"
        let original = UserNote(content: "v1", createdAt: base, updatedAt: base)
        a.state.notes = [key: original]
        b.state.notes = [key: original]

        for i in 0..<2 {
            try a.sync(with: b, now: base.addingTimeInterval(Double(i * 4 + 1)))
            try b.sync(with: a, now: base.addingTimeInterval(Double(i * 4 + 2)))
        }

        // 只有 A 修改并同步，B 没有改过这篇笔记，不应生成冲突副本。
        var edited = try XCTUnwrap(a.state.notes?[key])
        edited.content = "v2"
        edited.updatedAt = base.addingTimeInterval(20)
        edited.markSyncFieldsEdited([.content, .updatedAt], at: base.addingTimeInterval(20))
        a.state.notes = [key: edited]

        try a.sync(with: b, now: base.addingTimeInterval(21))
        try b.sync(with: a, now: base.addingTimeInterval(22))
        try a.sync(with: b, now: base.addingTimeInterval(23))

        XCTAssertEqual(a.state.notes?.count, 1)
        XCTAssertEqual(b.state.notes?.count, 1)
        XCTAssertEqual(a.state.notes?[key]?.content, "v2")
        XCTAssertEqual(b.state.notes?[key]?.content, "v2")
        XCTAssertEqual(a.state.notes, b.state.notes)
    }

    func testStaleDeviceFileDoesNotCreateConflictCopyOnSingleSideEdit() throws {
        let a = makeDevice("STA")
        let b = makeDevice("STB")
        let c = makeDevice("STC")
        let base = Date(timeIntervalSince1970: 3_950)
        let key = "custom:stale-device"
        let original = UserNote(content: "v1", createdAt: base, updatedAt: base)
        a.state.notes = [key: original]
        b.state.notes = [key: original]
        c.state.notes = [key: original]

        for round in 0..<2 {
            let t = base.addingTimeInterval(Double(round * 10))
            try a.sync(with: [b, c], now: t.addingTimeInterval(1))
            try b.sync(with: [a, c], now: t.addingTimeInterval(2))
            try c.sync(with: [a, b], now: t.addingTimeInterval(3))
        }
        XCTAssertEqual(a.state.notes?[key]?.content, "v1")
        XCTAssertEqual(b.state.notes?[key]?.content, "v1")
        XCTAssertEqual(c.state.notes?[key]?.content, "v1")

        // C 之后一直离线，云端保留它最后一次发布的 v1 设备文件。
        // A 与 B 先同步到 v2，再由 A 单边改成 v3；C 的旧文件版本早于 A 的基线，
        // 不能被当成与 v3 并发的远端编辑而生成冲突副本。
        var aNote = try XCTUnwrap(a.state.notes?[key])
        aNote.content = "v2"
        aNote.updatedAt = base.addingTimeInterval(30)
        aNote.markSyncFieldsEdited([.content, .updatedAt], at: base.addingTimeInterval(30))
        a.state.notes = [key: aNote]
        try a.sync(with: [b, c], now: base.addingTimeInterval(31))
        try b.sync(with: [a, c], now: base.addingTimeInterval(32))

        aNote = try XCTUnwrap(a.state.notes?[key])
        aNote.content = "v3"
        aNote.updatedAt = base.addingTimeInterval(40)
        aNote.markSyncFieldsEdited([.content, .updatedAt], at: base.addingTimeInterval(40))
        a.state.notes = [key: aNote]
        try a.sync(with: [b, c], now: base.addingTimeInterval(41))

        XCTAssertEqual(a.state.notes?.count, 1)
        XCTAssertEqual(a.state.notes?[key]?.content, "v3")

        try b.sync(with: [a, c], now: base.addingTimeInterval(42))
        try c.sync(with: [a, b], now: base.addingTimeInterval(43))
        for device in [a, b, c] {
            XCTAssertEqual(device.state.notes?.count, 1)
            XCTAssertEqual(device.state.notes?[key]?.content, "v3")
        }
        XCTAssertEqual(a.state.notes, b.state.notes)
        XCTAssertEqual(b.state.notes, c.state.notes)
    }

    func testConcurrentWordMeaningAndStarBothPreserved() throws {
        let a = makeDevice("WA")
        let b = makeDevice("WB")
        let base = Date(timeIntervalSince1970: 4_100)

        a.state.wordStates["w1"] = WordState(meaningOverride: "A 的释义")
        var starred = WordState()
        starred.starredAt = base.addingTimeInterval(10)
        b.state.wordStates["w1"] = starred

        try a.sync(with: b, now: base.addingTimeInterval(11))
        try b.sync(with: a, now: base.addingTimeInterval(12))
        try a.sync(with: b, now: base.addingTimeInterval(13))

        var expected = WordState()
        expected.starredAt = base.addingTimeInterval(10)
        expected.meaningOverride = "A 的释义"
        XCTAssertEqual(a.state.wordStates["w1"], expected)
        XCTAssertEqual(b.state.wordStates["w1"], expected)
    }

    func testConcurrentGrammarMeaningMasteryAndStarAllPreserved() throws {
        let a = makeDevice("GA")
        let b = makeDevice("GB")
        let base = Date(timeIntervalSince1970: 4_200)

        a.state.grammarStates = ["g1": GrammarState(meaningOverride: "我的语法释义")]
        var starred = GrammarState(mastered: true)
        starred.starred = true
        starred.starredAt = base.addingTimeInterval(10)
        b.state.grammarStates = ["g1": starred]

        try a.sync(with: b, now: base.addingTimeInterval(11))
        try b.sync(with: a, now: base.addingTimeInterval(12))
        try a.sync(with: b, now: base.addingTimeInterval(13))

        var expected = GrammarState(mastered: true)
        expected.starred = true
        expected.starredAt = base.addingTimeInterval(10)
        expected.meaningOverride = "我的语法释义"
        XCTAssertEqual(a.state.grammarStates?["g1"], expected)
        XCTAssertEqual(b.state.grammarStates?["g1"], expected)
    }

    func testConcurrentWrongBookWrongAndFavoriteBothPreserved() throws {
        let a = makeDevice("WBKA")
        let b = makeDevice("WBKB")
        let base = Date(timeIntervalSince1970: 4_300)
        let id = "exam:2025-12-N1:q1"

        a.state.wrongBook = [
            WrongBookEntry(id: id, selectedIndex: 2, source: "考试", addedAt: base)
        ]
        var favorite = WrongBookEntry(id: id, source: "收藏", addedAt: base.addingTimeInterval(5))
        favorite.isFavorite = true
        b.state.wrongBook = [favorite]

        try a.sync(with: b, now: base.addingTimeInterval(11))
        try b.sync(with: a, now: base.addingTimeInterval(12))
        try a.sync(with: b, now: base.addingTimeInterval(13))

        let mergedA = try XCTUnwrap(a.state.wrongBook?.first(where: { $0.id == id }))
        let mergedB = try XCTUnwrap(b.state.wrongBook?.first(where: { $0.id == id }))
        XCTAssertEqual(mergedA, mergedB)
        XCTAssertEqual(mergedA.source, "考试")
        XCTAssertEqual(mergedA.selectedIndex, 2)
        XCTAssertTrue(mergedA.isFavorite)

        // 从错题本移除但保留收藏：错题字段应生成墓碑，收藏状态仍然保留。
        var entry = mergedA
        entry.source = "收藏"
        entry.selectedIndex = nil
        entry.isFavorite = true
        a.state.wrongBook = [entry]
        try a.sync(with: b, now: base.addingTimeInterval(14))
        try b.sync(with: a, now: base.addingTimeInterval(15))
        let stripped = try XCTUnwrap(b.state.wrongBook?.first(where: { $0.id == id }))
        XCTAssertEqual(stripped.source, "收藏")
        XCTAssertNil(stripped.selectedIndex)
        XCTAssertTrue(stripped.isFavorite)
    }

    func testConcurrentPlanSameDayAndSameListBothPreserved() throws {
        let a = makeDevice("PSA")
        let b = makeDevice("PSB")
        let base = Date(timeIntervalSince1970: 4_400)
        let config = PlanConfig(level: .n5, totalLists: 2, sequential: false, seed: 1, createdAt: base)
        let progress = PlanProgress(
            config: config,
            lists: [["w0", "w1"], ["w2"]],
            dayDone: [:],
            known: [:],
            currentDay: 1,
            sortMode: .initial,
            shuffleSeed: 1
        )
        var progressA = progress
        progressA.dayDone["1"] = ["n"]
        progressA.known["0"] = ["w0"]
        var progressB = progress
        progressB.dayDone["1"] = ["r-1"]
        progressB.known["0"] = ["w1"]
        a.state.plans["standard:N5"] = progressA
        b.state.plans["standard:N5"] = progressB

        try a.sync(with: b, now: base.addingTimeInterval(10))
        try b.sync(with: a, now: base.addingTimeInterval(11))
        try a.sync(with: b, now: base.addingTimeInterval(12))
        try b.sync(with: a, now: base.addingTimeInterval(13))

        let plan = try XCTUnwrap(a.state.plans["standard:N5"])
        XCTAssertEqual(Set(plan.dayDone["1"] ?? []), Set(["n", "r-1"]))
        XCTAssertEqual(Set(plan.known["0"] ?? []), Set(["w0", "w1"]))
        XCTAssertEqual(a.state.plans, b.state.plans)
    }

    func testConcurrentGrammarSameDayDifferentTasksBothPreserved() throws {
        let a = makeDevice("GSA")
        let b = makeDevice("GSB")
        let base = Date(timeIntervalSince1970: 4_500)
        let config = GrammarPlanConfig(level: "N5", totalLists: 3, sequential: false, seed: 1, createdAt: base)
        let progress = GrammarPlanProgress(
            config: config,
            lists: [["g0"], ["g1"], ["g2"]],
            dayDone: [:],
            currentDay: 1
        )
        var progressA = progress
        progressA.dayDone["1"] = ["n"]
        var progressB = progress
        progressB.dayDone["1"] = ["r-1"]
        a.state.grammarPlans = ["standard:N5": progressA]
        b.state.grammarPlans = ["standard:N5": progressB]

        try a.sync(with: b, now: base.addingTimeInterval(10))
        try b.sync(with: a, now: base.addingTimeInterval(11))
        try a.sync(with: b, now: base.addingTimeInterval(12))
        try b.sync(with: a, now: base.addingTimeInterval(13))

        XCTAssertEqual(Set(a.state.grammarPlans?["standard:N5"]?.dayDone["1"] ?? []), Set(["n", "r-1"]))
        XCTAssertEqual(a.state.grammarPlans, b.state.grammarPlans)
    }

    func testConcurrentStudyLogContributionsAreSummed() throws {
        let a = makeDevice("SLA")
        let b = makeDevice("SLB")
        let base = Date(timeIntervalSince1970: 4_600)
        let day = "2026-12-31"
        let baseRecord = StudyDayRecord(learned: 10)
        a.state.studyLog = [day: baseRecord]
        a.state.studyLogContributions = [
            StudyLogContributionCodec.key(day: day, deviceID: a.id): baseRecord
        ]

        try a.sync(with: b, now: base.addingTimeInterval(1))
        try b.sync(with: a, now: base.addingTimeInterval(2))

        // A 之后复习 5 个词。
        let keyA = StudyLogContributionCodec.key(day: day, deviceID: a.id)
        var aggregateA = try XCTUnwrap(a.state.studyLog[day])
        aggregateA.reviewed += 5
        a.state.studyLog[day] = aggregateA
        var contributionsA = try XCTUnwrap(a.state.studyLogContributions)
        var ownA = contributionsA[keyA] ?? StudyDayRecord()
        ownA.reviewed += 5
        contributionsA[keyA] = ownA
        a.state.studyLogContributions = contributionsA

        // B 之后新学 7 个词（B 当前聚合值里已有 A 的 10）。
        let keyB = StudyLogContributionCodec.key(day: day, deviceID: b.id)
        var aggregateB = try XCTUnwrap(b.state.studyLog[day])
        aggregateB.learned += 7
        b.state.studyLog[day] = aggregateB
        var contributionsB = try XCTUnwrap(b.state.studyLogContributions)
        var ownB = contributionsB[keyB] ?? StudyDayRecord()
        ownB.learned += 7
        contributionsB[keyB] = ownB
        b.state.studyLogContributions = contributionsB

        try b.sync(with: a, now: base.addingTimeInterval(3))
        try a.sync(with: b, now: base.addingTimeInterval(4))
        try b.sync(with: a, now: base.addingTimeInterval(5))

        let finalA = try XCTUnwrap(a.state.studyLog[day])
        let finalB = try XCTUnwrap(b.state.studyLog[day])
        XCTAssertEqual(finalA.learned, 17)
        XCTAssertEqual(finalA.reviewed, 5)
        XCTAssertEqual(finalA, finalB)
        XCTAssertEqual(a.state.studyLog, b.state.studyLog)
    }

    func testConcurrentQuizBucketContributionsAreSummed() throws {
        let a = makeDevice("QBA")
        let b = makeDevice("QBB")
        let base = Date(timeIntervalSince1970: 4_700)
        let bucketKey = "word:N1"
        let baseBucket = QuizBucket(correct: 1, total: 2)
        a.state.quizBuckets = [bucketKey: baseBucket]
        a.state.quizBucketContributions = [
            QuizBucketContributionCodec.key(bucketKey: bucketKey, deviceID: a.id): baseBucket
        ]

        try a.sync(with: b, now: base.addingTimeInterval(1))
        try b.sync(with: a, now: base.addingTimeInterval(2))

        // A 再做对 1 题。
        let keyA = QuizBucketContributionCodec.key(bucketKey: bucketKey, deviceID: a.id)
        var bucketsA = a.state.quizBuckets ?? [:]
        var bucketA = bucketsA[bucketKey] ?? QuizBucket()
        bucketA.correct += 1
        bucketA.total += 1
        bucketsA[bucketKey] = bucketA
        a.state.quizBuckets = bucketsA
        var contributionsA = try XCTUnwrap(a.state.quizBucketContributions)
        var ownA = contributionsA[keyA] ?? QuizBucket()
        ownA.correct += 1
        ownA.total += 1
        contributionsA[keyA] = ownA
        a.state.quizBucketContributions = contributionsA

        // B 再做错 1 题。
        let keyB = QuizBucketContributionCodec.key(bucketKey: bucketKey, deviceID: b.id)
        var bucketsB = b.state.quizBuckets ?? [:]
        var bucketB = bucketsB[bucketKey] ?? QuizBucket()
        bucketB.total += 1
        bucketsB[bucketKey] = bucketB
        b.state.quizBuckets = bucketsB
        var contributionsB = try XCTUnwrap(b.state.quizBucketContributions)
        var ownB = contributionsB[keyB] ?? QuizBucket()
        ownB.total += 1
        contributionsB[keyB] = ownB
        b.state.quizBucketContributions = contributionsB

        try b.sync(with: a, now: base.addingTimeInterval(3))
        try a.sync(with: b, now: base.addingTimeInterval(4))
        try b.sync(with: a, now: base.addingTimeInterval(5))

        let finalA = try XCTUnwrap(a.state.quizBuckets?[bucketKey])
        let finalB = try XCTUnwrap(b.state.quizBuckets?[bucketKey])
        XCTAssertEqual(finalA.correct, 2)
        XCTAssertEqual(finalA.total, 4)
        XCTAssertEqual(finalA, finalB)
        XCTAssertEqual(a.state.quizBuckets, b.state.quizBuckets)
    }

    func testLocalEntryRevisionNeverReusesCounterEvenIfKnownRollsBack() throws {
        let a = makeDevice("A")
        let b = makeDevice("B")
        let base = Date(timeIntervalSince1970: 3_000)

        a.state.wordStates = ["w1": WordState(hardness: 1)]
        try a.sync(with: b, now: base)
        try b.sync(with: a, now: base.addingTimeInterval(1))

        let hardnessKey = WordStateSyncCodec.fieldKey(stateID: "w1", field: .hardness)
        let first = a.known.collections[SyncDomain.wordStateFields.rawValue]?[hardnessKey]?.revision
        XCTAssertNotNil(first)

        // 模拟 known 丢失/回退后继续本地编辑：新版本必须严格大于历史版本
        a.known = SyncKnownMeta()
        a.state.wordStates = ["w1": WordState(hardness: 2)]
        try a.sync(with: b, now: base.addingTimeInterval(2))
        let second = a.known.collections[SyncDomain.wordStateFields.rawValue]?[hardnessKey]?.revision
        XCTAssertNotNil(second)
        XCTAssertGreaterThan(second!.counter, first!.counter)

        // 两台继续同步后收敛，且版本号与内容一一对应
        try b.sync(with: a, now: base.addingTimeInterval(3))
        try a.sync(with: b, now: base.addingTimeInterval(4))
        XCTAssertEqual(a.state.wordStates, b.state.wordStates)
        XCTAssertEqual(a.known.collections[SyncDomain.wordStateFields.rawValue]?[hardnessKey],
                       b.known.collections[SyncDomain.wordStateFields.rawValue]?[hardnessKey])
    }

    func testRandomEditsOnBothDevicesConverge() throws {
        let a = makeDevice("A")
        let b = makeDevice("B")
        var now = Date(timeIntervalSince1970: 4_000)
        var seed: UInt64 = 0x9E3779B97F4A7C15

        func nextRandom() -> UInt64 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return seed
        }

        for round in 0..<20 {
            now = now.addingTimeInterval(1)
            let device = round % 2 == 0 ? a : b
            let wordID = "w-\(nextRandom() % 12)"
            var states = device.state.wordStates
            let current = states[wordID]?.hardness ?? 0
            states[wordID] = WordState(hardness: current + 1)
            device.state.wordStates = states
            try device.sync(with: device === a ? b : a, now: now)
        }

        // 最后一轮互相追平
        for _ in 0..<4 {
            now = now.addingTimeInterval(1)
            try a.sync(with: b, now: now)
            try b.sync(with: a, now: now)
        }
        XCTAssertEqual(a.state.wordStates, b.state.wordStates)
        XCTAssertEqual(a.known.collections[SyncDomain.wordStateFields.rawValue],
                       b.known.collections[SyncDomain.wordStateFields.rawValue])
    }

    func testConcurrentGrammarDayDoneMergesInsteadOfOverwriting() throws {
        let a = makeDevice("GA")
        let b = makeDevice("GB")
        let base = Date(timeIntervalSince1970: 5_000)
        let config = GrammarPlanConfig(level: "N5", totalLists: 3, sequential: false, seed: 1, createdAt: base)
        let progress = GrammarPlanProgress(
            config: config,
            lists: [["g0"], ["g1"], ["g2"]],
            dayDone: [:],
            currentDay: 1
        )
        var progressA = progress
        progressA.dayDone["1"] = ["g0"]
        var progressB = progress
        progressB.dayDone["2"] = ["g1"]
        a.state.grammarPlans = ["standard:N5": progressA]
        b.state.grammarPlans = ["standard:N5": progressB]

        try a.sync(with: b, now: base.addingTimeInterval(10))
        try b.sync(with: a, now: base.addingTimeInterval(11))
        try a.sync(with: b, now: base.addingTimeInterval(12))
        try b.sync(with: a, now: base.addingTimeInterval(13))

        XCTAssertEqual(a.state.grammarPlans?["standard:N5"]?.dayDone, ["1": ["g0"], "2": ["g1"]])
        XCTAssertEqual(a.state.grammarPlans, b.state.grammarPlans)
    }

    func testRestartingPlanClearsOldFieldProgressAcrossDevices() throws {
        let a = makeDevice("RA")
        let b = makeDevice("RB")
        let base = Date(timeIntervalSince1970: 6_000)
        let config = PlanConfig(level: .n5, totalLists: 2, sequential: false, seed: 1, createdAt: base)
        let progress = PlanProgress(
            config: config,
            lists: [["w0"], ["w1"]],
            dayDone: ["1": ["n"]],
            known: ["0": ["w0"]],
            currentDay: 2,
            sortMode: .initial,
            shuffleSeed: 1
        )
        a.state.plans = ["standard:N5": progress]
        b.state.plans = ["standard:N5": progress]
        for i in 0..<3 {
            try a.sync(with: b, now: base.addingTimeInterval(Double(i * 2 + 1)))
            try b.sync(with: a, now: base.addingTimeInterval(Double(i * 2 + 2)))
        }
        XCTAssertEqual(b.state.plans["standard:N5"]?.dayDone, ["1": ["n"]])

        // A 重开同一计划：dayDone / known 清空，旧字段应生成墓碑并同步清除 B 的进度
        var restarted = progress
        restarted.dayDone = [:]
        restarted.known = [:]
        restarted.currentDay = 1
        restarted.config.createdAt = base.addingTimeInterval(20)
        a.state.plans["standard:N5"] = restarted
        for i in 0..<3 {
            try a.sync(with: b, now: base.addingTimeInterval(Double(30 + i * 2)))
            try b.sync(with: a, now: base.addingTimeInterval(Double(31 + i * 2)))
        }
        XCTAssertEqual(a.state.plans["standard:N5"]?.dayDone, [:])
        XCTAssertEqual(b.state.plans["standard:N5"]?.dayDone, [:])
        XCTAssertEqual(b.state.plans["standard:N5"]?.known, [:])
    }

    func testIndependentClocksStillConvergeOnInkOnlyUpdate() throws {
        let a = makeDevice("IA")
        let b = makeDevice("IB")
        let base = Date(timeIntervalSince1970: 7_000)
        var note = UserNote(content: "", createdAt: base, updatedAt: base)
        note.inkData = Data([1, 2, 3, 4, 5])
        note.handwritingPageCount = 1
        a.state.notes = ["custom:ink": note]
        for i in 0..<3 {
            try a.sync(with: b, now: base.addingTimeInterval(Double(i * 2 + 1)))
            try b.sync(with: a, now: base.addingTimeInterval(Double(i * 2 + 2)))
        }
        XCTAssertEqual(a.state.notes?["custom:ink"]?.inkData, Data([1, 2, 3, 4, 5]))
        XCTAssertEqual(a.state.notes?["custom:ink"], b.state.notes?["custom:ink"])
    }

    func testLocalEntryCounterIsIsolatedPerDomainAndPersists() throws {
        let suite = "SyncConvergenceTests-clocks-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            XCTFail("无法创建测试 UserDefaults")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        let deviceID = UUID()
        let clock = SyncRevisionClock(defaults: defaults, deviceID: deviceID, deviceName: "Test")
        clock.observe(SyncRevision(counter: 500, deviceID: UUID()))

        // 其它域或远端观察值不应抬高本域基线：notes 拿到 11，words 仍从自身 5 递增到 6
        let notes = try clock.nextLocalEntryRevision(domain: SyncDomain.noteFields.rawValue, baseline: 10)
        let words = try clock.nextLocalEntryRevision(domain: SyncDomain.wordStateFields.rawValue, baseline: 5)
        XCTAssertEqual(notes.counter, 11)
        XCTAssertEqual(words.counter, 6)
        clock.persistCounter()

        let restored = SyncRevisionClock(defaults: defaults, deviceID: deviceID, deviceName: "Test")
        let nextWords = try restored.nextLocalEntryRevision(domain: SyncDomain.wordStateFields.rawValue, baseline: 5)
        XCTAssertEqual(nextWords.counter, 7)
        let nextNotes = try restored.nextLocalEntryRevision(domain: SyncDomain.noteFields.rawValue, baseline: 0)
        XCTAssertEqual(nextNotes.counter, 12)
    }

    func testAggregatedStudyLogPlanKeysAreDeterministicallySorted() {
        let day = "2026-12-31"
        let firstID = UUID()
        let secondID = UUID()
        var first = StudyDayRecord()
        first.wordCheckedPlanKeys = ["standard:N3", "standard:N1"]
        first.grammarCheckedPlanKeys = ["grammar:N2", "grammar:N1"]
        var second = StudyDayRecord()
        second.wordCheckedPlanKeys = ["standard:N2", "standard:N1"]
        second.grammarCheckedPlanKeys = ["grammar:N2"]

        let forward = StudyLogContributionCodec.aggregated([
            StudyLogContributionCodec.key(day: day, deviceID: firstID): first,
            StudyLogContributionCodec.key(day: day, deviceID: secondID): second
        ])
        let reversed = StudyLogContributionCodec.aggregated([
            StudyLogContributionCodec.key(day: day, deviceID: secondID): second,
            StudyLogContributionCodec.key(day: day, deviceID: firstID): first
        ])

        XCTAssertEqual(forward[day]?.wordCheckedPlanKeys, ["standard:N1", "standard:N2", "standard:N3"])
        XCTAssertEqual(forward[day]?.grammarCheckedPlanKeys, ["grammar:N1", "grammar:N2"])
        XCTAssertEqual(forward, reversed)
    }

    func testAggregatedStudyLogPreservesUnsetExerciseFields() {
        let day = "2026-12-31"
        var record = StudyDayRecord()
        record.learned = 3

        let result = StudyLogContributionCodec.aggregated([
            StudyLogContributionCodec.key(day: day, deviceID: UUID()): record
        ])

        XCTAssertEqual(result[day]?.learned, 3)
        XCTAssertNil(result[day]?.exerciseTotal)
        XCTAssertNil(result[day]?.exerciseCorrect)
    }

    func testAggregatedStudyLogSumsExerciseFieldsAndCountsActivity() {
        let day = "2026-12-31"
        var first = StudyDayRecord()
        first.exerciseTotal = 2
        first.exerciseCorrect = 1
        var second = StudyDayRecord()
        second.exerciseTotal = 3
        second.exerciseCorrect = 2

        let result = StudyLogContributionCodec.aggregated([
            StudyLogContributionCodec.key(day: day, deviceID: UUID()): first,
            StudyLogContributionCodec.key(day: day, deviceID: UUID()): second
        ])

        XCTAssertEqual(result[day]?.exerciseTotal, 5)
        XCTAssertEqual(result[day]?.exerciseCorrect, 3)
        XCTAssertTrue(first.hasActivity)
    }

    func testConcurrentDeleteWinsAndPreservesEditedNoteAsConflictCopy() throws {
        let a = makeDevice("DELA")
        let b = makeDevice("DELB")
        let base = Date(timeIntervalSince1970: 5_000)
        let key = "custom:delete-edit"
        let original = UserNote(content: "base", createdAt: base, updatedAt: base)
        a.state.notes = [key: original]
        b.state.notes = [key: original]
        for i in 0..<2 {
            try a.sync(with: b, now: base.addingTimeInterval(Double(i * 4 + 1)))
            try b.sync(with: a, now: base.addingTimeInterval(Double(i * 4 + 2)))
        }

        // B 离线编辑正文，编辑时间较早；A 稍后才删除并发布墓碑。
        var edited = try XCTUnwrap(b.state.notes?[key])
        edited.content = "B edited"
        edited.updatedAt = base.addingTimeInterval(20)
        edited.markSyncFieldsEdited([.content, .updatedAt], at: base.addingTimeInterval(20))
        b.state.notes = [key: edited]
        a.state.notes = [:]
        try a.sync(with: b, now: base.addingTimeInterval(30))

        // B 与 A 同步：删除墓碑胜出，B 的编辑内容另存为冲突副本。
        try b.sync(with: a, now: base.addingTimeInterval(31))
        XCTAssertNil(b.state.notes?[key])
        XCTAssertEqual(b.state.notes?.count, 1)
        let copy = try XCTUnwrap(b.state.notes?.values.first)
        XCTAssertEqual(copy.content, "B edited")
        XCTAssertTrue(copy.title?.contains("冲突副本") == true)

        // A 再同步拿到冲突副本，继续同步不重复生成。
        try a.sync(with: b, now: base.addingTimeInterval(32))
        try b.sync(with: a, now: base.addingTimeInterval(33))
        XCTAssertNil(a.state.notes?[key])
        XCTAssertEqual(a.state.notes?.count, 1)
        XCTAssertEqual(a.state.notes, b.state.notes)
    }

    func testConcurrentDeleteLosingToNewerEditRestoresNoteWithoutConflictCopy() throws {
        let a = makeDevice("RSTA")
        let b = makeDevice("RSTB")
        let base = Date(timeIntervalSince1970: 5_200)
        let key = "custom:delete-loses"
        let original = UserNote(content: "base", createdAt: base, updatedAt: base)
        a.state.notes = [key: original]
        b.state.notes = [key: original]
        for i in 0..<2 {
            try a.sync(with: b, now: base.addingTimeInterval(Double(i * 4 + 1)))
            try b.sync(with: a, now: base.addingTimeInterval(Double(i * 4 + 2)))
        }

        // A 先删除并发布墓碑；B 离线较晚编辑后同步，编辑应胜出且不生成副本。
        a.state.notes = [:]
        try a.sync(with: b, now: base.addingTimeInterval(30))

        var edited = try XCTUnwrap(b.state.notes?[key])
        edited.content = "B newer"
        edited.updatedAt = base.addingTimeInterval(40)
        edited.markSyncFieldsEdited([.content, .updatedAt], at: base.addingTimeInterval(40))
        b.state.notes = [key: edited]
        try b.sync(with: a, now: base.addingTimeInterval(41))
        XCTAssertEqual(b.state.notes?[key]?.content, "B newer")
        XCTAssertEqual(b.state.notes?.count, 1)

        try a.sync(with: b, now: base.addingTimeInterval(42))
        XCTAssertEqual(a.state.notes?[key]?.content, "B newer")
        XCTAssertEqual(a.state.notes?.count, 1)
        XCTAssertEqual(a.state.notes, b.state.notes)
    }

    func testConflictLoserIdentityMatchesAcrossCopiedRecordsAndKeepsNoteScope() throws {
        let localID = UUID()
        let authorID = UUID()
        let copierID = UUID()
        let remoteRevision = SyncRevision(counter: 5, deviceID: authorID)
        let known = [
            "field": KnownEntry(
                digest: SyncDigest.hash("base"),
                revision: SyncRevision(counter: 4, deviceID: localID),
                editedAt: Date(timeIntervalSince1970: 10)
            )
        ]
        var payload = SyncedMap<String>()
        payload.entries["field"] = SyncedEntry(
            value: "remote",
            revision: remoteRevision,
            editedAt: Date(timeIntervalSince1970: 20)
        )
        let authorRecord = SyncRecord(
            revision: remoteRevision,
            deviceName: "Author Device",
            payload: payload
        )
        let copiedRecord = SyncRecord(
            revision: SyncRevision(counter: 9, deviceID: copierID),
            deviceName: "Copied Device",
            payload: payload
        )

        func conflict(for records: [SyncRecord<SyncedMap<String>>], suite: String) throws -> CollectionConflict {
            let suiteName = "SyncConvergenceTests-\(suite)-\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
            addTeardownBlock {
                defaults.removePersistentDomain(forName: suiteName)
            }
            let clock = SyncRevisionClock(defaults: defaults, deviceID: localID, deviceName: "Local Device")
            let result = try SyncMergeEngine.mergeCollection(
                domain: .wordStateFields,
                localItems: ["field": "local"],
                known: known,
                records: records,
                clock: clock,
                editedAt: { _, _ in Date(timeIntervalSince1970: 100) },
                trackConflicts: true
            )
            return try XCTUnwrap(result.conflicts.first)
        }

        let direct = try conflict(for: [authorRecord], suite: "conflict-direct")
        let copied = try conflict(for: [copiedRecord], suite: "conflict-copied")

        XCTAssertEqual(direct.loserDeviceID, authorID)
        XCTAssertEqual(copied.loserDeviceID, authorID)
        XCTAssertEqual(direct.loserDeviceName, "Author Device")
        // 只有复制记录时拿不到作者设备名，退回实际读到条目的设备名，但副本键仍按作者设备保持一致。
        XCTAssertEqual(copied.loserDeviceName, "Copied Device")
        XCTAssertTrue(direct.localWins)
        XCTAssertEqual(direct.fallbackRecordID, authorID)
        XCTAssertEqual(copied.fallbackRecordID, copierID)

        let fields: [String: JSONValue] = ["field": .string("remote")]
        let directKey = NoteSyncCodec.conflictCopyKey(
            noteKey: "word:w1:conflict-existing",
            loserDeviceID: direct.loserDeviceID,
            fields: fields
        )
        let copiedKey = NoteSyncCodec.conflictCopyKey(
            noteKey: "word:w1:conflict-existing",
            loserDeviceID: copied.loserDeviceID,
            fields: fields
        )
        XCTAssertEqual(directKey, copiedKey)
        XCTAssertTrue(directKey.hasPrefix("word:w1:conflict-"))
        XCTAssertEqual(NoteKey.baseKey("exam:2025-12-N1:q1:conflict-abc"), "exam:2025-12-N1:q1")
        XCTAssertEqual(NoteKey.baseKey(directKey), "word:w1")
    }

    func testMalformedLargeNumbersDecodeSafelyWithoutCrashing() throws {
        let hardnessKey = WordStateSyncCodec.fieldKey(stateID: "w1", field: .hardness)
        XCTAssertEqual(WordStateSyncCodec.states(from: [hardnessKey: .double(1e300)]), [:])
        let grammarHardnessKey = GrammarStateSyncCodec.fieldKey(grammarID: "g1", field: .hardness)
        XCTAssertEqual(GrammarStateSyncCodec.states(from: [grammarHardnessKey: .double(1e300)]), [:])

        let items: [String: JSONValue] = [
            NoteSyncCodec.fieldKey(noteKey: "custom:bad", field: .content): .string("text"),
            NoteSyncCodec.fieldKey(noteKey: "custom:bad", field: .createdAt): .double(1000),
            NoteSyncCodec.fieldKey(noteKey: "custom:bad", field: .updatedAt): .double(1000),
            NoteSyncCodec.fieldKey(noteKey: "custom:bad", field: .ink): .object([
                "data": .string(Data([1, 2, 3]).base64EncodedString()),
                "pageCount": .double(1e300),
                "pageHeight": .double(1e300)
            ]),
            NoteSyncCodec.fieldKey(noteKey: "custom:bad", field: .ocrResult): .object([
                "version": .double(1e300),
                "updatedAt": .double(1e300)
            ])
        ]
        let note = try XCTUnwrap(NoteSyncCodec.notes(from: items, now: Date(timeIntervalSince1970: 2000))["custom:bad"])
        XCTAssertEqual(note.content, "text")
        XCTAssertNil(note.handwritingPageCount)
        XCTAssertNil(note.handwritingPageHeight)
        XCTAssertNil(note.handwritingOCRVersion)
        XCTAssertNil(note.handwritingOCRUpdatedAt)
    }

}
