import AppKit
import SwiftUI

struct Entry: Identifiable {
  let url: URL
  var id: URL { url }
  let folder: Bool
  static func list(_ dir: URL) throws -> [Entry] {
    let allowed =
      "tex jl ipynb txt bib sty cls md markdown toml json csv log py js html css yaml yml lua sh swift"
      .split(separator: " ").map(String.init)
    return try FileManager.default.contentsOfDirectory(
      at: dir,
      includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey],
      options: [.skipsHiddenFiles, .skipsPackageDescendants]
    ).compactMap { u -> Entry? in
      let v = try u.resourceValues(forKeys: [
        .isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey,
      ])
      guard v.isSymbolicLink != true else { return nil }
      if v.isDirectory == true { return Entry(url: u, folder: true) }
      return v.isRegularFile == true
        && (allowed.contains(u.pathExtension.lowercased())
          || u.lastPathComponent.lowercased() == "makefile")
        ? Entry(url: u, folder: false) : nil
    }.sorted {
      $0.folder != $1.folder
        ? $0.folder
        : $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent)
          == .orderedAscending
    }
  }
}

final class Workspace: ObservableObject {
  static let shared = Workspace()
  @Published var docs: [Document] = []
  @Published var current: Document?
  @Published var folder: URL?
  @Published var entries: [Entry] = []
  @Published var sidebar = true
  @Published var sheet: String?
  @Published var aiTarget: AITarget?
  @MainActor func askAI() {
    guard sheet == nil, aiTarget == nil, let current, !current.editor.hasMarkedText() else {
      return
    }
    current.editor.completer.dismiss()
    aiTarget = AITarget(current)
  }
  @Published var generation = 0
  var headers = Template.load()
  func add(_ d: Document) {
    docs.append(d)
    current = d
  }
  func create(_ key: String) {
    sheet = nil
    do { add(try Document(template: Template.all[key], header: headers[key])) } catch {
      NSAlert(error: error).runModal()
    }
  }
  func open(_ file: URL) {
    let u = file.resolvingSymlinksInPath()
    if u.hasDirectoryPath {
      folder = u
      sidebar = true
      refresh()
      return
    }
    if let existing = docs.first(where: { $0.url == u }) {
      current = existing
      existing.focus()
      return
    }
    do { add(try Document(url: u)) } catch { NSAlert(error: error).runModal() }
  }
  func choose(_ directory: Bool) {
    let p = NSOpenPanel()
    p.canChooseDirectories = directory
    p.canChooseFiles = !directory
    p.allowsMultipleSelection = !directory
    p.directoryURL = folder
    if p.runModal() == .OK { for u in p.urls { open(u) } }
  }
  func refresh() {
    guard let folder else { return }
    do {
      entries = try Entry.list(folder)
      generation += 1
    } catch { NSAlert(error: error).runModal() }
  }
  func close(_ d: Document) {
    guard let i = docs.firstIndex(where: { $0 === d }), d.mayClose() else { return }
    d.stop()
    docs.remove(at: i)
    if docs.isEmpty {
      create("text")
    } else if current === d {
      current = docs[min(i, docs.count - 1)]
    }
  }
  func canQuit() -> Bool { docs.allSatisfy { $0.mayClose() } }
}

