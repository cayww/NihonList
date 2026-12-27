import SwiftUI

/// 单词笔记顶部的参考信息：读音、词性、级别、词频、释义、补充与例句。
struct WordNoteReferenceCard: View {
    let word: VocabWord
    let meaning: String
    let maxContentHeight: CGFloat

    var body: some View {
        NoteReferenceCard(
            title: "单词",
            systemImage: "character.book.closed",
            maxContentHeight: maxContentHeight
        ) {
            WordNoteReferenceContent(word: word, meaning: meaning)
        }
    }
}

/// 语法笔记顶部的参考信息：读音、级别、分类、含义、接续、说明、注意、例句、辨析与关联。
struct GrammarNoteReferenceCard: View {
    let point: GrammarPoint
    let meaningOverride: String?
    let maxContentHeight: CGFloat

    var body: some View {
        NoteReferenceCard(
            title: "语法",
            systemImage: "text.book.closed",
            maxContentHeight: maxContentHeight
        ) {
            GrammarNoteReferenceContent(point: point, meaningOverride: meaningOverride)
        }
    }
}

/// 可折叠、内容超高时内部滚动的参考信息外框，和题目上下文卡片保持同一套视觉。
private struct NoteReferenceCard<Content: View>: View {
    let title: String
    let systemImage: String
    let maxContentHeight: CGFloat
    let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var contentHeight: CGFloat = 0

    init(
        title: String,
        systemImage: String,
        maxContentHeight: CGFloat,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.systemImage = systemImage
        self.maxContentHeight = maxContentHeight
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.primary)
                    Spacer(minLength: 8)
                    Text(expanded ? "收起" : "展开")
                        .font(.system(size: 13))
                        .foregroundColor(.brandAccent)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title)参考，\(expanded ? "已展开" : "已收起")")

            if expanded {
                ScrollView(.vertical, showsIndicators: true) {
                    content
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            GeometryReader { proxy in
                                Color.clear.preference(key: NoteReferenceHeightKey.self, value: proxy.size.height)
                            }
                        )
                }
                .frame(height: min(max(contentHeight, 1), maxContentHeight))
                .onPreferenceChange(NoteReferenceHeightKey.self) { newHeight in
                    contentHeight = newHeight
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }
}

private struct WordNoteReferenceContent: View {
    let word: VocabWord
    let meaning: String

    private var metaText: String {
        var parts: [String] = []
        let kana = word.k.trimmingCharacters(in: .whitespacesAndNewlines)
        if !kana.isEmpty, kana != word.w { parts.append(kana) }
        let level = word.l.trimmingCharacters(in: .whitespacesAndNewlines)
        if !level.isEmpty { parts.append(level.hasPrefix("JLPT") ? level : "JLPT \(level)") }
        if let pos = word.p?.trimmingCharacters(in: .whitespacesAndNewlines), !pos.isEmpty {
            parts.append(pos)
        }
        if let accent = word.a?.trimmingCharacters(in: .whitespacesAndNewlines), !accent.isEmpty {
            parts.append("音调 \(accent)")
        }
        if let fr = word.fr {
            parts.append("词频 #\(fr)")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !metaText.isEmpty {
                Text(metaText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            let meaningText = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
            if !meaningText.isEmpty {
                referenceField("中文释义", meaningText, emphasized: true)
            }

            if let note = word.n?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                referenceField("补充", note)
            }

            if let sentences = word.s, !sentences.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("例句 / 关联词")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                    ForEach(Array(sentences.enumerated()), id: \.offset) { _, sentence in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                if let t = sentence.t, !t.isEmpty {
                                    Text(t == "関" ? "关联" : t)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(.secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Capsule().fill(Color.softFill))
                                }
                                Text(sentence.j)
                                    .font(.system(size: 15))
                                    .foregroundColor(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let r = sentence.r, !r.isEmpty, r != sentence.j {
                                Text(r)
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if !sentence.z.isEmpty {
                                Text(sentence.z)
                                    .font(.system(size: 14))
                                    .foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct GrammarNoteReferenceContent: View {
    let point: GrammarPoint
    let meaningOverride: String?

    private var metaText: String {
        var parts: [String] = []
        let kana = point.kana.trimmingCharacters(in: .whitespacesAndNewlines)
        if !kana.isEmpty, kana != point.pattern { parts.append(kana) }
        if !point.level.isEmpty { parts.append(GrammarStore.levelTitle(point.level)) }
        if !point.category.isEmpty { parts.append(point.category) }
        if point.basis == "基准外" { parts.append("基准外") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !metaText.isEmpty {
                Text(metaText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            let cleanOverride = meaningOverride?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if point.senses.isEmpty {
                let meaning = (cleanOverride.isEmpty ? point.meaning : cleanOverride)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !meaning.isEmpty {
                    referenceField("含义", meaning, emphasized: true)
                }
            } else {
                ForEach(Array(point.senses.enumerated()), id: \.offset) { index, sense in
                    if index > 0 {
                        Divider()
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        if point.senses.count > 1 {
                            Text("用法 \(index + 1)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.brandAccent)
                        }
                        let senseMeaning = (index == 0 && !cleanOverride.isEmpty) ? cleanOverride : sense.meaning
                        if !senseMeaning.isEmpty {
                            referenceField("含义", senseMeaning, emphasized: true)
                        }
                        if !sense.jpMeaning.isEmpty {
                            referenceField("日文释义", sense.jpMeaning)
                        }
                        if !sense.connection.isEmpty {
                            referenceField("接续", sense.connection)
                        }
                        if !sense.explainCN.isEmpty {
                            referenceField("说明", sense.explainCN)
                        }
                        if !sense.attentionCN.isEmpty {
                            referenceField("注意", sense.attentionCN)
                        }
                        if !sense.examples.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("例句")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(.secondary)
                                ForEach(Array(sense.examples.enumerated()), id: \.offset) { _, example in
                                    VStack(alignment: .leading, spacing: 3) {
                                        GrammarHighlightedText(raw: example.jp)
                                            .font(.system(size: 15))
                                            .fixedSize(horizontal: false, vertical: true)
                                        if let reading = example.r, !reading.isEmpty, reading != example.jp {
                                            Text(reading)
                                                .font(.system(size: 13))
                                                .foregroundColor(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        if !example.zh.isEmpty {
                                            Text(example.zh)
                                                .font(.system(size: 14))
                                                .foregroundColor(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            if !point.comparisons.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("辨析")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                    ForEach(Array(point.comparisons.enumerated()), id: \.offset) { _, comparison in
                        VStack(alignment: .leading, spacing: 3) {
                            if !comparison.names.isEmpty {
                                Text(comparison.names.joined(separator: " / "))
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.brandAccent)
                            }
                            Text(comparison.text)
                                .font(.system(size: 14))
                                .foregroundColor(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            if !point.similar.isEmpty {
                Divider()
                referenceField("近义 / 关联", point.similar.joined(separator: "、"))
            }
        }
    }
}

private func referenceField(_ title: String, _ content: String, emphasized: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 4) {
        Text(title)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(.secondary)
        Text(content)
            .font(.system(size: emphasized ? 15 : 14, weight: emphasized ? .medium : .regular))
            .foregroundColor(.primary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct NoteReferenceHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
