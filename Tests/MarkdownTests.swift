import AppKit
import SwiftUI
import WebKit

@main
@MainActor
struct MarkdownTests {
  static func check(_ ok: Bool, _ what: String) throws {
    if !ok { throw Issue(what) }
  }

  static func wait(_ seconds: Double, until condition: () -> Bool) throws {
    let deadline = Date().addingTimeInterval(seconds)
    while !condition() {
      if Date() >= deadline { throw Issue("Timed out") }
      RunLoop.main.run(until: Date().addingTimeInterval(0.025))
    }
  }

  static func evaluate(_ expression: String, in view: WKWebView) throws -> String {
    var result: String?
    view.evaluateJavaScript(expression) { value, error in
      result = error?.localizedDescription ?? String(describing: value ?? "nil")
    }
    try wait(5) { result != nil }
    return result!
  }

  static func expect(_ expression: String, in view: WKWebView) throws {
    let deadline = Date().addingTimeInterval(4)
    var result: String
    repeat {
      result = try evaluate("String(Boolean(" + expression + "))", in: view)
      if result == "true" { return }
      RunLoop.main.run(until: Date().addingTimeInterval(0.04))
    } while Date() < deadline
    let body = try evaluate(
      "[location.href, document.readyState, typeof window.renderMarkdown, typeof window.katex, typeof window.markdownit, document.body?.innerHTML.slice(0, 700)].join(' ')",
      in: view)
    throw Issue("\(expression) → \(result)\n\(body)")
  }

  static func preview(in root: NSView) -> WKWebView? {
    if let web = root as? WKWebView { return web }
    for child in root.subviews {
      if let web = preview(in: child) { return web }
    }
    return nil
  }

