import AppKit
import SwiftUI

private struct CompletionList: View {
  let choices: [Completion.Item]
  let current: Int
  let select: (Int) -> Void

  var body: some View {
    let first = min(max(0, current - 4), max(0, choices.count - 8))
    VStack(spacing: 0) {
      ForEach(first..<min(first + 8, choices.count), id: \.self) { index in
        let item = choices[index]
        Button {
          select(index)
        } label: {
          HStack {
            Text(item.name).font(.system(size: 13, design: .monospaced))
            Spacer(minLength: 8)
            Text(item.detail).foregroundStyle(.secondary)
          }.lineLimit(1).padding(.horizontal, 9).frame(height: 26)
            .background(
              current == index ? Color.accentColor.opacity(0.24) : .clear,
              in: RoundedRectangle(cornerRadius: 5)
            )
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
    }.padding(4).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
  }
}

@MainActor
final class CompletionController {
  private var pending: Task<Void, Never>?
  private var popup: NSPanel?
  private var suggestions: Completion?
  private var selected = 0
  private weak var editor: CodeView?

  func dismiss() {
    pending?.cancel()
    pending = nil
    suggestions = nil
    if let popup { popup.parent?.removeChildWindow(popup) }
    popup?.orderOut(nil)
    popup = nil
  }

  func handle(_ event: NSEvent) -> Bool {
    guard let suggestions, let editor, !editor.hasMarkedText(),
      event.modifierFlags.intersection([.control, .option, .command, .shift]).isEmpty
    else { return false }
    switch event.keyCode {
    case 125, 126:
      let n = suggestions.items.count
      selected = (selected + (event.keyCode == 125 ? 1 : -1) + n) % n
      show(suggestions, in: editor)
    case 48: accept(selected)
    case 53: dismiss()
    default: return false
    }
    return true
  }

  func schedule(_ editor: CodeView) {
    dismiss()
    guard UserDefaults.standard.object(forKey: "automaticCompletion") as? Bool ?? true,
      let doc = editor.owner, ["tex", "jl"].contains(doc.syntax), doc.mode == "INSERT",
      !editor.hasMarkedText(), editor.selectedRange().length == 0
    else { return }
    let offset = editor.selectedRange().location
    pending = Task { [weak self, weak editor] in
      do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
      guard let self, let editor, editor.window?.firstResponder === editor,
        editor.window?.isKeyWindow == true,
        !editor.hasMarkedText(), editor.selectedRange() == NSRange(location: offset, length: 0),
        let doc = editor.owner, doc.mode == "INSERT"
      else { return }
      let text = editor.string
      let context = self.context(for: doc)
      let ext = doc.syntax
      let url = doc.url
      let result = await Task.detached(priority: .userInitiated) {
        Completion.choices(text, at: offset, ext: ext, file: url, context: context, automatic: true)
      }.value
      guard !Task.isCancelled, let result, editor.window?.firstResponder === editor,
        editor.window?.isKeyWindow == true, !editor.hasMarkedText(), doc.mode == "INSERT",
        editor.selectedRange() == NSRange(location: offset, length: 0),
        editor.string.utf8.elementsEqual(text.utf8)
      else { return }
      self.present(result, in: editor)
    }
  }

  private func context(for doc: Document) -> String {
    guard let book = doc.notebook, book.isJulia, book.type == "code" else { return "" }
    return book.cells.enumerated().compactMap { i, cell in
      i != book.index && cell["cell_type"] as? String == "code"
        ? Notebook.string(cell["source"]) : nil
    }.joined(separator: "\n")
  }

  @discardableResult
  func request(_ editor: CodeView, tab: Bool) -> Bool {
    dismiss()
    guard let doc = editor.owner, doc.mode == "INSERT", !editor.hasMarkedText(),
      editor.selectedRange().length == 0,
      let result = Completion.choices(
        editor.string, at: editor.selectedRange().location,
        ext: doc.syntax, file: doc.url, context: context(for: doc))
    else { return false }
    if tab && (result.items.count == 1 || result.items[0].name == result.prefix) {
      editor.applyCompletion(result.items[0], for: result)
    } else {
      present(result, in: editor)
    }
    return true
  }

  private func present(_ result: Completion, in editor: CodeView) {
    self.editor = editor
    suggestions = result
    selected = 0
    show(result, in: editor)
  }

  private func accept(_ index: Int) {
    guard let suggestions, suggestions.items.indices.contains(index), let editor else { return }
    dismiss()
    editor.applyCompletion(suggestions.items[index], for: suggestions)
  }

  private func show(_ result: Completion, in editor: CodeView) {
    guard let window = editor.window, let screen = window.screen else { return }
    let panel =
      popup
      ?? NSPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.becomesKeyOnlyIfNeeded = true
    panel.hidesOnDeactivate = true
    panel.contentView = NSHostingView(
      rootView: CompletionList(choices: result.items, current: selected) {
        [weak self] i in self?.accept(i)
      })
    let caret = editor.firstRect(forCharacterRange: editor.selectedRange(), actualRange: nil)
    let visible = screen.visibleFrame
    let height = CGFloat(min(8, result.items.count) * 26 + 8)
    let x = max(visible.minX, min(caret.minX, visible.maxX - 316))
    let y = caret.minY - height - 3 >= visible.minY ? caret.minY - height - 3 : caret.maxY + 3
    panel.setFrame(NSRect(x: x, y: y, width: 316, height: height), display: true)
    if popup == nil {
      popup = panel
      window.addChildWindow(panel, ordered: .above)
      if window.isVisible { panel.orderFront(nil) }
    }
  }
}

extension CodeView {
  func applyCompletion(_ item: Completion.Item, for result: Completion) {
    let r = result.range
    guard owner?.mode == "INSERT", !hasMarkedText(), selectedRange().length == 0,
      selectedRange().location == NSMaxRange(r), NSMaxRange(r) <= string.utf16.count,
      (string as NSString).substring(with: r).utf8.elementsEqual(result.prefix.utf8)
    else { return }
    insertText(item.insertion, replacementRange: r)
    let cursor = min(r.location + item.cursor, string.utf16.count)
    setSelectedRange(.init(location: cursor, length: 0))
    if item.insertion.hasPrefix("\\"), item.cursor > 0,
      item.cursor <= item.insertion.utf16.count,
      (item.insertion as NSString).character(at: item.cursor - 1) == 123
    {
      completer.schedule(self)
    }
  }
}
