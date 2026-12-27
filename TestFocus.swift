import Foundation

@main
struct TestFocus {
  static func main() throws {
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
