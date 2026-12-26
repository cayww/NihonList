import Foundation

enum SpellingInputMode: String, CaseIterable, Identifiable {
    case tiles
    case typing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tiles: return "点选字符"
        case .typing: return "键盘输入"
        }
    }
}

enum SpellingForm: String, CaseIterable, Identifiable {
    case kana
    case japanese

    var id: String { rawValue }

    var title: String {
        switch self {
        case .kana: return "纯假名"
        case .japanese: return "日文书写"
        }
    }

    var explanation: String {
        switch self {
        case .kana: return "仅按假名读音作答。"
        case .japanese: return "按日文标准书写形式作答，纯假名词保持假名。"
        }
    }

    func targetText(kana: String, japanese: String) -> String {
        switch self {
        case .kana:
            return kana
        case .japanese:
            return japanese.isEmpty ? kana : japanese
        }
    }

    func targetText(for word: VocabWord) -> String {
        targetText(kana: word.k, japanese: word.w)
    }

    func targetCharacters(from text: String) -> [String] {
        text.filter { !$0.isWhitespace }.map { String($0) }
    }

    func targetCharacters(for word: VocabWord) -> [String] {
        targetCharacters(from: targetText(for: word))
    }

    func targetCharacters(kana: String, japanese: String) -> [String] {
        targetCharacters(from: targetText(kana: kana, japanese: japanese))
    }

    /// 打字输入归一化：全半角统一、去空白、片假名转平假名、忽略大小写；
    /// 同时把「〜 / ∼ / ~ / ～」「_」等占位符以及弯引号统一，避免用户被词库排版符号卡住。
    /// 日文书写形下再走一遍公共归一化，兼容简体中文输入（时间 → 時間、对 → 対）。
    func normalizedAnswer(_ text: String) -> String {
        let compact = String(text.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace })
        let cleaned = Self.toHiragana(compact)
            .lowercased()
            .replacingOccurrences(of: "~", with: "")
            .replacingOccurrences(of: "～", with: "")
            .replacingOccurrences(of: "∼", with: "")
            .replacingOccurrences(of: "〜", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
        guard self == .japanese else { return cleaned }
        return SearchTextNormalizer.normalize(cleaned)
    }

    private static func toHiragana(_ text: String) -> String {
        var out = String()
        out.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            let value = scalar.value
            let shouldConvert = (0x30A1...0x30F6).contains(value) || (0x30FD...0x30FE).contains(value)
            if shouldConvert, let mapped = Unicode.Scalar(value - 0x60) {
                out.unicodeScalars.append(mapped)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}
