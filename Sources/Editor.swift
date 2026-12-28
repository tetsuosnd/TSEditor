import PDFKit
import SwiftUI

final class CodeView: NSTextView {
  weak var owner: Document?
  let completer = CompletionController()
  private var applying = false
  private var vimPosition = 0

  override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn: Bool) {
    if owner?.mode == "INSERT" || hasMarkedText() {
      super.drawInsertionPoint(in: rect, color: color, turnedOn: turnedOn)
    }
  }

  // Use TextKit's glyph metrics so kana, composed characters and Latin text
  // share the exact same layout as the underlying text.
  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    drawNumbers(dirtyRect)
    guard let owner, owner.mode != "INSERT", !hasMarkedText(),
      let layout = layoutManager, let container = textContainer,
      let font
    else { return }
    let ns = string as NSString
    let pos = min(ns.length, owner.mode == "VISUAL" ? vimPosition : selectedRange().location)
    let width = ("0" as NSString).size(withAttributes: [.font: font]).width
    var box: NSRect
    if pos < ns.length {
      let span = ns.rangeOfComposedCharacterSequence(at: pos)
      let glyphs = layout.glyphRange(forCharacterRange: span, actualCharacterRange: nil)
      guard glyphs.length > 0 else { return }
      box = layout.boundingRect(forGlyphRange: glyphs, in: container)
      if ns.character(at: pos) == 10 || ns.character(at: pos) == 9 || box.width < 1 {
        let line = layout.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        box = NSRect(
          x: line.minX + layout.location(forGlyphAt: glyphs.location).x,
          y: line.minY, width: width, height: line.height)
      }
    } else {
      layout.ensureLayout(for: container)
      let extra = layout.extraLineFragmentRect
      let last = ns.length > 0 && ns.character(at: ns.length - 1) != 10
      let end =
        last
        ? layout.lineFragmentUsedRect(forGlyphAt: layout.numberOfGlyphs - 1, effectiveRange: nil)
        : extra
      box = NSRect(
        x: last ? end.maxX - container.lineFragmentPadding : container.lineFragmentPadding,
        y: end.minY, width: width, height: max(end.height, layout.defaultLineHeight(for: font)))
    }
    box = box.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y).integral
    guard box.intersects(dirtyRect) else { return }
    let tint = NSColor.controlAccentColor
    tint.withAlphaComponent(0.42).setFill()
    box.fill()
    tint.setStroke()
    NSBezierPath(rect: box.insetBy(dx: 0.5, dy: 0.5)).stroke()
  }

  override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool
  {
    if !applying, let doc = owner, doc.mode != "INSERT" { return false }
    return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
  }
  func setup(_ scroll: NSScrollView) {
    isRichText = false
    allowsUndo = true
    usesFindBar = true
    isAutomaticQuoteSubstitutionEnabled = false
    isAutomaticDashSubstitutionEnabled = false
    isAutomaticSpellingCorrectionEnabled = false
    isAutomaticTextReplacementEnabled = false
    isContinuousSpellCheckingEnabled = false
    font = .monospacedSystemFont(ofSize: 15, weight: .regular)
    textColor = .textColor
    textContainerInset = NSSize(width: 52, height: 18)
    minSize = NSSize(width: 0, height: 0)
    maxSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    isVerticallyResizable = true
    isHorizontallyResizable = false
    autoresizingMask = [.width]
    textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
    textContainer?.widthTracksTextView = true
    scroll.hasVerticalScroller = true
    scroll.documentView = self
    NotificationCenter.default.addObserver(
      self, selector: #selector(moved), name: NSTextView.didChangeSelectionNotification,
      object: self)
  }
  @objc func moved() {
    completer.dismiss()
    guard !applying else { return }
    needsDisplay = true
    owner?.position()
  }
  override func didChangeText() {
    completer.dismiss()
    super.didChangeText()
    if !applying { owner?.changed() }
  }
  func colorize() {
    guard !hasMarkedText(), let layout = layoutManager, let owner else { return }
    let full = NSRange(location: 0, length: (string as NSString).length)
    layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: full)
    guard full.length < 500000 else { return }
    if owner.syntax == "md" {
      for (pattern, color) in Self.markdownColors {
        for match in pattern.matches(in: string, range: full) {
          layout.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: match.range)
        }
      }
      return
    }
    guard ["tex", "jl"].contains(owner.syntax) else { return }
    let pattern =
      owner.ext == "tex"
      ? #"%[^\n]*|\\[a-zA-Z]+|[{}$]"#
      : ##"#[^\n]*|"[^"\n]*"|\b(using|function|end|while|return|for|in|let|module|struct|mutable|if|else|elseif|begin|import|true|false|const|do)\b"##
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
    let text = string as NSString
    for match in regex.matches(in: string, range: full) {
      let first = text.character(at: match.range.location)
      let color: NSColor =
        [35, 37].contains(first) ? .secondaryLabelColor : first == 34 ? .systemOrange : .systemBlue
      layout.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: match.range)
    }
  }
  override func mouseDown(with event: NSEvent) {
    completer.dismiss()
    if event.modifierFlags.contains(.command), owner?.ext == "tex" {
      let index = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
      setSelectedRange(NSRange(location: index, length: 0))
      if owner?.mode != "INSERT" {
        let c = Source.cursor(string, index)
        owner?.vim?.send(["click": [c.0, c.1] as [Any]])
      }
      owner?.sync()
      return
    }
    super.mouseDown(with: event)
    if let owner, owner.mode != "INSERT" {
      let c = Source.cursor(string, selectedRange().location)
      owner.vim?.send(["click": [c.0, c.1] as [Any]])
    }
  }
  override func keyDown(with e: NSEvent) {
    guard let doc = owner, !hasMarkedText() else {
      super.keyDown(with: e)
      return
    }
    if completer.handle(e) { return }
    completer.dismiss()
    if e.keyCode == 36, e.modifierFlags.contains(.shift), doc.ext == "jl" || doc.notebook != nil {
      doc.execute()
      return
    }
    if doc.mode == "INSERT" {
      if e.keyCode == 48, e.modifierFlags.intersection([.control, .command, .option, .shift]).isEmpty, completer.request(self, tab: true) { return }
      if e.keyCode == 53 {
        doc.normal()
        return
      }
      let old = selectedRange()
      super.keyDown(with: e)
      if (selectedRange().location > old.location || e.keyCode == 51),
        ![36, 48, 123, 124, 125, 126].contains(e.keyCode) {
        completer.schedule(self)
      }
      return
    }
    let special: [UInt16: String] = [
      53: "<Esc>", 36: "<CR>", 51: "<BS>", 48: "<Tab>", 123: "<Left>", 124: "<Right>",
      125: "<Down>", 126: "<Up>", 117: "<Del>",
    ]
    var key = special[e.keyCode] ?? e.characters ?? ""
    if key == ":" || key == "/" {
      let alert = NSAlert()
      let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 26))
      alert.messageText = key == "/" ? "検索" : "Vim コマンド"
      alert.accessoryView = field
      alert.window.initialFirstResponder = field
      alert.addButton(withTitle: "実行")
      alert.addButton(withTitle: "キャンセル")
      guard alert.runModal() == .alertFirstButtonReturn else { return }
      let command = field.stringValue
      if key == "/" {
        doc.vim?.send(["search": command])
        return
      }
      switch command {
      case "w": doc.save()
      case "q": Workspace.shared.close(doc)
      case "wq": if doc.save() { Workspace.shared.close(doc) }
      default:
        if let line = Int(command), line > 0 {
          doc.vim?.send(["key": "\(line)G"])
        } else {
          doc.status = ":w  :q  :wq  :行番号"
        }
      }
      return
    }
    if key == "<" { key = "<LT>" }
    if e.modifierFlags.contains(.control), let c = e.charactersIgnoringModifiers {
      key = "<C-\(c)>"
    }
    doc.vim?.send(["key": key])
  }
  override func paste(_ sender: Any?) {
    if let doc = owner, doc.mode != "INSERT",
      let text = NSPasteboard.general.string(forType: .string)
    {
      doc.vim?.send(["paste": text])
    } else {
      super.paste(sender)
    }
  }
  func apply(_ msg: Message) {
    guard let doc = owner, doc.mode != "INSERT", let lines = msg["lines"] as? [String],
      let cursor = msg["cursor"] as? [Any], let mode = msg["mode"] as? String
    else { return }
    applying = true
    defer { applying = false }
    let value = lines.joined(separator: "\n")
    if !string.utf8.elementsEqual(value.utf8) {
      string = value
      undoManager?.removeAllActions()
      doc.changed()
    }
    func offset(_ p: [Any]) -> Int {
      guard p.count == 2, let row = p[0] as? Int, let prefix = p[1] as? String else { return 0 }
      return min(
        value.utf16.count,
        lines.prefix(max(0, row)).reduce(0) { $0 + $1.utf16.count + 1 } + prefix.utf16.count)
    }
    let pos = offset(cursor)
    let ns = value as NSString
    var range = NSRange(location: pos, length: 0)
    if let anchor = msg["anchor"] as? [Any] {
      let start = min(pos, offset(anchor))
      let end = max(pos, offset(anchor))
      let after = end < ns.length ? NSMaxRange(ns.rangeOfComposedCharacterSequence(at: end)) : end
      range = NSRange(location: start, length: after - start)
      if mode == "V" { range = ns.lineRange(for: range) }
    }
    vimPosition = pos
    needsDisplay = true
    doc.mode = mode == "i" ? "INSERT" : (range.length > 0 ? "VISUAL" : "NORMAL")
    setSelectedRange(range)
    scrollRangeToVisible(range)
    doc.position()
  }
}

