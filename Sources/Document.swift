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
  @Published var markdownLayout = MarkdownLayout.split
  @Published private(set) var markdownText = ""
  var isMarkdown: Bool { MarkdownFile.supports(ext) }
  var suggested: String
  var name: String { url?.lastPathComponent ?? suggested }
  var ext: String { (name as NSString).pathExtension.lowercased() }
  @Published var notebook: Notebook?
  @Published var busy = false
  @Published var kernelName = ""
  var jobs: [(Int, String)] = []
  var kernel: Worker?
  var kernelSession = UUID()
  var vimSession = UUID()
  var cellInitial = ""
  var source: Source
  var vim: Worker?
  @Published var localProcess: Process?
  var lab: Worker?
  @Published private(set) var building = false
  @Published private(set) var project: TeXProject?
  @Published private(set) var diagnostics: [TeXDiagnostic] = []
  @Published var navigator: TeXNavigator.Tab?
  let pdfTools = PDFTools()
  private var preferredRoot: URL?
  @Published private(set) var hasMakefile = false
  @Published private(set) var makeOptions = TeXBuild.Options()
  @Published private var approvedMakefile: TeXBuild.Makefile?
  var autoMake: Bool { approvedMakefile != nil }
  private(set) var pdfURL: URL?
  private var pending: TeXBuild?
  private var currentBuild: UUID?
  let editor = CodeView(frame: .zero)
  let scroll = NSScrollView()
  init(
    url: URL? = nil, template: Template? = nil, header: String? = nil,
    linkedTo parent: Document? = nil
  ) throws {
    self.url = url
    suggested = template?.name ?? "untitled.txt"
    source = try Source(url.map { try Data(contentsOf: $0) })
    if ext == "ipynb" {
      notebook = try Notebook(data: source.original)
      cellInitial = notebook!.text
      dirty = url == nil
    }
    editor.owner = self
    editor.setup(scroll)
    editor.string = notebook?.text ?? template?.fill(header) ?? source.text
    changed()
    editor.setSelectedRange(NSRange(location: 0, length: 0))
    if ext == "tex", let url {
      if let parent, let project = parent.project, project.files.contains(url) {
        self.project = project
        preferredRoot = project.root
        makeOptions = parent.makeOptions
        hasMakefile = parent.hasMakefile
        pdf = parent.pdf
        pdfURL = parent.pdfURL
        if hasMakefile { status = "このタブでは ⌘Return で組版を開始します。" }
      } else {
        build()
      }
    }
  }
  func changed() {
    if let book = notebook {
      if !editor.string.utf8.elementsEqual(book.text.utf8) {
        notebook?.setText(editor.string)
        dirty = true
      }
    } else {
      dirty = !editor.string.utf8.elementsEqual(source.text.utf8)
      if isMarkdown { markdownText = editor.string }
    }
    editor.colorize()
    position()
  }
  func position() {
    let c = Source.cursor(editor.string, editor.selectedRange().location)
    location = "\(c.0+1) 行　\(c.1.count+1) 列"
  }
  func focus() { editor.window?.makeFirstResponder(editor) }
  @discardableResult func save(as copy: Bool = false, typeset: Bool = false) -> Bool {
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
      if (dest.pathExtension.lowercased() == "ipynb") != (notebook != nil) {
        throw Issue("ノートブックは .ipynb で保存してください。")
      }
      if busy && dest != url { throw Issue("実行を停止してから別名保存してください。") }
      notebook?.setText(editor.string)
      let value = try notebook?.encoded() ?? editor.string
      try source.save(value, to: dest, check: url == dest)
      dirty = false
      if notebook != nil && dest != url && kernel != nil { stopKernel() }
      if url != dest {
        lab?.stop()
        lab = nil
        resetTeX()
        output = ""
        image = nil
      }
      url = dest
      changed()
      status = "保存しました"
      Workspace.shared.refresh()
      if ext == "tex" { build(manual: typeset) }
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
  private func resetTeX() {
    project = nil
    preferredRoot = nil
    diagnostics = []
    hasMakefile = false
    makeOptions = TeXBuild.Options()
    approvedMakefile = nil
    pending = nil
    currentBuild = nil
    pdf = nil
    pdfURL = nil
    syncTarget = nil
  }

  func chooseRoot(_ root: URL) {
    guard project?.candidates.contains(root) == true else { return }
    resetTeX()
    preferredRoot = root
    build()
  }

  func configureMake(_ options: TeXBuild.Options) throws {
    try options.validate()
    guard options != makeOptions else { return }
    makeOptions = options
    pauseMake()
  }

  func pauseMake() {
    diagnostics = []
    approvedMakefile = nil
    pending = nil
    currentBuild = nil
    syncTarget = nil
    pdfURL = nil
    pdf = nil
    output = ""
    status = "Makefile を確認して ⌘Return で組版してください。"
  }

  private func build(manual: Bool = false) {
    guard let source = url, ext == "tex" else { return }
    let discovered = TeXProject.discover(source, preferred: preferredRoot)
    if let project, project.root != discovered.root {
      resetTeX()
    }
    project = discovered
    let file = discovered.root
    diagnostics = []
    currentBuild = nil
    pending = nil
    guard discovered.candidates.isEmpty else {
      status = "メイン原稿を選択してください。"
      hasMakefile = false
      approvedMakefile = nil
      pdf = nil
      return
    }
    do {
      let recipe = try TeXBuild.Makefile(for: file)
      hasMakefile = recipe != nil
      if let recipe {
        guard manual || recipe == approvedMakefile else {
          let changed = autoMake
          pauseMake()
          if changed { status = "Makefile が変更されました。確認後に ⌘Return で再開してください。" }
          return
        }
      } else {
        makeOptions = TeXBuild.Options()
      }
      let request = try TeXBuild(source: file, makefile: recipe, options: makeOptions)
      approvedMakefile = recipe
      if manual { showResult = true }
      if building {
        pending = request
        status = "\(request.tool) で再組版を待機中…"
      } else {
        launch(request)
      }
    } catch {
      approvedMakefile = nil
      showBuildError(error)
    }
  }

  private func showBuildError(_ error: Error) {
    status = "組版エラー"
    let log = error.localizedDescription
    if let project { diagnostics = TeXDiagnostic.parse(log, project: project) }
    output = String(log.suffix(16000))
    showResult = true
  }

  private func launch(_ request: TeXBuild) {
    let token = UUID()
    currentBuild = token
    status = "\(request.tool) で組版中…"
    building = true
    output = ""
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = Result { try request.run() }
      DispatchQueue.main.async {
        guard let self else { return }
        self.building = false
        if let next = self.pending {
          self.pending = nil
          self.launch(next)
          return
        }
        guard self.currentBuild == token, self.project?.root == request.source else { return }
        self.currentBuild = nil
        do {
          guard let pdf = PDFDocument(data: try result.get()), pdf.pageCount > 0 else {
            throw Issue("PDF を読み込めません。\n\(request.pdf.path)")
          }
          self.syncTarget = nil
          self.pdfURL = request.pdf
          self.pdf = pdf
          self.status = "\(request.tool)　\(request.pdf.lastPathComponent)　\(pdf.pageCount) ページ"
          for other in Workspace.shared.docs
          where other !== self && !other.building
            && other.project?.root == request.source && other.makeOptions == self.makeOptions
            && other.output.isEmpty && !other.dirty
          {
            other.syncTarget = nil
            other.pdfURL = request.pdf
            other.pdf = pdf
          }
        } catch {
          self.showBuildError(error)
        }
      }
    }
  }
  func execute(all: Bool = false, browser: Bool = false) {
    if notebook != nil {
      runNotebook(all: all)
      return
    }
    guard ext == "jl" else {
      save(typeset: ext == "tex")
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
        let token = vimSession
        vim = try Worker(
          ["nvim", "--headless", "-u", "NONE", "-i", "NONE", "-n", "-S", script], folder: nil,
          receive: { [weak self] in if self?.vimSession == token { self?.editor.apply($0) } },
          ended: { [weak self] log in
            guard self?.vimSession == token else { return }
            self?.vim = nil
            self?.mode = "INSERT"
            self?.status = "Neovim 終了 " + log
          })
      }
      let c = Source.cursor(editor.string, editor.selectedRange().location)
      mode = "NORMAL"
      vim?.send(
        [
          "initial": first
            ? (notebook == nil ? source.text : cellInitial).components(separatedBy: "\n") : [],
          "draft": editor.string.components(separatedBy: "\n"), "at": [c.0, c.1] as [Any],
        ] as Message)
    } catch { status = error.localizedDescription }
  }
  func stop() {
    if localProcess?.isRunning == true { localProcess?.terminate() }
    stopKernel()
    vim?.stop()
    lab?.stop()
  }
}