final class BranchState: ObservableObject {
  @Published var opened: Set<URL> = []
  @Published var children: [URL: [Entry]] = [:]
}
struct Branch: View {
  @StateObject private var model = BranchState()
  let entries: [Entry]
  let filter: String
  let generation: Int
  func load(_ url: URL) {
    do { model.children[url] = try Entry.list(url) } catch { NSAlert(error: error).runModal() }
  }
  var body: some View {
    ForEach(entries) { e in
      if e.folder {
        DisclosureGroup(
          isExpanded: Binding(
            get: { model.opened.contains(e.url) },
            set: { on in
              if on {
                load(e.url)
                model.opened.insert(e.url)
              } else {
                model.opened.remove(e.url)
              }
            })
        ) {
          if model.opened.contains(e.url) {
            AnyView(
              Branch(entries: model.children[e.url] ?? [], filter: filter, generation: generation))
          }
        } label: {
          Label(e.url.lastPathComponent, systemImage: "folder")
        }
      } else if filter.isEmpty || e.url.lastPathComponent.localizedCaseInsensitiveContains(filter) {
        Button {
          Workspace.shared.open(e.url)
        } label: {
          Label(
            e.url.lastPathComponent,
            systemImage: e.url.pathExtension == "jl"
              ? "chevron.left.forwardslash.chevron.right" : "doc.text"
          ).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
    }.onChange(of: generation) { for u in model.opened { load(u) } }
  }
}
struct Tab: View {
  @ObservedObject var doc: Document
  let selected: Bool
  var body: some View {
    HStack(spacing: 7) {
      Button {
        Workspace.shared.current = doc
        doc.focus()
      } label: {
        HStack {
          if doc.dirty { Circle().fill(Color.orange).frame(width: 7, height: 7) }
          Text(doc.name).lineLimit(1).truncationMode(.middle)
        }
      }
      Button {
        Workspace.shared.close(doc)
      } label: {
        Image(systemName: "xmark").font(.caption2)
      }
    }.buttonStyle(.plain).padding(.horizontal, 12).frame(height: 34)
      .background(selected ? Color.accentColor.opacity(0.15) : Color.clear)
      .overlay(alignment: .bottom) {
        if selected { Rectangle().fill(Color.accentColor).frame(height: 2) }
      }
      .help(doc.url?.path ?? doc.name)
  }
}
struct TeXControls: View {
  @ObservedObject var doc: Document
  @State private var settings = false
  @State private var draft = TeXBuild.Options()
  @State private var error = ""

  private func apply(build: Bool) {
    let options = TeXBuild.Options(
      target: draft.target.trimmingCharacters(in: .whitespacesAndNewlines),
      output: draft.output.trimmingCharacters(in: .whitespacesAndNewlines))
    do {
      try doc.configureMake(options)
      settings = false
      if build { doc.save(typeset: true) }
      doc.focus()
    } catch { self.error = error.localizedDescription }
  }

  var body: some View {
    Button {
      doc.browse(.outline)
    } label: {
      Label("原稿・文献", systemImage: "list.bullet.indent")
    }
    .help("アウトライン・ファイル・文献")
    .popover(
      isPresented: Binding(get: { doc.navigator != nil }, set: { if !$0 { doc.navigator = nil } })
    ) {
      TeXNavigator(doc: doc, tab: doc.navigator ?? .outline)
    }
    Button("PDFへ") { doc.sync() }.help("原稿と PDF の双方で ⌘クリックして移動")
    if let project = doc.project, !project.candidates.isEmpty {
      Menu("メイン原稿を選択") {
        ForEach(project.candidates, id: \.self) { url in
          Button(url.path) { doc.chooseRoot(url) }
        }
      }.fixedSize()
    } else {
      if doc.hasMakefile {
        Button {
          draft = doc.makeOptions
          error = ""
          settings = true
        } label: {
          Label("組版設定", systemImage: "slider.horizontal.3").labelStyle(.iconOnly)
        }
        .disabled(doc.building)
        .help("Makefile のターゲットと出力 PDF を設定")
        .popover(isPresented: $settings, arrowEdge: .bottom) {
          VStack(alignment: .leading, spacing: 14) {
            Text("Makefile の組版設定").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
              GridRow {
                Text("ターゲット")
                TextField("既定のターゲット", text: $draft.target)
              }
              GridRow {
                Text("出力 PDF")
                TextField(
                  doc.project?.root.deletingPathExtension().lastPathComponent.appending(".pdf")
                    ?? "main.pdf",
                  text: $draft.output)
              }
            }.textFieldStyle(.roundedBorder).autocorrectionDisabled()
            Text("Makefile が生成する PDF を指定します。メイン原稿からの相対パス（例：build/main.pdf）も使えます。")
              .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            if doc.autoMake {
              Button("保存時の自動組版を解除") {
                doc.pauseMake()
                settings = false
              }
            } else {
              Text("初回の組版後は、このタブを保存するたびに make を実行します。")
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
              Button("キャンセル") { settings = false }.keyboardShortcut(.cancelAction)
              Spacer()
              Button("適用") { apply(build: false) }
              Button("適用して組版") { apply(build: true) }.buttonStyle(.borderedProminent)
            }
          }.controlSize(.regular).frame(width: 360).padding(18)
        }
      }
      Button(doc.hasMakefile ? "Makefile で組版 ⌘↩" : "組版 ⌘↩") { doc.save(typeset: true) }
        .help(doc.hasMakefile ? "このタブで Makefile を実行し、保存時の自動組版を有効にします" : "保存して latexmk で組版")
    }
  }
}

struct Pane: View {
  @ObservedObject var doc: Document
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(doc.ext.uppercased()).font(.caption.bold()).foregroundStyle(.secondary)
        Text(
          doc.project.map { "メイン  " + $0.root.lastPathComponent } ?? doc.url?
            .deletingLastPathComponent().path ?? "未保存"
        ).lineLimit(1).truncationMode(.head)
          .help(doc.project?.root.path ?? doc.url?.path ?? "")
          .foregroundStyle(.secondary)
        Spacer()
        if doc.isMarkdown {
          if doc.markdownLayout != .preview { MarkdownMenu(doc: doc) }
          Picker("表示", selection: $doc.markdownLayout) {
            ForEach(MarkdownLayout.allCases, id: \.self) { layout in
              Text(layout.rawValue).tag(layout)
            }
          }.pickerStyle(.segmented).labelsHidden().fixedSize()
        } else if doc.ext == "tex" {
          TeXControls(doc: doc)
        } else if doc.ext == "jl" {
          if let p = doc.localProcess {
            Button("停止") { if p.isRunning { p.terminate() } }
          } else {
            Button("単体実行") { doc.runLocal() }.help("毎回新しい Julia で選択範囲または全文を実行")
          }
          Button("JupyterLab") { doc.execute(browser: true) }
          Button("セル実行 ⇧↩") { doc.execute() }
        }
        if ["tex", "jl"].contains(doc.ext) {
          Button {
            doc.showResult.toggle()
          } label: {
            Image(systemName: "sidebar.right")
          }
        }
      }.controlSize(.small).padding(9)
      Divider()
      HSplitView {
        if !doc.isMarkdown || doc.markdownLayout != .preview {
          TextPane(doc: doc).frame(minWidth: 310, maxWidth: .infinity, maxHeight: .infinity)
        }
        if doc.isMarkdown && doc.markdownLayout != .source {
          MarkdownPreview(
            text: doc.markdownText, file: doc.url, openDocument: Workspace.shared.open
          )
          .id(doc.url).frame(
            minWidth: 240, idealWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
        } else if doc.showResult && ["tex", "jl"].contains(doc.ext) {
          Group {
            if doc.ext == "tex", doc.output.isEmpty, let pdf = doc.pdf {
              PDFPane(doc: doc, pdf: pdf, tools: doc.pdfTools)
            } else if doc.ext == "tex" && !doc.output.isEmpty {
              TeXProblems(doc: doc)
            } else if doc.ext == "tex" && doc.project?.candidates.isEmpty == false {
              ContentUnavailableView(
                "メイン原稿を選択", systemImage: "doc.on.doc",
                description: Text("このファイルを読み込む原稿が複数あります。上のメニューで選択してください。"))
            } else if doc.ext == "tex" && doc.output.isEmpty && doc.building {
              ProgressView(doc.status)
            } else if doc.ext == "tex" && doc.output.isEmpty && doc.hasMakefile {
              ContentUnavailableView(
                "Makefile で組版", systemImage: "doc.badge.gearshape",
                description: Text("信頼できる Makefile か確認し、⌘Return で組版してください。以後はこのタブを保存するたびに実行します。"))
            } else if doc.output.isEmpty && doc.image == nil {
              ContentUnavailableView(
                doc.ext == "tex" ? "PDF プレビュー" : "Julia",
                systemImage: doc.ext == "tex" ? "doc.richtext" : "terminal",
                description: Text(doc.ext == "tex" ? "保存すると自動で組版します" : "⇧↩ で選択範囲または # %% セルを実行"))
            } else {
              ScrollView {
                VStack(alignment: .leading) {
                  Text(doc.output).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                  if let image = doc.image { Image(nsImage: image).resizable().scaledToFit() }
                }.padding().frame(maxWidth: .infinity, alignment: .leading)
              }
            }
          }.frame(minWidth: 240, idealWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
      }
      Divider()
      HStack {
        Text(doc.isMarkdown && doc.markdownLayout == .preview ? "PREVIEW" : doc.mode)
          .bold().foregroundStyle(Color.accentColor)
        Text(doc.status).lineLimit(1)
        Spacer()
        Text(doc.location)
        Text("UTF-8")
      }.font(.caption.monospacedDigit()).padding(8)
    }
  }
}

final class PreferencesState: ObservableObject {
  @Published var autoComplete =
    UserDefaults.standard.object(forKey: "automaticCompletion") as? Bool ?? true
  @Published var key = "japanese"
  @Published var headers = Workspace.shared.headers
  @Published var warning = ""
}
struct Preferences: View {
  @StateObject private var model = PreferencesState()
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      Toggle("LaTeX・Julia の入力中に補完候補を表示", isOn: $model.autoComplete)
      Divider()
      Text("LaTeX のプリアンブル").font(.title2.bold())
      Picker("", selection: $model.key) {
        ForEach(0..<3, id: \.self) { i in Text(Template.titles[i]).tag(Template.keys[i]) }
      }.pickerStyle(.segmented)
      Text("新規作成時に適用します。\\begin{document} の直前までを編集します。")
      TextEditor(
        text: Binding(
          get: { model.headers[model.key] ?? Template.all[model.key]!.header },
          set: { model.headers[model.key] = $0 })
      )
      .font(.system(.body, design: .monospaced)).autocorrectionDisabled().border(
        Color.secondary.opacity(0.3)
      ).id(model.key)
      Text(model.warning).foregroundStyle(.red)
      HStack {
        Button("初期値に戻す") {
          model.headers.removeValue(forKey: model.key)
          model.warning = ""
        }
        Spacer()
        Button("キャンセル") { Workspace.shared.sheet = nil }.keyboardShortcut(.cancelAction)
        Button("保存") {
          for k in Template.keys.prefix(3) {
            if let h = model.headers[k], !Template.valid(h) {
              model.key = k
              model.warning = "\\documentclass と本文の区切りを確認してください。"
              return
            }
          }
          UserDefaults.standard.set(model.headers, forKey: "headers")
          UserDefaults.standard.set(model.autoComplete, forKey: "automaticCompletion")
          Workspace.shared.headers = model.headers
          Workspace.shared.sheet = nil
        }.keyboardShortcut(.defaultAction)
      }
    }.padding(22).frame(width: 660, height: 500)
  }
}

