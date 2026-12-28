import PDFKit
import SwiftUI

final class CodeView: NSTextView {
  weak var owner: Document?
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
    guard let owner, owner.mode != "INSERT", !hasMarkedText(),
          let layout = layoutManager, let container = textContainer,
          let font else { return }
    let ns = string as NSString
    let pos = min(ns.length, owner.mode == "VISUAL" ? vimPosition : selectedRange().location)
    let width = ("0" as NSString).size(withAttributes: [.font:font]).width
    var box: NSRect
    if pos < ns.length {
      let span = ns.rangeOfComposedCharacterSequence(at: pos)
      let glyphs = layout.glyphRange(forCharacterRange: span, actualCharacterRange: nil)
      guard glyphs.length > 0 else { return }
      box = layout.boundingRect(forGlyphRange: glyphs, in: container)
      if ns.character(at: pos) == 10 || ns.character(at: pos) == 9 || box.width < 1 {
        let line = layout.lineFragmentRect(forGlyphAt:glyphs.location,effectiveRange:nil)
        box = NSRect(x:line.minX + layout.location(forGlyphAt:glyphs.location).x,
                     y:line.minY,width:width,height:line.height)
      }
    } else {
      layout.ensureLayout(for:container)
      let extra = layout.extraLineFragmentRect
      let last = ns.length > 0 && ns.character(at:ns.length-1) != 10
      let end = last ? layout.lineFragmentUsedRect(forGlyphAt:layout.numberOfGlyphs-1,effectiveRange:nil) : extra
      box = NSRect(x:last ? end.maxX-container.lineFragmentPadding : container.lineFragmentPadding,
                   y:end.minY,width:width,height:max(end.height,layout.defaultLineHeight(for:font)))
    }
    box = box.offsetBy(dx:textContainerOrigin.x,dy:textContainerOrigin.y).integral
    guard box.intersects(dirtyRect) else { return }
    let tint = NSColor.controlAccentColor
    tint.withAlphaComponent(0.42).setFill()
    box.fill()
    tint.setStroke()
    NSBezierPath(rect:box.insetBy(dx:0.5,dy:0.5)).stroke()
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
    textContainerInset = NSSize(width: 16, height: 18)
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
    guard !applying else { return }
    owner?.position()
  }
  override func didChangeText() {
    super.didChangeText()
    if !applying { owner?.changed() }
  }
  func colorize() {
    guard !hasMarkedText(), let layout = layoutManager, let owner else { return }
    let full = NSRange(location: 0, length: (string as NSString).length)
    layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: full)
    guard ["tex", "jl"].contains(owner.ext), full.length < 500000 else { return }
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
    if e.keyCode == 36, e.modifierFlags.contains(.shift), doc.ext == "jl" {
      doc.execute()
      return
    }
    if doc.mode == "INSERT" {
      if e.keyCode == 53 {
        doc.normal()
        return
      }
      super.keyDown(with: e)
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
  func makeNSView(context: Context) -> PDFView {
    let view = PDFView()
    view.displayMode = .singlePageContinuous
    view.autoScales = true
    return view
  }
  func updateNSView(_ view: PDFView, context: Context) {
    guard view.document !== pdf else { return }
    let index = view.currentPage.flatMap { view.document?.index(for: $0) } ?? 0
    view.document = pdf
    if let page = pdf.page(at: min(index, pdf.pageCount - 1)) { view.go(to: page) }
  }
}
