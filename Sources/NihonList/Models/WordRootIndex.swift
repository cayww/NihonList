import Foundation

/// A pronunciation-specific family. The same spelling can belong to several families.
struct WordRootIndex: Sendable {
  struct Family: Decodable, Sendable {
    let head: String
    let reading: String
    let kind: String
    let sense: String?
  }

  struct Component: Decodable, Sendable {
    let family: Int
    let sound: String
    let hint: String
  }

  struct Entry: Decodable, Sendable {
    let ids: [String]
    let roots: [Component]
    let parts: [String]?
    let note: String?
  }

  private struct Resource: Decodable {
    let families: [Family]
    let entries: [Entry]
  }

  private let resource: Resource
  private let byWordID: [String: Int]
  private let members: [[Int]]

  init(data: Data) throws {
    let file = try JSONDecoder().decode(Resource.self, from: data)
    var index: [String: Int] = [:]
    var groups = [[Int]](repeating: [], count: file.families.count)
    for (offset, entry) in file.entries.enumerated() {
      guard !entry.ids.isEmpty, !entry.roots.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
      for id in entry.ids {
        guard index.updateValue(offset, forKey: id) == nil else {
          throw CocoaError(.fileReadCorruptFile)
        }
      }
      for root in entry.roots {
        guard groups.indices.contains(root.family), groups[root.family].last != offset else {
          throw CocoaError(.fileReadCorruptFile)
        }
        groups[root.family].append(offset)
      }
    }
    resource = file
    byWordID = index
    members = groups
  }

  /// Start only on the first dictionary lookup. Successive sheets share the same task.
  static let bundled = Task.detached(priority: .userInitiated) { () -> WordRootIndex? in
    guard let url = Bundle.module.url(forResource: "word_roots", withExtension: "json") else {
      return nil
    }
    return try? WordRootIndex(data: Data(contentsOf: url))
  }

  func entry(for id: String) -> Entry? {
    byWordID[id].map { resource.entries[$0] }
  }

  func family(for component: Component) -> Family {
    resource.families[component.family]
  }

  /// Each result contains the equivalent word IDs across books, excluding all copies of the current word.
  func relatedIDs(for component: Component, excluding id: String) -> [[String]] {
    let current = byWordID[id]
    return members[component.family].compactMap { $0 == current ? nil : resource.entries[$0].ids }
  }
}
