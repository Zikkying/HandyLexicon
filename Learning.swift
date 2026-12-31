import AppKit

struct LexiconError: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

private let protected = try! NSRegularExpression(
  pattern:
    #"[0-9０-９零〇一二两三四五六七八九十百千万亿年月日时秒分点周刻晨晚否非不未莫勿没无别暂禁免增减强弱升降高低大小冷热开关正负]|上午|下午|今天|明天|昨天|删除|保留|提交|停止|同意|拒绝|成功|失败"#
)
private let spelling = try! NSRegularExpression(
  pattern:
    #"\A[A-Za-z一-鿿]+(?:[ .-][A-Za-z一-鿿]+)*\z"#)
private let token = try! NSRegularExpression(pattern: #"[A-Za-z]+(?:[.-][A-Za-z]+)*|."#)

private func ascii(_ word: String) -> Bool { word.utf8.allSatisfy { $0 < 128 } }

private func valid(_ src: String, _ dst: String) -> Bool {
  for w in [src, dst] {
    let range = NSRange(location: 0, length: w.utf16.count)
    guard (2...24).contains(w.count), ascii(w) || w.count <= 9,
      w.split(separator: " ").count <= 3,
      spelling.firstMatch(in: w, range: range) != nil
    else { return false }
  }
  return src != dst
}

private func needsReview(_ a: String, _ b: String) -> Bool {
  let text = a + b
  return a.sorted() == b.sorted()
    || protected.firstMatch(in: text, range: NSRange(location: 0, length: text.utf16.count)) != nil
}

func pronunciation(_ word: String) -> String {
  (word.applyingTransform(.mandarinToLatin, reverse: false) ?? word)
    .folding(
      options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "zh_CN")
    )
    .replacingOccurrences(of: " ", with: "")
}

private func tokens(_ text: String) -> [String] {
  let source = text as NSString
  return token.matches(in: text, range: NSRange(location: 0, length: source.length))
    .map { source.substring(with: $0.range) }
}

struct Correction: Hashable {
  let src, dst: String
}

func edits(_ old: String, _ new: String, words: [String]) -> Set<Correction> {
  guard old.utf16.count <= 1200, new.utf16.count <= 1224,
    (old + new).rangeOfCharacter(from: CharacterSet(charactersIn: "@/\\:=\n\r")) == nil
  else { return [] }
  let before = tokens(old)
  let after = tokens(new)
  let terms = Set(words.filter { !ascii($0) && (2...9).contains($0.count) })
    .sorted { $0.count == $1.count ? $0 < $1 : $0.count > $1.count }
  // Unchanged tokens anchor each change. Ignore pure insertions and deletions.
  let difference = after.difference(from: before)
  var removed = IndexSet()
  var inserted = IndexSet()
  for change in difference {
    switch change {
    case .remove(let i, _, _): removed.insert(i)
    case .insert(let i, _, _): inserted.insert(i)
    }
  }
  var result = Set<Correction>()
  var i = 0
  var j = 0
  while i < before.count || j < after.count {
    let x = i
    let y = j
    while removed.contains(i) { i += 1 }
    while inserted.contains(j) { j += 1 }
    if x < i && y < j {
      var src = before[x..<i].joined()
      var dst = after[y..<j].joined()
      if !ascii(dst) {
        for term in terms {
          guard let range = term.range(of: dst) else { continue }
          let prefix = String(term[..<range.lowerBound])
          let suffix = String(term[range.upperBound...])
          if before[..<x].joined().hasSuffix(prefix), after[..<y].joined().hasSuffix(prefix),
            before[i...].joined().hasPrefix(suffix), after[j...].joined().hasPrefix(suffix)
          {
            src = prefix + src + suffix
            dst = term
            break
          }
        }
      }
      if abs(src.count - dst.count) <= 4 && valid(src, dst) {
        result.insert(Correction(src: src, dst: dst))
      }
    }
    i += 1
    j += 1
  }
  return result
}

private final class LocalModel: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) { completionHandler(nil) }

  // Called on the serial word processing queue, never on the AppKit event loop.
  func accepts(_ entry: Entry, model: String) -> Bool {
    let prompt = "仅当词对是明确的同音误写或拼写错误，且目标是专名或术语时返回 learn。歧义或改意时返回 review。只返回一个英文标签。\n"
    let config = URLSessionConfiguration.ephemeral
    config.connectionProxyDictionary = [:]
    config.timeoutIntervalForResource = 15
    config.httpShouldSetCookies = false
    let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    var req = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/chat")!)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    let body: [String: Any] = [
      "model": model, "stream": false, "options": ["temperature": 0, "num_predict": 8],
      "messages": [["role": "user", "content": prompt + entry.src + " → " + entry.dst]],
    ]
    guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return false }
    req.httpBody = payload
    let done = DispatchSemaphore(value: 0)
    let reply = Reply()
    session.dataTask(with: req) { data, response, _ in
      defer { done.signal() }
      guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let message = json["message"] as? [String: Any], let content = message["content"] as? String
      else { return }
      reply.ok = content.trimmingCharacters(in: .whitespacesAndNewlines) == "learn"
    }.resume()
    return done.wait(timeout: .now() + 16) == .success && reply.ok
  }

  private final class Reply: @unchecked Sendable { var ok = false }
}

