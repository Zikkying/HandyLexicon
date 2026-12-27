import Foundation

@main
struct TestWords {
  static func main() {
    let entries = [
      Entry(src: "swiftui", dst: "SwiftUI", status: "active", n: 2),
      Entry(src: "墨式", dst: "模式", status: "manual", n: 0),
      Entry(src: "模式", dst: "样式", status: "manual", n: 0),
      Entry(src: "book", dst: "Book", status: "active", n: 2),
      Entry(src: "book store", dst: "Bookstore", status: "manual", n: 0),
      Entry(src: "notes md", dst: "Notes.md", status: "manual", n: 0),
      Entry(src: "beta", dst: "Beta", status: "blocked", n: 2),
      Entry(src: "editor", dst: "Editor", status: "pending", n: 2),
      Entry(src: "mango", dst: "Mango", status: "review", n: 2),
    ]
    for (input, expected) in [
      ("🍋用swiftui，swiftui!", "🍋用SwiftUI，SwiftUI!"),
      ("改墨式和模式", "改模式和样式"),
      ("beta editor mango", "beta editor mango"),
      ("book store /book book.md book", "Bookstore /book book.md Book"),
      ("notebook book_id a-book book@invalid.test", "notebook book_id a-book book@invalid.test"),
      ("打开notes 点 MD 和 N O T E S dot m d。", "打开Notes.md 和 Notes.md。"),
      ("notes.md.bak src/notes.md notes md", "notes.md.bak src/notes.md Notes.md"),
    ] {
      let output = correct(input, using: entries)
      precondition(output == expected, "\(input) → \(output)")
    }
    print("PASS: replacements, overlap, status, paths and filenames")
  }
}
