import Foundation
import CryptoKit

// MARK: - Logical revisions

/// 逻辑版本：计数器 + 设备 ID，不依赖各设备系统时钟。
struct SyncRevision: Codable, Comparable, Hashable {
    let counter: UInt64
    let deviceID: UUID

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.counter == rhs.counter
            ? lhs.deviceID.uuidString < rhs.deviceID.uuidString
            : lhs.counter < rhs.counter
    }
}

/// 每台设备自己的领域文件信封；每台设备只写自己的目录，不直接改其它设备的文件。
struct SyncRecord<Payload: Codable>: Codable, Identifiable {
    let schemaVersion: Int
    let revision: SyncRevision
    let deviceName: String
    let updatedAt: Date
    let payload: Payload?

    var id: UUID { revision.deviceID }

    init(revision: SyncRevision, deviceName: String, updatedAt: Date = Date(), payload: Payload?) {
        schemaVersion = 1
        self.revision = revision
        self.deviceName = deviceName
        self.updatedAt = updatedAt
        self.payload = payload
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, revision, deviceName, updatedAt, payload
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion <= 1 else {
            throw SyncFileError.corrupt("同步文件版本较新，请先更新 App。")
        }
        revision = try c.decode(SyncRevision.self, forKey: .revision)
        deviceName = try c.decode(String.self, forKey: .deviceName)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        payload = try c.decodeIfPresent(Payload.self, forKey: .payload)
    }
}

enum SyncFileError: LocalizedError {
    case corrupt(String)

    var errorDescription: String? {
        switch self {
        case .corrupt(let message): return message
        }
    }
}

// MARK: - Clock

/// 全局逻辑时钟：所有域共用一个 counter，观察远端后在本机编辑时取更大版本。
final class SyncRevisionClock {
    let deviceID: UUID
    let deviceName: String
    private let defaults: UserDefaults
    private var counter: UInt64
    private var lastPersistedCounter: UInt64
    /// 各域本机曾分配给「条目」的最大版本号；不受 observe(远端) 抬高影响，只在本机发布新条目版本时递增并持久化。
    /// 按域隔离：其它域的本地编辑不能抬高本域离线旧编辑的版本号，否则会让旧编辑反超远端较新修改。
    /// 这样即使本机 known 元数据因故回退，也不会复用同一个 (counter, deviceID) 发布不同内容。
    private var localEntryCounters: [String: UInt64]
    private var lastPersistedEntryCounters: [String: UInt64]
    private static let counterKey = "sync.clockCounter"
    private static let entryCountersKey = "sync.localEntryCounters"

    init(defaults: UserDefaults = .standard, deviceID: UUID, deviceName: String) {
        self.defaults = defaults
        self.deviceID = deviceID
        self.deviceName = deviceName
        let stored = (defaults.object(forKey: Self.counterKey) as? NSNumber)?.uint64Value ?? 0
        counter = stored
        lastPersistedCounter = stored
        var storedEntries: [String: UInt64] = [:]
        if let raw = defaults.dictionary(forKey: Self.entryCountersKey) {
            for (domain, value) in raw {
                if let number = value as? NSNumber {
                    storedEntries[domain] = number.uint64Value
                }
            }
        }
        localEntryCounters = storedEntries
        lastPersistedEntryCounters = storedEntries
    }

    func observe(_ incoming: UInt64) {
        counter = max(counter, incoming)
    }

    func observe(_ revision: SyncRevision) {
        observe(revision.counter)
    }

    func nextRevision() throws -> SyncRevision {
        let (next, overflow) = counter.addingReportingOverflow(1)
        guard !overflow else { throw SyncFileError.corrupt("同步版本号异常。") }
        counter = next
        return SyncRevision(counter: next, deviceID: deviceID)
    }

    /// 为本域新编辑的条目分配版本：不低于本域 known 基线，也不低于本机在该域历史发布过的条目版本。
    /// 不借用 observe 得到的远端高版本或其它域的本地编辑计数，避免把离线旧编辑抬高到远端较新修改之上。
    func nextLocalEntryRevision(domain: String, baseline: UInt64) throws -> SyncRevision {
        let floor = max(localEntryCounters[domain] ?? 0, baseline)
        let (next, overflow) = floor.addingReportingOverflow(1)
        guard !overflow else { throw SyncFileError.corrupt("同步版本号异常。") }
        localEntryCounters[domain] = next
        counter = max(counter, next)
        return SyncRevision(counter: next, deviceID: deviceID)
    }

    func makeRecord<T: Codable>(_ payload: T?) throws -> SyncRecord<T> {
        let revision = try nextRevision()
        return SyncRecord(revision: revision, deviceName: deviceName, payload: payload)
    }

    func persistCounter() {
        if counter != lastPersistedCounter {
            defaults.set(NSNumber(value: counter), forKey: Self.counterKey)
            lastPersistedCounter = counter
        }
        if localEntryCounters != lastPersistedEntryCounters {
            defaults.set(localEntryCounters.mapValues { NSNumber(value: $0) }, forKey: Self.entryCountersKey)
            lastPersistedEntryCounters = localEntryCounters
        }
    }
}

// MARK: - Known state & digests

/// 本机对某一条目上次同步时的摘要与版本；digest == nil 表示删除墓碑。
/// deletedAt 记录墓碑创建时间，用于按时间回收长期保留的墓碑。
struct KnownEntry: Codable, Equatable {
    var digest: String?
    var revision: SyncRevision
    var deletedAt: Date? = nil
    /// 实际编辑时间，仅在逻辑版本计数器相同时用于冲突裁决。
    var editedAt: Date? = nil
}

struct SyncKnownMeta: Codable, Equatable {
    var preferences: [String: KnownEntry] = [:]
    /// key 为 SyncDomain.rawValue。
    var collections: [String: [String: KnownEntry]] = [:]

    init() {}

    var isEmpty: Bool {
        preferences.isEmpty && collections.values.allSatisfy(\.isEmpty)
    }

    func known(for domain: SyncDomain) -> [String: KnownEntry] {
        collections[domain.rawValue] ?? [:]
    }

    mutating func setKnown(_ map: [String: KnownEntry], for domain: SyncDomain) {
        if map.isEmpty {
            collections.removeValue(forKey: domain.rawValue)
        } else {
            collections[domain.rawValue] = map
        }
    }
}

/// 条目信封；value == nil 为删除墓碑。
struct SyncedEntry<Value: Codable & Equatable>: Codable, Equatable {
    let value: Value?
    let revision: SyncRevision
    /// 墓碑创建时间（仅 value == nil 时有意义）；随条目一起传播，便于各设备按同一时间点回收。
    var deletedAt: Date? = nil
    /// 实际编辑时间，仅在逻辑版本计数器相同时用于冲突裁决。
    var editedAt: Date? = nil

    init(value: Value?, revision: SyncRevision, deletedAt: Date? = nil, editedAt: Date? = nil) {
        self.value = value
        self.revision = revision
        self.deletedAt = deletedAt
        self.editedAt = editedAt
    }
}

/// 练习作答同步条目：按「试卷 + 题目」逐题合并，避免同卷不同题的跨设备作答互相覆盖。
struct SyncedExamAnswer: Codable, Equatable {
    let examID: String
    let questionID: String
    let option: Int

    var key: String { "\(examID)\u{1F}\(questionID)" }
}

/// 一台设备对一个集合域的视图：每个条目自带最后一次编辑的版本。
struct SyncedMap<Value: Codable & Equatable>: Codable, Equatable {
    var entries: [String: SyncedEntry<Value>] = [:]
}

