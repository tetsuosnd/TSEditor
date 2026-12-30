import AppKit
import SwiftUI

extension Workspace {
  // Never open an arbitrary path mentioned by an external build log.
  @MainActor @discardableResult
  func jump(to place: TeXPlace, from origin: Document, selectLine: Bool = false) -> Document? {
    guard !origin.editor.hasMarkedText() else { return nil }
    let target: Document
    if origin.url == place.file || origin.url == nil {
      target = origin
    } else {
      guard origin.project?.files.contains(place.file) == true else {
        origin.status = "原稿を保存して参照関係を更新してください。"
        return nil
      }
      if let open = docs.first(where: { $0.url == place.file }) {
        target = open
      } else {
        do {
          target = try Document(url: place.file, linkedTo: origin)
          add(target)
        } catch {
          origin.status = error.localizedDescription
          return nil
        }
      }
    }
    guard !target.editor.hasMarkedText() else { return nil }
    if docs.contains(where: { $0 === target }) { current = target }
    let text = target.editor.string as NSString
    var pos = 0
    guard place.line > 0 else { return nil }
    for _ in 1..<place.line {
      guard pos < text.length else {
        target.status = "行番号が現在の原稿と一致しません。"
        return nil
      }
      pos = NSMaxRange(text.lineRange(for: .init(location: pos, length: 0)))
    }
    let line = text.lineRange(for: .init(location: pos, length: 0))
    let length = text.substring(with: line).trimmingCharacters(in: .newlines).utf16.count
    let range = NSRange(location: pos, length: selectLine && target.mode == "INSERT" ? length : 0)
    target.editor.setSelectedRange(range)
    target.editor.scrollRangeToVisible(line)
    if target.editor.window != nil && line.length > 0 { target.editor.showFindIndicator(for: line) }
    if target.mode != "INSERT" { target.vim?.send(["key": "<Esc>\(place.line)G0"]) }
    target.status = "\(place.file.lastPathComponent)　\(place.line) 行"
    target.focus()
    return target
  }

  @MainActor func analyze(_ error: TeXDiagnostic?, in doc: Document) {
    guard sheet == nil, aiTarget == nil, !doc.editor.hasMarkedText() else { return }
    let target: Document
    let detail: String
    if let error {
      guard let opened = jump(to: error.place, from: doc, selectLine: true) else { return }
      target = opened
      detail = "\(error.place.file.lastPathComponent) の \(error.place.line) 行目\n\(error.message)"
    } else {
      target = doc
      detail = String(doc.output.suffix(1200))
    }
    target.editor.completer.dismiss()
    aiTarget = AITarget(target, diagnostic: detail)
  }
}

extension Document {
  @MainActor func browse(_ tab: TeXNavigator.Tab) {
    guard ext == "tex", !editor.hasMarkedText() else { return }
    editor.completer.dismiss()
    navigator = tab
  }

  @MainActor func insertCitation(_ key: String) {
    guard mode == "INSERT", !editor.hasMarkedText() else { return }
    let ns = editor.string as NSString
    var range = editor.selectedRange()
    let start = max(0, range.location - 512)
    let prefix = ns.substring(with: .init(location: start, length: range.location - start))
    let pattern =
      #"\\(?:[a-zA-Z]*cite[a-zA-Z]*|Cite)\*?(?:\[[^\]\n]*\])*\{(?:[^{}\n]*,\s*)?([^{}\s,]*)$"#
    var value = "\\cite{" + key + "}"
    if let match = TeXProject.matches(pattern, prefix).last {
      let partial = match.range(at: 1).length
      range.location -= partial
      range.length += partial
      let next = NSMaxRange(range)
      value = key + (next < ns.length && [125, 44].contains(ns.character(at: next)) ? "" : "}")
    }
    editor.insertText(value, replacementRange: range)
    focus()
  }
}

