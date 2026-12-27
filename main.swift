import AppKit
import ApplicationServices

umask(0o077)
let arg = CommandLine.arguments.dropFirst().first
if arg == "--same-sound" {
  let data = FileHandle.standardInput.readDataToEndOfFile()
  guard let words = try? JSONDecoder().decode([String].self, from: data), words.count == 2 else {
    exit(2)
  }
  let sounds = words.map(pronunciation)
  print(sounds[0] == sounds[1] ? "yes" : "no")
  exit(0)
}
if let arg,
  [
    "--configure", "--observe", "--sync", "--add", "--approve", "--forget", "--export",
    "--sync-handy",
  ].contains(arg)
{
  do {
    if arg == "--configure" {
      try Setup.install(Set(CommandLine.arguments.dropFirst(2)))
    } else {
      let input =
        ["--observe", "--add", "--approve", "--forget"].contains(arg)
        ? FileHandle.standardInput.readDataToEndOfFile() : Data()
      try update(String(arg.dropFirst(2)), input)
    }
    exit(0)
  } catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
  }
}
if arg == "--status" {
  guard let remote = CFMessagePortCreateRemote(nil, portName) else {
    print("offline")
    exit(1)
  }
  var reply: Unmanaged<CFData>?
  let code = CFMessagePortSendRequest(
    remote, 2, Data("status".utf8) as CFData, 0.25, 1, CFRunLoopMode.defaultMode.rawValue, &reply)
  if let d = reply?.takeRetainedValue() {
    print(String(decoding: d as Data, as: UTF8.self))
  } else {
    print("status", code)
    exit(1)
  }
  exit(0)
}
if arg == "--hook" || arg == "--preview" {
  let raw = FileHandle.standardInput.readDataToEndOfFile()
  guard let text = String(data: raw, encoding: .utf8) else {
    FileHandle.standardOutput.write(raw)
    exit(0)
  }
  guard
    arg == "--preview"
      || allowed.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")
  else {
    FileHandle.standardOutput.write(raw)
    exit(0)
  }
  let output = correct(text, using: DictionaryState.current().entries)
  let data = Data(output.utf8)
  if arg == "--hook", !output.isEmpty, output.utf16.count <= 1200,
    let remote = CFMessagePortCreateRemote(nil, portName)
  {
    _ = CFMessagePortSendRequest(
      remote, 1, data as CFData, 0.18, 0.6, CFRunLoopMode.defaultMode.rawValue, nil)
  }
  FileHandle.standardOutput.write(data)
  exit(0)
}

