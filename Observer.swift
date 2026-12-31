import AppKit
import ApplicationServices

private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
  var value: CFTypeRef?
  guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
    return nil
  }
  return value
}
enum FocusIssue: String, Error {
  case permission = "辅助功能权限未开启"
  case textLength = "听写为空或超过 1200 字符"
  case notAllowed = "当前应用未在允许列表"
  case appChanged = "已切换应用"
  case missingFocus = "没找到输入焦点"
  case unsupported = "当前焦点不是支持的文本框"
  case secure = "已跳过密码框"
  case selected = "输入框中有选中的文字"
  case cursor = "未读到光标位置"
  case count = "未读到输入框字符数"
  case inconsistent = "光标位置与字符数不同步"
  case fieldChanged = "已切换输入框"
  case timeout = "输入框响应超时"

  var canRetry: Bool {
    switch self {
    case .missingFocus, .unsupported, .cursor, .count, .inconsistent, .timeout: return true
    default: return false
    }
  }
}

// Leave time for the hook to return before Handy pastes.
func prepareFocus<T>(_ read: () throws -> T) throws -> T {
  let deadline = ProcessInfo.processInfo.systemUptime + 0.32
  var attempt = 0
  while true {
    do {
      let value = try read()
      guard ProcessInfo.processInfo.systemUptime < deadline else { throw FocusIssue.timeout }
      return value
    } catch let reason as FocusIssue {
      let wait = attempt == 0 ? 0.03 : 0.06
      guard reason.canRetry, attempt < 2,
        ProcessInfo.processInfo.systemUptime + wait < deadline
      else { throw reason }
      attempt += 1
      Thread.sleep(forTimeInterval: wait)
    }
  }
}

