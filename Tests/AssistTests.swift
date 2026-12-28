import AppKit
import SwiftUI

@main
@MainActor
struct AssistTests {
  static func check(_ ok: Bool, _ label: String) throws {
    if !ok { throw Issue(label) }
  }

  static func wait(_ run: AIRun, seconds: Double = 6) throws {
    let deadline = Date().addingTimeInterval(seconds)
    while run.running {
      if Date() >= deadline {
        run.stop()
        throw Issue("Test timed out")
      }
      RunLoop.main.run(until: Date().addingTimeInterval(0.025))
    }
  }

  static func document(_ name: String, _ text: String) throws -> Document {
    let doc = try Document(template: Template(name: name, text: text))
    doc.editor.setSelectedRange(NSRange(location: text.utf16.count, length: 0))
    return doc
  }

  static func key(_ code: UInt16) -> NSEvent {
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
      windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
      isARepeat: false, keyCode: code)!
  }

  static func completion() throws {
    let julia = try document("test.jl", "😀 x = \\alpha")
    julia.editor.keyDown(with: key(48))
    try check(julia.editor.string == "😀 x = α", "Julia Unicode completion")
    let tex = try document("test.tex", "日本語\\frac")
    tex.editor.keyDown(with: key(48))
    try check(
      tex.editor.string == "日本語\\frac{}{}"
        && tex.editor.selectedRange().location == "日本語\\frac{".utf16.count, "TeX snippet and cursor"
    )
    let pick = try document("test.tex", "\\begin{alig")
    try check(pick.editor.offerCompletion(), "Environment choices")
    pick.editor.keyDown(with: key(125))
    pick.editor.keyDown(with: key(48))
    try check(pick.editor.string == "\\begin{align*}\n  \n\\end{align*}", "Down and Tab")
    let label = try document("test.tex", "\\label{eq:a}\n\\ref{eq:}")
    label.editor.setSelectedRange(NSRange(location: label.editor.string.utf16.count - 1, length: 0))
    label.editor.keyDown(with: key(48))
    try check(
      label.editor.string == "\\label{eq:a}\n\\ref{eq:a}"
        && label.editor.selectedRange().location == label.editor.string.utf16.count,
      "Reuse closing brace")
    let cancel = try document("test.jl", "pri")
    try check(cancel.editor.offerCompletion(), "Manual list")
    cancel.editor.keyDown(with: key(53))
    try check(cancel.mode == "INSERT" && cancel.editor.string == "pri", "Esc dismisses first")
    cancel.editor.setMarkedText(
      "あ", selectedRange: NSRange(location: 1, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    try check(cancel.editor.hasMarkedText() && !cancel.editor.offerCompletion(), "IME composition")
    cancel.editor.unmarkText()
    print("Editor completion PASS")
  }

  static func reject(_ target: AITarget) throws {
    do {
      try target.apply("unsafe", replacing: false)
    } catch { return }
    throw Issue("Stale answer applied")
  }

  static func selections() throws {
    let doc = try document("test.md", "📝秘密 selected 非公開")
    let empty = AITarget(doc)
    try check(
      !empty.prompt(.question, instruction: "test").contains("秘密"), "No implicit whole document")
    doc.editor.setSelectedRange((doc.editor.string as NSString).range(of: "selected"))
    let target = AITarget(doc)
    let prompt = target.prompt(.translate, instruction: "日本語へ")
    try check(
      prompt.contains("日本語へ") && prompt.hasSuffix("selected") && !prompt.contains("秘密")
        && !prompt.contains("非公開") && !prompt.contains("test.md"), "Selection boundaries")
    let host = NSHostingView(rootView: AssistantPanel(target: target))
    host.layoutSubtreeIfNeeded()
    try check(host.fittingSize.width >= 750 && host.fittingSize.height >= 520, "Panel layout")
    try target.apply("訳文", replacing: true)
    try check(
      doc.editor.string == "📝秘密 訳文 非公開" && doc.markdownText == doc.editor.string,
      "Replace selection")
    try reject(target)
    try reject(empty)
    let book = try Document(url: URL(fileURLWithPath: "examples/Julia.ipynb"))
    book.changeCell { $0.index = 1 }
    let start = AITarget(book)
    try check(start.prompt(.generate, instruction: "test").contains("Julia"), "Language preset")
    try start.apply("modelParameter = 1\n", replacing: false)
    try check(book.notebook?.text.hasPrefix("modelParameter") == true, "Insert into cell")
    let stale = AITarget(book)
    book.changeCell { $0.index = 2 }
    book.editor.string = "modelParam"
    book.editor.setSelectedRange(NSRange(location: 10, length: 0))
    book.editor.keyDown(with: key(48))
    try check(book.editor.string == "modelParameter", "Notebook symbols")
    book.changeCell { $0.index = 1 }
    try reject(stale)
    print("AI panel, selection and stale documents PASS")
  }

  static func simulatedCLI() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: root) }
    func script(_ name: String, _ body: String) throws -> URL {
      let url = root.appendingPathComponent(name)
      try check(
        fm.createFile(
          atPath: url.path, contents: Data(("#!/bin/sh\n" + body).utf8),
          attributes: [.posixPermissions: 0o700]), "Test executable")
      return url
    }
    let run = AIRun()
    let test = "日本語\n\"$(echo wrong)\" & * \\alpha\n" + String(repeating: "文", count: 40_000)
    for provider in AIProvider.allCases {
      let echo = try script(
        provider.command,
        """
        [ -z "$(/bin/ls -A)" ] || exit 10
        [ "$*" = '\(provider.arguments.joined(separator: " "))' ] || exit 11
        echo 'stderr excluded' >&2
        /bin/cat
        """)
      run.start(provider, prompt: test, executable: echo)
      try wait(run)
      try check(
        run.error.isEmpty && run.answer == test && run.source == provider,
        "stdin round trip \(provider.command) \(run.error)")
    }
    let failure = try script("failure", "echo 'private error'; exit 2")
    run.answer = "keep my edit"
    run.start(.claude, prompt: test, executable: failure)
    try wait(run)
    try check(
      run.answer == "keep my edit" && run.error.contains("claude auth login"), "Login failure")
    let sleeper = try script("slow", "exec /bin/sleep 3")
    run.start(.codex, prompt: "test", executable: sleeper, timeout: 0.1)
    try wait(run)
    try check(run.error.contains("タイムアウト"), "Timeout")
    run.start(.claude, prompt: "test", executable: sleeper)
    run.stop()
    try check(!run.running && run.answer == "keep my edit", "Cancel")
    print("Mock Codex and Claude CLI, failure, timeout and cancellation PASS")
  }

  static func main() {
    NSApplication.shared.setActivationPolicy(.prohibited)
    do {
      if CommandLine.arguments.dropFirst().elementsEqual(["--live-codex"]) {
        let run = AIRun()
        run.start(.codex, prompt: "Reply with OK only. Do not use tools.")
        try wait(run, seconds: 185)
        try check(
          run.error.isEmpty && run.answer.trimmingCharacters(in: .whitespacesAndNewlines) == "OK",
          run.error.isEmpty ? "Unexpected reply" : run.error)
        print("Live Codex PASS")
      } else {
        try completion()
        try selections()
        try simulatedCLI()
      }
    } catch {
      print(error)
      exit(1)
    }
  }
}
