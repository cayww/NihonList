import Foundation

/// 五十音表的假名种类。
enum KanaScriptKind: String, CaseIterable, Identifiable {
    case hiragana
    case katakana

    var id: String { rawValue }
    var title: String { self == .hiragana ? "平假名" : "片假名" }
}

/// 五十音分组：清音（含 ん）、浊音 / 半浊音、拗音。
enum KanaGroup: String, CaseIterable, Identifiable {
    case seion
    case dakuon
    case youon

    var id: String { rawValue }
    var title: String {
        switch self {
        case .seion: return "清音"
        case .dakuon: return "浊音 · 半浊音"
        case .youon: return "拗音"
        }
    }
}

/// 单个假名条目：平假名写法、罗马音、所属分组。
struct KanaItem: Identifiable, Hashable {
    let hira: String
    let romaji: String
    let group: KanaGroup

    var id: String { hira }
    var kata: String { KanaCatalog.toKatakana(hira) }

    func display(_ script: KanaScriptKind) -> String {
        script == .hiragana ? hira : kata
    }
}

/// 五十音数据与转换：五十音表与五十音练习共用同一份假名、罗马音与录音映射。
enum KanaCatalog {
    static let colCount = 5

    /// 清音十行，每行五列；空缺位置为空串。
    static let baseRows: [[String]] = [
        ["あ", "い", "う", "え", "お"],
        ["か", "き", "く", "け", "こ"],
        ["さ", "し", "す", "せ", "そ"],
        ["た", "ち", "つ", "て", "と"],
        ["な", "に", "ぬ", "ね", "の"],
        ["は", "ひ", "ふ", "へ", "ほ"],
        ["ま", "み", "む", "め", "も"],
        ["や", "", "ゆ", "", "よ"],
        ["ら", "り", "る", "れ", "ろ"],
        ["わ", "", "", "", "を"],
    ]

    struct VoicedRow {
        let voiced: [String]
        let semi: [String]?
    }

    /// 浊音四行与半浊音一行，与清音列对齐。
    static let voicedRows: [VoicedRow] = [
        VoicedRow(voiced: ["が", "ぎ", "ぐ", "げ", "ご"], semi: nil),
        VoicedRow(voiced: ["ざ", "じ", "ず", "ぜ", "ぞ"], semi: nil),
        VoicedRow(voiced: ["だ", "ぢ", "づ", "で", "ど"], semi: nil),
        VoicedRow(voiced: ["ば", "び", "ぶ", "べ", "ぼ"], semi: ["ぱ", "ぴ", "ぷ", "ぺ", "ぽ"]),
    ]

    static let youon: [String] = [
        "きゃ", "きゅ", "きょ", "しゃ", "しゅ", "しょ", "ちゃ", "ちゅ", "ちょ",
        "にゃ", "にゅ", "にょ", "ひゃ", "ひゅ", "ひょ", "みゃ", "みゅ", "みょ",
        "りゃ", "りゅ", "りょ", "ぎゃ", "ぎゅ", "ぎょ", "じゃ", "じゅ", "じょ",
        "びゃ", "びゅ", "びょ", "ぴゃ", "ぴゅ", "ぴょ",
    ]

    private static let katakanaSmall: [String: String] = [
        "ゃ": "ャ", "ゅ": "ュ", "ょ": "ョ", "っ": "ッ",
    ]