struct TeXNavigator: View {
  enum Tab: String, CaseIterable {
    case outline = "アウトライン"
    case files = "ファイル"
    case citations = "文献"
  }
  @ObservedObject var doc: Document
  @State private var query = ""
  @State private var index: TeXProject?
  @State private var section: Tab
  init(doc: Document, tab: Tab) {
    self.doc = doc
    _section = State(initialValue: tab)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Picker("種類", selection: $section) {
        ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.labelsHidden().pickerStyle(.segmented).onChange(of: section) { query = "" }
      TextField(section == .citations ? "著者・タイトル・年・引用キーで検索" : "検索", text: $query)
        .textFieldStyle(.roundedBorder)
      if let index {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            switch section {
            case .outline:
              let items = index.headings.filter {
                matches($0.kind + " " + $0.title + " " + index.path($0.place.file))
              }
              if items.isEmpty { hint("該当する見出し・数式・図表がありません。") }
              ForEach(items.indices, id: \.self) { i in
                let item = items[i]
                row(
                  item.kind, item.title, "\(index.path(item.place.file)) · \(item.place.line) 行",
                  indent: item.indent
                ) {
                  jump(item.place)
                }
              }
            case .files:
              let files = index.files.filter { matches(index.path($0)) }
              if files.isEmpty { hint("該当する原稿がありません。") }
              ForEach(files, id: \.self) { url in
                row(url == index.root ? "メイン" : "子", index.path(url), "") {
                  jump(TeXPlace(file: url, line: 1))
                }
              }
            case .citations:
              let entries = index.records.filter { $0.matches(query) }
              if entries.isEmpty {
                hint(
                  index.bibliography.isEmpty
                    ? "原稿の \\bibliography、\\addbibresource または \\bibitem を確認してください。"
                    : "該当する文献がありません。")
              }
              ForEach(entries.indices, id: \.self) { i in
                let entry = entries[i]
                row(
                  entry.year, entry.title.isEmpty ? entry.key : entry.title,
                  [entry.author, entry.key].filter { !$0.isEmpty }.joined(separator: " · ")
                ) {
                  doc.navigator = nil
                  doc.insertCitation(entry.key)
                }.disabled(doc.mode != "INSERT")
              }
            }
          }
        }
        if section == .citations {
          Text(doc.mode == "INSERT" ? "文献を選ぶとカーソル位置に引用を挿入します。" : "引用を挿入するには INSERT に戻ってください。")
            .font(.caption).foregroundStyle(.secondary)
        }
      } else {
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .controlSize(.regular).padding(14).frame(width: 414, height: 432)
    .task {
      let root =
        doc.project?.root ?? doc.url
        ?? FileManager.default.temporaryDirectory
        .appendingPathComponent(doc.id.uuidString).appendingPathComponent(doc.name)
      var texts: [URL: String] = [:]
      for tab in Workspace.shared.docs where tab.dirty && ["tex", "bib"].contains(tab.ext) {
        if let url = tab.url { texts[url] = tab.editor.string }
      }
      texts[doc.url ?? root] = doc.editor.string
      let snapshot = texts
      index = await Task.detached { TeXProject.scan(root, texts: snapshot, detailed: true) }.value
    }
  }

  private func matches(_ value: String) -> Bool {
    query.isEmpty || value.localizedStandardContains(query)
  }
  private func jump(_ place: TeXPlace) {
    doc.navigator = nil
    Workspace.shared.jump(to: place, from: doc)
  }
  private func hint(_ text: String) -> some View {
    Text(text).foregroundStyle(.secondary).padding(.vertical, 16)
  }
  @ViewBuilder private func row(
    _ tag: String, _ title: String, _ detail: String, indent: Int = 0, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(alignment: .top, spacing: 9) {
        Text(tag).font(.caption.bold()).foregroundStyle(Color.accentColor).frame(minWidth: 32)
        VStack(alignment: .leading, spacing: 3) {
          Text(verbatim: title).lineLimit(3).multilineTextAlignment(.leading)
          if !detail.isEmpty {
            Text(verbatim: detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
          }
        }
        Spacer()
      }.padding(.leading, CGFloat(indent) * 9).padding(.vertical, 8).contentShape(Rectangle())
    }.buttonStyle(.plain)
    Divider()
  }
}

struct TeXProblems: View {
  @ObservedObject var doc: Document
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        if doc.diagnostics.isEmpty {
          Button("ログを AI に相談…") { Workspace.shared.analyze(nil, in: doc) }
        }
        ForEach(doc.diagnostics, id: \.self) { problem in
          VStack(alignment: .leading, spacing: 6) {
            Button {
              Workspace.shared.jump(to: problem.place, from: doc)
            } label: {
              Label(
                "\(doc.project?.path(problem.place.file) ?? problem.place.file.lastPathComponent) · \(problem.place.line) 行",
                systemImage: "exclamationmark.triangle"
              )
              .foregroundStyle(Color.accentColor)
            }.buttonStyle(.plain)
            Text(verbatim: problem.message).textSelection(.enabled)
            Button("AI に原因と修正案を相談…") { Workspace.shared.analyze(problem, in: doc) }
              .controlSize(.small)
          }
          Divider()
        }
        Text("組版ログ").font(.headline)
        Text(verbatim: doc.output).font(.system(.caption, design: .monospaced)).textSelection(
          .enabled)
      }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
    }
  }
}