struct TextPane: NSViewRepresentable {
  let doc: Document
  func makeNSView(context: Context) -> NSScrollView {
    DispatchQueue.main.async { doc.focus() }
    return doc.scroll
  }
  func updateNSView(_ view: NSScrollView, context: Context) {}
}
struct Preview: NSViewRepresentable {
  let pdf: PDFDocument
  let doc: Document
  let hit: SyncTeX.Hit?
  final class Coordinator { var last: UUID? }
  func makeCoordinator() -> Coordinator { Coordinator() }
  func makeNSView(context: Context) -> SyncView {
    let view = SyncView()
    view.owner = doc
    view.displayMode = .singlePageContinuous
    view.autoScales = true
    return view
  }
  func updateNSView(_ view: SyncView, context: Context) {
    if view.document !== pdf {
      let index = view.currentPage.flatMap { view.document?.index(for: $0) } ?? 0
      view.document = pdf
      if pdf.pageCount > 0, let page = pdf.page(at: min(index, pdf.pageCount - 1)) {
        view.go(to: page)
      }
    }
    if let hit, context.coordinator.last != hit.id {
      context.coordinator.last = hit.id
      DispatchQueue.main.async { view.jump(hit) }
    }
  }
}

extension CodeView {
  private static let markdownColors: [(NSRegularExpression, NSColor)] = [
    (#"(?m)^ {0,3}#{1,6}(?:[ \t].*|$)"#, NSColor.systemBlue),
    (#"(?m)^ {0,3}(?:>|(?:[-*+]|\d+[.)])[ \t]+)"#, .systemPurple),
    (#"\*\*[^*\n]+\*\*|__[^_\n]+__"#, .systemPurple),
    (#"!?\[[^\]\n]*\]\([^\n)]*\)"#, .systemTeal),
    (#"\$\$?[^$\n]+\$\$?"#, .systemOrange),
    (#"(?ms)^ {0,3}(`{3,}|~{3,})[^\n]*\n.*?(?:^ {0,3}\1[ \t]*$|\z)|`[^`\n]+`"#, .systemGreen)
  ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

  func markdown(_ prefix: String, _ placeholder: String, _ suffix: String, startLine: Bool = false) {
    guard let owner, owner.syntax == "md", owner.mode == "INSERT", !hasMarkedText() else { return }
    let text = string as NSString
    var range = selectedRange()
    if startLine {
      range = text.lineRange(for: range)
      if range.length > 0, text.character(at: NSMaxRange(range) - 1) == 10 { range.length -= 1 }
    }
    let value = range.length == 0 ? placeholder : text.substring(with: range)
    let body = startLine ? value.replacingOccurrences(of: #"\n(?!\z)"#, with: "\n" + prefix,
      options: .regularExpression) : value
    owner.focus()
    insertText(prefix + body + suffix, replacementRange: range)
    setSelectedRange(NSRange(location: range.location + prefix.utf16.count, length: body.utf16.count))
  }

  func drawNumbers(_ dirty: NSRect) {
    guard dirty.minX < 54, let layout = layoutManager, let container = textContainer else { return }
    let ns = string as NSString
    let origin = textContainerOrigin
    let glyphs = layout.glyphRange(
      forBoundingRect: visibleRect.offsetBy(dx: -origin.x, dy: -origin.y), in: container)
    let first = glyphs.length > 0 ? layout.characterIndexForGlyph(at: glyphs.location) : ns.length
    var number = 1 + ns.substring(to: first).utf8.filter { $0 == 10 }.count
    if first > 0 && first < ns.length && ns.character(at: first - 1) != 10 { number += 1 }
    let current = ns.lineRange(for: NSRange(location: selectedRange().location, length: 0)).location
    let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    func draw(_ index: Int, _ y: CGFloat) {
      let s = String(number) as NSString
      let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: index == current
          ? NSColor.controlAccentColor : NSColor.secondaryLabelColor,
      ]
      s.draw(
        at: NSPoint(x: 45 - s.size(withAttributes: attrs).width, y: y + origin.y + 2),
        withAttributes: attrs)
      number += 1
    }
    layout.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, range, _ in
      guard range.length > 0 else { return }
      let index = layout.characterIndexForGlyph(at: range.location)
      if index == 0 || ns.character(at: index - 1) == 10 { draw(index, rect.minY) }
    }
    if ns.length == 0
      || (ns.character(at: ns.length - 1) == 10 && NSMaxRange(glyphs) == layout.numberOfGlyphs)
    {
      draw(ns.length, layout.extraLineFragmentRect.minY)
    }
  }
  func offerCompletion() -> Bool { completer.request(self, tab: false) }

  override func resignFirstResponder() -> Bool {
    completer.dismiss()
    return super.resignFirstResponder()
  }
  override func viewWillMove(toWindow newWindow: NSWindow?) {
    completer.dismiss()
    super.viewWillMove(toWindow: newWindow)
  }
  override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
    completer.dismiss()
    super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
  }
}

final class SyncView: PDFView {
  weak var owner: Document?
  override func mouseDown(with event: NSEvent) {
    let pt = convert(event.locationInWindow, from: nil)
    guard event.modifierFlags.contains(.command), let page = page(for: pt, nearest: false),
      let pdf = document
    else {
      super.mouseDown(with: event)
      return
    }
    let pos = convert(pt, to: page)
    let bounds = page.bounds(for: .mediaBox)
    owner?.sync(
      .init(page: pdf.index(for: page) + 1, x: pos.x - bounds.minX, y: bounds.maxY - pos.y))
  }
  func jump(_ hit: SyncTeX.Hit) {
    guard let page = document?.page(at: hit.page - 1) else { return }
    let bounds = page.bounds(for: .mediaBox)
    let y = bounds.maxY - hit.y
    go(to: NSRect(x: bounds.minX + hit.x, y: y - 10, width: 15, height: 28), on: page)
    if let selection = page.selection(
      for: NSRect(x: bounds.minX, y: y - 3, width: bounds.width, height: 10))
    {
      setCurrentSelection(selection, animate: true)
    }
  }
}
