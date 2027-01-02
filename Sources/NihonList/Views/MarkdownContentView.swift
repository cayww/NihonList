import SwiftUI

/// AI 释义的 Markdown 展示：支持标题、段落、无序 / 有序列表、引用、代码块与分隔线。
/// 解析失败（不支持的语法、未闭合代码块等）时自动回退显示模型原文。
struct MarkdownContentView: View {
    let source: String
    var baseSize: CGFloat = 15
    /// 非空时预览里的待办复选框可点按，回调参数为该待办在文中的序号（从 0 开始）。
    var onToggleTask: ((Int) -> Void)? = nil

    var body: some View {
        if let blocks = try? MarkdownBlockParser.parse(source) {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    blockView(block)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(source)
                .font(.system(size: baseSize))
                .foregroundColor(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(text)
                .font(.system(size: headingSize(level), weight: .semibold))
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, level <= 2 ? 2 : 0)

        case .paragraph(let text):
            Text(text)
                .font(.system(size: baseSize))
                .foregroundColor(.primary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

        case .bullet(let depth, let text):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(depth == 0 ? "•" : "◦")
                    .font(.system(size: baseSize, weight: .semibold))
                    .foregroundColor(.brandAccent)
                Text(text)
                    .font(.system(size: baseSize))
                    .foregroundColor(.primary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(depth) * 14)

        case .task(let depth, let isDone, let text, let taskIndex):
            HStack(alignment: onToggleTask == nil ? .firstTextBaseline : .top, spacing: 7) {
                if let onToggleTask {
                    Button {
                        onToggleTask(taskIndex)
                    } label: {
                        Image(systemName: isDone ? "checkmark.square.fill" : "square")
                            .font(.system(size: baseSize, weight: .medium))
                            .foregroundColor(isDone ? Color.brandAccent : Color.secondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isDone ? "取消完成待办" : "标记待办为已办")
                } else {
                    Image(systemName: isDone ? "checkmark.square.fill" : "square")
                        .font(.system(size: baseSize - 1, weight: .medium))
                        .foregroundColor(isDone ? Color.brandAccent : Color.secondary)
                }
                Text(text)
                    .font(.system(size: baseSize))
                    .foregroundColor(isDone ? Color.secondary : Color.primary)
                    .strikethrough(isDone, color: .secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard let onToggleTask else { return }
                        onToggleTask(taskIndex)
                    }
            }
            .padding(.leading, CGFloat(depth) * 14)

        case .ordered(let number, let depth, let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(number).")
                    .font(.system(size: baseSize, weight: .medium))
                    .foregroundColor(.brandAccent)
                    .monospacedDigit()
                Text(text)
                    .font(.system(size: baseSize))
                    .foregroundColor(.primary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(depth) * 14)

        case .quote(let text):
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Color.brandAccent.opacity(0.55))
                    .frame(width: 3)
                Text(text)
                    .font(.system(size: baseSize))
                    .foregroundColor(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .fixedSize(horizontal: false, vertical: true)

        case .code(let content):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(content)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundColor(.primary)
                    .padding(10)
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(.tertiarySystemFill))
            )

        case .rule:
            Divider()
        }
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return baseSize + 6
        case 2: return baseSize + 4
        case 3: return baseSize + 2
        default: return baseSize + 1
        }
    }
}

enum MarkdownParseError: Error {
    case invalidSyntax
    case unclosedCodeFence
    case empty
}

enum MarkdownBlock {
    case heading(level: Int, text: AttributedString)
    case paragraph(AttributedString)
    case bullet(depth: Int, text: AttributedString)
    case task(depth: Int, isDone: Bool, text: AttributedString, index: Int)
    case ordered(number: String, depth: Int, text: AttributedString)
    case quote(AttributedString)
    case code(String)
    case rule
}

enum MarkdownBlockParser {
    static func parse(_ raw: String) throws -> [MarkdownBlock] {
        let (_, lines, _) = try scanSource(from: raw)
        var blocks: [MarkdownBlock] = []
        var paragraphLines: [String] = []
        var index = 0
        var taskIndex = 0

        func flushParagraph() throws {
            guard !paragraphLines.isEmpty else { return }
            let joined = paragraphLines.joined(separator: "\n")
            blocks.append(.paragraph(try inline(joined)))
            paragraphLines.removeAll()
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                try flushParagraph()
                index += 1
                continue
            }

            // 代码块
            if trimmed.hasPrefix("```") {
                try flushParagraph()
                index += 1
                var codeLines: [String] = []
                var closed = false
                while index < lines.count {
                    let candidate = lines[index]
                    if candidate.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        closed = true
                        index += 1
                        break
                    }
                    codeLines.append(candidate)
                    index += 1
                }
                guard closed else { throw MarkdownParseError.unclosedCodeFence }
                blocks.append(.code(codeLines.joined(separator: "\n")))
                continue
            }