extension Document {
  func sync(_ hit: SyncTeX.Hit? = nil) {
    guard let file = url, ext == "tex", let pdf, let pdfURL, !building, !dirty, output.isEmpty
    else {
      status = "保存して組版が完了してから同期してください。"
      return
    }
    let row = Source.cursor(editor.string, editor.selectedRange().location).0 + 1
    let root = project?.root ?? file
    let files = project?.files ?? [file]
    if hit == nil { showResult = true }
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      do {
        let placement = try hit.map { try SyncTeX.locate(root, hit: $0, pdf: pdfURL, files: files) }
        let destination =
          placement == nil ? try SyncTeX.forward(file, line: row, pdf: pdfURL, root: root) : nil
        DispatchQueue.main.async {
          guard let self, self.url == file, self.pdf === pdf, !self.dirty, !self.building else {
            return
          }
          if let destination {
            self.syncTarget = destination
            self.status = "PDF　\(destination.page) ページ"
          } else if let placement {
            Workspace.shared.jump(
              to: TeXPlace(file: placement.file, line: placement.line), from: self)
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

extension Document {
  var syntax: String {
    guard let notebook else { return isMarkdown ? "md" : ext }
    return notebook.type == "code" ? "jl" : (notebook.type == "markdown" ? "md" : "txt")
  }
  func changeCell(_ mutate: (inout Notebook) -> Void) {
    guard var book = notebook, !editor.hasMarkedText() else { return }
    book.setText(editor.string)
    mutate(&book)
    vimSession = UUID()
    vim?.stop()
    vim = nil
    mode = "INSERT"
    notebook = book
    cellInitial = book.text
    editor.string = book.text
    editor.undoManager?.removeAllActions()
    editor.setSelectedRange(NSRange(location: 0, length: 0))
    editor.scrollRangeToVisible(editor.selectedRange())
    editor.colorize()
    position()
    focus()
  }
  func deleteCell() {
    guard let book = notebook, !busy else { return }
    let alert = NSAlert()
    alert.messageText = "セル \(book.index+1) とその出力を削除しますか？"
    alert.addButton(withTitle: "キャンセル")
    alert.addButton(withTitle: "削除")
    if alert.runModal() == .alertSecondButtonReturn {
      changeCell { $0.delete() }
      dirty = true
    }
  }
  func stopKernel() {
    kernelSession = UUID()
    kernelName = ""
    kernel?.stop()
    kernel = nil
    jobs = []
    busy = false
    status = "カーネル停止"
  }
  func runNotebook(all: Bool) {
    guard !busy, let book = notebook, !editor.hasMarkedText() else { return }
    guard book.isJulia else {
      status = "Julia 以外のカーネルは実行できません"
      return
    }
    let rows = all ? Array(book.cells.indices) : [book.index]
    jobs = rows.compactMap { i in
      let code = Notebook.string(book.cells[i]["source"])
      return book.cells[i]["cell_type"] as? String == "code"
        && !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (i, code) : nil
    }
    guard !jobs.isEmpty else {
      status = "実行するコードがありません"
      return
    }
    if url == nil && !save() {
      jobs = []
      return
    }
    guard let url else { return }
    let token = kernelSession
    busy = true
    output = ""
    status = "Julia 起動中…"
    do {
      if kernel == nil {
        let python =
          ProcessInfo.processInfo.environment["TSE_PYTHON"]
          ?? (NSHomeDirectory() + "/.venvs/jupyter/bin/python")
        guard FileManager.default.isExecutableFile(atPath: python) else {
          throw Issue("Jupyter 用 Python のパスを確認してください。")
        }
        let script = Bundle.main.path(forResource: "kernel", ofType: "py")!
        kernel = try Worker(
          [python, script, book.kernel], folder: url.deletingLastPathComponent(),
          receive: { [weak self] msg in
            guard let self, self.kernelSession == token else { return }
            if let error = msg["failure"] as? String {
              self.stopKernel()
              self.output = error
              self.status = "Julia カーネルエラー"
              return
            }
            if let name = msg["ready"] as? String {
              self.kernelName = name
              self.sendNext()
              return
            }
            guard let job = self.jobs.first, let outputs = msg["outputs"] as? [Message] else {
              return
            }
            guard self.matches(job) else { return }
            self.notebook?.update(job.0, outputs: outputs, count: msg["count"] ?? NSNull())
            self.dirty = true
            self.jobs.removeFirst()
            if msg["failed"] as? Bool == true {
              self.jobs = []
              self.busy = false
              self.status = "セル \(job.0+1) で実行エラー"
            } else {
              self.sendNext()
            }
          },
          ended: { [weak self] log in
            guard let self, self.kernelSession == token else { return }
            self.kernel = nil
            self.kernelName = ""
            self.busy = false
            self.jobs = []
            self.status = "カーネル終了"
            if !log.isEmpty { self.output = log }
          })
      } else {
        sendNext()
      }
    } catch {
      stopKernel()
      output = error.localizedDescription
    }
  }
  func matches(_ job: (Int, String)) -> Bool {
    guard let book = notebook, book.cells.indices.contains(job.0),
      Notebook.string(book.cells[job.0]["source"]).utf8.elementsEqual(job.1.utf8)
    else {
      jobs = []
      busy = false
      status = "コードが変更されました。再実行してください。"
      return false
    }
    return true
  }
  func sendNext() {
    guard let job = jobs.first else {
      busy = false
      status = "実行完了"
      return
    }
    guard matches(job) else { return }
    status = "セル \(job.0+1) 実行中…"
    kernel?.send(job.1)
  }
}
