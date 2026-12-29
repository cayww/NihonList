import Foundation

/// 学习计划科目：记单词 / 记语法。新建计划、计划配置与计划库共用同一套来源模型。
enum PlanSubject: String, Hashable, CaseIterable, Identifiable {
    case words
    case grammar

    var id: String { rawValue }

    var unit: String { self == .words ? "词" : "条" }
    var title: String { self == .words ? "单词" : "语法" }
    var newPlanTitle: String { self == .words ? "新建单词计划" : "新建语法计划" }
    var collectionSectionTitle: String { self == .words ? "词书合集" : "语法合集" }
    var listCountTitle: String { self == .words ? "词单组数" : "分组数量" }
    var perListPickerTitle: String { self == .words ? "每词单词数" : "每组条数" }
    var perListTitle: String { self == .words ? "每个词单" : "每组" }
    var timesTitle: String { self == .words ? "每词单学" : "每组学" }
    var groupHeader: String { self == .words ? "词单划分" : "语法分组" }
    var totalTitle: String { self == .words ? "词库共" : "语法共" }
    var groupUnit: String { self == .words ? "个词单" : "组" }
    /// 新建计划默认每组条数：单词默认 50，语法条目少、默认每组 20 条更易起步。
    var defaultItemsPerList: Int { self == .words ? 50 : 20 }
}

/// 词单 / 语法分组的划分规则：按每份内容量反推组数，避免大词书被塞进过少的大词单。
enum PlanPartition {
    static let minListCount = 10
    static let maxListCount = 600
    static let minItemsPerList = 20
    static let maxItemsPerList = 150
    static let defaultItemsPerList = 50
    static let preferredItemsPerList = [20, 30, 50, 80, 100, 150]

    /// 词单数允许范围，同时受「每组 20–150 条」与「10–600 组」约束；小体量内容至少按条目数钳制。
    static func listCountRange(total: Int) -> ClosedRange<Int> {
        let total = max(0, total)
        guard total > 0 else { return 1...1 }
        // 只有内容量足以支撑「至少 10 组、每组至少 20 条」时才套用这套下限，
        // 避免 N5 语法（140 条）等小体量内容被钳成固定的「10 组、每组 14 条」。
        if total >= minListCount * minItemsPerList {
            let lower = min(total, max(minListCount, ceilDiv(total, maxItemsPerList)))
            let upper = max(lower, min(total, min(maxListCount, total / minItemsPerList)))
            return lower...upper
        }
        let lower = min(total, max(1, ceilDiv(total, maxItemsPerList)))
        let minSmallGroup = total < 50 ? 1 : 5
        let smallUpper = max(1, min(total, min(60, total / minSmallGroup)))
        let upper = max(lower, smallUpper)
        return lower...upper
    }

    /// 默认按每组 `targetPerList` 条计算，并落在允许范围内。
    static func defaultListCount(total: Int, targetPerList: Int = defaultItemsPerList) -> Int {
        guard total > 0 else { return 1 }
        let range = listCountRange(total: total)
        let target = ceilDiv(total, max(1, targetPerList))
        return min(max(target, range.lowerBound), range.upperBound)
    }

    /// 由用户选定的每份数量换算词单数。
    static func listCount(forPerList perList: Int, total: Int) -> Int {
        guard total > 0 else { return 1 }
        let range = listCountRange(total: total)
        let target = ceilDiv(total, max(1, perList))
        return min(max(target, range.lowerBound), range.upperBound)
    }

    /// 当前词单数对应的每份内容量；词单数越界时按允许范围钳制。
    static func perList(total: Int, listCount: Int) -> Int {
        guard total > 0 else { return 0 }
        let range = listCountRange(total: total)
        let n = min(max(listCount, range.lowerBound), range.upperBound)
        return ceilDiv(total, n)
    }

    /// 词单数钳制到当前总量允许的范围。
    static func clampedListCount(_ listCount: Int, total: Int) -> Int {
        guard total > 0 else { return 1 }
        let range = listCountRange(total: total)
        return min(max(listCount, range.lowerBound), range.upperBound)
    }

    /// 实际生成的词单数量：建计划时按所选词单数均衡划分，每组至少 1 条，因此恒等于钳制后的组数。
    static func actualListCount(total: Int, listCount: Int) -> Int {
        guard total > 0 else { return 0 }
        return clampedListCount(listCount, total: total)
    }

    /// 把 total 条内容均衡分到 listCount 个非空词单：前 remainder 组各多 1 条，实际组数恒为 min(listCount, total)。
    static func balancedSizes(total: Int, listCount: Int) -> [Int] {
        guard total > 0, listCount > 0 else { return [] }
        let n = min(listCount, total)
        let base = total / n
        let extra = total % n
        return (0..<n).map { base + ($0 < extra ? 1 : 0) }
    }

    /// 每词单条数快捷档位：常用档位 + 当前组数对应的实际条数，保证菜单总能显示当前值。
    static func perListChoices(total: Int, listCount: Int) -> [Int] {
        guard total > 0 else { return [0] }
        var values = Set(perListOptions(total: total))
        let current = perList(total: total, listCount: listCount)
        if current > 0 { values.insert(current) }
        return values.sorted()
    }