    private static let katakanaMain: [String: String] = [
        "あ": "ア", "い": "イ", "う": "ウ", "え": "エ", "お": "オ",
        "か": "カ", "き": "キ", "く": "ク", "け": "ケ", "こ": "コ",
        "さ": "サ", "し": "シ", "す": "ス", "せ": "セ", "そ": "ソ",
        "た": "タ", "ち": "チ", "つ": "ツ", "て": "テ", "と": "ト",
        "な": "ナ", "に": "ニ", "ぬ": "ヌ", "ね": "ネ", "の": "ノ",
        "は": "ハ", "ひ": "ヒ", "ふ": "フ", "へ": "ヘ", "ほ": "ホ",
        "ま": "マ", "み": "ミ", "む": "ム", "め": "メ", "も": "モ",
        "や": "ヤ", "ゆ": "ユ", "よ": "ヨ",
        "ら": "ラ", "り": "リ", "る": "ル", "れ": "レ", "ろ": "ロ",
        "わ": "ワ", "を": "ヲ", "ん": "ン",
        "が": "ガ", "ぎ": "ギ", "ぐ": "グ", "げ": "ゲ", "ご": "ゴ",
        "ざ": "ザ", "じ": "ジ", "ず": "ズ", "ぜ": "ゼ", "ぞ": "ゾ",
        "だ": "ダ", "ぢ": "ヂ", "づ": "ヅ", "で": "デ", "ど": "ド",
        "ば": "バ", "び": "ビ", "ぶ": "ブ", "べ": "ベ", "ぼ": "ボ",
        "ぱ": "パ", "ぴ": "ピ", "ぷ": "プ", "ぺ": "ペ", "ぽ": "ポ",
    ]

    /// 假名（平假名写法）→ 罗马音。拗音为两字组合，键与上面的假名列表一致。
    static let romaji: [String: String] = [
        // 清音
        "あ": "a", "い": "i", "う": "u", "え": "e", "お": "o",
        "か": "ka", "き": "ki", "く": "ku", "け": "ke", "こ": "ko",
        "さ": "sa", "し": "shi", "す": "su", "せ": "se", "そ": "so",
        "た": "ta", "ち": "chi", "つ": "tsu", "て": "te", "と": "to",
        "な": "na", "に": "ni", "ぬ": "nu", "ね": "ne", "の": "no",
        "は": "ha", "ひ": "hi", "ふ": "fu", "へ": "he", "ほ": "ho",
        "ま": "ma", "み": "mi", "む": "mu", "め": "me", "も": "mo",
        "や": "ya", "ゆ": "yu", "よ": "yo",
        "ら": "ra", "り": "ri", "る": "ru", "れ": "re", "ろ": "ro",
        "わ": "wa", "を": "wo", "ん": "n",
        // 浊音 / 半浊音
        "が": "ga", "ぎ": "gi", "ぐ": "gu", "げ": "ge", "ご": "go",
        "ざ": "za", "じ": "ji", "ず": "zu", "ぜ": "ze", "ぞ": "zo",
        "だ": "da", "ぢ": "ji", "づ": "zu", "で": "de", "ど": "do",
        "ば": "ba", "び": "bi", "ぶ": "bu", "べ": "be", "ぼ": "bo",
        "ぱ": "pa", "ぴ": "pi", "ぷ": "pu", "ぺ": "pe", "ぽ": "po",
        // 拗音
        "きゃ": "kya", "きゅ": "kyu", "きょ": "kyo",
        "しゃ": "sha", "しゅ": "shu", "しょ": "sho",
        "ちゃ": "cha", "ちゅ": "chu", "ちょ": "cho",
        "にゃ": "nya", "にゅ": "nyu", "にょ": "nyo",
        "ひゃ": "hya", "ひゅ": "hyu", "ひょ": "hyo",
        "みゃ": "mya", "みゅ": "myu", "みょ": "myo",
        "りゃ": "rya", "りゅ": "ryu", "りょ": "ryo",
        "ぎゃ": "gya", "ぎゅ": "gyu", "ぎょ": "gyo",
        "じゃ": "ja", "じゅ": "ju", "じょ": "jo",
        "びゃ": "bya", "びゅ": "byu", "びょ": "byo",
        "ぴゃ": "pya", "ぴゅ": "pyu", "ぴょ": "pyo",
    ]

    /// 少数假名的录音文件名沿用原录音的训令式拼写（与界面显示的罗马音不同）。
    private static let clipOverrides: [String: String] = [
        "ぢ": "di", "づ": "du",
        "しゃ": "sya", "しゅ": "syu", "しょ": "syo",
        "ちゃ": "cya", "ちゅ": "cyu", "ちょ": "cyo",
        "じゃ": "zya", "じゅ": "zyu", "じょ": "zyo",
    ]