            // 分隔线
            if isRule(trimmed) {
                try flushParagraph()
                blocks.append(.rule)
                index += 1
                continue
            }

            // 标题
            if let heading = headingMatch(trimmed) {
                try flushParagraph()
                blocks.append(.heading(level: heading.level, text: try inline(heading.text)))
                index += 1
                continue
            }

            // 引用（合并连续引用行）
            if trimmed.hasPrefix(">") {
                try flushParagraph()
                var quoteLines: [String] = []
                while index < lines.count {
                    let next = lines[index].trimmingCharacters(in: .whitespaces)
                    guard next.hasPrefix(">") else { break }
                    let content = String(next.dropFirst()).trimmingCharacters(in: .whitespaces)
                    quoteLines.append(content)
                    index += 1
                }
                blocks.append(.quote(try inline(quoteLines.joined(separator: "\n"))))
                continue
            }

            // 任务列表
            if let task = taskMatch(line) {
                try flushParagraph()
                blocks.append(.task(
                    depth: task.depth,
                    isDone: task.isDone,
                    text: try inline(task.text),
                    index: taskIndex
                ))
                taskIndex += 1
                index += 1
                continue
            }

            // 无序列表
            if let bullet = bulletMatch(line) {
                try flushParagraph()
                blocks.append(.bullet(depth: bullet.depth, text: try inline(bullet.text)))
                index += 1
                continue
            }

            // 有序列表
            if let ordered = orderedMatch(line) {
                try flushParagraph()
                blocks.append(.ordered(
                    number: ordered.number,
                    depth: ordered.depth,
                    text: try inline(ordered.text)
                ))
                index += 1
                continue
            }