enum SyncDigest {
    static func hash<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(value)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Preferences JSON values

enum JSONValue: Codable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Int.self) { self = .int(v); return }
        if let v = try? c.decode(Double.self) { self = .double(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([JSONValue].self) { self = .array(v); return }
        if let v = try? c.decode([String: JSONValue].self) { self = .object(v); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "不支持的 JSON 值")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}

enum SyncSettingsCodec {
    /// 与设备本地配置隔离的出厂默认值，避免导入/合并缺省字段时被 UserDefaults.standard 当前值污染。
    static let defaultSnapshot: AppSettingsSnapshot = {
        let suite = "NihonList.SyncSettingsDefaults-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            return AppSettings(defaults: .standard).snapshot
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        return AppSettings(defaults: defaults).snapshot
    }()

    private static let defaultFields: [String: JSONValue] = SyncSettingsCodec.encodeFields(defaultSnapshot)

    private static func encodeFields(_ settings: AppSettingsSnapshot) -> [String: JSONValue] {
        guard let data = try? JSONEncoder().encode(settings),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .object(let fields) = value else { return [:] }
        return fields
    }

    /// 仅发布与出厂默认值不同的字段：云端缺少某字段表示沿用默认值，本机显式设置才不会被远端默认值覆盖；
    /// 字段恢复默认值时由合并逻辑生成删除墓碑。
    static func settingsFields(_ settings: AppSettingsSnapshot) -> [String: JSONValue] {
        encodeFields(settings).filter { key, value in
            defaultFields[key] != value
        }
    }

    static func settings(fromFields fields: [String: JSONValue]) -> AppSettingsSnapshot {
        var merged = defaultFields
        for (key, value) in fields { merged[key] = value }
        guard let data = try? JSONEncoder().encode(JSONValue.object(merged)),
              let settings = try? JSONDecoder().decode(AppSettingsSnapshot.self, from: data) else {
            return defaultSnapshot
        }
        return settings
    }
}

// MARK: - Note field codec

/// 笔记同步字段：标题、正文等独立合并；墨迹、OCR 结果与稳定基线各自打包成原子字段，
/// 避免墨迹与识别结果交叉组合，也避免任何字段更新携带旧标题覆盖远端新标题。
enum NoteSyncField: String, CaseIterable {
    case content
    case createdAt
    case updatedAt
    case ink
    case title
    case tags
    case isPinned
    case paperStyle
    case paperDensity
    case ocrResult
    case ocrBaseline
    case ocrUserCorrected
}

enum NoteSyncCodec {
    private static let fieldSeparator = "\u{1F}"
    /// 手写逻辑页高的合理上限（点）。典型值约 1024pt，留足大屏余量同时拦住 1e300 这类畸形数。
    private static let maxValidPageHeight: Double = 100_000

    static func fieldKey(noteKey: String, field: NoteSyncField) -> String {
        noteKey + fieldSeparator + field.rawValue
    }

    static func splitKey(_ key: String) -> (noteKey: String, field: NoteSyncField)? {
        guard let range = key.range(of: fieldSeparator, options: .backwards),
              let field = NoteSyncField(rawValue: String(key[range.upperBound...])) else {
            return nil
        }
        return (String(key[..<range.lowerBound]), field)
    }

    /// 冲突副本使用确定性键：同一个败出版本在多台设备并发生成时落到同一条目，不会产生重复副本。
    static func conflictCopyKey(noteKey: String, loserDeviceID: UUID, fields: [String: JSONValue]) -> String {
        let baseKey = NoteKey.baseKey(noteKey)
        let seed = baseKey + fieldSeparator + loserDeviceID.uuidString + fieldSeparator + SyncDigest.hash(fields)
        return NoteKey.conflictCopyKey(for: baseKey, hash: String(SyncDigest.hash(seed).prefix(24)))
    }

    /// 将本地笔记拆成「笔记键 + 字段」条目，并给出各字段对应的实际编辑时间。
    static func items(for notes: [String: UserNote]) -> (items: [String: JSONValue], editedAt: [String: Date]) {
        var items: [String: JSONValue] = [:]
        var editedAt: [String: Date] = [:]
        for (noteKey, note) in notes {
            let fields = encode(note)
            for field in NoteSyncField.allCases {
                let key = fieldKey(noteKey: noteKey, field: field)
                items[key] = fields[field] ?? .null
                editedAt[key] = timestamp(for: field, in: note)
            }
        }
        return (items, editedAt)
    }

    static func notes(from items: [String: JSONValue], now: Date = Date()) -> [String: UserNote] {
        notesAndReconciliation(from: items, now: now).notes
    }

    /// 组装笔记并校验墨迹与 OCR 结果的一致性；reconciled 表示有 OCR 被判定为过期并清除。
    /// `now` 由调用方传入，确保同一份输入在同一轮同步中得到确定的结果。
    static func notesAndReconciliation(from items: [String: JSONValue], now: Date = Date()) -> (
        notes: [String: UserNote],
        reconciled: Bool
    ) {
        var grouped: [String: [NoteSyncField: JSONValue]] = [:]
        for (key, value) in items {
            guard let parsed = splitKey(key) else { continue }
            grouped[parsed.noteKey, default: [:]][parsed.field] = value
        }
        var result: [String: UserNote] = [:]
        var reconciled = false
        for (noteKey, fields) in grouped {
            guard let decoded = decode(fields, now: now) else { continue }
            result[noteKey] = decoded.note
            if decoded.reconciled { reconciled = true }
        }
        return (result, reconciled)
    }

    /// 把本机已知的字段编辑时间带回状态里的笔记，保证后续只改一个字段时其它字段仍保留原时间。
    static func attachFieldEditedAt(from known: [String: KnownEntry], to notes: inout [String: UserNote]) {
        for (key, entry) in known {
            guard let parsed = splitKey(key), let editedAt = entry.editedAt,
                  var note = notes[parsed.noteKey] else { continue }
            var map = note.syncFieldEditedAt ?? [:]
            map[parsed.field.rawValue] = editedAt
            note.syncFieldEditedAt = map
            notes[parsed.noteKey] = note
        }
    }

    private static func timestamp(for field: NoteSyncField, in note: UserNote) -> Date {
        if let explicit = note.syncFieldEditedAt?[field.rawValue] {
            return explicit
        }
        if field == .createdAt { return note.createdAt }
        if field == .ocrResult || field == .ocrBaseline || field == .ocrUserCorrected {
            return note.handwritingOCRUpdatedAt ?? note.updatedAt
        }
        return note.updatedAt
    }

    private static func encode(_ note: UserNote) -> [NoteSyncField: JSONValue] {
        [
            .content: .string(note.content),
            .createdAt: dateValue(note.createdAt),
            .updatedAt: dateValue(note.updatedAt),
            .ink: encodeInk(note),
            .title: note.title.map(JSONValue.string) ?? .null,
            .tags: note.tags.map { .array($0.map(JSONValue.string)) } ?? .null,
            .isPinned: note.isPinned.map(JSONValue.bool) ?? .null,
            .paperStyle: note.paperStyle.map { .string($0.rawValue) } ?? .null,
            .paperDensity: note.paperDensity.map { .string($0.rawValue) } ?? .null,
            .ocrResult: encodeOCRResult(note),
            .ocrBaseline: encodeOCRBaseline(note),
            .ocrUserCorrected: note.handwritingOCRUserCorrected.map(JSONValue.bool) ?? .null,
        ]
    }

    private static func encodeInk(_ note: UserNote) -> JSONValue {
        .object([
            "data": note.inkData.flatMap { $0.isEmpty ? nil : $0 }.map { .string($0.base64EncodedString()) } ?? .null,
            "pageCount": note.handwritingPageCount.map { .int($0) } ?? .null,
            "pageHeight": note.handwritingPageHeight.map { .double($0) } ?? .null,
        ])
    }

    private static func encodeOCRResult(_ note: UserNote) -> JSONValue {
        let hasResult = note.handwritingOCRText != nil
            || note.handwritingOCRIndexText != nil
            || note.handwritingOCRLines != nil
            || note.handwritingOCRInkHash != nil
            || note.handwritingOCRStrokeIDs != nil
            || note.handwritingOCRVersion != nil
            || note.handwritingOCRUpdatedAt != nil
        guard hasResult else { return .null }
        return .object([
            "text": note.handwritingOCRText.map(JSONValue.string) ?? .null,
            "indexText": note.handwritingOCRIndexText.map(JSONValue.string) ?? .null,
            "lines": encodedJSON(note.handwritingOCRLines),
            "inkHash": note.handwritingOCRInkHash.map(JSONValue.string) ?? .null,
            "strokeIDs": note.handwritingOCRStrokeIDs.map { .array($0.map(JSONValue.string)) } ?? .null,
            "version": note.handwritingOCRVersion.map { .int($0) } ?? .null,
            "updatedAt": dateValue(note.handwritingOCRUpdatedAt),
        ])
    }

    private static func encodeOCRBaseline(_ note: UserNote) -> JSONValue {
        let hasBaseline = note.handwritingOCRBaselineText != nil
            || note.handwritingOCRBaselineLines != nil
            || note.handwritingOCRBaselineStrokeIDs != nil
            || note.handwritingOCRBaselineVersion != nil
        guard hasBaseline else { return .null }
        return .object([
            "text": note.handwritingOCRBaselineText.map(JSONValue.string) ?? .null,
            "lines": encodedJSON(note.handwritingOCRBaselineLines),
            "strokeIDs": note.handwritingOCRBaselineStrokeIDs.map { .array($0.map(JSONValue.string)) } ?? .null,
            "version": note.handwritingOCRBaselineVersion.map { .int($0) } ?? .null,
        ])
    }

    private static func decode(_ fields: [NoteSyncField: JSONValue], now: Date) -> (note: UserNote, reconciled: Bool)? {
        guard fields[.content] != nil else { return nil }
        let content = string(fields[.content]) ?? ""
        let updatedAt = date(fields[.updatedAt]) ?? Date(timeIntervalSince1970: 0)
        let createdAt = date(fields[.createdAt]) ?? updatedAt
        var note = UserNote(content: content, createdAt: createdAt, updatedAt: updatedAt)

        let ink = object(fields[.ink])
        note.inkData = inkData(ink?["data"])
        note.handwritingPageCount = integer(ink?["pageCount"])
        note.handwritingPageHeight = pageHeight(ink?["pageHeight"])

        note.title = string(fields[.title])
        note.tags = stringArray(fields[.tags])
        if let pinned = boolean(fields[.isPinned]) {
            note.isPinned = pinned ? true : nil
        }
        note.paperStyle = string(fields[.paperStyle]).flatMap(NotePaperStyle.init(rawValue:))
        note.paperDensity = string(fields[.paperDensity]).flatMap(NotePaperDensity.init(rawValue:))

        if let ocr = object(fields[.ocrResult]) {
            note.handwritingOCRText = string(ocr["text"])
            note.handwritingOCRIndexText = string(ocr["indexText"])
            note.handwritingOCRLines = decodedJSON(ocr["lines"], as: [NoteHandwritingLine].self)
            note.handwritingOCRInkHash = string(ocr["inkHash"])
            note.handwritingOCRStrokeIDs = stringArray(ocr["strokeIDs"])
            note.handwritingOCRVersion = integer(ocr["version"])
            note.handwritingOCRUpdatedAt = date(ocr["updatedAt"])
        }
        if let baseline = object(fields[.ocrBaseline]) {
            note.handwritingOCRBaselineText = string(baseline["text"])
            note.handwritingOCRBaselineLines = decodedJSON(baseline["lines"], as: [NoteHandwritingLine].self)
            note.handwritingOCRBaselineStrokeIDs = stringArray(baseline["strokeIDs"])
            note.handwritingOCRBaselineVersion = integer(baseline["version"])
        }
        if let corrected = boolean(fields[.ocrUserCorrected]) {
            note.handwritingOCRUserCorrected = corrected ? true : nil
        }

        let hasOCRResult = note.handwritingOCRText != nil
            || note.handwritingOCRIndexText != nil
            || note.handwritingOCRLines != nil
            || note.handwritingOCRInkHash != nil
            || note.handwritingOCRStrokeIDs != nil
            || note.handwritingOCRVersion != nil
            || note.handwritingOCRUpdatedAt != nil
        var reconciled = false
        if hasOCRResult {
            let actualHash = HandwritingOCRService.inkHash(for: note.inkData ?? Data())
            if !note.hasInk || note.handwritingOCRInkHash != actualHash {
                note.clearHandwritingOCR()
                note.markSyncFieldsEdited([.ocrResult, .ocrBaseline, .ocrUserCorrected], at: now)
                reconciled = true
            }
        }
        return (note, reconciled)
    }

    private static func dateValue(_ date: Date?) -> JSONValue {
        date.map { .double($0.timeIntervalSince1970) } ?? .null
    }

    private static func encodedJSON<T: Encodable>(_ value: T?) -> JSONValue {
        guard let value,
              let data = try? JSONEncoder().encode(value),
              let json = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return .null
        }
        return json
    }

    private static func decodedJSON<T: Decodable>(_ value: JSONValue?, as type: T.Type) -> T? {
        guard let value, value != .null,
              let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func object(_ value: JSONValue?) -> [String: JSONValue]? {
        guard case .object(let fields)? = value else { return nil }
        return fields
    }

    private static func string(_ value: JSONValue?) -> String? {
        guard case .string(let text)? = value else { return nil }
        return text
    }

    private static func boolean(_ value: JSONValue?) -> Bool? {
        guard case .bool(let flag)? = value else { return nil }
        return flag
    }

    private static func integer(_ value: JSONValue?) -> Int? {
        switch value {
        case .int(let number)?: return number
        case .double(let number)?: return Int(exactly: number)
        default: return nil
        }
    }

    private static func double(_ value: JSONValue?) -> Double? {
        switch value {
        case .double(let number)?: return number.isFinite ? number : nil
        case .int(let number)?: return Double(number)
        default: return nil
        }
    }

    private static func pageHeight(_ value: JSONValue?) -> Double? {
        guard let height = double(value), height > 1, height <= maxValidPageHeight else { return nil }
        return height
    }

    private static func date(_ value: JSONValue?) -> Date? {
        double(value).map { Date(timeIntervalSince1970: $0) }
    }

    private static func stringArray(_ value: JSONValue?) -> [String]? {
        guard case .array(let values)? = value else { return nil }
        return values.compactMap { item in
            guard case .string(let text) = item else { return nil }
            return text
        }
    }

    private static func inkData(_ value: JSONValue?) -> Data? {
        guard let encoded = string(value),
              let data = Data(base64Encoded: encoded),
              !data.isEmpty else { return nil }
        return data
    }
}

// MARK: - Word / grammar state field codecs

/// 新字段同步用的 JSON 值读写辅助。
private enum SyncFieldJSON {
    static func string(_ value: JSONValue?) -> String? {
        guard case .string(let text)? = value else { return nil }
        return text
    }

    static func bool(_ value: JSONValue?) -> Bool? {
        guard case .bool(let flag)? = value else { return nil }
        return flag
    }

    static func int(_ value: JSONValue?) -> Int? {
        switch value {
        case .int(let number)?: return number
        case .double(let number)?: return Int(exactly: number)
        default: return nil
        }
    }

    static func double(_ value: JSONValue?) -> Double? {
        switch value {
        case .double(let number)?: return number.isFinite ? number : nil
        case .int(let number)?: return Double(number)
        default: return nil
        }
    }

    static func date(_ value: JSONValue?) -> Date? {
        double(value).map { Date(timeIntervalSince1970: $0) }
    }

    static func object(_ value: JSONValue?) -> [String: JSONValue]? {
        guard case .object(let fields)? = value else { return nil }
        return fields
    }

    static func encode<T: Encodable>(_ value: T) -> JSONValue? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(JSONValue.self, from: data)
    }

    static func decode<T: Decodable>(_ value: JSONValue?, as type: T.Type) -> T? {
        guard let value, value != .null,
              let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

/// 单词状态按字段合并：自定义释义、收藏时间与不熟次数互不覆盖。
enum WordStateSyncField: String, CaseIterable {
    case hardness
    case starredAt
    case meaningOverride
}

enum WordStateSyncCodec {
    private static let separator = "\u{1F}"

    static func fieldKey(stateID: String, field: WordStateSyncField) -> String {
        stateID + separator + field.rawValue
    }

    static func splitKey(_ key: String) -> (stateID: String, field: WordStateSyncField)? {
        guard let range = key.range(of: separator, options: .backwards),
              let field = WordStateSyncField(rawValue: String(key[range.upperBound...])) else {
            return nil
        }
        return (String(key[..<range.lowerBound]), field)
    }

    static func items(for states: [String: WordState]) -> [String: JSONValue] {
        var items: [String: JSONValue] = [:]
        for (id, state) in states {
            if state.hardness != 0 {
                items[fieldKey(stateID: id, field: .hardness)] = .int(state.hardness)
            }
            if let starredAt = state.starredAt {
                items[fieldKey(stateID: id, field: .starredAt)] = .double(starredAt.timeIntervalSince1970)
            }
            if let override = state.meaningOverride, !override.isEmpty {
                items[fieldKey(stateID: id, field: .meaningOverride)] = .string(override)
            }
        }
        return items
    }

    static func states(from items: [String: JSONValue]) -> [String: WordState] {
        var result: [String: WordState] = [:]
        for (key, value) in items {
            guard let parsed = splitKey(key) else { continue }
            var state = result[parsed.stateID] ?? WordState()
            switch parsed.field {
            case .hardness:
                if let hardness = SyncFieldJSON.int(value) { state.hardness = max(0, hardness) }
            case .starredAt:
                state.starredAt = SyncFieldJSON.date(value)
            case .meaningOverride:
                state.meaningOverride = SyncFieldJSON.string(value)
            }
            result[parsed.stateID] = state
        }
        return result.filter { _, state in
            state.hardness != 0 || state.starredAt != nil || !(state.meaningOverride ?? "").isEmpty
        }
    }
}

/// 语法状态按字段合并：自定义释义、掌握、收藏、不熟次数互不覆盖。
/// 收藏标记与收藏时间打包为一个原子字段，避免出现「已收藏但没有时间」的中间状态。
enum GrammarStateSyncField: String, CaseIterable {
    case mastered
    case starred
    case hardness
    case meaningOverride
}

enum GrammarStateSyncCodec {
    private static let separator = "\u{1F}"

    static func fieldKey(grammarID: String, field: GrammarStateSyncField) -> String {
        grammarID + separator + field.rawValue
    }

    static func splitKey(_ key: String) -> (grammarID: String, field: GrammarStateSyncField)? {
        guard let range = key.range(of: separator, options: .backwards),
              let field = GrammarStateSyncField(rawValue: String(key[range.upperBound...])) else {
            return nil
        }
        return (String(key[..<range.lowerBound]), field)
    }

    static func items(for states: [String: GrammarState]) -> [String: JSONValue] {
        var items: [String: JSONValue] = [:]
        for (id, state) in states {
            if state.mastered {
                items[fieldKey(grammarID: id, field: .mastered)] = .bool(true)
            }
            if state.starred || state.starredAt != nil {
                items[fieldKey(grammarID: id, field: .starred)] = .object([
                    "flag": .bool(state.starred),
                    "at": state.starredAt.map { .double($0.timeIntervalSince1970) } ?? .null,
                ])
            }
            if state.hardness != 0 {
                items[fieldKey(grammarID: id, field: .hardness)] = .int(state.hardness)
            }
            if let override = state.meaningOverride, !override.isEmpty {
                items[fieldKey(grammarID: id, field: .meaningOverride)] = .string(override)
            }
        }
        return items
    }

    static func states(from items: [String: JSONValue]) -> [String: GrammarState] {
        var result: [String: GrammarState] = [:]
        for (key, value) in items {
            guard let parsed = splitKey(key) else { continue }
            var state = result[parsed.grammarID] ?? GrammarState()
            switch parsed.field {
            case .mastered:
                state.mastered = SyncFieldJSON.bool(value) ?? false
            case .starred:
                if let object = SyncFieldJSON.object(value) {
                    let flag = SyncFieldJSON.bool(object["flag"])
                    let at = SyncFieldJSON.date(object["at"])
                    let starred = flag ?? (at != nil)
                    state.starred = starred
                    state.starredAt = starred ? at : nil
                }
            case .hardness:
                if let hardness = SyncFieldJSON.int(value) { state.hardness = max(0, hardness) }
            case .meaningOverride:
                state.meaningOverride = SyncFieldJSON.string(value)
            }
            result[parsed.grammarID] = state
        }
        return result.filter { _, state in
            state.mastered || state.starred || state.starredAt != nil
                || state.hardness != 0 || !(state.meaningOverride ?? "").isEmpty
        }
    }
}

// MARK: - Wrong book field codec

/// 错题本按可变状态拆字段：题目内容、错题身份、收藏状态各自独立合并。
/// 这样一端加入错题、另一端收藏同一题时，两个状态都能保留。
enum WrongBookSyncField: String, CaseIterable {
    case content
    case wrong
    case favorite
}

enum WrongBookSyncCodec {
    private static let separator = "\u{1F}"

    static func fieldKey(entryID: String, field: WrongBookSyncField) -> String {
        entryID + separator + field.rawValue
    }

    static func splitKey(_ key: String) -> (entryID: String, field: WrongBookSyncField)? {
        guard let range = key.range(of: separator, options: .backwards),
              let field = WrongBookSyncField(rawValue: String(key[range.upperBound...])) else {
            return nil
        }
        return (String(key[..<range.lowerBound]), field)
    }

    static func items(for entries: [WrongBookEntry]) -> [String: JSONValue] {
        var items: [String: JSONValue] = [:]
        for entry in entries {
            var payload = entry
            payload.isFavorite = false
            payload.source = ""
            payload.selectedIndex = nil
            if let content = SyncFieldJSON.encode(payload) {
                items[fieldKey(entryID: entry.id, field: .content)] = content
            }
            if entry.source != "收藏" {
                var wrong: [String: JSONValue] = [
                    "source": .string(entry.source),
                ]
                if let selectedIndex = entry.selectedIndex {
                    wrong["selectedIndex"] = .int(selectedIndex)
                }
                items[fieldKey(entryID: entry.id, field: .wrong)] = .object(wrong)
            }
            if entry.isFavorite {
                items[fieldKey(entryID: entry.id, field: .favorite)] = .bool(true)
            }
        }
        return items
    }

    static func entries(from items: [String: JSONValue]) -> [String: WrongBookEntry] {
        var grouped: [String: [WrongBookSyncField: JSONValue]] = [:]
        for (key, value) in items {
            guard let parsed = splitKey(key) else { continue }
            grouped[parsed.entryID, default: [:]][parsed.field] = value
        }
        var result: [String: WrongBookEntry] = [:]
        for (id, fields) in grouped {
            guard let content = fields[.content],
                  var entry = SyncFieldJSON.decode(content, as: WrongBookEntry.self) else { continue }
            let isFavorite = SyncFieldJSON.bool(fields[.favorite]) == true
            let hasWrong = fields[.wrong] != nil
            guard hasWrong || isFavorite else { continue }
            if let wrong = SyncFieldJSON.object(fields[.wrong]) {
                entry.source = SyncFieldJSON.string(wrong["source"]) ?? "考试"
                entry.selectedIndex = SyncFieldJSON.int(wrong["selectedIndex"])
            } else {
                entry.source = "收藏"
                entry.selectedIndex = nil
            }
            entry.isFavorite = isFavorite
            result[id] = entry
        }
        return result
    }
}

// MARK: - Plan item codec

/// 单词 / 语法计划进度按「计划 + 天或词单 + 单个任务或单词」拆条合并，
/// 避免两台设备同一天各自完成不同任务、或同一词单各自标记不同单词时整组覆盖。
enum PlanItemCodec {
    private static let separator = "\u{1F}"

    static func key(planKey: String, section: String, index: String, itemID: String) -> String {
        [planKey, section, index, itemID].joined(separator: separator)
    }

    static func splitKey(_ key: String) -> (planKey: String, section: String, index: String, itemID: String)? {
        let parts = key.components(separatedBy: separator)
        guard parts.count == 4 else { return nil }
        return (parts[0], parts[1], parts[2], parts[3])
    }

    /// `dayDone` 与 `known` 中的每个任务 / 单词都作为独立条目发布，值只表示「存在」。
    static func items(for plans: [String: PlanProgress]) -> [String: JSONValue] {
        var items: [String: JSONValue] = [:]
        for (planKey, progress) in plans {
            for (day, ids) in progress.dayDone {
                for id in Set(ids) {
                    items[key(planKey: planKey, section: "dayDone", index: day, itemID: id)] = .bool(true)
                }
            }
            for (listIndex, ids) in progress.known {
                for id in Set(ids) {
                    items[key(planKey: planKey, section: "known", index: listIndex, itemID: id)] = .bool(true)
                }
            }
        }
        return items
    }

    /// 用元素级合并结果重建每个计划的 `dayDone` 与 `known`；基线数组只用于尽量保留原有展示顺序。
    static func apply(to plans: [String: PlanProgress], items: [String: JSONValue]) -> [String: PlanProgress] {
        var dayDone: [String: [String: Set<String>]] = [:]
        var known: [String: [String: Set<String>]] = [:]
        for (key, _) in items {
            guard let parsed = splitKey(key) else { continue }
            if parsed.section == "dayDone" {
                dayDone[parsed.planKey, default: [:]][parsed.index, default: []].insert(parsed.itemID)
            } else if parsed.section == "known" {
                known[parsed.planKey, default: [:]][parsed.index, default: []].insert(parsed.itemID)
            }
        }
        var result = plans
        for (planKey, var progress) in result {
            progress.dayDone = orderedGroups(dayDone[planKey] ?? [:], baseline: progress.dayDone)
            progress.known = orderedGroups(known[planKey] ?? [:], baseline: progress.known)
            result[planKey] = progress
        }
        return result
    }

    static func grammarItems(for plans: [String: GrammarPlanProgress]) -> [String: JSONValue] {
        var items: [String: JSONValue] = [:]
        for (planKey, progress) in plans {
            for (day, ids) in progress.dayDone {
                for id in Set(ids) {
                    items[key(planKey: planKey, section: "dayDone", index: day, itemID: id)] = .bool(true)
                }
            }
        }
        return items
    }

    static func applyGrammar(to plans: [String: GrammarPlanProgress], items: [String: JSONValue]) -> [String: GrammarPlanProgress] {
        var dayDone: [String: [String: Set<String>]] = [:]
        for (key, _) in items {
            guard let parsed = splitKey(key), parsed.section == "dayDone" else { continue }
            dayDone[parsed.planKey, default: [:]][parsed.index, default: []].insert(parsed.itemID)
        }
        var result = plans
        for (planKey, var progress) in result {
            progress.dayDone = orderedGroups(dayDone[planKey] ?? [:], baseline: progress.dayDone)
            result[planKey] = progress
        }
        return result
    }

    private static func orderedGroups(
        _ merged: [String: Set<String>],
        baseline: [String: [String]]
    ) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for (group, ids) in merged where !ids.isEmpty {
            var ordered = (baseline[group] ?? []).filter { ids.contains($0) }
            let existing = Set(ordered)
            ordered.append(contentsOf: ids.subtracting(existing).sorted())
            result[group] = ordered
        }
        return result
    }
}

// MARK: - Study log / quiz bucket contribution codecs

/// 学习统计按「日期 + 设备」保存各设备自己的累计贡献，同步后按设备求和，
/// 避免两台设备同一天都有学习时整条记录被 LWW 覆盖。
enum StudyLogContributionCodec {
    private static let separator = "\u{1F}"

    static func key(day: String, deviceID: UUID) -> String {
        day + separator + deviceID.uuidString
    }

    static func splitKey(_ key: String) -> (day: String, deviceID: UUID)? {
        guard let range = key.range(of: separator, options: .backwards),
              let deviceID = UUID(uuidString: String(key[range.upperBound...])) else { return nil }
        return (String(key[..<range.lowerBound]), deviceID)
    }

    /// 新版本首次同步时把本机已有统计视为本机贡献，避免本机历史统计直接消失。
    static func localContributions(for state: PersistedState, deviceID: UUID) -> [String: StudyDayRecord] {
        if let existing = state.studyLogContributions {
            return existing
        }
        var seeded: [String: StudyDayRecord] = [:]
        for (day, record) in state.studyLog where hasData(record) {
            seeded[key(day: day, deviceID: deviceID)] = record
        }
        return seeded
    }

    static func aggregated(_ contributions: [String: StudyDayRecord]) -> [String: StudyDayRecord] {
        var result: [String: StudyDayRecord] = [:]
        for (key, record) in contributions {
            guard let parsed = splitKey(key) else { continue }
            var total = result[parsed.day] ?? StudyDayRecord()
            total.learned += record.learned
            total.reviewed += record.reviewed
            total.quizCorrect += record.quizCorrect
            total.quizTotal += record.quizTotal
            total.wordQuizCorrect += record.wordQuizCorrect
            total.wordQuizTotal += record.wordQuizTotal
            total.grammarQuizCorrect += record.grammarQuizCorrect
            total.grammarQuizTotal += record.grammarQuizTotal
            total.grammarLearned += record.grammarLearned
            total.grammarReviewed += record.grammarReviewed
            if total.exerciseTotal != nil || record.exerciseTotal != nil {
                total.exerciseTotal = (total.exerciseTotal ?? 0) + (record.exerciseTotal ?? 0)
            }
            if total.exerciseCorrect != nil || record.exerciseCorrect != nil {
                total.exerciseCorrect = (total.exerciseCorrect ?? 0) + (record.exerciseCorrect ?? 0)
            }
            total.wordCheckedIn = total.wordCheckedIn || record.wordCheckedIn
            total.grammarCheckedIn = total.grammarCheckedIn || record.grammarCheckedIn
            for planKey in record.wordCheckedPlanKeys where !total.wordCheckedPlanKeys.contains(planKey) {
                total.wordCheckedPlanKeys.append(planKey)
            }
            for planKey in record.grammarCheckedPlanKeys where !total.grammarCheckedPlanKeys.contains(planKey) {
                total.grammarCheckedPlanKeys.append(planKey)
            }
            total.planCheckedIn = total.planCheckedIn || record.planCheckedIn
            result[parsed.day] = total
        }
        for (day, var record) in result {
            record.wordCheckedPlanKeys.sort()
            record.grammarCheckedPlanKeys.sort()
            result[day] = record
        }
        return result.filter { _, record in hasData(record) }
    }

    private static func hasData(_ record: StudyDayRecord) -> Bool {
        record.learned != 0 || record.reviewed != 0
            || record.quizCorrect != 0 || record.quizTotal != 0
            || record.wordQuizCorrect != 0 || record.wordQuizTotal != 0
            || record.grammarQuizCorrect != 0 || record.grammarQuizTotal != 0
            || record.grammarLearned != 0 || record.grammarReviewed != 0
            || (record.exerciseTotal ?? 0) != 0 || (record.exerciseCorrect ?? 0) != 0
            || record.wordCheckedIn || record.grammarCheckedIn || record.planCheckedIn
            || !record.wordCheckedPlanKeys.isEmpty || !record.grammarCheckedPlanKeys.isEmpty
    }
}

/// 测试强弱项统计按「统计桶 + 设备」保存各设备累计，合并后求和。
enum QuizBucketContributionCodec {
    private static let separator = "\u{1F}"

    static func key(bucketKey: String, deviceID: UUID) -> String {
        bucketKey + separator + deviceID.uuidString
    }

    static func splitKey(_ key: String) -> (bucketKey: String, deviceID: UUID)? {
        guard let range = key.range(of: separator, options: .backwards),
              let deviceID = UUID(uuidString: String(key[range.upperBound...])) else { return nil }
        return (String(key[..<range.lowerBound]), deviceID)
    }

    static func localContributions(for state: PersistedState, deviceID: UUID) -> [String: QuizBucket] {
        if let existing = state.quizBucketContributions {
            return existing
        }
        var seeded: [String: QuizBucket] = [:]
        for (bucketKey, bucket) in state.quizBuckets ?? [:] where bucket.total != 0 || bucket.correct != 0 {
            seeded[key(bucketKey: bucketKey, deviceID: deviceID)] = bucket
        }
        return seeded
    }

    static func aggregated(_ contributions: [String: QuizBucket]) -> [String: QuizBucket] {
        var result: [String: QuizBucket] = [:]
        for (key, bucket) in contributions {
            guard let parsed = splitKey(key) else { continue }
            var total = result[parsed.bucketKey] ?? QuizBucket()
            total.correct += bucket.correct
            total.total += bucket.total
            result[parsed.bucketKey] = total
        }
        return result.filter { _, bucket in bucket.correct != 0 || bucket.total != 0 }
    }
}

// MARK: - Domain files

/// 从一台设备目录读到的原始领域文件；保留设备目录名用于定位损坏文件。
struct SyncRemoteFile: Equatable, Sendable {
    let deviceID: String
    let data: Data
}

enum SyncDomain: String, CaseIterable {
    case preferences
    // 单词 / 语法状态按字段拆分，避免收藏、自定义释义与练习次数互相覆盖。
    case wordStateFields = "word-state-fields-v1"
    case grammarStateFields = "grammar-state-fields-v1"
    case wordPlans = "word-plans"
    // 计划进度按单个任务 / 单词拆条合并。
    case wordPlanItems = "word-plan-items-v1"
    case grammarPlans = "grammar-plans"
    case grammarPlanItems = "grammar-plan-items-v1"
    // 学习统计与测试统计按「日期 / 统计桶 + 设备」保存贡献，合并后求和。
    case studyLogContributions = "study-log-contributions-v1"
    case aiExplanations = "ai-explanations"
    // 错题本按内容 / 错题身份 / 收藏状态拆字段。
    case wrongBookFields = "wrong-book-fields-v1"
    // 笔记按字段独立合并；墨迹/OCR 使用分组字段结构。
    case noteFields = "note-fields-v2"
    case sentenceAnalyses = "sentence-analyses"
    case examRecords = "exam-records"
    case studySessions = "study-sessions"
    case quizBucketContributions = "quiz-bucket-contributions-v1"
    case examAnswers = "exam-answers"
    case examSessions = "exam-sessions"
    case examSessionAnswers = "exam-session-answers"
    case kanaMistakes = "kana-mistakes"
    case meta

    var fileName: String { rawValue + ".json" }

    /// 由远端文件名（如 `word-state-fields-v1.json`）反查领域；WebDAV 目录列表按文件名匹配领域时使用。
    init?(fileName: String) {
        guard fileName.hasSuffix(".json") else { return nil }
        self.init(rawValue: String(fileName.dropLast(5)))
    }
}

/// 同步文件名与本机已知元数据：与 WebDAV 传输共用。
enum SyncFileStore {
    static let devicesDirectoryName = "Devices"

    static var knownMetaURL: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        return base.appendingPathComponent("NihonList", isDirectory: true).appendingPathComponent("sync-known.json")
    }

    static func loadKnownMeta() -> SyncKnownMeta {
        guard let data = try? Data(contentsOf: knownMetaURL),
              let meta = try? JSONDecoder().decode(SyncKnownMeta.self, from: data) else {
            return SyncKnownMeta()
        }
        return meta
    }

    static func saveKnownMeta(_ meta: SyncKnownMeta) throws {
        let url = knownMetaURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(meta).write(to: url, options: .atomic)
    }
}

