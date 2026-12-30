import AppKit
import PDFKit
import SwiftUI

@main
@MainActor
struct TeXTests {
  static func check(_ value: Bool, _ message: String) throws {
    if !value { throw Issue(message) }
  }

  static func wait(_ doc: Document, success: Bool = true) throws {
    let end = Date().addingTimeInterval(45)
    while doc.building {
      if Date() > end { throw Issue("Timed out: \(doc.status)") }
      RunLoop.main.run(until: Date().addingTimeInterval(0.025))
    }
    if success {
      try check(doc.output.isEmpty && doc.pdf?.pageCount == 1, "\(doc.status)\n\(doc.output)")
    } else {
      try check(!doc.output.isEmpty, "Expected a build error")
    }
  }

  static func exercise() throws {
    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent(
      "原稿 project \(UUID())", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: folder) }
    let source = folder.appendingPathComponent("main.tex")
    let recipe = folder.appendingPathComponent("Makefile")
    let log = folder.appendingPathComponent("runs")
    func runs() -> [String] {
      let data = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
      return data.split(separator: "\n").map(String.init)
    }
    let manuscript =
      "\\documentclass{article}\n\\begin{document}\nFirst draft.\n\n\\end{document}\n"
    try manuscript.write(to: source, atomically: true, encoding: .utf8)
    let rules = """
      .PHONY: paper camera broken missing fast
      paper:
      \t@echo paper >> runs
      \t@lualatex -no-shell-escape -synctex=1 -interaction=nonstopmode -halt-on-error main.tex
      camera:
      \t@echo camera >> runs
      \t@mkdir -p build
      \t@lualatex -no-shell-escape -synctex=1 -interaction=nonstopmode -halt-on-error -output-directory=build -jobname=report main.tex
      broken:
      \t@echo "故意のエラー" >&2
      \t@exit 1
      missing:
      \t@echo "no PDF"
      fast:
      \t@echo fast >> runs
      \t@sleep 0.2

      """
    try rules.write(to: recipe, atomically: true, encoding: .utf8)
    let entries = try Entry.list(folder)
    try check(entries.contains { $0.url.lastPathComponent == "Makefile" }, "Makefile in sidebar")
    let doc = try Document(url: source)
    try check(
      doc.hasMakefile && !doc.building && !doc.autoMake && doc.pdf == nil,
      "Opening a Makefile project")
    let host = NSHostingView(rootView: TeXControls(doc: doc))
    host.layoutSubtreeIfNeeded()
    try check(host.fittingSize.width > 100, "TeX controls")
    try check(doc.save() && !doc.building && runs().isEmpty, "Save before first explicit build")
    doc.execute(all: true)
    try wait(doc)
    try check(
      doc.autoMake && runs() == ["paper"] && doc.pdf?.string?.contains("First") == true,
      "Default target")
    doc.editor.string = manuscript.replacingOccurrences(of: "First", with: "Second")
    try check(doc.save(), "Save manuscript")
    try wait(doc)
    try check(
      runs() == ["paper", "paper"] && doc.pdf?.string?.contains("Second") == true,
      "Save reruns make")
    let other = try Document(url: source)
    try check(!other.autoMake && !other.building, "Other tabs cannot inherit automatic execution")
    print("Makefile detection, explicit first run and save PASS")

    try doc.configureMake(.init(target: "camera", output: "build/report.pdf"))
    try check(!doc.autoMake && doc.save() && !doc.building, "Changing a target disarms auto build")
    try check(doc.save(typeset: true), "Manual build")
    try wait(doc)
    guard let pdf = doc.pdfURL else { throw Issue("Missing PDF URL") }
    try check(
      runs().last == "camera" && pdf.path == folder.appendingPathComponent("build/report.pdf").path,
      "Custom target and PDF path: \(pdf.path)")
    let hit = try SyncTeX.forward(source, line: 3, pdf: pdf)
    let line = try SyncTeX.reverse(source, hit: hit, pdf: pdf)
    try check(line == 3 && hit.page == 1, "SyncTeX round trip \(line)")
    let start = (doc.editor.string as NSString).range(of: "Second").location
    doc.editor.setSelectedRange(NSRange(location: start, length: 0))
    doc.sync()
    let deadline = Date().addingTimeInterval(5)
    while doc.syncTarget == nil && Date() < deadline {
      RunLoop.main.run(until: Date().addingTimeInterval(0.025))
    }
    try check(
      doc.syncTarget?.page == 1 && doc.syncTarget?.x == hit.x && doc.syncTarget?.y == hit.y,
      "Editor must sync against the configured PDF")
    print("Named target, output folder and SyncTeX PASS")

    let before = runs()
    let stale = try TeXBuild(source: source, makefile: TeXBuild.Makefile(for: source))
    try (rules + "# changed\n").write(to: recipe, atomically: true, encoding: .utf8)
    try check(
      doc.save() && !doc.autoMake && !doc.building && runs() == before,
      "Changed Makefile auto execution")
    do {
      _ = try stale.run()
      throw Issue("Stale recipe executed")
    } catch let issue as Issue {
      try check(issue.localizedDescription.contains("変更"), "Queued recipe validation")
    }
    for target in ["-n", "VAR=value", "target\nextra"] {
      do {
        try doc.configureMake(.init(target: target))
      } catch is Issue { continue }
      throw Issue("Accepted invalid target")
    }
    try doc.configureMake(.init(target: "broken"))
    doc.execute(all: true)
    try wait(doc, success: false)
    try check(doc.output.contains("故意のエラー"), "Show stderr, no fallback")
    try doc.configureMake(.init(target: "missing", output: "absent.pdf"))
    doc.execute(all: true)
    try wait(doc, success: false)
    try check(doc.output.contains("absent.pdf"), "Missing output error")
    try doc.configureMake(.init(target: "fast"))
    doc.execute(all: true)
    try check(doc.save() && doc.save(), "Request builds during an active build")
    try wait(doc)
    try check(runs() == before + ["fast", "fast"], "Coalesce pending saves")
    doc.pauseMake()
    try check(doc.save() && !doc.building && !doc.autoMake, "Stop automatic builds")
    print("Changed Makefile, invalid targets, errors and queued builds PASS")

    try fm.removeItem(at: recipe)
    try check(doc.save() && !doc.hasMakefile, "Detect absence of Makefile")
    try wait(doc)
    try check(
      doc.status.contains("latexmk") && doc.pdfURL?.lastPathComponent == "main.pdf",
      "Latexmk fallback")
    print("Fallback to latexmk PASS")

    let first = folder.appendingPathComponent("one.mk")
    let second = folder.appendingPathComponent("two.mk")
    for path in [first, second] {
      try rules.write(to: path, atomically: true, encoding: .utf8)
    }
    try fm.createSymbolicLink(at: recipe, withDestinationURL: first)
    try check(
      doc.save() && doc.hasMakefile && !doc.building, "Newly added Makefile requires manual start")
    try doc.configureMake(.init(target: "fast"))
    doc.execute(all: true)
    try wait(doc)
    try fm.removeItem(at: recipe)
    try fm.createSymbolicLink(at: recipe, withDestinationURL: second)
    try check(
      doc.save() && !doc.building && !doc.autoMake, "Changed symlink should revoke auto build")
    print("New Makefile and symlink change PASS")
  }

  static func main() {
    NSApplication.shared.setActivationPolicy(.prohibited)
    do {
      try projectTests()
      try exercise()
    } catch {
      print(error.localizedDescription)
      exit(1)
    }
  }
}
