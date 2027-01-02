import Foundation
import XCTest

@testable import NihonList

final class WordRootIndexTests: XCTestCase {
  func testRelatedWordsExcludeAllCopiesAndSeparateReadingsAndSenses() throws {
    let json = """
      {
        "families": [
          {"head":"生","reading":"せい","kind":"音读"},
          {"head":"生","reading":"なま","kind":"训读"},
          {"head":"かける","reading":"かける","kind":"构词","sense":"动作对象"},
          {"head":"かける","reading":"かける","kind":"构词","sense":"追赶"}
        ],
        "entries": [
          {"ids":["seibutsu-a","seibutsu-b"],"roots":[{"family":0,"sound":"せい","hint":"生命"}]},
          {"ids":["seikatsu-a","seikatsu-b"],"roots":[{"family":0,"sound":"せい","hint":"生活"}]},
          {"ids":["namamono"],"roots":[{"family":1,"sound":"なま","hint":"生鲜"}]},
          {"ids":["hanashikakeru"],"roots":[{"family":2,"sound":"かける","hint":"朝对方说话"}]},
          {"ids":["oikakeru"],"roots":[{"family":3,"sound":"かける","hint":"追赶"}]}
        ]
      }
      """
    let index = try WordRootIndex(data: Data(json.utf8))
    let seibutsu = try XCTUnwrap(index.entry(for: "seibutsu-b")?.roots.first)
    XCTAssertEqual(
      index.relatedIDs(for: seibutsu, excluding: "seibutsu-b"), [["seikatsu-a", "seikatsu-b"]])
    let namamono = try XCTUnwrap(index.entry(for: "namamono")?.roots.first)
    XCTAssertEqual(index.family(for: namamono).reading, "なま")
    XCTAssertTrue(index.relatedIDs(for: namamono, excluding: "namamono").isEmpty)
    let oikakeru = try XCTUnwrap(index.entry(for: "oikakeru")?.roots.first)
    XCTAssertEqual(index.family(for: oikakeru).sense, "追赶")
    XCTAssertTrue(index.relatedIDs(for: oikakeru, excluding: "oikakeru").isEmpty)
    XCTAssertNil(index.entry(for: "missing"))
  }

  func testRejectsOutOfBoundsFamily() {
    let json = """
      {"families":[],"entries":[{"ids":["school"],"roots":[{"family":0,"sound":"がっ","hint":"学习"}]}]}
      """
    XCTAssertThrowsError(try WordRootIndex(data: Data(json.utf8)))
  }
}
