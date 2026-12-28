import SwiftUI
import WebKit

enum MarkdownLayout: String, CaseIterable {
  case source = "原文"
  case split = "分割"
  case preview = "プレビュー"
}

struct MarkdownPreview: NSViewRepresentable {
  let text: String
  let file: URL?
  var compact = false
  let openDocument: (URL) -> Void

  func makeCoordinator() -> MarkdownRenderer {
    MarkdownRenderer(file: file, openDocument: openDocument)
  }

  func makeNSView(context: Context) -> WKWebView {
    let view = context.coordinator.makeView()
    if let page = Bundle.main.url(
      forResource: "index", withExtension: "html", subdirectory: "Markdown")
    {
      context.coordinator.load(page, in: view)
    }
    return view
  }

  func updateNSView(_ view: WKWebView, context: Context) {
    context.coordinator.update(text, compact: compact, in: view)
  }
}

@MainActor
final class MarkdownRenderer: NSObject, WKNavigationDelegate {
  private let folder: URL?
  private let openDocument: (URL) -> Void
  private var page: URL?
  private var loaded = false
  private var source: String?
  private var compact = false
  private var pending: Task<Void, Never>?

  init(file: URL?, openDocument: @escaping (URL) -> Void) {
    self.folder = file?.deletingLastPathComponent().resolvingSymlinksInPath()
    self.openDocument = openDocument
  }

  func makeView() -> WKWebView {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.setURLSchemeHandler(MarkdownImages(folder: folder), forURLScheme: "tse-image")
    let view = WKWebView(frame: .zero, configuration: config)
    view.navigationDelegate = self
    view.setAccessibilityLabel("Markdown プレビュー")
    return view
  }

  func load(_ page: URL, in view: WKWebView) {
    self.page = page.absoluteURL
    loaded = false
    view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
  }

  func update(_ text: String, compact: Bool, in view: WKWebView) {
    guard self.compact != compact || source?.utf8.elementsEqual(text.utf8) != true else { return }
    self.source = text
    self.compact = compact
    pending?.cancel()
    guard loaded else { return }
    pending = Task { [weak self, weak view] in
      do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
      if let view { self?.render(in: view) }
    }
  }

  private func render(in view: WKWebView) {
    guard loaded, let source else { return }
    // Never interpolate document contents into executable JavaScript.
    view.callAsyncJavaScript(
      "window.renderMarkdown(source, compact);",
      arguments: ["source": source, "compact": compact], in: nil, in: .page,
      completionHandler: nil)
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    loaded = true
    render(in: webView)
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    if let page { load(page, in: webView) }
  }

  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
  ) {
    guard let url = action.request.url else { return decisionHandler(.cancel) }
    if action.navigationType == .other, url == page {
      return decisionHandler(.allow)
    }
    decisionHandler(.cancel)
    guard action.navigationType == .linkActivated else { return }
    if ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil {
      NSWorkspace.shared.open(url)
    } else if url.scheme == "tse-doc", let file = MarkdownFile.resolve(url, under: folder),
      MarkdownFile.supports(file.pathExtension)
    {
      openDocument(file)
    }
  }
}

enum MarkdownFile {
  static func supports(_ ext: String) -> Bool {
    ["md", "markdown"].contains(ext.lowercased())
  }

  // Only accept a relative path from our renderer. Resolve symlinks before checking containment.
  static func resolve(_ request: URL, under folder: URL?) -> URL? {
    guard let folder, request.host == "local",
      let relative = String(request.path(percentEncoded: true).dropFirst()).removingPercentEncoding,
      !relative.isEmpty, !relative.hasPrefix("/"), !relative.contains(":"),
      !relative.contains("\0"), !relative.split(separator: "/").contains("..")
    else { return nil }
    let root = folder.resolvingSymlinksInPath().standardizedFileURL
    let file = root.appendingPathComponent(relative).resolvingSymlinksInPath().standardizedFileURL
    guard file.pathComponents.starts(with: root.pathComponents),
      (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    else { return nil }
    return file
  }
}

@MainActor
private final class MarkdownImages: NSObject, WKURLSchemeHandler {
  let folder: URL?
  private var loads: [ObjectIdentifier: Task<Void, Never>] = [:]
  private static let types = [
    "png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg",
    "gif": "image/gif", "webp": "image/webp", "avif": "image/avif",
  ]

  init(folder: URL?) { self.folder = folder }

  func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
    guard let request = task.request.url else { return task.didFailWithError(URLError(.badURL)) }
    let key = ObjectIdentifier(task)
    loads[key] = Task { [weak self, folder, types = Self.types] in
      let result = await Task.detached(priority: .userInitiated) { () -> (String, Data)? in
        guard let file = MarkdownFile.resolve(request, under: folder),
          let type = types[file.pathExtension.lowercased()],
          let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
          size <= 24 * 1024 * 1024, let data = try? Data(contentsOf: file)
        else { return nil }
        return (type, data)
      }.value
      guard !Task.isCancelled else { return }
      self?.loads[key] = nil
      guard let (type, data) = result else {
        return task.didFailWithError(URLError(.fileDoesNotExist))
      }
      task.didReceive(
        URLResponse(
          url: request, mimeType: type,
          expectedContentLength: data.count, textEncodingName: nil))
      task.didReceive(data)
      task.didFinish()
    }
  }

  func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
    loads.removeValue(forKey: ObjectIdentifier(task))?.cancel()
  }
}