// MARK: - Merge results

/// 一次合并中检测到的同字段并发修改：调用方可据此保留败出内容（例如笔记冲突副本）。
struct CollectionConflict {
    let key: String
    let loserDeviceID: UUID
    let loserDeviceName: String
    /// 当远端败出条目被其它设备文件复制时，记录实际读到该条目的设备文件标识，作为重建败出内容的后备来源。
    let fallbackRecordID: UUID?
    let localWins: Bool
}

struct CollectionMergeResult<Value: Codable & Equatable> {
    var items: [String: Value]
    var known: [String: KnownEntry]
    var payload: SyncedMap<Value>
    var needsPublish: Bool
    var localEdits: Bool
    var conflicts: [CollectionConflict] = []
}

struct PreferencesMergeResult {
    var settings: AppSettingsSnapshot
    var known: [String: KnownEntry]
    var payload: SyncedMap<JSONValue>
    var needsPublish: Bool
    var localEdits: Bool
}

enum SyncMergeEngine {
    /// 删除墓碑的保留时长：超过该时间的墓碑在合并时被回收，避免 sync-known 与设备文件随删除操作无限增长。
    /// 远端设备离线超过该时长后重新同步，可能让已删除条目重新出现，因此取值足够长。
    static let tombstoneRetention: TimeInterval = 180 * 24 * 60 * 60

