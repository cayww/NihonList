import SwiftUI
import UIKit

/// Markdown 文字编辑器的快捷格式动作。
enum MarkdownFormatAction: CaseIterable, Identifiable {
    case heading
    case bold
    case list
    case todo
    case quote
    case code

    var id: String { String(describing: self) }

    var title: String {
        switch self {
        case .heading: return "标题"
        case .bold: return "加粗"
        case .list: return "列表"
        case .todo: return "待办"
        case .quote: return "引用"
        case .code: return "代码"
        }
    }

    var systemImage: String {
        switch self {
        case .heading: return "textformat.size"
        case .bold: return "bold"
        case .list: return "list.bullet"
        case .todo: return "checkmark.square"
        case .quote: return "text.quote"
        case .code: return "chevron.left.forwardslash.chevron.right"
        }
    }

    fileprivate var linePrefix: String? {
        switch self {
        case .heading: return "## "
        case .list: return "- "
        case .todo: return "- [ ] "
        case .quote: return "> "
        case .bold, .code: return nil
        }
    }

    fileprivate var wrap: (prefix: String, suffix: String, placeholder: String)? {
        switch self {
        case .bold: return ("**", "**", "粗体文字")
        case .code: return ("`", "`", "代码")
        default: return nil
        }
    }
}

/// 持有当前文字输入控件，供格式按钮直接改写选区并同步回 SwiftUI 绑定。
final class MarkdownTextController: ObservableObject {
    weak var textView: UITextView?
    var onTextChange: ((String) -> Void)?

    func apply(_ action: MarkdownFormatAction) {
        guard let textView else { return }
        let original = textView.text ?? ""
        let ns = original as NSString
        let selection = textView.selectedRange
        let safeLocation = min(max(selection.location, 0), ns.length)
        let safeLength = min(max(selection.length, 0), ns.length - safeLocation)
        let safeSelection = NSRange(location: safeLocation, length: safeLength)
        let replacement: String
        let newSelection: NSRange

        if let prefix = action.linePrefix {
            let lineRange = ns.lineRange(for: safeSelection)
            let block = ns.substring(with: lineRange)
            let hasTrailingNewline = block.hasSuffix("\n")
            var lines = block.components(separatedBy: "\n")
            if hasTrailingNewline { lines.removeLast() }
            let nonEmptyLines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            let shouldRemove = !nonEmptyLines.isEmpty && nonEmptyLines.allSatisfy { $0.hasPrefix(prefix) }
            let transformedLines = lines.map { line -> String in
                if shouldRemove {
                    return line.hasPrefix(prefix) ? String(line.dropFirst(prefix.count)) : line
                }
                if line.hasPrefix(prefix) { return line }
                if line.isEmpty && lines.count == 1 {
                    return prefix
                }
                return prefix + line
            }
            let transformed = transformedLines.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")
            replacement = ns.replacingCharacters(in: lineRange, with: transformed)
            if safeSelection.length == 0, lines.count == 1 {
                var cursor = safeSelection.location
                if shouldRemove {
                    if cursor >= lineRange.location + prefix.count {
                        cursor -= prefix.count
                    }
                } else {
                    cursor += prefix.count
                }
                newSelection = NSRange(location: max(lineRange.location, cursor), length: 0)
            } else {
                newSelection = NSRange(
                    location: lineRange.location + (transformed as NSString).length,
                    length: 0
                )
            }
        } else if let wrap = action.wrap {
            let selectedText = ns.substring(with: safeSelection)
            let inner = selectedText.isEmpty ? wrap.placeholder : selectedText
            let inserted = wrap.prefix + inner + wrap.suffix
            replacement = ns.replacingCharacters(in: safeSelection, with: inserted)
            newSelection = NSRange(
                location: safeSelection.location + (wrap.prefix as NSString).length,
                length: (inner as NSString).length
            )
        } else {
            return
        }

        textView.text = replacement
        textView.selectedRange = newSelection
        onTextChange?(replacement)
        textView.becomeFirstResponder()
        textView.scrollRangeToVisible(newSelection)
    }
}

/// 替代 SwiftUI TextEditor 的 UITextView 封装，支持读取和改写当前选区。
struct MarkdownTextEditor: UIViewRepresentable {
    @Binding var text: String
    let controller: MarkdownTextController

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.backgroundColor = .clear
        textView.isOpaque = false
        textView.textColor = .label
        textView.font = .systemFont(ofSize: 16)
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 8, bottom: 12, right: 8)
        textView.textContainer.lineFragmentPadding = 0
        textView.keyboardDismissMode = .interactive
        textView.alwaysBounceVertical = true
        textView.text = text
        controller.textView = textView
        controller.onTextChange = { [weak coordinator = context.coordinator] newText in
            coordinator?.setText(newText)
        }
        return textView
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        context.coordinator.text = $text
        if uiView.text != text {
            uiView.text = text
        }
        controller.textView = uiView
        controller.onTextChange = { [weak coordinator = context.coordinator] newText in
            coordinator?.setText(newText)
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func textViewDidChange(_ textView: UITextView) {
            if text.wrappedValue != textView.text {
                text.wrappedValue = textView.text
            }
        }

        func setText(_ newText: String) {
            if text.wrappedValue != newText {
                text.wrappedValue = newText
            }
        }
    }
}

/// 文字编辑模式下的 Markdown 快捷工具栏。
struct MarkdownFormattingBar: View {
    let controller: MarkdownTextController

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(MarkdownFormatAction.allCases) { action in
                    Button {
                        controller.apply(action)
                        ToolHaptic.tap()
                    } label: {
                        Label(action.title, systemImage: action.systemImage)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(Color.softFill)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(action.title)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(AppBackground())
        .overlay(alignment: .bottom) {
            Divider().opacity(0.35)
        }
    }
}