import SwiftUI

struct WordRootSection: View {
  let word: VocabWord
  let index: WordRootIndex
  let entry: WordRootIndex.Entry
  @Binding var isExpanded: Bool
  @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

  var body: some View {
    Section {
      if isExpanded {
        if let parts = entry.parts {
          Text(parts.joined(separator: " ＋ "))
            .font(.headline)
            .foregroundStyle(Color.brandAccent)
            .fixedSize(horizontal: false, vertical: true)
        }
        if let note = entry.note {
          Text(note).font(.subheadline).foregroundStyle(.secondary)
        }
        ForEach(entry.roots, id: \.family) { component in
          let family = index.family(for: component)
          let members = index.relatedIDs(for: component, excluding: word.id)
          if members.isEmpty {
            label(family, component)
          } else {
            NavigationLink {
              WordFamilyView(family: family, members: members, sourceID: word.id)
            } label: {
              label(family, component)
            }
            .accessibilityHint("查看同根词")
          }
        }
      }
    } header: {
      Button {
        withAnimation(motionAllowed ? .snappy(duration: 0.22) : nil) {
          isExpanded.toggle()
        }
      } label: {
        HStack(spacing: 6) {
          Text("词根与构词")
          Spacer(minLength: 0)
          Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .rotationEffect(.degrees(isExpanded ? 90 : 0))
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityLabel("词根与构词")
      .accessibilityValue(isExpanded ? "已展开" : "已收起")
      .accessibilityHint(isExpanded ? "点按收起" : "点按展开")
    }
  }

  private func label(_ family: WordRootIndex.Family, _ component: WordRootIndex.Component)
    -> some View
  {
    VStack(alignment: .leading, spacing: 5) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(family.head).font(.headline)
        Text(family.kind).font(.caption.weight(.medium)).foregroundStyle(Color.brandAccent)
          .padding(.horizontal, 7).padding(.vertical, 2)
          .background(Capsule().fill(Color.brandAccent.opacity(0.1)))
      }
      Text(
        family.reading == component.sound
          ? family.reading : "\(family.reading) → \(component.sound)（词中）"
      )
      .font(.subheadline).foregroundStyle(.secondary)
      Text(component.hint).font(.subheadline)
    }
    .padding(.vertical, 3)
  }
}

private struct WordFamilyView: View {
  let family: WordRootIndex.Family
  let members: [[String]]
  let sourceID: String
  @EnvironmentObject private var store: AppStore
  @State private var selected: VocabWord?

  private var words: [VocabWord] {
    let vocab = VocabStore.shared
    let source = vocab.library(for: sourceID)
    return members.compactMap { ids -> VocabWord? in
      let preferred = ids.first { vocab.library(for: $0) == source } ?? ids.first
      return preferred.flatMap { store.word($0) }
    }.sorted { ($0.fr ?? Int.max, $0.k, $0.w) < ($1.fr ?? Int.max, $1.k, $1.w) }
  }

  var body: some View {
    List {
      Section(
        [family.head, family.reading, family.kind, family.sense].compactMap { $0 }.joined(
          separator: " · ")
      ) {
        ForEach(words) { item in
          Button {
            selected = item
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.w).font(.headline).foregroundStyle(.primary)
                if let accent = item.a, !accent.isEmpty {
                  Text(accent).font(.caption).foregroundStyle(.secondary)
                }
              }
              Text(item.k).font(.subheadline).foregroundStyle(.secondary)
              Text(store.meaning(for: item)).font(.subheadline).foregroundStyle(.primary).lineLimit(
                2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      }
    }
    .navigationTitle("同根词")
    .navigationBarTitleDisplayMode(.inline)
    .sheet(item: $selected) { item in DictionarySheet(word: item) }
  }
}