    /// 逻辑版本冲突裁决：先比较逻辑计数器；仅计数器相同再比较实际编辑时间，仍相同才用设备 ID 兜底。
    /// 实际编辑时间只作为同版本的 tie-break，不参与跨版本裁决，避免单台设备系统时钟偏差长期压过逻辑版本。
    static func isNewer<Value: Codable & Equatable>(
        _ candidate: SyncedEntry<Value>,
        than current: SyncedEntry<Value>
    ) -> Bool {
        let candidateTime = candidate.editedAt ?? candidate.deletedAt
        let currentTime = current.editedAt ?? current.deletedAt
        if candidate.revision.counter != current.revision.counter {
            return candidate.revision.counter > current.revision.counter
        }
        if let candidateTime, let currentTime, candidateTime != currentTime {
            return candidateTime > currentTime
        }
        return current.revision < candidate.revision
    }

    /// 集合域：记录本机改动、观察远端版本，按条目 LWW 合并，生成自己的发布视图。
    /// `editedAt` 用于给本机新编辑的条目附上实际编辑时间，在逻辑计数器碰撞时决定胜负。
    ///
    /// 本机改动必须在观察远端版本之前分配逻辑版本：离线期间基于旧版本产生的编辑不能因为同步时
    /// 看到了更高远端计数器，就被抬成比远端更新的版本而反过来覆盖远端较新的编辑。
    static func mergeCollection<Value: Codable & Equatable>(
        domain: SyncDomain,
        localItems: [String: Value],
        known: [String: KnownEntry],
        records: [SyncRecord<SyncedMap<Value>>],
        clock: SyncRevisionClock,
        editedAt: ((String, Value) -> Date?)? = nil,
        trackConflicts: Bool = false,
        now: Date = Date()
    ) throws -> CollectionMergeResult<Value> {
        var known = known
        let knownBeforeLocal = known
        // 离线编辑只能从本域 known 基线或本机历史条目版本递增，不能使用 observe 后的共享 clock 当前值：
        // 同一轮同步中其它域可能已观察过远端的更高版本，借用它会抬高旧编辑并反超远端较新的修改。
        // 同时保证不低于本机曾发布过的条目版本，避免 known 回退后复用同一 (counter, deviceID) 发布不同内容。
        let baseline = known.values.map(\.revision.counter).max() ?? 0
        // 同一轮同步内的所有本机改动（含删除墓碑）共享一个逻辑版本。
        // 逐字段递增会因字典遍历顺序让各字段拿到不同 counter，并发编辑时跨设备字段版本错位，
        // 使 isNewer 按 counter 判出的胜负随遍历顺序漂移；共享批次版本后可稳定由 editedAt 裁决。
        var batchRevision: SyncRevision?
        func nextLocalRevision() throws -> SyncRevision {
            if let batchRevision { return batchRevision }
            let revision = try clock.nextLocalEntryRevision(domain: domain.rawValue, baseline: baseline)
            batchRevision = revision
            return revision
        }
        var localEdits = false
        var localDigests: [String: String] = [:]
        for (key, value) in localItems {
            let digest = SyncDigest.hash(value)
            if trackConflicts { localDigests[key] = digest }
            if known[key]?.digest != digest {
                known[key] = KnownEntry(
                    digest: digest,
                    revision: try nextLocalRevision(),
                    editedAt: editedAt?(key, value) ?? now
                )
                localEdits = true
            }
        }
        let tombstoneCutoff = now.addingTimeInterval(-SyncMergeEngine.tombstoneRetention)
        for key in Array(known.keys) where known[key]?.digest != nil && localItems[key] == nil {
            known[key] = KnownEntry(
                digest: nil,
                revision: try nextLocalRevision(),
                deletedAt: now,
                editedAt: now
            )
            localEdits = true
        }

        // 观察本域已知与远端版本仅用于后续发布信封取号，不再影响上面已分配的条目版本。
        for entry in known.values { clock.observe(entry.revision) }
        for record in records {
            clock.observe(record.revision)
            if let payload = record.payload {
                for entry in payload.entries.values { clock.observe(entry.revision) }
            }
        }

        var winners: [String: SyncedEntry<Value>] = [:]
        for (key, entry) in known {
            if entry.digest == nil {
                // 过期墓碑视为不存在，本机/远端仍存在的数据可以重新生效。
                if let deletedAt = entry.deletedAt, deletedAt < tombstoneCutoff { continue }
                winners[key] = SyncedEntry(
                    value: nil,
                    revision: entry.revision,
                    deletedAt: entry.deletedAt,
                    editedAt: entry.editedAt ?? entry.deletedAt
                )
            } else if let value = localItems[key] {
                // 前面分配版本时已校验过 known 摘要与当前本地值一致（不一致会分配新版本并写回 known），
                // 这里沿用 known 的版本即可保证「版本号 ↔ 内容」一一对应。
                winners[key] = SyncedEntry(value: value, revision: entry.revision, editedAt: entry.editedAt)
            }
        }
        for record in records {
            guard let payload = record.payload else { continue }
            for (key, entry) in payload.entries {
                if entry.value == nil, let deletedAt = entry.deletedAt, deletedAt < tombstoneCutoff { continue }
                if let current = winners[key],
                   !isNewer(entry, than: current) { continue }
                winners[key] = entry
            }
        }
        // 同字段冲突检测：仅在本机与其它设备都相对上次 known 改过同一字段、且值不同时记录。
        // 本机未改（digest 等于 known）或远端未改（仍是基线）都不算冲突，避免把普通同步变成冲突副本。
        var conflicts: [CollectionConflict] = []
        if trackConflicts {
            var bestRemoteChanged: [String: (entry: SyncedEntry<Value>, record: SyncRecord<SyncedMap<Value>>)] = [:]
            for record in records where record.id != clock.deviceID {
                guard let payload = record.payload else { continue }
                for (key, entry) in payload.entries {
                    let baseDigest = knownBeforeLocal[key]?.digest
                    let localChanged: Bool
                    if let localDigest = localDigests[key] {
                        localChanged = localDigest != baseDigest
                    } else {
                        // 本机条目缺失且原基线有值：本机做了删除（生成墓碑）。
                        localChanged = baseDigest != nil && known[key]?.digest == nil
                    }
                    guard localChanged else { continue }
                    // 远端文件中可能残留比本机基线更旧的条目（离线设备、旧设备文件或尚未同步
                    // 已消化冲突的设备）。只有版本比基线新的远端条目才是并发改动，否则旧值会被
                    // 误判成远端编辑，导致本机单边修改也反复生成冲突副本。
                    if let baseKnown = knownBeforeLocal[key] {
                        let baseEntry = SyncedEntry<Value>(
                            value: nil,
                            revision: baseKnown.revision,
                            deletedAt: baseKnown.deletedAt,
                            editedAt: baseKnown.editedAt ?? baseKnown.deletedAt
                        )
                        guard isNewer(entry, than: baseEntry) else { continue }
                    }
                    let remoteDigest = entry.value.map { SyncDigest.hash($0) }
                    let remoteChanged: Bool
                    if let remoteDigest {
                        remoteChanged = remoteDigest != baseDigest
                    } else {
                        // 远端条目为删除墓碑；只有基线原本有值才算远端改动。
                        remoteChanged = baseDigest != nil
                    }
                    guard remoteChanged else { continue }
                    // 两端改成同一个值不算冲突。
                    if let localDigest = localDigests[key], let remoteDigest, localDigest == remoteDigest {
                        continue
                    }
                    // 两端都删除不算冲突。
                    if localItems[key] == nil, entry.value == nil { continue }
                    if let current = bestRemoteChanged[key],
                       !isNewer(entry, than: current.entry) {
                        continue
                    }
                    bestRemoteChanged[key] = (entry, record)
                }
            }
            for (key, remote) in bestRemoteChanged {
                let localValue = localItems[key]
                let remoteValue = remote.entry.value
                guard localValue != nil || remoteValue != nil else { continue }
                let localEntry: SyncedEntry<Value>
                if let localValue {
                    guard let localKnown = known[key], localKnown.digest != nil else { continue }
                    localEntry = SyncedEntry(
                        value: localValue,
                        revision: localKnown.revision,
                        editedAt: localKnown.editedAt
                    )
                } else {
                    guard let localKnown = known[key], localKnown.digest == nil else { continue }
                    localEntry = SyncedEntry(
                        value: nil,
                        revision: localKnown.revision,
                        deletedAt: localKnown.deletedAt,
                        editedAt: localKnown.editedAt ?? localKnown.deletedAt
                    )
                }
                let localWins = !isNewer(remote.entry, than: localEntry)
                // 只有败出方仍有可保留的正文 / 属性值时才需要冲突副本。
                let losingValueExists = localWins ? (remoteValue != nil) : (localValue != nil)
                guard losingValueExists else { continue }
                let loserDeviceID: UUID
                let loserDeviceName: String
                let fallbackRecordID: UUID?
                if localWins {
                    // 败出字段可能被其它设备文件复制发布；按条目自身的作者设备标识，保证各设备算出同一个副本键。
                    loserDeviceID = remote.entry.revision.deviceID
                    let authorRecord = records
                        .filter { $0.revision.deviceID == loserDeviceID }
                        .max { $0.revision < $1.revision }
                    loserDeviceName = authorRecord?.deviceName ?? remote.record.deviceName
                    fallbackRecordID = remote.record.revision.deviceID
                } else {
                    loserDeviceID = clock.deviceID
                    loserDeviceName = clock.deviceName
                    fallbackRecordID = nil
                }
                conflicts.append(CollectionConflict(
                    key: key,
                    loserDeviceID: loserDeviceID,
                    loserDeviceName: loserDeviceName,
                    fallbackRecordID: fallbackRecordID,
                    localWins: localWins
                ))
            }
        }

        // 墓碑回收：保留足够久（默认 180 天）确保各设备都已读到删除；更早的直接从结果与本机发布视图移除。
        winners = winners.filter { _, entry in
            guard entry.value == nil, let deletedAt = entry.deletedAt else { return true }
            return deletedAt >= tombstoneCutoff
        }

        var items: [String: Value] = [:]
        var newKnown: [String: KnownEntry] = [:]
        for (key, entry) in winners {
            if let value = entry.value {
                items[key] = value
                newKnown[key] = KnownEntry(
                    digest: SyncDigest.hash(value),
                    revision: entry.revision,
                    editedAt: entry.editedAt
                )
            } else {
                newKnown[key] = KnownEntry(
                    digest: nil,
                    revision: entry.revision,
                    deletedAt: entry.deletedAt,
                    editedAt: entry.editedAt ?? entry.deletedAt
                )
            }
        }

        var ownEntries: [String: SyncedEntry<Value>] = [:]
        for (key, entry) in newKnown {
            if entry.digest == nil {
                ownEntries[key] = SyncedEntry(
                    value: nil,
                    revision: entry.revision,
                    deletedAt: entry.deletedAt,
                    editedAt: entry.editedAt
                )
            } else if let value = items[key] {
                ownEntries[key] = SyncedEntry(value: value, revision: entry.revision, editedAt: entry.editedAt)
            }
        }
        let payload = SyncedMap(entries: ownEntries)
        let ownRecord = records.filter { $0.id == clock.deviceID }.max { $0.revision < $1.revision }
        let ownRevisions = ownRecord?.payload?.entries.mapValues(\.revision) ?? [:]
        let newRevisions = ownEntries.mapValues(\.revision)
        let needsPublish = !ownEntries.isEmpty && (ownRecord == nil || ownRevisions != newRevisions)
        return CollectionMergeResult(
            items: items,
            known: newKnown,
            payload: payload,
            needsPublish: needsPublish,
            localEdits: localEdits,
            conflicts: conflicts
        )
    }

