import AppKit
import PDFKit
import SwiftUI

extension TeXTests {
  static func projectTests() throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(
      "分割 project \(UUID())", isDirectory: true
    ).resolvingSymlinksInPath()
    let chapters = dir.appendingPathComponent("parts", isDirectory: true)
    try fm.createDirectory(at: chapters, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let main = dir.appendingPathComponent("main.tex")
    let first = chapters.appendingPathComponent("first.tex")
    let second = chapters.appendingPathComponent("second.tex")
    let bib = dir.appendingPathComponent("refs.bib")
    func write(_ text: String, _ url: URL) throws {
      try text.write(to: url, atomically: true, encoding: .utf8)
    }
    let contents = #"""
      \documentclass{article}
      \usepackage{hyperref}
      \begin{document}
      \section{Introduction}
      % \section{Ignored}
      \input{parts/first}
      \include{parts/second}
      \nocite{paper}
      \bibliographystyle{plain}
      \bibliography{refs}
      \end{document}
      """#
    let chapter = #"""
      \subsection{Discussion}
      Searchable draft.

      \begin{equation}\label{eq:test} x \end{equation}
      \begin{figure}\caption{The figure}\end{figure}
      """#
    try write(contents, main)
    try write(chapter, first)
    try write(
      "\\section*{Data}\nSearchable text.\n\\begin{table}\\caption{Numbers}\\end{table}\n", second)
    try write(
      #"""
      @article{paper,
        title = {An {EFT} calculation, revisited},
        author = "Shindou, Tetsuo and Doe, Jane",
        journal = {Test},
        year = 2026}
      @book{japanese, author={山田 太郎}, title={物理の本}}
      """#, bib)
    let project = TeXProject.discover(first)
    try check(
      project.root == main && project.files == [main, first, second],
      "Resolve input and include \(project.files)")
    let index = TeXProject.scan(main, detailed: true)
    try check(
      index.headings.map(\.title) == [
        "Introduction", "Discussion", "eq:test", "The figure", "Data", "Numbers",
      ], "Outline \(index.headings.map(\.title))")
    try check(index.headings[2].place == .init(file: first, line: 4), "Equation location")
    try check(
      index.records.count == 2 && index.records[0].matches("doe EFT 2026")
        && index.records[1].matches("山田 物理"), "BibTeX indexing \(index.records)")
    let loop = TeXProject.scan(
      main, texts: [first: "\\input{main}\n\\begin{verbatim}\n\\section{code}\n\\end{verbatim}"],
      detailed: true)
    try check(
      loop.files.count == 3 && !loop.headings.contains { $0.title == "code" }, "Cycle and verbatim")
    let alternative = dir.appendingPathComponent("alternative.tex")
    try write(contents, alternative)
    try check(TeXProject.discover(first).candidates.count == 2, "Multiple possible parents")
    try write("% !TeX root = ../main.tex\n" + chapter, first)
    try check(TeXProject.discover(first).root == main, "Explicit root")
    try fm.removeItem(at: alternative)
    try write(chapter, first)
    print("Root detection, outline, circular includes and BibTeX PASS")

    let doc = try Document(url: first)
    try waitForProject(doc)
    try check(doc.pdfURL?.lastPathComponent == "main.pdf", "Build main from child")
    let pdf = doc.pdf!
    let hit = try SyncTeX.forward(first, line: 2, pdf: doc.pdfURL!, root: main)
    let reverse = try SyncTeX.locate(main, hit: hit, pdf: doc.pdfURL!, files: project.files)
    try check(reverse.file == first && reverse.line == 2, "Child SyncTeX \(reverse)")
    let tools = doc.pdfTools
    tools.view.frame = NSRect(x: 0, y: 0, width: 530, height: 400)
    let window = NSWindow(
      contentRect: tools.view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = tools.view
    tools.display(pdf)
    tools.query = "Searchable"
    tools.search(pdf)
    try check(tools.found.count == 2, "PDF matches \(tools.found.count)")
    tools.move(1)
    try check(tools.index == 1, "Next match")
    tools.move(1)
    try check(tools.index == 0, "Search wraps")
    let list = PDFTools.bookmarks(pdf)
    try check(list.contains { $0.label.contains("Introduction") }, "PDF outline")
    let initial = tools.view.scaleFactor
    tools.zoom(true)
    try check(tools.view.scaleFactor > initial, "Zoom in")
    tools.zoom(false)
    tools.view.go(to: pdf.page(at: 1)!)
    let zoom = tools.view.scaleFactor
    let copy = PDFDocument(data: try Data(contentsOf: doc.pdfURL!))!
    tools.display(copy)
    try check(
      abs(tools.view.scaleFactor - zoom) < 0.01 && tools.view.currentPage === copy.page(at: 1),
      "Keep page and scale")
    try check(!window.isVisible, "Offscreen PDF")
    print("Child typesetting, SyncTeX, PDF bookmarks, search, zoom and rebuild PASS")

    let workspace = Workspace.shared
    workspace.add(doc)
    defer {
      workspace.aiTarget = nil
      workspace.docs = []
      workspace.current = nil
    }
    guard let navigated = workspace.jump(to: index.headings[4].place, from: doc) else {
      throw Issue("Navigation")
    }
    try check(
      navigated.url == second && navigated.editor.selectedRange().location == 0
        && !navigated.building, "Cross-file navigation")
    let end = navigated.editor.string.utf16.count
    navigated.editor.setSelectedRange(NSRange(location: end, length: 0))
    navigated.insertCitation("paper")
    try check(navigated.editor.string.hasSuffix("\\cite{paper}"), "Insert citation")
    navigated.editor.string = "原稿\\cite{ja}"
    navigated.editor.setSelectedRange(
      NSRange(location: navigated.editor.string.utf16.count - 1, length: 0))
    navigated.insertCitation("japanese")
    try check(navigated.editor.string == "原稿\\cite{japanese}", "Complete citation")
    workspace.docs = [doc]
    workspace.current = doc
    let broken = chapter.replacingOccurrences(of: "Searchable draft.", with: "\\UnknownCommand")
    doc.editor.string = broken
    try check(doc.save(), "Save child")
    try wait(doc, success: false)
    guard let issue = doc.diagnostics.first(where: { $0.place.file == first && $0.place.line == 2 })
    else {
      throw Issue("No diagnostic: \(doc.diagnostics)\n\(doc.output.suffix(1400))")
    }
    workspace.analyze(issue, in: doc)
    guard let selection = workspace.aiTarget else { throw Issue("AI diagnostic") }
    let prompt = selection.prompt(.diagnose, instruction: "")
    try check(
      selection.selected == "\\UnknownCommand" && prompt.contains("Undefined control sequence")
        && !prompt.contains("Discussion"), "AI scope \(prompt)")
    let result = AIRevision.split("未定義のコマンドです。\n---TSEDITOR-FIX---\nFixed text.")
    try check(
      result.explanation.contains("未定義") && result.replacement == "Fixed text.", "Split explanation"
    )
    try check(
      AIRevision.split("Only explanation").replacement.isEmpty,
      "No accidental explanation insertion")
    try check(AIRevision.diff("a\nb\nc", "a\nB\nc") == ["  a", "− b", "+ B", "  c"], "Line diff")
    try selection.apply(result.replacement, replacing: true)
    try check(doc.editor.string.contains("Fixed text.") && doc.save(), "Apply correction")
    try waitForProject(doc)
    try check(doc.diagnostics.isEmpty, "Clear repaired errors")
    let other = TeXDiagnostic.parse(
      "(./parts/second.tex\n! Missing $ inserted.\nl.3 x\n)\n../secret.tex:1: ignore",
      project: project)
    try check(
      other.count == 1 && other.first?.place == .init(file: second, line: 3),
      "Classic log and scope")
    print("Navigation, citation insertion, real TeX errors, AI selection, diff and repair PASS")
  }

  static func waitForProject(_ doc: Document) throws {
    let deadline = Date().addingTimeInterval(75)
    while doc.building && Date() < deadline {
      RunLoop.main.run(until: Date().addingTimeInterval(0.025))
    }
    try check(
      !doc.building && doc.output.isEmpty && (doc.pdf?.pageCount ?? 0) >= 2,
      "Project build \(doc.status) \(doc.output.suffix(1200))")
  }
}
