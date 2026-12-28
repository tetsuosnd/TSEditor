import AppKit
import PDFKit
import SwiftUI

final class Document: ObservableObject, Identifiable {
  let id = UUID()
  @Published var url: URL?
  @Published var dirty = false
  @Published var mode = "INSERT" {
    didSet {
      if oldValue != mode {
        editor.insertionPointColor = mode == "INSERT" ? .controlAccentColor : .clear
        editor.needsDisplay = true
      }
    }
  }
  @Published var status = ""
  @Published var location = ""
  @Published var syncTarget: SyncTeX.Hit?
  @Published var pdf: PDFDocument?
  @Published var output = ""
  @Published var image: NSImage?
  @Published var showResult = true
  var suggested: String
  var name: String { url?.lastPathComponent ?? suggested }
  var ext: String { (name as NSString).pathExtension.lowercased() }
  var source: Source
  var vim: Worker?
  @Published var localProcess: Process?
  var lab: Worker?
  var building = false, pending = false
  let editor = CodeView(frame: .zero)
  let scroll = NSScrollView()
  init(url: URL? = nil, template: Template? = nil, header: String? = nil) throws {
    self.url = url
    suggested = template?.name ?? "untitled.txt"
    source = try Source(url.map { try Data(contentsOf: $0) })
    editor.owner = self
    editor.setup(scroll)
    editor.string = template?.fill(header) ?? source.text
    changed()
    editor.setSelectedRange(NSRange(location: 0, length: 0))
    if ext == "tex", url != nil { build() }
  }
  func changed() {
    dirty = !editor.string.utf8.elementsEqual(source.text.utf8)
    editor.colorize()
    position()
  }
  func position() {
    let c = Source.cursor(editor.string, editor.selectedRange().location)
    location = "\(c.0+1) 行　\(c.1.count+1) 列"
  }
  func focus() { editor.window?.makeFirstResponder(editor) }
  @discardableResult func save(as copy: Bool = false) -> Bool {
    if editor.hasMarkedText() { editor.unmarkText() }
    var dest = url
    if copy || dest == nil {
      let panel = NSSavePanel()
      panel.nameFieldStringValue = name
      panel.directoryURL = url?.deletingLastPathComponent() ?? Workspace.shared.folder
      guard panel.runModal() == .OK, let path = panel.url else { return false }
      dest = path.resolvingSymlinksInPath()
    }
    guard let dest else { return false }
    do {
      if Workspace.shared.docs.contains(where: { $0 !== self && $0.url == dest }) {
        throw Issue("別タブで開いています。")
      }
      try source.save(editor.string, to: dest, check: url == dest)
      if url != dest {
        lab?.stop()
        lab = nil
        pdf = nil
        output = ""
        image = nil
      }
      url = dest
      changed()
      status = "保存しました"
      Workspace.shared.refresh()
      if ext == "tex" { build() }
      return true
    } catch {
      NSAlert(error: error).runModal()
      return false
    }
  }
  func mayClose() -> Bool {
    guard dirty else { return true }
    let alert = NSAlert()
    alert.messageText = "「\(name)」の変更を保存しますか？"
    for title in ["保存", "キャンセル", "保存しない"] { alert.addButton(withTitle: title) }
    switch alert.runModal() {
    case .alertFirstButtonReturn: return save()
    case .alertThirdButtonReturn: return true
    default: return false
    }
  }
  func build() {
    guard let file = url, ext == "tex" else { return }
    if building {
      pending = true
      return
    }
    status = "組版中…"
    building = true
    output = ""
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = Result { try compileTeX(file) }
      DispatchQueue.main.async {
        guard let self else { return }
        self.building = false
        if self.url == file {
          switch result {
          case .success(let data):
            self.syncTarget = nil
            self.pdf = PDFDocument(data: data)
            self.status = "PDF　\(self.pdf?.pageCount ?? 0) ページ"
          case .failure(let error):
            self.status = "組版エラー"
            self.output = error.localizedDescription
            self.showResult = true
          }
        }
        if self.pending {
          self.pending = false
          self.build()
        }
      }
    }
  }
  func execute(all: Bool = false, browser: Bool = false) {
    guard ext == "jl" else {
      save()
      return
    }
    guard localProcess == nil else { return }
    if url == nil && !save() { return }
    guard let file = url, ext == "jl" else { return }
    let code =
      browser ? "" : (all ? editor.string : Source.cell(editor.string, editor.selectedRange()))
    guard browser || !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    showResult = true
    if !browser {
      output = ""
      image = nil
    }
    status = "Julia 実行中…"
    do {
      if lab == nil {
        let python =
          ProcessInfo.processInfo.environment["TSE_PYTHON"] ?? NSHomeDirectory()
          + "/.venvs/jupyter/bin/python"
        guard FileManager.default.isExecutableFile(atPath: python) else {
          throw Issue("JupyterLab 用 Python がありません。TSE_PYTHON を確認してください。")
        }
        let script = Bundle.main.path(forResource: "lab", ofType: "py")!
        lab = try Worker(
          [python, script, file.lastPathComponent], folder: file.deletingLastPathComponent(),
          receive: { [weak self] msg in
            guard let self, self.url == file else { return }
            if let s = msg["url"] as? String, let u = URL(string: s), u.scheme == "http",
              ["127.0.0.1", "localhost"].contains(u.host ?? "")
            {
              NSWorkspace.shared.open(u)
              self.status = "Julia 接続済み"
            }
            if let text = msg["text"] as? String {
              self.output += text.replacingOccurrences(
                of: "\u{1b}\\[[0-9;]*m", with: "", options: .regularExpression)
            }
            if let s = msg["image"] as? String,
              let data = Data(base64Encoded: s, options: .ignoreUnknownCharacters)
            {
              self.image = NSImage(data: data)
            }
            if msg["done"] != nil { self.status = "Julia 待機中" }
          },
          ended: { [weak self] log in
            guard let self, self.url == file else { return }
            self.lab = nil
            self.status = "JupyterLab 終了"
            if log.contains("PermissionError")
              && (log.contains("bind") || log.contains("Operation not permitted"))
            {
              self.output += "\nJupyterLab がローカルポートを開けませんでした。「単体実行」で別プロセスの Julia を使えます。\n"
            }
            self.output += "\n" + log
          })
        if browser { return }
      }
      lab?.send(code)
    } catch {
      output = error.localizedDescription
      status = "起動失敗"
    }
  }
  func normal() {
    do {
      let first = vim == nil
      if first {
        let script = Bundle.main.path(forResource: "bridge", ofType: "lua")!
        vim = try Worker(
          ["nvim", "--headless", "-u", "NONE", "-i", "NONE", "-n", "-S", script], folder: nil,
          receive: { [weak self] in self?.editor.apply($0) },
          ended: { [weak self] log in
            self?.vim = nil
            self?.mode = "INSERT"
            self?.status = "Neovim 終了 " + log
          })
      }
      let c = Source.cursor(editor.string, editor.selectedRange().location)
      mode = "NORMAL"
      vim?.send(
        [
          "initial": first ? source.text.components(separatedBy: "\n") : [],
          "draft": editor.string.components(separatedBy: "\n"), "at": [c.0, c.1] as [Any],
        ] as Message)
    } catch { status = error.localizedDescription }
  }
  func stop() {
    if localProcess?.isRunning == true { localProcess?.terminate() }
    vim?.stop()
    lab?.stop()
  }
}

