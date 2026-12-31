import Foundation

@main
struct TestFocus {
  static func main() throws {
    let phrase = "请检查文件的格式。"
    func anchor(
      _ codex: Bool, _ before: Int, _ start: Int, _ after: Int,
      _ pos: Int, _ read: String?
    ) -> Int? {
      insertionOffset(
        codex: codex, before: before, start: start, after: after,
        cursor: CFRange(location: pos, length: 0), original: phrase
      ) { x, n in
        precondition(x == start && n == phrase.utf16.count)
        return read
      }
    }
    precondition(phrase.utf16.count == 9)
    precondition(anchor(true, 1, 0, 9, 9, phrase) == 0)
    precondition(anchor(false, 1, 0, 9, 9, phrase) == nil)
    precondition(anchor(true, 1, 0, 9, 4, phrase) == 0)
    precondition(anchor(true, 1, 0, 9, 9, "请检查图片的格式。") == nil)
    precondition(anchor(true, 1, 0, 9, 9, nil) == nil)
    precondition(anchor(true, 1, 0, 8, 8, phrase) == nil)
    precondition(anchor(true, 2, 0, 10, 9, phrase) == nil)
    precondition(anchor(true, 1, 1, 10, 10, phrase) == 1)
    precondition(anchor(true, 5, 3, 14, 12, phrase) == 5)
    precondition(anchor(true, 5, 3, 14, 2, phrase) == nil)
    precondition(anchor(false, 0, 0, 9, 9, phrase) == 0)
    var calls = 0
    let baseline = try prepareFocus { () throws -> Int in
      calls += 1
      if calls == 1 { throw FocusIssue.missingFocus }
      if calls == 2 { throw FocusIssue.cursor }
      return 42
    }
    precondition(baseline == 42 && calls == 3)
    for reason in [
      FocusIssue.permission, .notAllowed, .appChanged, .fieldChanged, .selected, .secure,
      .textLength,
      .missingFocus, .cursor, .count, .inconsistent, .timeout, .unsupported,
    ] {
      calls = 0
      do {
        try prepareFocus { () throws -> Void in
          calls += 1
          throw reason
        }
        fatalError("Expected failure for \(reason)")
      } catch let issue as FocusIssue {
        let transient: [FocusIssue] = [
          .missingFocus, .cursor, .count, .inconsistent, .timeout, .unsupported,
        ]
        precondition(issue == reason && calls == (transient.contains(reason) ? 3 : 1))
      }
    }
    do {
      try prepareFocus { Thread.sleep(forTimeInterval: 0.34) }
      fatalError("Accepted late baseline")
    } catch FocusIssue.timeout {}
    print("PASS: recovered focus, specific reasons, stop conditions, and deadline")
  }
}