            paragraphLines.append(line)
            index += 1
        }

        try flushParagraph()
        guard !blocks.isEmpty else { throw MarkdownParseError.empty }
        return blocks
    }

    /// 与 `parse` 完全一致的预处理（换行归一化、去首尾空白、剥整篇外层代码围栏）。
    /// 返回原文行数组（用于按行号回写）与参与解析的行切片在原数组中的起始下标。
    private static func scanSource(from raw: String) throws -> (allLines: [String], scanLines: [String], startIndex: Int) {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let trimmedAll = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAll.isEmpty else { throw MarkdownParseError.empty }
        let source = unwrapOuterFence(trimmedAll)
        let allLines = normalized.components(separatedBy: "\n")
        let scanLines = source.components(separatedBy: "\n")
        let startIndex: Int
        if let range = normalized.range(of: source, options: .backwards) {
            startIndex = normalized[..<range.lowerBound].reduce(0) { $0 + ($1 == "\n" ? 1 : 0) }
        } else {
            startIndex = 0
        }
        return (allLines, scanLines, startIndex)
    }

    /// 返回扫描行中任务行所在的原文行号（跳过围栏代码块，与 `parse` 的 `.task` 顺序一一对应）。
    private static func taskLineNumbers(in raw: String) -> (allLines: [String], lineNumbers: [Int]) {
        guard let (allLines, scanLines, startIndex) = try? scanSource(from: raw) else {
            return (raw.components(separatedBy: "\n"), [])
        }
        var lineNumbers: [Int] = []
        var inCode = false
        for (offset, line) in scanLines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                inCode.toggle()
                continue
            }
            guard !inCode else { continue }
            if trimmed.isEmpty { continue }
            if taskMatch(line) != nil {
                lineNumbers.append(startIndex + offset)
            }
        }
        return (allLines, lineNumbers)
    }

    /// 文档是否包含任务列表项（跳过围栏代码块内的示例文本）。
    static func containsTask(_ raw: String) -> Bool {
        !taskLineNumbers(in: raw).lineNumbers.isEmpty
    }

    /// 切换第 `taskIndex` 个任务项的完成状态（`[ ]` ↔ `[x]`），与渲染的 `.task` 序号严格一致。
    static func togglingTask(in raw: String, taskIndex: Int) -> String {
        guard taskIndex >= 0 else { return raw }
        let (allLines, lineNumbers) = taskLineNumbers(in: raw)
        guard taskIndex < lineNumbers.count else { return raw }
        let lineIdx = lineNumbers[taskIndex]
        var line = allLines[lineIdx]

        // 定位列表符号之后的 `[x]` / `[ ]`（该行已通过 taskMatch 校验，结构确定存在）。
        var cursor = line.startIndex
        while cursor < line.endIndex, line[cursor].isWhitespace {
            cursor = line.index(after: cursor)
        }
        guard cursor < line.endIndex else { return raw }
        cursor = line.index(after: cursor) // 跳过 - / * / +
        while cursor < line.endIndex, line[cursor].isWhitespace {
            cursor = line.index(after: cursor)
        }
        // cursor 指向 `[`（taskMatch 已确认）
        guard cursor < line.endIndex, line[cursor] == "[" else { return raw }
        let innerIdx = line.index(after: cursor)
        guard innerIdx < line.endIndex else { return raw }
        let replacement = line[innerIdx] == " " ? "x" : " "
        line.replaceSubrange(innerIdx...innerIdx, with: replacement)

        var updated = allLines
        updated[lineIdx] = line
        return updated.joined(separator: "\n")
    }

    /// 如果模型把整段内容包在单个 ``` 围栏内，剥掉外层围栏再解析。
    private static func unwrapOuterFence(_ text: String) -> String {
        guard text.hasPrefix("```"), text.hasSuffix("```"), text.count > 6 else { return text }
        let lines = text.components(separatedBy: "\n")
        guard lines.count >= 2,
              lines.first?.trimmingCharacters(in: .whitespaces).hasPrefix("```") == true,
              lines.last?.trimmingCharacters(in: .whitespaces) == "```" else { return text }
        let inner = lines.dropFirst().dropLast().joined(separator: "\n")
        guard !inner.contains("```") else { return text }
        return inner.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func headingMatch(_ trimmed: String) -> (level: Int, text: String)? {
        let hashes = trimmed.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes) else { return nil }
        var rest = String(trimmed.dropFirst(hashes)).trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        while rest.hasSuffix("#") && rest.count > 1 {
            rest.removeLast()
        }
        let text = rest.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return (hashes, text)
    }

    private static func isRule(_ trimmed: String) -> Bool {
        let compact = trimmed.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3 else { return false }
        let chars = Set(compact)
        return chars.count == 1 && (chars.first == "-" || chars.first == "*" || chars.first == "_")
    }

    private static func leadingDepth(_ line: String) -> Int {
        var spaces = 0
        for ch in line {
            if ch == " " { spaces += 1 }
            else if ch == "\t" { spaces += 2 }
            else { break }
        }
        return min(spaces / 2, 3)
    }

    private static func bulletMatch(_ line: String) -> (depth: Int, text: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.first, "-*+".contains(first) else { return nil }
        let after = trimmed.dropFirst()
        guard after.first == " " || after.first == "\t" else { return nil }
        let text = after.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return (leadingDepth(line), text)
    }

    private static func taskMatch(_ line: String) -> (depth: Int, isDone: Bool, text: String)? {
        guard let bullet = bulletMatch(line) else { return nil }
        let content = bullet.text
        let marker = Array(content)
        guard marker.count >= 3,
              marker[0] == "[",
              marker[2] == "]",
              marker[1] == " " || marker[1] == "x" || marker[1] == "X" else {
            return nil
        }

        var text = String(content.dropFirst(3))
        if text.hasPrefix(" ") {
            text.removeFirst()
        }
        return (bullet.depth, marker[1] != " ", text)
    }

    private static func orderedMatch(_ line: String) -> (number: String, depth: Int, text: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let digits = trimmed.prefix(while: { $0.isNumber })
        guard !digits.isEmpty, digits.count <= 3 else { return nil }
        let afterDigits = trimmed.dropFirst(digits.count)
        guard let marker = afterDigits.first, marker == "." || marker == ")" else { return nil }
        let afterMarker = afterDigits.dropFirst()
        guard afterMarker.first == " " else { return nil }
        let text = afterMarker.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return (String(digits), leadingDepth(line), text)
    }

    private static func inline(_ text: String) throws -> AttributedString {
        do {
            var attr = try AttributedString(
                markdown: text,
                options: .init(
                    allowsExtendedAttributes: false,
                    interpretedSyntax: .inlineOnlyPreservingWhitespace,
                    failurePolicy: .throwError
                )
            )
            for run in attr.runs {
                if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                    attr[run.range].font = .system(size: 14, design: .monospaced)
                }
            }
            return attr
        } catch {
            throw MarkdownParseError.invalidSyntax
        }
    }
}
