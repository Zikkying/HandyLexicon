import AppKit
import UniformTypeIdentifiers

enum Setup {
  static let fm = FileManager.default
  static let list = dataDir.appendingPathComponent("allowed-apps.txt")
  static let hook = dataDir.deletingLastPathComponent()
    .appendingPathComponent("com.pais.handy/hooks/transcription")
  static let userApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
  static let systemApps = URL(fileURLWithPath: "/Applications", isDirectory: true)

  static func script() throws -> Data {
    let bundle = Bundle.main.bundleURL.resolvingSymlinksInPath()
    let parent = bundle.deletingLastPathComponent().path
    guard bundle.lastPathComponent == "HandyLexicon.app",
      parent == systemApps.resolvingSymlinksInPath().path
        || parent == userApps.resolvingSymlinksInPath().path
    else {
      throw LexiconError("请先将 HandyLexicon.app 拖入「应用程序」，弹出磁盘映像，再从「应用程序」打开。")
    }
    guard let url = Bundle.main.url(forResource: "transcription", withExtension: nil) else {
      throw LexiconError("未找到听写扩展，请重新安装。")
    }
    var contents = try String(contentsOf: url, encoding: .utf8)
    if parent == systemApps.resolvingSymlinksInPath().path {
      contents = contents.replacingOccurrences(of: "$HOME/Applications/", with: "/Applications/")
    }
    return Data(contents.utf8)
  }

  static func checkHook(_ contents: Data) throws -> Bool {
    if (try? fm.destinationOfSymbolicLink(atPath: hook.path)) != nil {
      throw LexiconError("已有其他扩展链接，未做修改。请检查 Handy 的 hooks/transcription。")
    }
    if !fm.fileExists(atPath: hook.path) { return false }
    guard (try? Data(contentsOf: hook)) == contents else {
      throw LexiconError("已有其他听写扩展，未覆盖。请先检查 Handy 的 hooks/transcription 文件。")
    }
    return true
  }

  static func save(_ ids: Set<String>) throws {
    let text = ids.sorted().joined(separator: "\n") + "\n"
    try Data(text.utf8).write(to: list, options: .atomic)
  }

  static func install(_ ids: Set<String>) throws {
    guard !ids.isEmpty,
      ids.allSatisfy({
        $0.range(of: #"^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+$"#, options: .regularExpression) != nil
      })
    else { throw LexiconError("请选择有效的 Mac 应用。") }
    let contents = try script()
    let exists = try checkHook(contents)
    for folder in [dataDir, hook.deletingLastPathComponent()] {
      try fm.createDirectory(
        at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    if !exists { try contents.write(to: hook, options: .withoutOverwriting) }
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: hook.path)
    try save(allowed.union(ids))
  }

  static func showError(_ error: Error) {
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "无法启用 Handy 词库助手"
    alert.informativeText = error.localizedDescription
    alert.addButton(withTitle: "好")
    alert.runModal()
  }

  static func choose(first: Bool) -> Bool {
    NSApp.activate(ignoringOtherApps: true)
    var ids = Set<String>()
    if first {
      let alert = NSAlert()
      alert.messageText = "在哪些应用中学习改词？"
      alert.informativeText =
        "助手会安装 Handy 听写扩展，仅在你选择的应用中替换词语。授权辅助功能后，助手会比对听写后 30 秒内的修改，将短词对保存在本机。可从菜单栏「词」调整范围。"
      alert.addButton(withTitle: "选择应用…")
      alert.addButton(withTitle: "仅文本编辑")
      alert.addButton(withTitle: "稍后")
      switch alert.runModal() {
      case .alertFirstButtonReturn: break
      case .alertSecondButtonReturn: ids = ["com.apple.TextEdit"]
      default: return false
      }
    }
    if ids.isEmpty {
      let panel = NSOpenPanel()
      panel.title = "允许使用词库的应用"
      panel.prompt = "允许"
      panel.message = "选择一个或多个应用。浏览器的所有网页会共用同一设置。"
      panel.directoryURL = systemApps
      panel.canChooseFiles = true
      panel.canChooseDirectories = false
      panel.allowedContentTypes = [.applicationBundle]
      panel.allowsMultipleSelection = true
      guard panel.runModal() == .OK else { return false }
      ids = Set(panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier })
    }
    do {
      try install(ids)
      return true
    } catch {
      showError(error)
      return false
    }
  }
}

extension LexiconApp {
  func setupIfNeeded() {
    do {
      let exists = try Setup.checkHook(Setup.script())
      if exists && Setup.fm.isExecutableFile(atPath: Setup.hook.path)
        && Setup.fm.fileExists(atPath: Setup.list.path)
      {
        return
      }
      if Setup.choose(first: true), !AXIsProcessTrusted() { ask() }
    } catch {
      Setup.showError(error)
      NSApp.terminate(nil)
    }
  }

  @objc func addApps() {
    if Setup.choose(first: false), !AXIsProcessTrusted() { ask() }
  }

  @objc func removeApp(_ sender: NSMenuItem) {
    guard let id = sender.representedObject as? String else { return }
    observation?.finish("已调整允许列表", discard: true)
    do { try Setup.save(allowed.subtracting([id])) } catch { Setup.showError(error) }
  }

  func appMenu() -> NSMenu {
    let menu = NSMenu()
    let add = menu.addItem(withTitle: "添加应用…", action: #selector(addApps), keyEquivalent: "")
    add.target = self
    let ids = allowed.sorted()
    if !ids.isEmpty { menu.addItem(.separator()) }
    for id in ids {
      let name =
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension()
        .lastPathComponent ?? id
      let remove = menu.addItem(
        withTitle: "移除 " + name, action: #selector(removeApp(_:)), keyEquivalent: "")
      remove.representedObject = id
      remove.toolTip = id
      remove.target = self
    }
    return menu
  }
}