private func focus(_ app: AXUIElement) throws -> AXUIElement {
  guard let object = attribute(app, kAXFocusedUIElementAttribute),
    CFGetTypeID(object) == AXUIElementGetTypeID()
  else { throw FocusIssue.missingFocus }
  let element = object as! AXUIElement
  AXUIElementSetMessagingTimeout(element, 0.08)
  guard let role = attribute(element, kAXRoleAttribute) as? String,
    ["AXTextArea", "AXTextField", "AXComboBox", "AXWebArea"].contains(role)
  else { throw FocusIssue.unsupported }
  var subrole: CFTypeRef?
  let error = AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
  guard error == .success || error == .noValue || error == .attributeUnsupported else {
    throw FocusIssue.timeout
  }
  guard subrole as? String != "AXSecureTextField" else { throw FocusIssue.secure }
  return element
}
private func selection(_ e: AXUIElement) -> CFRange? {
  guard let v = attribute(e, kAXSelectedTextRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID()
  else { return nil }
  var r = CFRange()
  guard AXValueGetValue(v as! AXValue, .cfRange, &r), r.location >= 0 else { return nil }
  return r
}
private func countChars(_ e: AXUIElement) -> Int? {
  (attribute(e, kAXNumberOfCharactersAttribute) as? NSNumber)?.intValue
}
private func substring(_ e: AXUIElement, _ start: Int, _ length: Int) -> String? {
  var r = CFRange(location: start, length: length)
  guard let range = AXValueCreate(.cfRange, &r) else { return nil }
  var v: CFTypeRef?
  guard
    AXUIElementCopyParameterizedAttributeValue(
      e, kAXStringForRangeParameterizedAttribute as CFString, range, &v) == .success
  else { return nil }
  return v as? String
}

// Codex exposes an empty contenteditable as a single newline. Pasting replaces it.
// Verify the entire inserted range before using its actual offset for later edits.
func insertionOffset(
  codex: Bool, before: Int, start: Int, after: Int, cursor: CFRange,
  original: String, read: (Int, Int) -> String?
) -> Int? {
  let size = original.utf16.count
  guard size > 0, start >= 0, start <= before, after >= start + size,
    cursor.location >= start, cursor.location <= start + size,
    cursor.length >= 0, cursor.length <= start + size - cursor.location
  else { return nil }
  let replacedPlaceholder = codex && before == 1 && start == 0 && after == size
  guard after - before == size || replacedPlaceholder else { return nil }
  guard let inserted = read(start, size), inserted.utf16.elementsEqual(original.utf16) else {
    return nil
  }
  return after - size
}

final class Observation {
  var onAnchor: (() -> Void)?
  private var timer: Timer?
  private let app: AXUIElement, field: AXUIElement, pid: pid_t
  private let start: Int, original: String, codex: Bool
  private var offset: Int
  private var missedReads = 0
  private var anchorIssue = "未匹配到插入片段"
  private let began = ProcessInfo.processInfo.systemUptime
  private var anchored = false
  private var last: String
  private var edited: TimeInterval = 0
  private var saved: String?
  private let completion: (String, [String]?) -> Void
  init(_ text: String, completion: @escaping (String, [String]?) -> Void) throws {
    guard AXIsProcessTrusted() else { throw FocusIssue.permission }
    guard !text.isEmpty, text.utf16.count <= 1200 else { throw FocusIssue.textLength }
    guard let front = NSWorkspace.shared.frontmostApplication else { throw FocusIssue.appChanged }
    guard allowed.contains(front.bundleIdentifier ?? "") else { throw FocusIssue.notAllowed }
    let app = AXUIElementCreateApplication(front.processIdentifier)
    AXUIElementSetMessagingTimeout(app, 0.08)
    var first: AXUIElement?
    let (e, r, n) = try prepareFocus { () throws -> (AXUIElement, CFRange, Int) in
      guard NSWorkspace.shared.frontmostApplication?.processIdentifier == front.processIdentifier
      else { throw FocusIssue.appChanged }
      let element = try focus(app)
      if let first, !CFEqual(first, element) { throw FocusIssue.fieldChanged }
      first = element
      guard let range = selection(element) else { throw FocusIssue.cursor }
      guard range.length == 0 else { throw FocusIssue.selected }
      guard let count = countChars(element) else { throw FocusIssue.count }
      guard count >= range.location else { throw FocusIssue.inconsistent }
      return (element, range, count)
    }
    self.app = app
    self.pid = front.processIdentifier
    field = e
    start = r.location
    offset = n
    codex = front.bundleIdentifier == "com.openai.codex"
    original = text
    last = text
    self.completion = completion
    timer = Timer.scheduledTimer(withTimeInterval: 0.10, repeats: true) { [weak self] _ in
      self?.tick()
    }
  }
  func finish(_ why: String, discard: Bool = false) {
    guard let t = timer else { return }
    t.invalidate()
    timer = nil
    if !discard, let revised = saved, revised != original {
      var words = [String]()
      revised.enumerateSubstrings(in: revised.startIndex..<revised.endIndex, options: .byWords) {
        w, _, _, _ in
        if let w = w, w.count > 1, w.count <= 12 { words.append(w) }
      }
      completion("纠正片段已比对", [original, revised] + words)
    } else {
      completion(why, nil)
    }
    last = ""
    saved = nil
  }
  private func missed(_ reason: String) {
    missedReads += 1
    if !codex || missedReads > 3 { finish(reason) }
  }
  private func tick() {
    let elapsed = ProcessInfo.processInfo.systemUptime - began
    guard elapsed < 30 else {
      finish("本次观察结束")
      return
    }
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    else {
      finish("已切换应用")
      return
    }
    if !anchored && elapsed >= (codex ? 3.5 : 2.5) {
      finish(anchorIssue)
      return
    }
    do {
      let e = try focus(app)
      guard CFEqual(field, e) else {
        finish("已离开输入框")
        return
      }
    } catch let reason as FocusIssue {
      if reason.canRetry { missed(reason.rawValue) } else { finish(reason.rawValue) }
      return
    } catch {
      finish("未能读取焦点")
      return
    }
    guard let n = countChars(field), let cursor = selection(field)
    else {
      missed("未能继续读取光标或字符数")
      return
    }
    if !anchored {
      missedReads = 0
      guard
        let adjusted = insertionOffset(
          codex: codex, before: offset, start: start, after: n,
          cursor: cursor, original: original,
          read: { position, size in
            let value = substring(field, position, size)
            anchorIssue = value == nil ? "输入框不支持按范围读取" : "插入文字与听写原文不一致"
            return value
          })
      else { return }
      offset = adjusted
      anchored = true
      onAnchor?()
      return
    }
    let length = n - offset
    guard length > 0, length <= original.utf16.count + 24,
      cursor.location >= start, cursor.location + cursor.length <= start + length
    else {
      finish("已离开听写片段")
      return
    }
    guard let now = substring(field, start, length), now.utf16.count == length else {
      missed("输入框不支持按范围读取")
      return
    }
    missedReads = 0
    // On send, Codex recreates the empty editor's newline. Keep the last stable edit.
    if codex && start == 0 && offset == 0 && cursor.location == 0 && cursor.length == 0
      && now == "\n"
    {
      finish("输入框已清空")
      return
    }
    if now != last {
      if now.hasPrefix(last) && cursor.location == start + length && last == original {
        finish("已开始追加文字")
        return
      }
      edited = elapsed
      last = now
      saved = nil
    } else if now != original && elapsed - edited >= 0.45 && cursor.length == 0 {
      saved = now
    }
  }
}
