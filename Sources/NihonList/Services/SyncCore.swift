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
    case unavailable
    case corrupt(String)
    case io(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: return "同步文件夹不可用，请重新选择文件夹。"
        case .corrupt(let message): return message
        case .io(let message): return "读写同步文件失败：\(message)"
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
    private static let counterKey = "sync.clockCounter"

    init(defaults: UserDefaults = .standard, deviceID: UUID, deviceName: String) {
        self.defaults = defaults
        self.deviceID = deviceID
        self.deviceName = deviceName
        counter = (defaults.object(forKey: Self.counterKey) as? NSNumber)?.uint64Value ?? 0
        lastPersistedCounter = counter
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

    func makeRecord<T: Codable>(_ payload: T?) throws -> SyncRecord<T> {
        let revision = try nextRevision()
        return SyncRecord(revision: revision, deviceName: deviceName, payload: payload)
    }

    func persistCounter() {
        guard counter != lastPersistedCounter else { return }
        defaults.set(NSNumber(value: counter), forKey: Self.counterKey)
        lastPersistedCounter = counter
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
}

enum NoteSyncCodec {
    private static let fieldSeparator = "\u{1F}"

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
        if field == .ocrResult || field == .ocrBaseline {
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
        note.handwritingPageHeight = double(ink?["pageHeight"])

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
                note.markSyncFieldsEdited([.ocrResult, .ocrBaseline], at: now)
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
        case .double(let number)? where number.isFinite: return Int(number)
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

// MARK: - Legacy note domain migration

/// 旧版本曾发布的两种笔记格式：
/// - `notes`：整条 `UserNote` 作为条目；
/// - `note-fields`：第一版按字段拆分格式，墨迹与 OCR 仍是多个扁平字段。
/// 当前版本只读它们并转换为 v2 字段条目，继续写回 `note-fields-v2`，避免升级设备静默忽略旧版本写入的更新。
private enum LegacyNoteField: String, CaseIterable {
    case content
    case createdAt
    case updatedAt
    case inkData
    case title
    case tags
    case isPinned
    case paperStyle
    case paperDensity
    case handwritingPageCount
    case handwritingPageHeight
    case handwritingOCRText
    case handwritingOCRIndexText
    case handwritingOCRLines
    case handwritingOCRInkHash
    case handwritingOCRStrokeIDs
    case handwritingOCRVersion
    case handwritingOCRUpdatedAt
    case handwritingOCRBaselineText
    case handwritingOCRBaselineLines
    case handwritingOCRBaselineStrokeIDs
    case handwritingOCRBaselineVersion

    var currentField: NoteSyncField {
        switch self {
        case .content: return .content
        case .createdAt: return .createdAt
        case .updatedAt: return .updatedAt
        case .inkData, .handwritingPageCount, .handwritingPageHeight: return .ink
        case .title: return .title
        case .tags: return .tags
        case .isPinned: return .isPinned
        case .paperStyle: return .paperStyle
        case .paperDensity: return .paperDensity
        case .handwritingOCRText, .handwritingOCRIndexText, .handwritingOCRLines,
             .handwritingOCRInkHash, .handwritingOCRStrokeIDs, .handwritingOCRVersion,
             .handwritingOCRUpdatedAt:
            return .ocrResult
        case .handwritingOCRBaselineText, .handwritingOCRBaselineLines,
             .handwritingOCRBaselineStrokeIDs, .handwritingOCRBaselineVersion:
            return .ocrBaseline
        }
    }

    /// 是否属于 v2 中的对象分组字段（墨迹 / OCR 结果 / OCR 基线）。
    var isGrouped: Bool {
        switch self {
        case .inkData, .handwritingPageCount, .handwritingPageHeight,
             .handwritingOCRText, .handwritingOCRIndexText, .handwritingOCRLines,
             .handwritingOCRInkHash, .handwritingOCRStrokeIDs, .handwritingOCRVersion,
             .handwritingOCRUpdatedAt, .handwritingOCRBaselineText, .handwritingOCRBaselineLines,
             .handwritingOCRBaselineStrokeIDs, .handwritingOCRBaselineVersion:
            return true
        default:
            return false
        }
    }

    /// 分组字段在 v2 对象中的键名。
    var groupedKey: String {
        switch self {
        case .inkData: return "data"
        case .handwritingPageCount: return "pageCount"
        case .handwritingPageHeight: return "pageHeight"
        case .handwritingOCRText, .handwritingOCRBaselineText: return "text"
        case .handwritingOCRIndexText: return "indexText"
        case .handwritingOCRLines, .handwritingOCRBaselineLines: return "lines"
        case .handwritingOCRInkHash: return "inkHash"
        case .handwritingOCRStrokeIDs, .handwritingOCRBaselineStrokeIDs: return "strokeIDs"
        case .handwritingOCRVersion, .handwritingOCRBaselineVersion: return "version"
        case .handwritingOCRUpdatedAt: return "updatedAt"
        default: return rawValue
        }
    }

}

enum LegacyNoteMigration {
    private static let fieldSeparator = "\u{1F}"
    private struct FieldPart {
        let field: LegacyNoteField
        let entry: SyncedEntry<JSONValue>
    }

    /// 把第一版 `note-fields` 的扁平字段记录转换为当前 v2 分组字段记录。
    static func convertedFieldRecords(
        _ records: [SyncRecord<SyncedMap<JSONValue>>]
    ) -> [SyncRecord<SyncedMap<JSONValue>>] {
        records.map { record in
            guard let payload = record.payload else {
                return SyncRecord(
                    revision: record.revision,
                    deviceName: record.deviceName,
                    updatedAt: record.updatedAt,
                    payload: nil
                )
            }
            var grouped: [String: [NoteSyncField: [FieldPart]]] = [:]
            for (key, entry) in payload.entries {
                guard let parsed = splitLegacyKey(key) else { continue }
                grouped[parsed.noteKey, default: [:]][parsed.field.currentField, default: []].append(
                    FieldPart(field: parsed.field, entry: entry)
                )
            }
            var converted: [String: SyncedEntry<JSONValue>] = [:]
            for (noteKey, fields) in grouped {
                for (field, parts) in fields {
                    guard let latest = newest(parts) else { continue }
                    let value: JSONValue?
                    if parts.allSatisfy({ $0.entry.value == nil }) {
                        value = nil
                    } else if field == .content || field == .createdAt || field == .updatedAt
                                || field == .title || field == .tags || field == .isPinned
                                || field == .paperStyle || field == .paperDensity {
                        value = latest.entry.value
                    } else if field != .ink && parts.allSatisfy({ isJSONNull($0.entry.value) }) {
                        // v2 对没有 OCR 结果的笔记写 `.null` 而不是全空对象，迁移时保持相同规范化结果。
                        value = .null
                    } else {
                        var object: [String: JSONValue] = [:]
                        for part in parts {
                            object[part.field.groupedKey] = part.entry.value ?? .null
                        }
                        value = .object(object)
                    }
                    converted[NoteSyncCodec.fieldKey(noteKey: noteKey, field: field)] = SyncedEntry(
                        value: value,
                        revision: latest.entry.revision,
                        deletedAt: value == nil ? (parts.compactMap(\.entry.deletedAt).max() ?? latest.entry.editedAt) : nil,
                        editedAt: parts.compactMap(\.entry.editedAt).max() ?? latest.entry.editedAt
                    )
                }
            }
            return SyncRecord(
                revision: record.revision,
                deviceName: record.deviceName,
                updatedAt: record.updatedAt,
                payload: SyncedMap(entries: converted)
            )
        }
    }

    /// 把旧版整条笔记记录转换为当前 v2 字段条目，保留原条目版本与字段真实编辑时间。
    static func convertedWholeNoteRecords(
        _ records: [SyncRecord<SyncedMap<UserNote>>]
    ) -> [SyncRecord<SyncedMap<JSONValue>>] {
        records.map { record in
            guard let payload = record.payload else {
                return SyncRecord(
                    revision: record.revision,
                    deviceName: record.deviceName,
                    updatedAt: record.updatedAt,
                    payload: nil
                )
            }
            var converted: [String: SyncedEntry<JSONValue>] = [:]
            for (noteKey, entry) in payload.entries {
                if let note = entry.value {
                    let fields = NoteSyncCodec.items(for: [noteKey: note])
                    for field in NoteSyncField.allCases {
                        let key = NoteSyncCodec.fieldKey(noteKey: noteKey, field: field)
                        converted[key] = SyncedEntry(
                            value: fields.items[key],
                            revision: entry.revision,
                            editedAt: fields.editedAt[key] ?? entry.editedAt
                        )
                    }
                } else {
                    for field in NoteSyncField.allCases {
                        let key = NoteSyncCodec.fieldKey(noteKey: noteKey, field: field)
                        converted[key] = SyncedEntry(
                            value: nil,
                            revision: entry.revision,
                            deletedAt: entry.deletedAt ?? entry.editedAt,
                            editedAt: entry.editedAt
                        )
                    }
                }
            }
            return SyncRecord(
                revision: record.revision,
                deviceName: record.deviceName,
                updatedAt: record.updatedAt,
                payload: SyncedMap(entries: converted)
            )
        }
    }

    /// 旧 known 的摘要对应旧格式（整条 `UserNote` 或扁平字段值），不能直接拿来和 v2 分组摘要比较。
    /// 首次升级到 v2 时用它对照本机笔记生成基线：未改字段沿用旧版本；已改或已删字段用哨兵摘要触发本地新版本，
    /// 版本号仍从旧 known 基线递增，避免旧域远端的同版本数据把本机离线修改或删除覆盖掉。
    static let migratedChangedDigest = "nihonlist.legacy-note-changed"

    static func migratedNoteFieldKnown(
        for notes: [String: UserNote],
        knownMeta: SyncKnownMeta
    ) -> [String: KnownEntry] {
        let wholeKnown = knownMeta.collections[SyncDomain.legacyNotes.rawValue] ?? [:]
        let fieldKnown = knownMeta.collections[SyncDomain.legacyNoteFields.rawValue] ?? [:]
        var fieldNoteKeys = Set<String>()
        for key in fieldKnown.keys {
            guard let parsed = splitLegacyKey(key) else { continue }
            fieldNoteKeys.insert(parsed.noteKey)
        }
        let allKeys = Set(notes.keys).union(wholeKnown.keys).union(fieldNoteKeys)
        let componentsByField = Dictionary(grouping: LegacyNoteField.allCases, by: \.currentField)
        var result: [String: KnownEntry] = [:]

        func legacyFlatKey(_ noteKey: String, _ field: LegacyNoteField) -> String {
            noteKey + fieldSeparator + field.rawValue
        }
        func latest(_ entries: [KnownEntry]) -> KnownEntry? {
            entries.max { lhs, rhs in
                if lhs.revision != rhs.revision { return lhs.revision < rhs.revision }
                let lhsTime = lhs.editedAt ?? lhs.deletedAt ?? .distantPast
                let rhsTime = rhs.editedAt ?? rhs.deletedAt ?? .distantPast
                return lhsTime < rhsTime
            }
        }

        for noteKey in allKeys {
            let note = notes[noteKey]
            let v2 = note.map { NoteSyncCodec.items(for: [noteKey: $0]) }
            let flatValues = v2.map { legacyFlatValues(from: $0.items, noteKey: noteKey) }
            var handled = Set<NoteSyncField>()

            for field in NoteSyncField.allCases {
                guard let components = componentsByField[field], !components.isEmpty else { continue }
                let knownParts = components.compactMap { component -> (LegacyNoteField, KnownEntry)? in
                    guard let entry = fieldKnown[legacyFlatKey(noteKey, component)] else { return nil }
                    return (component, entry)
                }
                guard let newestPart = latest(knownParts.map(\.1)) else { continue }
                handled.insert(field)
                let key = NoteSyncCodec.fieldKey(noteKey: noteKey, field: field)
                let maxEdited = knownParts.compactMap(\.1.editedAt).max()
                let allPartsKnown = knownParts.count == components.count
                let allDeleted = allPartsKnown && knownParts.allSatisfy { $0.1.digest == nil }

                if allDeleted {
                    let deletedAt = knownParts.compactMap { $0.1.deletedAt ?? $0.1.editedAt }.max() ?? newestPart.editedAt
                    result[key] = KnownEntry(
                        digest: nil,
                        revision: newestPart.revision,
                        deletedAt: deletedAt,
                        editedAt: maxEdited ?? newestPart.editedAt
                    )
                    continue
                }
                guard let v2, let flatValues else {
                    // 本地笔记已不存在，旧 known 仍记着有效字段：按本机删除生成本地墓碑。
                    result[key] = KnownEntry(
                        digest: migratedChangedDigest,
                        revision: newestPart.revision,
                        editedAt: maxEdited ?? newestPart.editedAt
                    )
                    continue
                }
                if allPartsKnown, knownParts.allSatisfy({ $0.1.digest != nil }) {
                    let unchanged = components.allSatisfy { component in
                        let entry = fieldKnown[legacyFlatKey(noteKey, component)]
                        let value = flatValues[component] ?? .null
                        return entry?.digest == SyncDigest.hash(value)
                    }
                    result[key] = KnownEntry(
                        digest: unchanged ? SyncDigest.hash(v2.items[key] ?? .null) : migratedChangedDigest,
                        revision: newestPart.revision,
                        editedAt: maxEdited ?? v2.editedAt[key]
                    )
                } else {
                    result[key] = KnownEntry(
                        digest: migratedChangedDigest,
                        revision: newestPart.revision,
                        editedAt: maxEdited ?? v2.editedAt[key]
                    )
                }
            }

            // 兼容更早的整条笔记格式；同一字段若已有较新的扁平字段 known，则以扁平字段为准。
            guard let whole = wholeKnown[noteKey] else { continue }
            let remaining = NoteSyncField.allCases.filter { !handled.contains($0) }
            guard !remaining.isEmpty else { continue }
            if whole.digest == nil {
                let deletedAt = whole.deletedAt ?? whole.editedAt
                for field in remaining {
                    result[NoteSyncCodec.fieldKey(noteKey: noteKey, field: field)] = KnownEntry(
                        digest: nil,
                        revision: whole.revision,
                        deletedAt: deletedAt,
                        editedAt: whole.editedAt
                    )
                }
                continue
            }
            guard let note, let v2 else {
                for field in remaining {
                    result[NoteSyncCodec.fieldKey(noteKey: noteKey, field: field)] = KnownEntry(
                        digest: migratedChangedDigest,
                        revision: whole.revision,
                        editedAt: whole.editedAt
                    )
                }
                continue
            }
            // 旧版整条笔记摘要不包含 v2 才加入的本地字段编辑时间。
            var legacyNote = note
            legacyNote.syncFieldEditedAt = nil
            let unchanged = SyncDigest.hash(legacyNote) == whole.digest
            for field in remaining {
                let key = NoteSyncCodec.fieldKey(noteKey: noteKey, field: field)
                if unchanged {
                    result[key] = KnownEntry(
                        digest: SyncDigest.hash(v2.items[key] ?? .null),
                        revision: whole.revision,
                        editedAt: whole.editedAt ?? v2.editedAt[key]
                    )
                } else {
                    result[key] = KnownEntry(
                        digest: migratedChangedDigest,
                        revision: whole.revision,
                        editedAt: whole.editedAt
                    )
                }
            }
        }
        return result
    }

    private static func legacyFlatValues(
        from items: [String: JSONValue],
        noteKey: String
    ) -> [LegacyNoteField: JSONValue] {
        var values: [LegacyNoteField: JSONValue] = [:]
        for field in LegacyNoteField.allCases {
            let value = items[NoteSyncCodec.fieldKey(noteKey: noteKey, field: field.currentField)]
            if field.isGrouped {
                if case .object(let object)? = value {
                    values[field] = object[field.groupedKey] ?? .null
                } else {
                    values[field] = .null
                }
            } else {
                values[field] = value ?? .null
            }
        }
        return values
    }

    private static func splitLegacyKey(_ key: String) -> (noteKey: String, field: LegacyNoteField)? {
        guard let range = key.range(of: fieldSeparator, options: .backwards),
              let field = LegacyNoteField(rawValue: String(key[range.upperBound...])) else {
            return nil
        }
        return (String(key[..<range.lowerBound]), field)
    }

    private static func isJSONNull(_ value: JSONValue?) -> Bool {
        guard let value else { return true }
        if case .null = value { return true }
        return false
    }

    private static func newest(_ parts: [FieldPart]) -> FieldPart? {
        parts.max { lhs, rhs in
            if lhs.entry.revision != rhs.entry.revision {
                return lhs.entry.revision < rhs.entry.revision
            }
            let lhsTime = lhs.entry.editedAt ?? lhs.entry.deletedAt ?? .distantPast
            let rhsTime = rhs.entry.editedAt ?? rhs.entry.deletedAt ?? .distantPast
            return lhsTime < rhsTime
        }
    }
}

// MARK: - Domain files

enum SyncDomain: String, CaseIterable {
    case preferences
    case wordStates = "word-states"
    case grammarStates = "grammar-states"
    case wordPlans = "word-plans"
    case grammarPlans = "grammar-plans"
    case studyLog = "study-log"
    case aiExplanations = "ai-explanations"
    case wrongBook = "wrong-book"
    // 只读兼容：旧版整条笔记与第一版按字段拆分格式，升级后仍读取并迁移到 v2。
    case legacyNotes = "notes"
    case legacyNoteFields = "note-fields"
    // 笔记按字段独立合并；升级原子墨迹/OCR 分组后使用新领域文件，避免读取上一版字段结构。
    case noteFields = "note-fields-v2"
    case sentenceAnalyses = "sentence-analyses"
    case examRecords = "exam-records"
    case studySessions = "study-sessions"
    case quizBuckets = "quiz-buckets"
    case examAnswers = "exam-answers"
    case examSessions = "exam-sessions"
    case examSessionAnswers = "exam-session-answers"
    case meta

    var fileName: String { rawValue + ".json" }
}

/// 目录读写：Devices/<deviceID>/<domain>.json，只读所有者之外的设备文件并合并。
enum SyncFileStore {
    static let devicesDirectoryName = "Devices"

    static func devicesDirectory(in folder: URL) -> URL {
        folder.appendingPathComponent(devicesDirectoryName, isDirectory: true)
    }

    static func deviceDirectory(in folder: URL, deviceID: UUID) -> URL {
        devicesDirectory(in: folder).appendingPathComponent(deviceID.uuidString, isDirectory: true)
    }

    static func domainFile(in folder: URL, deviceID: UUID, domain: SyncDomain) -> URL {
        deviceDirectory(in: folder, deviceID: deviceID).appendingPathComponent(domain.fileName)
    }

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

    static func ensureFolder(_ folder: URL) throws {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
            throw SyncFileError.unavailable
        }
    }

    private static func placeholderURL(for url: URL) -> URL {
        url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).icloud")
    }

    /// iCloud 把未下载的目录/文件表示为隐藏的 `.<name>.icloud` 占位；反推对应的逻辑路径。
    private static func logicalURL(forICloudPlaceholder entry: URL) -> URL? {
        let name = entry.lastPathComponent
        let suffix = ".icloud"
        guard name.hasPrefix("."), name.hasSuffix(suffix) else { return nil }
        let base = String(name.dropFirst().dropLast(suffix.count))
        guard !base.isEmpty else { return nil }
        return entry.deletingLastPathComponent().appendingPathComponent(base)
    }

    private static let cloudResourceKeys: Set<URLResourceKey> = [
        .isUbiquitousItemKey,
        .ubiquitousItemDownloadingStatusKey,
        .ubiquitousItemIsDownloadingKey,
    ]

    private static func isItemReady(_ url: URL) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return false }
        guard let values = try? url.resourceValues(forKeys: cloudResourceKeys),
              values.isUbiquitousItem == true else { return true }
        // 系统未提供下载状态时按本地文件可用处理，避免 nil 把可读文件判成未下载。
        guard let status = values.ubiquitousItemDownloadingStatus else { return true }
        return status == .current && values.ubiquitousItemIsDownloading != true
    }

    private static func isItemPending(_ url: URL) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: placeholderURL(for: url).path) { return true }
        guard fm.fileExists(atPath: url.path) else { return false }
        guard let values = try? url.resourceValues(forKeys: cloudResourceKeys),
              values.isUbiquitousItem == true else { return false }
        if values.ubiquitousItemIsDownloading == true { return true }
        guard let status = values.ubiquitousItemDownloadingStatus else { return false }
        return status != .current
    }

    @discardableResult
    private static func startDownloadIfNeeded(_ url: URL) -> Bool {
        let fm = FileManager.default
        let placeholder = placeholderURL(for: url)
        let hasPlaceholder = fm.fileExists(atPath: placeholder.path)
        var needsDownload = hasPlaceholder
        if !needsDownload, fm.fileExists(atPath: url.path),
           let values = try? url.resourceValues(forKeys: cloudResourceKeys),
           values.isUbiquitousItem == true {
           let isDownloading = values.ubiquitousItemIsDownloading == true
           let status = values.ubiquitousItemDownloadingStatus
           if isDownloading || (status != nil && status != .current) {
               needsDownload = true
           }
        }
        guard needsDownload else { return false }
        try? fm.startDownloadingUbiquitousItem(at: url)
        if hasPlaceholder {
            try? fm.startDownloadingUbiquitousItem(at: placeholder)
        }
        return true
    }

    /// 主动让 iCloud 检查 Devices、各设备目录与领域文件是否有云端新版本。
    /// 只检查本地已存在文件的状态不够：另一设备修改（尤其 notes.json 仅新增手写墨迹）后，
    /// 本机可能仍显示 `.current` 且保留旧内容，需要显式请求下载最新版。
    private static func requestCloudRefresh(in devices: URL, excludingDeviceID: UUID?) -> Bool {
        let fm = FileManager.default
        var requested = false
        func isOwnDeviceDirectory(_ url: URL) -> Bool {
            guard let excludingDeviceID else { return false }
            return url.lastPathComponent.caseInsensitiveCompare(excludingDeviceID.uuidString) == .orderedSame
        }
        func request(_ url: URL, marksNeedsObservation: Bool = true) {
            let placeholder = placeholderURL(for: url)
            guard fm.fileExists(atPath: url.path) || fm.fileExists(atPath: placeholder.path) else { return }
            try? fm.startDownloadingUbiquitousItem(at: url)
            if fm.fileExists(atPath: placeholder.path) {
                try? fm.startDownloadingUbiquitousItem(at: placeholder)
            }
            if marksNeedsObservation {
                requested = true
            }
        }
        let devicesWasPending = isItemPending(devices)
        // 唤醒 Devices 目录本身通常不代表有远端变更，避免单设备同步固定等待；
        // 但 Devices 仍处于 iCloud 占位 / 下载中时，新远端设备目录可能稍后才展开，需要保留观察窗口。
        request(devices, marksNeedsObservation: false)
        let entries = (try? fm.contentsOfDirectory(
            at: devices,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        )) ?? []
        for entry in entries {
            if entry.lastPathComponent == ".DS_Store" { continue }
            if let logical = logicalURL(forICloudPlaceholder: entry) {
                if !isOwnDeviceDirectory(logical) {
                    request(logical)
                }
                continue
            }
            guard (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            guard !isOwnDeviceDirectory(entry) else { continue }
            request(entry)
            for domain in SyncDomain.allCases {
                request(entry.appendingPathComponent(domain.fileName))
            }
        }
        return requested || devicesWasPending
    }

    /// 判断目录条目中是否包含当前设备以外的设备目录（含尚未展开的 iCloud 占位）。
    static func hasRemoteDeviceEntries(_ entries: [URL], excludingDeviceID: UUID?) -> Bool {
        entries.contains { entry in
            guard entry.lastPathComponent != ".DS_Store" else { return false }
            guard let excludingDeviceID else { return true }
            let logical = logicalURL(forICloudPlaceholder: entry) ?? entry
            return logical.lastPathComponent.caseInsensitiveCompare(excludingDeviceID.uuidString) != .orderedSame
        }
    }

    static func ensureDownloaded(_ url: URL) async {
        startDownloadIfNeeded(url)
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if isItemReady(url) { return }
            guard isItemPending(url) else { return }
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    static func clearConflicts(_ url: URL) {
        for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? [] {
            version.isResolved = true
        }
        try? NSFileVersion.removeOtherVersionsOfItem(at: url)
    }

    private static let uploadResourceKeys: Set<URLResourceKey> = [
        .isUbiquitousItemKey,
        .ubiquitousItemIsUploadedKey,
        .ubiquitousItemIsUploadingKey,
    ]

    /// 本机目录下是否还有领域文件尚未完成 iCloud 上传。
    /// 元数据缺失或目录暂时无法读取时按「仍待上传」处理，未知状态不能当作已完成。
    static func hasPendingUploads(in folder: URL, deviceID: UUID) -> Bool {
        let dir = deviceDirectory(in: folder, deviceID: deviceID)
        guard FileManager.default.fileExists(atPath: dir.path) else { return false }
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: Array(uploadResourceKeys),
            options: [.skipsHiddenFiles]
        ) else { return true }
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: uploadResourceKeys) else { return true }
            guard values.isUbiquitousItem != false else { continue }
            if values.ubiquitousItemIsUploaded != true || values.ubiquitousItemIsUploading == true {
                return true
            }
        }
        return false
    }

    /// 等待本机领域文件上传完成；timeout 为 0 时只检查一次。
    static func waitForUploads(in folder: URL, deviceID: UUID, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(max(timeout, 0))
        while true {
            if !hasPendingUploads(in: folder, deviceID: deviceID) { return true }
            if Date() >= deadline || Task.isCancelled { return false }
            try? await Task.sleep(for: .milliseconds(350))
        }
    }

    static func readCoordinatedData(at url: URL) async throws -> Data? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) || fm.fileExists(atPath: placeholderURL(for: url).path) else { return nil }
        await ensureDownloaded(url)
        // 仍在从 iCloud 下载的文件留给下一轮同步，不阻塞其他领域合并。
        guard isItemReady(url) else { return nil }
        var coordError: NSError?
        var readError: Error?
        var data: Data?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordError) { newURL in
            do { data = try Data(contentsOf: newURL) } catch { readError = error }
        }
        if let coordError { throw SyncFileError.io(coordError.localizedDescription) }
        if let readError { throw SyncFileError.io(readError.localizedDescription) }
        guard let data else { throw SyncFileError.io("无法读取同步文件") }
        clearConflicts(url)
        return data
    }

    static func readAllDomainFiles(in folder: URL, excludingDeviceID: UUID? = nil) async throws -> (
        files: [SyncDomain: [Data]],
        hasPendingDownloads: Bool
    ) {
        try ensureFolder(folder)
        let fm = FileManager.default
        let devices = devicesDirectory(in: folder)

        // 共享文件夹里其他设备的目录可能仍只是 iCloud 占位（隐藏 `.UUID.icloud`），
        // 必须由 App 主动触发下载，不能依赖用户先到「文件」App 手动下载整个目录。
        if !fm.fileExists(atPath: devices.path) {
            guard fm.fileExists(atPath: placeholderURL(for: devices).path) else {
                return (files: [:], hasPendingDownloads: false)
            }
            startDownloadIfNeeded(devices)
            let deadline = Date().addingTimeInterval(15)
            while !fm.fileExists(atPath: devices.path), Date() < deadline {
                guard !Task.isCancelled else { return (files: [:], hasPendingDownloads: true) }
                try? await Task.sleep(for: .milliseconds(250))
            }
            if !fm.fileExists(atPath: devices.path) {
                return (files: [:], hasPendingDownloads: true)
            }
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: devices.path, isDirectory: &isDir), isDir.boolValue else {
            return (files: [:], hasPendingDownloads: false)
        }

        // 有远端设备需要刷新时保留观察窗口，持续等目录出现新条目；不能只睡一次固定时长，
        // 否则慢网络下目录尚未展开就提前读取旧文件并标记「已同步」。单设备没有远端目录时不额外等待。
        let refreshRequested = requestCloudRefresh(in: devices, excludingDeviceID: excludingDeviceID)
        let refreshGraceDeadline = refreshRequested ? Date().addingTimeInterval(1.5) : Date()
        startDownloadIfNeeded(devices)
        var requestedDownloads = Set<String>()
        func requestDownload(_ url: URL) {
            let key = url.standardizedFileURL.path
            guard !requestedDownloads.contains(key) else { return }
            if Self.startDownloadIfNeeded(url) {
                requestedDownloads.insert(key)
            }
        }
        var hasPendingDownloads = false
        var quietRounds = 0
        var lastEntrySignature: Set<String> = []
        let deadline = Date().addingTimeInterval(20)
        while true {
            let entries = (try? fm.contentsOfDirectory(
                at: devices,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: []
            )) ?? []
            // 目录本身可能已存在但内容尚未展开，也必须算作 pending，否则空列表会提前结束等待。
            var pending = isItemPending(devices)
            for entry in entries {
                if entry.lastPathComponent == ".DS_Store" { continue }
                if let logical = logicalURL(forICloudPlaceholder: entry) {
                    requestDownload(logical)
                    pending = true
                    continue
                }
                guard (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                requestDownload(entry)
                if isItemPending(entry) { pending = true }
                for domain in SyncDomain.allCases {
                    let file = entry.appendingPathComponent(domain.fileName)
                    requestDownload(file)
                    if isItemPending(file) { pending = true }
                }
            }
            let signature = Set(entries.map(\.lastPathComponent))
            let hasRemoteEntries = Self.hasRemoteDeviceEntries(entries, excludingDeviceID: excludingDeviceID)
            // 单设备（没有远端设备目录）、没有待下载项且无需云端刷新观察时，本地内容已就绪，直接结束等待。
            if !pending, !hasRemoteEntries, !refreshRequested {
                hasPendingDownloads = false
                break
            }
            if pending {
                quietRounds = 0
            } else if signature != lastEntrySignature || Date() < refreshGraceDeadline {
                quietRounds = 0
            } else {
                quietRounds += 1
            }
            lastEntrySignature = signature
            if quietRounds >= 3 || Date() >= deadline || Task.isCancelled {
                hasPendingDownloads = pending
                break
            }
            try? await Task.sleep(for: .milliseconds(250))
        }

        let dirs = (try? fm.contentsOfDirectory(
            at: devices,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ))?.filter {
            (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        } ?? []
        var result: [SyncDomain: [Data]] = [:]
        for domain in SyncDomain.allCases {
            var dataList: [Data] = []
            for dir in dirs {
                let file = dir.appendingPathComponent(domain.fileName)
                // 已经等待过一轮下载；仍未就绪的文件留给下一轮同步并标记 pending。
                guard isItemReady(file) else {
                    if isItemPending(file) { hasPendingDownloads = true }
                    continue
                }
                if let data = try await readCoordinatedData(at: file) {
                    dataList.append(data)
                }
            }
            if !dataList.isEmpty { result[domain] = dataList }
        }
        return (files: result, hasPendingDownloads: hasPendingDownloads)
    }

    static func writeDomain<T: Codable>(_ record: SyncRecord<T>, domain: SyncDomain, in folder: URL, deviceID: UUID) throws {
        try writeDomainData(try JSONEncoder().encode(record), domain: domain, in: folder, deviceID: deviceID)
    }

    static func writeDomainData(_ data: Data, domain: SyncDomain, in folder: URL, deviceID: UUID) throws {
        try ensureFolder(folder)
        let dir = deviceDirectory(in: folder, deviceID: deviceID)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(domain.fileName)
        var coordError: NSError?
        var writeError: Error?
        let coordinator = NSFileCoordinator()
        let existsInCloudOrDisk = FileManager.default.fileExists(atPath: url.path)
            || FileManager.default.fileExists(atPath: placeholderURL(for: url).path)
        let options: NSFileCoordinator.WritingOptions = existsInCloudOrDisk ? .forReplacing : []
        coordinator.coordinate(writingItemAt: url, options: options, error: &coordError) { newURL in
            do { try data.write(to: newURL, options: .atomic) } catch { writeError = error }
        }
        if let coordError { throw SyncFileError.io(coordError.localizedDescription) }
        if let writeError { throw SyncFileError.io(writeError.localizedDescription) }
        clearConflicts(url)
    }
}

// MARK: - Merge results

struct CollectionMergeResult<Value: Codable & Equatable> {
    var items: [String: Value]
    var known: [String: KnownEntry]
    var payload: SyncedMap<Value>
    var needsPublish: Bool
    var localEdits: Bool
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
        editedAt: ((String, Value) -> Date?)? = nil
    ) throws -> CollectionMergeResult<Value> {
        let now = Date()
        var known = known
        // 离线编辑的版本只能从本域上次同步的 known 基线递增，不能使用共享 clock 的当前值：
        // 同一轮同步中其它域可能已观察过远端的更高版本，借用它会抬高旧编辑并反超远端较新的修改。
        var localCounter = known.values.map(\.revision.counter).max() ?? 0
        func nextLocalRevision() throws -> SyncRevision {
            let (next, overflow) = localCounter.addingReportingOverflow(1)
            guard !overflow else { throw SyncFileError.corrupt("同步版本号异常。") }
            localCounter = next
            return SyncRevision(counter: next, deviceID: clock.deviceID)
        }
        var localEdits = false
        for (key, value) in localItems {
            let digest = SyncDigest.hash(value)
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
        return CollectionMergeResult(items: items, known: newKnown, payload: payload, needsPublish: needsPublish, localEdits: localEdits)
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
