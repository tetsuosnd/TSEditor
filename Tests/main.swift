import Foundation
import PDFKit

let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: dir) }
let file = dir.appendingPathComponent("原稿.txt")
let bytes = Data("\u{feff}日本語\r\nあ".utf8)
try bytes.write(to: file)
var source = try Source(bytes)
precondition(source.text == "日本語\nあ")
try source.save(source.text + "い", to: file, check: true)
let saved = try Data(contentsOf: file)
precondition(saved == bytes + Data("い".utf8))
try bytes.write(to: file)
do {
  try source.save("変更", to: file, check: true)
  fatalError("conflict missed")
} catch is Issue {}
let code = "# %% 前\n1\n# %% 次\n2"
precondition(Source.cell(code, NSRange(location: code.utf16.count, length: 0)) == "# %% 次\n2")
precondition(Source.cell(code, NSRange(location: 5, length: 1)) == "前")
precondition(!Template.valid("\\documentclass{article}\n\\begin{document}"))
let templates = try JSONDecoder().decode(
  [String: Template].self, from: Data(contentsOf: URL(fileURLWithPath: "Resources/Templates.json")))
for key in Template.keys.prefix(3) {
  let t = templates[key]!
  let h = t.header + "\n\\usepackage{bm}"
  precondition(Template.valid(h))
  let url = dir.appendingPathComponent(key + ".tex")
  try t.fill(h).write(to: url, atomically: true, encoding: .utf8)
  let data = try TeXBuild(source: url, makefile: nil).run()
  guard let pdf = PDFDocument(data: data), pdf.pageCount == (key == "beamer" ? 2 : 1) else {
    fatalError(key)
  }
  if key == "japanese" {
    let row =
      t.fill(h).components(separatedBy: "\n").firstIndex(where: { $0.contains("ここから本文") })! + 1
    let hit = try SyncTeX.forward(url, line: row)
    let back = try SyncTeX.reverse(url, hit: hit)
    print("SyncTeX", row, hit.page, back)
    precondition(back == row)
  }
  print(key, pdf.pageCount)
}
let prefix = "日本語\\fra"
precondition(Completion.choices(prefix, at: prefix.utf16.count, ext: "tex")!.items.contains { $0.name == "\\frac" })
precondition(Completion.choices("println\npri", at: 11, ext: "jl")!.items.contains { $0.name == "println" })
precondition(Completion.choices("日本語", at: 3, ext: "txt") == nil)
print("PASS")
let value = try localJulia("println(\"日本語\"); sum(1:10)", file: nil, process: Process())
precondition(value.contains("55") && value.contains("日本語"))
print("Julia PASS")

var book = try Notebook(data: Data(contentsOf: URL(fileURLWithPath: "examples/Julia.ipynb")))
precondition(book.isJulia && book.text.contains("計算\n"))
book.cells[0]["attachments"] = ["a.txt": ["text/plain": "添付"]]
book.cells[1]["metadata"] = ["tags": ["test"]]
book.update(1, outputs: [["output_type": "stream", "name": "stdout", "text": "日本語"]], count: 1)
book.index = 2
book.setText("sum(x .^ 2) # 合計")
book.insert("markdown")
book.move(-1)
precondition(book.index == 2 && book.type == "markdown")
book.delete()
let bookURL = dir.appendingPathComponent("計算.ipynb")
var bookSource = try Source()
try bookSource.save(book.encoded(), to: bookURL, check: false)
let reopened = try Notebook(data: Data(contentsOf: bookURL))
precondition(NSDictionary(dictionary: book.root).isEqual(to: reopened.root))
precondition(NSArray(array: book.cells).isEqual(to: reopened.cells))
precondition(reopened.cells.count == 3 && reopened.cells[0]["source"] is [String])
var blank = try Notebook(data: nil)
precondition(blank.isJulia && blank.type == "code")
blank.delete()
precondition(blank.cells.count == 1 && blank.index == 0 && blank.text.isEmpty)
blank.root["metadata"] = ["kernelspec": ["language": "python", "name": "python3"]]
precondition(!blank.isJulia)
precondition((try? Notebook(data: Data("{\"nbformat\":3}".utf8))) == nil)
print("Notebook PASS")

func candidates(_ text: String, ext: String = "tex", context: String = "") -> [Completion.Item] {
  Completion.choices(text, at: text.utf16.count, ext: ext, file: dir.appendingPathComponent("main.tex"),
    context: context)?.items ?? []
}
precondition(candidates("日本語\\fra").first?.insertion == "\\frac{}{}")
precondition(candidates("  \\begin{alig").first?.insertion == "align}\n    \n  \\end{align}")
precondition(candidates("\\newcommand{\\MyCommand}{} \n\\MyC").first?.name == "\\MyCommand")
precondition(candidates("\\label{eq:energy}\n\\eqref{eq:").first?.insertion == "eq:energy}")
precondition(candidates("\\bibitem{paper01}\n\\cite{pa").first?.insertion == "paper01}")
try "@article{shindo2026,\n  title={Title}\n}".write(to: dir.appendingPathComponent("refs.bib"),
  atomically: true, encoding: .utf8)
precondition(candidates("\\bibliography{refs}\n\\cite{key,sh").first?.name == "shindo2026")
precondition(candidates("\\addbibresource{refs.bib}\n\\cite[p.2]{sh").first?.name == "shindo2026")
precondition(Completion.symbols.count == 2550)
for (key, symbol) in [("\\alpha","α"),("\\hbar","ħ"),("\\_1","₁"),("\\^2","²"),("\\_<","˱"),("\\_>","˲")] {
  precondition(candidates("x" + key, ext: "jl").first?.insertion == symbol)
}
precondition(candidates("funct", ext: "jl").first?.insertion == "function ()\n    \nend")
precondition(candidates("modelP", ext: "jl", context: "modelParameter = 1").first?.name == "modelParameter")
precondition(candidates("eac", ext: "jl").contains { $0.name == "eachindex" })
precondition(Completion.choices("pr", at: 2, ext: "jl", automatic: true) != nil)
precondition(Completion.choices("# pr", at: 4, ext: "jl", automatic: true) == nil)
print("Completion PASS")