    static func toKatakana(_ hira: String) -> String {
        var out = ""
        let chars = Array(hira)
        var i = 0
        while i < chars.count {
            let c = String(chars[i])
            if i + 1 < chars.count, let s = katakanaSmall[String(chars[i + 1])], let m = katakanaMain[c] {
                out += m + s
                i += 2
            } else {
                out += katakanaMain[c] ?? c
                i += 1
            }
        }
        return out
    }

    /// 假名 → 内置真人录音文件名（`kana-<clip>.mp3`）。
    static func clipKey(for hira: String) -> String? {
        guard let roman = romaji[hira] else { return nil }
        return clipOverrides[hira] ?? roman
    }

    /// 全部可练习假名：清音（含 ん）+ 浊音 / 半浊音 + 拗音，共 104 个。
    static let allItems: [KanaItem] = {
        var items: [KanaItem] = []
        for row in baseRows {
            for hira in row where !hira.isEmpty {
                if let roman = romaji[hira] {
                    items.append(KanaItem(hira: hira, romaji: roman, group: .seion))
                }
            }
        }
        if let roman = romaji["ん"] {
            items.append(KanaItem(hira: "ん", romaji: roman, group: .seion))
        }
        for row in voicedRows {
            for hira in row.voiced + (row.semi ?? []) {
                if let roman = romaji[hira] {
                    items.append(KanaItem(hira: hira, romaji: roman, group: .dakuon))
                }
            }
        }
        for hira in youon {
            if let roman = romaji[hira] {
                items.append(KanaItem(hira: hira, romaji: roman, group: .youon))
            }
        }
        return items
    }()

    static func items(in groups: Set<KanaGroup>) -> [KanaItem] {
        allItems.filter { groups.contains($0.group) }
    }

    /// 看假名选读音的 4 个罗马音选项（含正确答案）；干扰项优先取自 `pool`。
    static func romajiOptions(correct: String, item: KanaItem, pool: [KanaItem]) -> [String] {
        var values: [String] = []
        let sameGroup = pool.filter { $0.romaji != correct }.shuffled()
        let others = allItems.filter { $0.romaji != correct }.shuffled()
        for candidate in sameGroup + others {
            if !values.contains(candidate.romaji) {
                values.append(candidate.romaji)
                if values.count == 3 { break }
            }
        }
        return ([correct] + values).shuffled()
    }

    /// 选假名题的 4 个选项（含正确答案）；干扰项优先取自 `pool`，排除同音假名。
    static func kanaOptions(correct: String, script: KanaScriptKind, item: KanaItem, pool: [KanaItem]) -> [String] {
        var values: [String] = []
        let sameGroup = pool.filter { $0.hira != item.hira && $0.romaji != item.romaji }.shuffled()
        let others = allItems.filter { $0.hira != item.hira && $0.romaji != item.romaji }.shuffled()
        for candidate in sameGroup + others {
            let display = candidate.display(script)
            if display != correct && !values.contains(display) {
                values.append(display)
                if values.count == 3 { break }
            }
        }
        return ([correct] + values).shuffled()
    }

    /// 拼假名题目的卡片：正确字符加干扰字符，整体打乱。
    static func spellingTiles(answer: String, script: KanaScriptKind) -> [KanaTile] {
        let target = Array(answer).map(String.init)
        var tiles: [KanaTile] = target.enumerated().map { KanaTile(id: "t\($0.offset)", ch: $0.element) }
        let allChars = Set(allItems.map { $0.display(script) }).filter { $0.count == 1 }
        let extras = allChars.filter { !target.contains($0) }.shuffled().prefix(max(2, 4 - target.count))
        for (i, ch) in extras.enumerated() {
            tiles.append(KanaTile(id: "x\(i)", ch: ch))
        }
        return tiles.shuffled()
    }
}

/// 拼假名题目的一张字符卡片。
struct KanaTile: Identifiable, Equatable {
    let id: String
    let ch: String
}
