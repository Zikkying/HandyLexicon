import Foundation

let identifier = "org.handylexicon.HandyLexicon"
let dataDir = FileManager.default.homeDirectoryForCurrentUser
  .appendingPathComponent("Library/Application Support").appendingPathComponent(identifier)
let portName = (identifier + ".insertion") as CFString

var allowed: Set<String> {
  let file = dataDir.appendingPathComponent("allowed-apps.txt")
  guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
  return Set(text.split(whereSeparator: { $0.isWhitespace }).map(String.init))
}

struct Entry: Codable {
  let src, dst: String
  var status: String
  var n: Int
  var enabled: Bool { status == "active" || status == "manual" }
}

struct DictionaryState: Codable {
  var entries: [Entry] = []
  var lastSync: String?
  var owned: [String]?
  static func current() -> DictionaryState {
    guard let data = try? Data(contentsOf: dataDir.appendingPathComponent("lexicon.json")),
      let state = try? JSONDecoder().decode(DictionaryState.self, from: data)
    else {
      return DictionaryState(entries: [], lastSync: nil)
    }
    return state
  }
}

// A manually approved Markdown filename also accepts spoken separators and spaced letters.
private func pattern(_ entry: Entry) -> String {
  let escaped = NSRegularExpression.escapedPattern(for: entry.src)
  guard entry.src.utf8.allSatisfy({ $0 < 128 }) else { return escaped }
  var body = escaped
  if entry.status == "manual", entry.dst.lowercased().hasSuffix(".md") {
    let stem = String(entry.dst.dropLast(3))
    if stem.range(of: #"^[A-Za-z]+$"#, options: .regularExpression) != nil {
      let letters = stem.map(String.init).joined(separator: #"\s*"#)
      body = "(?i:" + letters + #"(?:\s*(?:[.．。]|点|dot)\s*|\s+)m\s*d|"# + escaped + ")"
    }
  }
  return #"(?<![A-Za-z0-9_@./\\-])(?:"# + body + #")(?![A-Za-z0-9_@/\\-]|\.[A-Za-z0-9])"#
}

// Match against the original string once. A correction cannot trigger another rule.
func correct(_ input: String, using entries: [Entry]) -> String {
  let rules = entries.filter {
    guard $0.enabled, !$0.src.isEmpty else { return false }
    return input.contains($0.src) || ($0.status == "manual" && $0.dst.lowercased().hasSuffix(".md"))
  }
  .sorted { $0.src.count > $1.src.count }
  let source = input as NSString
  let range = NSRange(location: 0, length: source.length)
  var edits: [(NSRange, String)] = []
  var occupied = IndexSet()
  for rule in rules {
    guard let regex = try? NSRegularExpression(pattern: pattern(rule)) else { continue }
    for match in regex.matches(in: input, range: range) {
      let span = match.range.location..<NSMaxRange(match.range)
      guard !occupied.intersects(integersIn: span) else { continue }
      edits.append((match.range, rule.dst))
      occupied.insert(integersIn: span)
    }
  }
  let output = NSMutableString(string: input)
  for (span, value) in edits.sorted(by: { $0.0.location > $1.0.location }) {
    output.replaceCharacters(in: span, with: value)
  }
  return output as String
}