    /// 偏好设置：按字段 LWW；首次连接时云端已有字段覆盖本机默认，云端没有的字段由本机补齐。
    static func mergePreferences(
        local: AppSettingsSnapshot,
        known: [String: KnownEntry],
        records: [SyncRecord<SyncedMap<JSONValue>>],
        clock: SyncRevisionClock
    ) throws -> PreferencesMergeResult {
        let localFields = SyncSettingsCodec.settingsFields(local)
        let now = Date()
        var known = known
        var localEdits = false
        var winners: [String: SyncedEntry<JSONValue>] = [:]
        let tombstoneCutoff = now.addingTimeInterval(-Self.tombstoneRetention)

        func observeRemoteRecords() {
            for record in records {
                clock.observe(record.revision)
                if let payload = record.payload {
                    for entry in payload.entries.values { clock.observe(entry.revision) }
                }
            }
        }

        func mergeRemoteEntries(from record: SyncRecord<SyncedMap<JSONValue>>) {
            guard let payload = record.payload else { return }
            for (key, entry) in payload.entries {
                if entry.value == nil, let deletedAt = entry.deletedAt, deletedAt < tombstoneCutoff { continue }
                if let current = winners[key], !isNewer(entry, than: current) { continue }
                winners[key] = entry
            }
        }

        if known.isEmpty {
            // 首次连接：先观察云端版本并取云端已发布的配置字段
            observeRemoteRecords()
            for record in records {
                mergeRemoteEntries(from: record)
            }
            // 云端没有的本机字段补上
            for (key, value) in localFields where winners[key] == nil {
                winners[key] = SyncedEntry(value: value, revision: try clock.nextRevision(), editedAt: now)
                localEdits = true
            }
        } else {
            // 与集合域一致：本地修改只从本域 known 基线递增，避免被其它域观察到的远端高版本抬高。
            var localCounter = known.values.map(\.revision.counter).max() ?? 0
            func nextLocalRevision() throws -> SyncRevision {
                let (next, overflow) = localCounter.addingReportingOverflow(1)
                guard !overflow else { throw SyncFileError.corrupt("同步版本号异常。") }
                localCounter = next
                return SyncRevision(counter: next, deviceID: clock.deviceID)
            }
            for (key, value) in localFields {
                let digest = SyncDigest.hash(value)
                if known[key]?.digest != digest {
                    known[key] = KnownEntry(digest: digest, revision: try nextLocalRevision(), editedAt: now)
                    localEdits = true
                }
            }
            let deleteTime = now
            for key in Array(known.keys) where known[key]?.digest != nil && localFields[key] == nil {
                known[key] = KnownEntry(
                    digest: nil,
                    revision: try nextLocalRevision(),
                    deletedAt: deleteTime,
                    editedAt: deleteTime
                )
                localEdits = true
            }
            observeRemoteRecords()
            for (key, entry) in known {
                if entry.digest == nil {
                    if let deletedAt = entry.deletedAt, deletedAt < tombstoneCutoff { continue }
                    winners[key] = SyncedEntry(
                        value: nil,
                        revision: entry.revision,
                        deletedAt: entry.deletedAt,
                        editedAt: entry.editedAt ?? entry.deletedAt
                    )
                } else if let value = localFields[key] {
                    winners[key] = SyncedEntry(value: value, revision: entry.revision, editedAt: entry.editedAt)
                }
            }
            for record in records {
                mergeRemoteEntries(from: record)
            }
        }

        // 与集合域相同：按 deletedAt 回收过期墓碑。
        winners = winners.filter { _, entry in
            guard entry.value == nil, let deletedAt = entry.deletedAt else { return true }
            return deletedAt >= tombstoneCutoff
        }

        var mergedFields: [String: JSONValue] = [:]
        var newKnown: [String: KnownEntry] = [:]
        for (key, entry) in winners {
            if let value = entry.value {
                mergedFields[key] = value
                newKnown[key] = KnownEntry(
                    digest: SyncDigest.hash(value),
                    revision: entry.revision,
                    editedAt: entry.editedAt
                )
            } else {
                newKnown[key] = KnownEntry(
                    digest: nil,
                    revision: entry.revision,
                    deletedAt: entry.deletedAt,
                    editedAt: entry.editedAt ?? entry.deletedAt
                )
            }
        }
        let mergedSettings = SyncSettingsCodec.settings(fromFields: mergedFields)

        var ownEntries: [String: SyncedEntry<JSONValue>] = [:]
        for (key, entry) in newKnown {
            if entry.digest == nil {
                ownEntries[key] = SyncedEntry(
                    value: nil,
                    revision: entry.revision,
                    deletedAt: entry.deletedAt,
                    editedAt: entry.editedAt
                )
            } else if let value = mergedFields[key] {
                ownEntries[key] = SyncedEntry(value: value, revision: entry.revision, editedAt: entry.editedAt)
            }
        }
        let payload = SyncedMap(entries: ownEntries)
        let ownRecord = records.filter { $0.id == clock.deviceID }.max { $0.revision < $1.revision }
        let ownRevisions = ownRecord?.payload?.entries.mapValues(\.revision) ?? [:]
        let newRevisions = ownEntries.mapValues(\.revision)
        let needsPublish = !ownEntries.isEmpty && (ownRecord == nil || ownRevisions != newRevisions)
        return PreferencesMergeResult(settings: mergedSettings, known: newKnown, payload: payload, needsPublish: needsPublish, localEdits: localEdits)
    }
}