extension Document {
  func sync(_ hit: SyncTeX.Hit? = nil) {
    guard let file = url, ext == "tex", let pdf, !building, !dirty, output.isEmpty else {
      status = "保存して組版が完了してから同期してください。"
      return
    }
    let row = Source.cursor(editor.string, editor.selectedRange().location).0 + 1
    if hit == nil { showResult = true }
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      do {
        let line = try hit.map { try SyncTeX.reverse(file, hit: $0) }
        let destination = line == nil ? try SyncTeX.forward(file, line: row) : nil
        DispatchQueue.main.async {
          guard let self, self.url == file, self.pdf === pdf, !self.dirty, !self.building else {
            return
          }
          if let destination {
            self.syncTarget = destination
            self.status = "PDF　\(destination.page) ページ"
          } else if let line {
            let lines = self.editor.string.components(separatedBy: "\n")
            guard line <= lines.count else { return }
            let pos = lines.prefix(line - 1).reduce(0) { $0 + $1.utf16.count + 1 }
            let r = NSRange(location: pos, length: 0)
            self.editor.setSelectedRange(r)
            self.editor.scrollRangeToVisible(r)
            self.editor.showFindIndicator(for: (self.editor.string as NSString).lineRange(for: r))
            if self.mode != "INSERT" { self.vim?.send(["key": "<Esc>\(line)G0"]) }
            self.focus()
            self.status = "原稿　\(line) 行"
          }
        }
      } catch { DispatchQueue.main.async { self?.status = error.localizedDescription } }
    }
  }
}

extension Document {
  func runLocal() {
    guard ext == "jl", localProcess == nil else { return }
    let selection = editor.selectedRange()
    let code =
      selection.length > 0 ? (editor.string as NSString).substring(with: selection) : editor.string
    guard !code.isEmpty else { return }
    let process = Process()
    let file = url
    localProcess = process
    showResult = true
    image = nil
    output = "Julia を起動しています…"
    status = "Julia 単体実行中"
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = Result { try localJulia(code, file: file, process: process) }
      DispatchQueue.main.async {
        guard let self, self.localProcess === process else { return }
        self.localProcess = nil
        switch result {
        case .success(let text):
          self.output = text.isEmpty ? "実行完了" : text
          self.status = "Julia 実行完了"
        case .failure(let e):
          self.output = e.localizedDescription
          self.status = "Julia 実行エラー"
        }
      }
    }
  }
}