    /// 每份数量可选值：优先保留常用档位，再去重为当前总量下实际生效的每份数量。
    static func perListOptions(total: Int) -> [Int] {
        guard total > 0 else { return [0] }
        let range = listCountRange(total: total)
        var options = Set<Int>()
        let preferred = total < minListCount * minItemsPerList
            ? [5, 10, 15, 20, 30, 50, 70]
            : preferredItemsPerList
        for target in preferred {
            let count = listCount(forPerList: target, total: total)
            options.insert(perList(total: total, listCount: count))
        }
        for count in [range.lowerBound, range.upperBound, defaultListCount(total: total)] {
            options.insert(perList(total: total, listCount: count))
        }
        return options.sorted()
    }

    private static func ceilDiv(_ value: Int, _ divisor: Int) -> Int {
        (value + divisor - 1) / divisor
    }
}

/// 新建计划时可选的一个内容来源：标准/扩展库的 JLPT 级别，或某本词书 / 精选合集。
struct PlanSourceOption: Identifiable, Hashable {
    enum Kind: Hashable {
        case level(String)
        case collection(String)
    }

    let subject: PlanSubject
    let libraryRaw: String
    let kind: Kind
    let title: String
    /// 来源说明，如「扩展词库 · 词书」「标准词库 · 精选合集」。
    let note: String
    /// 补充说明，如级别副标题或合集原始备注。
    let summary: String
    let total: Int
    let unit: String

    var id: String {
        let kindID: String
        switch kind {
        case .level(let raw): kindID = "level:\(raw)"
        case .collection(let id): kindID = "collection:\(id)"
        }
        return "\(subject.rawValue)|\(libraryRaw)|\(kindID)"
    }

    var extended: Bool { libraryRaw == "extended" }

    var libraryTitle: String {
        switch subject {
        case .words:
            return (VocabLibrary(rawValue: libraryRaw) ?? .standard).title
        case .grammar:
            return (GrammarLibrary(rawValue: libraryRaw) ?? .standard).title
        }
    }

    var countText: String { "\(total) \(unit)" }
}

/// 根据两套内置词库实时列出可选来源，供「新建计划」选择页使用。
enum PlanSourceCatalog {
    static let vocabPlanLevels: [JLPTLevel] = [.n5, .n4, .n3, .n2, .n1]
    static let grammarPlanLevels: [String] = ["N5", "N4", "N3", "N2", "N1"]

    static func sources(for subject: PlanSubject, extended: Bool) -> [PlanSourceOption] {
        switch subject {
        case .words:
            return wordSources(extended: extended)
        case .grammar:
            return grammarSources(extended: extended)
        }
    }

    static func wordSource(for level: JLPTLevel, library: VocabLibrary) -> PlanSourceOption {
        let count = VocabStore.shared.wordCount(for: level, library: library)
        return PlanSourceOption(
            subject: .words,
            libraryRaw: library.rawValue,
            kind: .level(level.rawValue),
            title: level.title,
            note: "\(library.title) · JLPT 分级",
            summary: level.subtitle,
            total: count,
            unit: "词"
        )
    }

    static func wordSource(for collection: VocabCollection, library: VocabLibrary) -> PlanSourceOption {
        let count = VocabStore.shared.wordCount(in: collection, library: library)
        let kind = collection.id.hasPrefix("book:") ? "扩展词书" : (library == .standard ? "精选合集" : "词书")
        return PlanSourceOption(
            subject: .words,
            libraryRaw: library.rawValue,
            kind: .collection(collection.id),
            title: collection.name,
            note: "\(library.title) · \(kind)",
            summary: collection.note,
            total: count,
            unit: "词"
        )
    }

    static func grammarSource(level: String, library: GrammarLibrary) -> PlanSourceOption {
        let count = GrammarStore.shared.pointCount(level: level, library: library)
        return PlanSourceOption(
            subject: .grammar,
            libraryRaw: library.rawValue,
            kind: .level(level),
            title: GrammarStore.levelTitle(level),
            note: "\(library.title) · JLPT 分级",
            summary: "按 JLPT 级别划分的语法条目",
            total: count,
            unit: "条"
        )
    }

    static func grammarSource(for collection: GrammarCollection, library: GrammarLibrary) -> PlanSourceOption {
        let count = GrammarStore.shared.pointCount(in: collection, library: library)
        let kind = collection.id.hasPrefix("book:") ? "扩展词书" : (library == .standard ? "精选合集" : "词书")
        return PlanSourceOption(
            subject: .grammar,
            libraryRaw: library.rawValue,
            kind: .collection(collection.id),
            title: collection.name,
            note: "\(library.title) · \(kind)",
            summary: collection.note,
            total: count,
            unit: "条"
        )
    }

    private static func wordSources(extended: Bool) -> [PlanSourceOption] {
        let library: VocabLibrary = extended ? .extended : .standard
        let levelSources = vocabPlanLevels.map { wordSource(for: $0, library: library) }
        let collectionSources = VocabStore.shared.collections(for: library).map {
            wordSource(for: $0, library: library)
        }
        return levelSources + collectionSources
    }

    private static func grammarSources(extended: Bool) -> [PlanSourceOption] {
        let library: GrammarLibrary = extended ? .extended : .standard
        let levelSources = grammarPlanLevels.map { grammarSource(level: $0, library: library) }
        let collectionSources = GrammarStore.shared.collections(for: library).map {
            grammarSource(for: $0, library: library)
        }
        return levelSources + collectionSources
    }
}