final class MainViewState: ObservableObject {
  @Published var filter = ""
}
struct MainView: View {
  @StateObject private var model = MainViewState()
  @ObservedObject var ws = Workspace.shared
  var body: some View {
    HSplitView {
      if ws.sidebar {
        VStack(alignment: .leading) {
          HStack {
            Text(ws.folder?.lastPathComponent ?? "ファイル").bold().lineLimit(1)
            Spacer()
            Button {
              ws.refresh()
            } label: {
              Image(systemName: "arrow.clockwise")
            }.buttonStyle(.plain)
          }
          TextField("ファイル名で絞り込み", text: $model.filter).textFieldStyle(.roundedBorder)
          if ws.folder == nil {
            Button("フォルダを開く") { ws.choose(true) }
            Spacer()
          } else {
            List {
              Branch(entries: ws.entries, filter: model.filter, generation: ws.generation).id(
                ws.folder)
            }.listStyle(.sidebar)
          }
        }.padding(12).frame(minWidth: 160, idealWidth: 220, maxWidth: 285, maxHeight: .infinity)
          .background(.regularMaterial)
      }
      VStack(spacing: 0) {
        ScrollViewReader { proxy in
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
              ForEach(ws.docs) { d in Tab(doc: d, selected: d === ws.current).id(d.id) }
            }
          }
          .onChange(of: ws.current?.id) { if let id = ws.current?.id { proxy.scrollTo(id) } }
        }.frame(height: 34)
        Divider()
        if let d = ws.current {
          if d.notebook != nil { NotebookPane(doc: d).id(d.id) } else { Pane(doc: d).id(d.id) }
        }
      }.frame(minWidth: 560)
    }.frame(minWidth: 780, minHeight: 500)
      .toolbar {
        Button {
          ws.sidebar.toggle()
        } label: {
          Label("サイドバー", systemImage: "sidebar.left")
        }
        Button {
          ws.choose(true)
        } label: {
          Label("フォルダを開く", systemImage: "folder")
        }
        Button {
          ws.sheet = "new"
        } label: {
          Label("新規", systemImage: "square.and.pencil")
        }
        Button {
          ws.current?.save()
        } label: {
          Label("保存", systemImage: "square.and.arrow.down")
        }
        Button {
          ws.askAI()
        } label: {
          Label("AI に相談", systemImage: "sparkles")
        }.help("AI に相談（⌘⇧A）")
        Button {
          ws.sheet = "settings"
        } label: {
          Label("設定", systemImage: "gearshape")
        }
      }
      .sheet(item: $ws.aiTarget, onDismiss: { ws.current?.focus() }) { target in
        AssistantPanel(target: target)
      }
      .sheet(isPresented: Binding(get: { ws.sheet != nil }, set: { if !$0 { ws.sheet = nil } })) {
        if ws.sheet == "settings" {
          Preferences()
        } else {
          VStack(alignment: .leading, spacing: 12) {
            Text("新規ファイル").font(.title2.bold())
            ForEach(Template.keys.indices, id: \.self) { i in
              let key = Template.keys[i]
              Button {
                ws.create(key)
              } label: {
                HStack {
                  Text(Template.titles[i])
                  Spacer()
                  Text(Template.all[key]!.name).foregroundStyle(.secondary)
                }.padding(6)
              }
            }
            Button("キャンセル") { ws.sheet = nil }.keyboardShortcut(.cancelAction)
          }.padding(22).frame(width: 380)
        }
      }.onAppear { if ws.docs.isEmpty { ws.create("text") } }
  }
}
final class Delegate: NSObject, NSApplicationDelegate {
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    Workspace.shared.canQuit() ? .terminateNow : .terminateCancel
  }
  func applicationWillTerminate(_ notification: Notification) {
    Workspace.shared.docs.forEach { $0.stop() }
  }
  func application(_ application: NSApplication, open urls: [URL]) {
    urls.forEach { Workspace.shared.open($0) }
  }
}
#if !MARKDOWN_TESTS && !ASSIST_TESTS && !TEX_TESTS
  @main