final class LexiconApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
  var status: NSStatusItem!
  var observation: Observation?
  var port: CFMessagePort?
  var current = "只观察指定应用的听写片段"
  var displayStatus: String {
    if allowed.isEmpty { return "请先配置允许的应用" }
    guard AXIsProcessTrusted() else { return FocusIssue.permission.rawValue }
    if paused { return "已暂停收集" }
    if current == FocusIssue.permission.rawValue { return "权限已开启，等待下一次听写" }
    return current
  }
  let queue = DispatchQueue(label: "dictionary.updates")
  private var pendingJobs = 0
  private var busy: Bool { pendingJobs > 0 }
  var paused: Bool {
    get { UserDefaults.standard.bool(forKey: "collectionPaused") }
    set { UserDefaults.standard.set(newValue, forKey: "collectionPaused") }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    status.button?.title = "词"
    status.button?.toolTip = "Handy 词库助手"
    let menu = NSMenu()
    menu.delegate = self
    status.menu = menu
    var context = CFMessagePortContext(
      version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil,
      copyDescription: nil)
    port = CFMessagePortCreateLocal(
      nil, portName,
      { _, id, raw, ctx in
        guard let ctx = ctx, let raw = raw, let text = String(data: raw as Data, encoding: .utf8)
        else { return nil }
        let app = Unmanaged<LexiconApp>.fromOpaque(ctx).takeUnretainedValue()
        if id == 1 { app.begin(text) }
        let message = String(AXIsProcessTrusted()) + "|" + app.displayStatus
        return Unmanaged.passRetained(Data(message.utf8) as CFData)
      }, &context, nil)
    guard let port = port, let src = CFMessagePortCreateRunLoopSource(nil, port, 0) else {
      NSApp.terminate(nil)
      return
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
    Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.daily() }
    DispatchQueue.main.async {
      self.setupIfNeeded()
      if arg == "--ask" && !AXIsProcessTrusted() { self.ask() }
      if !allowed.isEmpty { self.daily() }
    }
  }
  @objc func ask() {
    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(opts)
  }
  func daily() {
    let now = Date()
    guard Calendar.current.component(.hour, from: now) >= 3, !busy, !paused, observation == nil,
      [CGEventType.keyDown, .mouseMoved, .leftMouseDown].allSatisfy({
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) > 90
      })
    else { return }
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier: "en_US_POSIX")
    fmt.dateFormat = "yyyy-MM-dd"
    if DictionaryState.current().lastSync != fmt.string(from: now) { run("sync", []) }
  }
  func begin(_ text: String) {
    guard !paused else { return }
    observation?.finish("上一条已结束")
    do {
      observation = try Observation(text) { [weak self] msg, items in
        guard let self else { return }
        self.observation = nil
        self.current = msg
        if let items = items { self.run("observe", items) }
      }
      current = "已找到输入框，等待听写粘贴"
      observation?.onAnchor = { [weak self] in
        self?.current = "正在比对本次听写，最多 30 秒"
      }
    } catch let reason as FocusIssue {
      current = reason == .permission ? reason.rawValue : "上次未观察 · " + reason.rawValue
    } catch {
      current = "上次未观察 · 输入框读取失败"
    }
  }
  func run(_ cmd: String, _ args: [String]) {
    if cmd != "observe" { pendingJobs += 1 }
    queue.async {
      let success: Bool
      do {
        try update(cmd, JSONEncoder().encode(args))
        success = true
      } catch {
        success = false
      }
      DispatchQueue.main.async {
        if cmd != "observe" {
          self.pendingJobs -= 1
          self.current = success ? "已更新本地词库" : "词库未更新，请稍后重试"
        } else if !success {
          self.current = "未能登记词对"
        }
      }
    }
  }
  @objc func toggle() {
    paused.toggle()
    if paused { observation?.finish("已暂停", discard: true) }
  }
  @objc func sync() {
    observation?.finish("结束比对")
    run("sync", [])
  }
  @objc func change(_ sender: NSMenuItem) {
    guard let e = sender.representedObject as? Entry else { return }
    run(sender.tag == 1 ? "approve" : "forget", [e.src, e.dst])
  }
  @objc func showFolder() { NSWorkspace.shared.open(dataDir) }
  @objc func quit() { NSApp.terminate(nil) }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func item(_ title: String, _ action: Selector? = nil) -> NSMenuItem {
      let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
      i.target = self
      menu.addItem(i)
      return i
    }
    _ = item("Handy 词库助手")
    item("允许的应用").submenu = appMenu()
    if !AXIsProcessTrusted() {
      _ = item("允许辅助功能以学习改词…", #selector(ask))
    } else {
      _ = item(displayStatus)
    }
    _ = item(paused ? "恢复收集" : "暂停收集", #selector(toggle))
    _ = item(busy ? "正在同步…" : "立即同步词库", busy ? nil : #selector(sync))
    _ = item("每天 03:00 后空闲时同步")
    let entries = DictionaryState.current().entries
    for (title, values) in [
      ("待确认", entries.filter { ["pending", "review"].contains($0.status) }),
      ("已学习", entries.filter { $0.enabled }), ("出现一次", entries.filter { $0.status == "seen" }),
    ] {
      let parent = item(title + " · " + String(values.count))
      if values.isEmpty { continue }
      let sub = NSMenu()
      parent.submenu = sub
      for e in values {
        let entry = NSMenuItem(
          title: e.src + " → " + e.dst + "  (" + String(e.n) + ")", action: nil, keyEquivalent: "")
        sub.addItem(entry)
        let controls = NSMenu()
        entry.submenu = controls
        for tag in (e.enabled ? [0] : [1, 0]) {
          let a = NSMenuItem(
            title: tag == 1 ? "加入词库" : "撤销并忽略此词对", action: #selector(change(_:)), keyEquivalent: "")
          a.target = self
          a.representedObject = e
          a.tag = tag
          controls.addItem(a)
        }
      }
    }
    _ = item("打开词库文件夹", #selector(showFolder))
    menu.addItem(.separator())
    _ = item("退出词库助手", #selector(quit))
  }
}
let application = NSApplication.shared
let delegate = LexiconApp()
application.delegate = delegate
application.run()