func evaluate(_ e: Entry, model: String, consult: (Entry, String) -> Bool) -> String {
  guard valid(e.src, e.dst), !needsReview(e.src, e.dst), e.dst.count >= 3 else { return "review" }
  if ascii(e.src), e.src.lowercased() == e.dst.lowercased(),
    e.dst.dropFirst().contains(where: { $0.isUppercase })
  {
    return "active"
  }
  guard !model.isEmpty, !model.lowercased().contains("cloud") else { return "review" }
  if !ascii(e.src + e.dst), pronunciation(e.src) != pronunciation(e.dst) { return "review" }
  return consult(e, model) ? "active" : "review"
}

extension DictionaryState {
  private mutating func find(_ c: Correction) -> Int {
    if let index = entries.firstIndex(where: { $0.src == c.src && $0.dst == c.dst }) {
      return index
    }
    entries.append(Entry(src: c.src, dst: c.dst, status: "seen", n: 0))
    return entries.count - 1
  }

  mutating func observe(_ args: [String]) throws {
    guard args.count >= 2 else { throw LexiconError("缺少比对片段") }
    for change in edits(args[0], args[1], words: Array(args.dropFirst(2))) {
      let i = find(change)
      guard !entries[i].enabled, entries[i].status != "blocked" else { continue }
      entries[i].n += 1
      if needsReview(change.src, change.dst) {
        entries[i].status = "review"
      } else if entries[i].n >= 2 && entries[i].status == "seen" {
        entries[i].status = "pending"
      }
    }
  }

  mutating func choose(_ pair: [String], command: String) throws {
    guard pair.count == 2, valid(pair[0], pair[1]) else { throw LexiconError("无效词对") }
    if command != "add", !entries.contains(where: { $0.src == pair[0] && $0.dst == pair[1] }) {
      throw LexiconError("未找到词对")
    }
    let index = find(Correction(src: pair[0], dst: pair[1]))
    if command == "forget" {
      entries[index].status = "blocked"
      return
    }
    for i in entries.indices where entries[i].src == pair[0] && entries[i].enabled {
      entries[i].status = "review"
    }
    entries[index].status = "manual"
  }

  mutating func sync(model: String) {
    for i in entries.indices where entries[i].status == "pending" {
      let e = entries[i]
      let conflict = entries.contains {
        $0.src == e.src && $0.dst != e.dst && $0.status != "blocked"
      }
      entries[i].status =
        conflict ? "review" : evaluate(e, model: model, consult: LocalModel().accepts)
    }
    let date = DateFormatter()
    date.locale = Locale(identifier: "en_US_POSIX")
    date.dateFormat = "yyyy-MM-dd"
    lastSync = date.string(from: Date())
  }

  var enabledWords: [String] {
    var seen = Set<String>()
    return entries.filter { $0.enabled && seen.insert($0.dst).inserted }.map(\.dst)
  }

  mutating func mergeWords(_ words: inout [String]) {
    let terms = enabledWords
    var managed = owned ?? []
    for w in managed where !terms.contains(w) {
      if let i = words.firstIndex(of: w) { words.remove(at: i) }
      managed.removeAll { $0 == w }
    }
    for w in terms where !words.contains(w) {
      words.append(w)
      if !managed.contains(w) { managed.append(w) }
    }
    owned = managed
  }

  mutating func syncHandy() throws {
    guard NSRunningApplication.runningApplications(withBundleIdentifier: "com.pais.handy").isEmpty
    else { throw LexiconError("请先完全退出 Handy") }
    let path = dataDir.deletingLastPathComponent().appendingPathComponent(
      "com.pais.handy/settings_store.json")
    let raw = try Data(contentsOf: path)
    guard var doc = try JSONSerialization.jsonObject(with: raw) as? [String: Any],
      var settings = doc["settings"] as? [String: Any],
      var words = settings["custom_words"] as? [String]
    else { throw LexiconError("无法识别 Handy 配置") }
    let previous = words
    mergeWords(&words)
    if previous != words {
      guard try Data(contentsOf: path) == raw else { throw LexiconError("Handy 配置已更改，请重试") }
      settings["custom_words"] = words
      doc["settings"] = settings
      try JSONSerialization.data(withJSONObject: doc, options: [.prettyPrinted]).write(
        to: path, options: .atomic)
    }
  }
}

func update(_ cmd: String, _ input: Data) throws {
  let fm = FileManager.default
  try fm.createDirectory(
    at: dataDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
  let lock = open(dataDir.appendingPathComponent("lock").path, O_CREAT | O_RDWR, 0o600)
  guard lock >= 0 else { throw LexiconError("无法打开词库锁") }
  defer { close(lock) }
  guard flock(lock, LOCK_EX) == 0 else { throw LexiconError("词库正在使用") }
  let url = dataDir.appendingPathComponent("lexicon.json")
  let decoder = JSONDecoder()
  var state =
    fm.fileExists(atPath: url.path)
    ? try decoder.decode(DictionaryState.self, from: Data(contentsOf: url)) : DictionaryState()
  switch cmd {
  case "observe": try state.observe(decoder.decode([String].self, from: input))
  case "approve", "forget":
    try state.choose(decoder.decode([String].self, from: input), command: cmd)
  case "add":
    for pair in try decoder.decode([[String]].self, from: input) {
      try state.choose(pair, command: cmd)
    }
  case "sync":
    let file = dataDir.appendingPathComponent("model.txt")
    let model = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    state.sync(model: model.trimmingCharacters(in: .whitespacesAndNewlines))
  case "sync-handy": try state.syncHandy()
  case "export":
    for word in state.enabledWords { print(word) }
    return
  default: throw LexiconError("未知操作")
  }
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
  try encoder.encode(state).write(to: url, options: .atomic)
}
