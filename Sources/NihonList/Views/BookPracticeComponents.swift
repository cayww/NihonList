import SwiftUI

/// 从生词本 / 语法本进入的练习类型。
enum BookPracticeRoute: String, Identifiable {
    case spelling
    case quiz

    var id: String { rawValue }
}

/// 生词本与语法本顶部共用的双入口练习栏。
struct BookPracticeEntryBar: View {
    let spellingTitle: String
    let quizTitle: String
    let onSpelling: () -> Void
    let onQuiz: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            entryButton(title: spellingTitle, systemImage: "square.grid.2x2", action: onSpelling)
            Divider()
                .frame(height: 22)
            entryButton(title: quizTitle, systemImage: "bolt.fill", action: onQuiz)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.card)
        )
    }

    private func entryButton(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.brandAccent)
                .frame(maxWidth: .infinity, minHeight: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// 生词练习范围筛选：沿用听写播放列表的 plain List 与右侧圆形勾选样式。
struct WordPracticeFilterSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let words: [VocabWord]
    @Binding var selectedIDs: Set<String>

    var body: some View {
        NavigationStack {
            List {
                ForEach(words) { word in
                    let included = selectedIDs.contains(word.id)
                    Button {
                        toggle(word.id)
                    } label: {
                        HStack(spacing: 8) {
                            Text(word.w)
                                .font(.system(size: 17))
                                .foregroundColor(included ? .primary : Color.secondary.opacity(0.55))
                                .lineLimit(1)
                            if word.k != word.w {
                                Text(word.k)
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Text(store.meaning(for: word))
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                            Image(systemName: included ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20))
                                .foregroundColor(included ? .brandAccent : Color.secondary.opacity(0.4))
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(word.w)，\(store.meaning(for: word))")
                    .accessibilityValue(included ? "已勾选" : "未勾选")
                }
            }
            .listStyle(.plain)
            .navigationTitle("筛选生词（\(words.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func toggle(_ id: String) {
        var next = selectedIDs
        if next.contains(id) {
            next.remove(id)
        } else {
            next.insert(id)
        }
        selectedIDs = next
    }
}

/// 语法练习范围筛选：与听写播放列表一致的 plain List 样式。
struct GrammarPracticeFilterSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let points: [GrammarPoint]
    @Binding var selectedIDs: Set<String>

    var body: some View {
        NavigationStack {
            List {
                ForEach(points) { point in
                    let included = selectedIDs.contains(point.id)
                    Button {
                        toggle(point.id)
                    } label: {
                        HStack(spacing: 8) {
                            Text(point.pattern)
                                .font(.system(size: 17))
                                .foregroundColor(included ? .primary : Color.secondary.opacity(0.55))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer(minLength: 6)
                            Text(filterMeaning(for: point))
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                            Image(systemName: included ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20))
                                .foregroundColor(included ? .brandAccent : Color.secondary.opacity(0.4))
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(point.pattern)，\(filterMeaning(for: point))")
                    .accessibilityValue(included ? "已勾选" : "未勾选")
                }
            }
            .listStyle(.plain)
            .navigationTitle("筛选语法（\(points.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func filterMeaning(for point: GrammarPoint) -> String {
        let meaning = store.grammarMeaning(for: point).trimmingCharacters(in: .whitespacesAndNewlines)
        return meaning.isEmpty ? point.category : meaning
    }

    private func toggle(_ id: String) {
        var next = selectedIDs
        if next.contains(id) {
            next.remove(id)
        } else {
            next.insert(id)
        }
        selectedIDs = next
    }
}