  static func layouts(_ doc: Document) throws {
    let host = NSHostingView(rootView: Pane(doc: doc))
    host.frame = NSRect(x: 0, y: 0, width: 980, height: 700)
    let window = NSWindow(
      contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    for layout in [MarkdownLayout.split, .source, .preview, .split] {
      doc.markdownLayout = layout
      try wait(4) {
        host.layoutSubtreeIfNeeded()
        return (doc.scroll.isDescendant(of: host) == (layout != .preview))
          && ((preview(in: host) != nil) == (layout != .source))
      }
      if let web = preview(in: host) {
        try expect("document.querySelector('h1')?.textContent === '日本語'", in: web)
      }
    }
    try check(!window.isVisible, "test must run off screen")
    doc.editor.setSelectedRange(NSRange(location: 2, length: 3))
    doc.editor.markdown("**", "強調", "**")
    guard let web = preview(in: host) else { throw Issue("missing live preview") }
    try expect("document.querySelector('h1 strong')?.textContent === '日本語'", in: web)
    print("Markdown display modes and live update PASS")
  }

  static func exercise() throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: dir) }
    let docs = dir.appendingPathComponent("原稿")
    let images = docs.appendingPathComponent("図")
    try fm.createDirectory(at: images, withIntermediateDirectories: true)
    let file = docs.appendingPathComponent("テスト.MARKDOWN")
    let image = images.appendingPathComponent("写真 1.png")
    try fm.copyItem(at: URL(fileURLWithPath: "Assets/TSEditor.png"), to: image)
    let outside = dir.appendingPathComponent("outside.png")
    try fm.copyItem(at: image, to: outside)
    try fm.createSymbolicLink(
      at: docs.appendingPathComponent("alias.png"), withDestinationURL: outside)
    for path in ["alias.png", "..%2Foutside.png", "%2Fetc%2Fhosts", "https%3A%2F%2Fexample.org"] {
      let request = URL(string: "tse-image://local/" + path)!
      try check(MarkdownFile.resolve(request, under: docs) == nil, "Unexpected path: " + path)
    }

    let templates = try JSONDecoder().decode(
      [String: Template].self,
      from: Data(contentsOf: URL(fileURLWithPath: "Resources/Templates.json")))
    let blank = try Document(template: templates["markdown"])
    try check(blank.isMarkdown && blank.markdownLayout == .split && blank.dirty, "new Markdown")
    let sample = #"""
      # 日本語
      > 引用

      - **強調**
      - [外部](https://example.org)
      - [文書](別.md)

      | 科目 | 頁 |
      | --- | ---: |
      | Julia | 2 |

      ![図](図/写真%201.png)
      ![非表示](https://example.org/remote.png)

      $x_i^2$ と \(\alpha\) と `$raw$`

      $$
      \frac{1}{2}
      $$

      ```tex
      $y$
      ```

      <script>window.unwanted = true</script>
      """#
    try sample.write(to: file, atomically: true, encoding: .utf8)
    let linked = docs.appendingPathComponent("別.md")
    try "# 別の原稿".write(to: linked, atomically: true, encoding: .utf8)
    let entries = try Entry.list(docs)
    try check(entries.contains { $0.url.lastPathComponent == file.lastPathComponent }, "sidebar")
    let doc = try Document(url: file)
    try check(doc.syntax == "md" && !doc.dirty && doc.markdownText == sample, "open")
    var opened: URL?
    let renderer = MarkdownRenderer(file: file) { opened = $0 }
    let view = renderer.makeView()
    view.frame = NSRect(x: 0, y: 0, width: 640, height: 480)
    let page = CommandLine.arguments.dropFirst().first ?? "Resources/Markdown/index.html"
    renderer.load(URL(fileURLWithPath: page), in: view)
    renderer.update(doc.markdownText, compact: false, in: view)
    try wait(12) { !view.isLoading }
    try expect("document.querySelector('h1')?.id === '日本語'", in: view)
    try expect(
      "document.querySelectorAll('td').length === 2 && document.querySelector('li strong') && document.querySelector('blockquote')",
      in: view)
    try expect(
      "document.querySelector('a[href^=\"https:\"]') && document.querySelector('a[href^=\"tse-doc:\"]')",
      in: view)
    try expect("!window.unwanted && !document.querySelector('main script')", in: view)
    try expect("document.images.length === 1 && document.images[0].naturalWidth > 0", in: view)
    try expect(
      "document.querySelectorAll('.katex').length === 3 && document.querySelector('.katex-display .mfrac')",
      in: view)
    try expect("document.querySelector('pre code').textContent.trim() === '$y$'", in: view)
    try expect(
      "Array.from(document.fonts).some(f => f.family.includes('KaTeX') && f.status === 'loaded')",
      in: view)
    _ = try evaluate("document.querySelector('a[href^=\"tse-doc:\"]').click()", in: view)
    try wait(4) { opened?.lastPathComponent == "別.md" }
    let example = try String(contentsOfFile: "examples/Markdown.md", encoding: .utf8)
    renderer.update(example, compact: false, in: view)
    try expect(
      "document.querySelector('h1')?.textContent === '平方和の計算メモ' && document.querySelectorAll('tbody tr').length === 3 && document.querySelector('th .katex') && !document.querySelector('.katex-error')",
      in: view)
    print("Markdown rendering PASS")

    try layouts(doc)
    try check(doc.markdownText.hasPrefix("# **日本語**") && doc.dirty, "format")
    try check(doc.save() && !doc.dirty, "save")
    let reopened = try Document(url: file)
    try check(reopened.markdownText == doc.markdownText, "round trip")
    reopened.editor.setSelectedRange(NSRange(location: 0, length: 0))
    reopened.editor.markdown("> ", "引用", "", startLine: true)
    try check(reopened.markdownText.hasPrefix("> # **日本語**\n"), "line format")
    let book = try Document(url: URL(fileURLWithPath: "examples/Julia.ipynb"))
    try check(book.syntax == "md" && book.kernel == nil, "Notebook Markdown")
    renderer.update("## 古い内容", compact: false, in: view)
    renderer.update(book.notebook!.text, compact: true, in: view)
    try expect(
      "document.querySelector('main.compact h1')?.textContent === 'Julia の計算' && !document.querySelector('h2')",
      in: view)
    book.changeCell { $0.index = 1 }
    try check(book.syntax == "jl" && book.kernel == nil, "Notebook code")
    print("Markdown editing, saving and Notebook preview PASS")
  }

  static func main() {
    NSApplication.shared.setActivationPolicy(.prohibited)
    do { try exercise() } catch {
      print(error)
      exit(1)
    }
  }
}