#endif
struct TSEditorApp: App {
  @NSApplicationDelegateAdaptor(Delegate.self) var delegate
  @StateObject var ws = Workspace.shared
  var body: some Scene {
    Window("TSEditor Native", id: "workspace") { MainView() }.defaultSize(width: 1250, height: 800)
      .commands {
        CommandGroup(replacing: .newItem) {
          Button("新規…") { ws.sheet = "new" }.keyboardShortcut("n")
          Button("開く…") { ws.choose(false) }.keyboardShortcut("o")
          Button("フォルダを開く…") { ws.choose(true) }.keyboardShortcut(
            "o", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .saveItem) {
          Button("保存") { ws.current?.save() }.keyboardShortcut("s")
          Button("別名で保存…") { ws.current?.save(as: true) }.keyboardShortcut(
            "s", modifiers: [.command, .shift])
          Button("タブを閉じる") { if let d = ws.current { ws.close(d) } }.keyboardShortcut("w")
        }
        CommandGroup(replacing: .appSettings) {
          Button("設定…") { ws.sheet = "settings" }.keyboardShortcut(",")
        }
        CommandMenu("実行") {
          Button("AI に相談…") { ws.askAI() }.keyboardShortcut("a", modifiers: [.command, .shift])
          Button("原稿のアウトライン") { ws.current?.browse(.outline) }
            .keyboardShortcut("o", modifiers: [.command, .option]).disabled(
              ws.current?.ext != "tex")
          Button("文献を検索して引用…") { ws.current?.browse(.citations) }
            .keyboardShortcut("c", modifiers: [.command, .option]).disabled(
              ws.current?.ext != "tex")
          Divider()
          Button("Julia 単体で実行") { ws.current?.runLocal() }.keyboardShortcut(
            .return, modifiers: [.option, .command])
          Button("PDF の対応箇所へ") { ws.current?.sync() }.keyboardShortcut(
            "j", modifiers: [.command, .shift])
          Button("コード補完") { _ = ws.current?.editor.offerCompletion() }.keyboardShortcut(
            " ", modifiers: [.option, .control])
          Button("組版・全文実行") { ws.current?.execute(all: true) }.keyboardShortcut(.return)
          Button("サイドバー切り替え") { ws.sidebar.toggle() }.keyboardShortcut("b")
        }
      }
  }
}

struct NotebookPane: View {
  @ObservedObject var doc: Document
  var body: some View {
    if let book = doc.notebook {
      VStack(spacing: 0) {
        HStack {
          Label(
            doc.kernelName.isEmpty ? (book.kernel.isEmpty ? "Julia" : book.kernel) : doc.kernelName,
            systemImage: "terminal"
          ).lineLimit(1)
          Spacer()
          Button("セル実行 ⇧↩") { doc.runNotebook(all: false) }.disabled(
            doc.busy || book.type != "code" || !book.isJulia)
          Button("すべて実行 ⌘↩") { doc.runNotebook(all: true) }.disabled(doc.busy || !book.isJulia)
          Button("停止") {
            doc.stopKernel()
            doc.kernelName = ""
          }.disabled(doc.kernel == nil)
        }.controlSize(.small).padding(9)
        Divider()
        HSplitView {
          VStack(spacing: 4) {
            HStack {
              Text("セル \(book.index+1) / \(book.cells.count)").font(.caption.bold())
              Spacer()
              Menu("追加") {
                Button("Julia コード") {
                  doc.changeCell { $0.insert("code") }
                  doc.dirty = true
                }
                Button("Markdown") {
                  doc.changeCell { $0.insert("markdown") }
                  doc.dirty = true
                }
              }.fixedSize().disabled(doc.busy)
            }.padding(7)
            ScrollViewReader { proxy in
              ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                  ForEach(book.cells.indices, id: \.self) { i in
                    let cell = book.cells[i]
                    let count = (cell["execution_count"] as? Int).map(String.init) ?? " "
                    let source = Notebook.string(cell["source"]).trimmingCharacters(
                      in: .whitespacesAndNewlines)
                    Button {
                      doc.changeCell { $0.index = i }
                    } label: {
                      VStack(alignment: .leading, spacing: 4) {
                        Text(
                          "\(i+1)   "
                            + ((cell["cell_type"] as? String) == "code"
                              ? "In [\(count)]" : (cell["cell_type"] as? String ?? ""))
                        ).font(.caption.monospaced()).foregroundStyle(.secondary)
                        Text(source.isEmpty ? "空のセル" : String(source.prefix(100))).lineLimit(2)
                          .font(.callout)
                      }.frame(maxWidth: .infinity, alignment: .leading).padding(9).background(
                        book.index == i ? Color.accentColor.opacity(0.18) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7)
                      ).contentShape(Rectangle())
                    }.buttonStyle(.plain).id(i)
                  }
                }
              }.onChange(of: book.index) { proxy.scrollTo(book.index) }
            }
            HStack {
              Button {
                doc.changeCell { $0.move(-1) }
                doc.dirty = true
              } label: {
                Image(systemName: "arrow.up")
              }.disabled(book.index == 0)
              Button {
                doc.changeCell { $0.move(1) }
                doc.dirty = true
              } label: {
                Image(systemName: "arrow.down")
              }.disabled(book.index + 1 == book.cells.count)
              Spacer()
              Button {
                doc.deleteCell()
              } label: {
                Image(systemName: "trash")
              }
            }.disabled(doc.busy).padding(8)
          }.frame(minWidth: 145, idealWidth: 185, maxWidth: 260)
          VSplitView {
            TextPane(doc: doc).frame(minWidth: 310, minHeight: 145, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 6) {
              HStack {
                Text(book.type == "markdown" ? "Markdown プレビュー" : "出力").font(.caption.bold())
                Spacer()
                if book.type == "markdown" {
                  MarkdownMenu(doc: doc)
                } else if !book.outputs.isEmpty {
                  Button("出力を消去") {
                    doc.notebook?.update(book.index, outputs: [], count: NSNull())
                    doc.dirty = true
                  }.disabled(doc.busy).controlSize(.small)
                }
              }
              if !doc.output.isEmpty {
                Text(doc.output).foregroundStyle(.red).textSelection(.enabled)
              }
              if book.type == "markdown" {
                MarkdownPreview(
                  text: book.text, file: doc.url, compact: true,
                  openDocument: Workspace.shared.open
                ).id(doc.url).id(book.index)
              } else {
                ScrollView {
                  VStack(alignment: .leading, spacing: 6) {
                    ForEach(book.outputs.indices, id: \.self) { i in
                      CellResult(item: book.outputs[i])
                    }
                  }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
              }
            }.padding(10).frame(minHeight: 85, idealHeight: 155)
          }
        }
        Divider()
        HStack {
          Text(doc.mode).foregroundStyle(Color.accentColor)
          Text(doc.status).lineLimit(1)
          Spacer()
          Text(doc.location)
        }.font(.caption).padding(8)
      }
    }
  }
}
struct CellResult: View {
  let item: Message
  var body: some View {
    let data = item["data"] as? Message ?? [:]
    let encoded = Notebook.string(data["image/png"] ?? data["image/jpeg"])
    if !encoded.isEmpty,
      let bytes = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters),
      let image = NSImage(data: bytes)
    {
      Image(nsImage: image).resizable().scaledToFit()
    } else {
      let trace = (item["traceback"] as? [String])?.joined(separator: "\n")
      let text = trace ?? Notebook.string(item["text"] ?? data["text/plain"] ?? item["evalue"])
      Text(
        text.isEmpty
          ? "リッチ出力（ファイル内に保持）"
          : text.replacingOccurrences(
            of: "\u{1b}\\[[0-9;]*m", with: "", options: .regularExpression)
      )
      .font(.system(.body, design: .monospaced)).foregroundColor(trace == nil ? .primary : .red)
    }
  }
}

struct MarkdownMenu: View {
  @ObservedObject var doc: Document

  var body: some View {
    Menu("書式") {
      Button("見出し") { doc.editor.markdown("## ", "見出し", "", startLine: true) }
      Button("箇条書き") { doc.editor.markdown("- ", "項目", "", startLine: true) }
      Button("引用") { doc.editor.markdown("> ", "引用", "", startLine: true) }
      Divider()
      Button("太字") { doc.editor.markdown("**", "太字", "**") }
      Button("斜体") { doc.editor.markdown("*", "斜体", "*") }
      Button("コード") { doc.editor.markdown("`", "コード", "`") }
      Button("リンク") { doc.editor.markdown("[", "リンク名", "](https://)") }
      Button("数式") { doc.editor.markdown("$", "x", "$") }
    }
    .fixedSize()
    .controlSize(.small)
    .disabled(doc.mode != "INSERT" || doc.editor.hasMarkedText())
  }
}
