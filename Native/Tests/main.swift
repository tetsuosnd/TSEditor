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
  let data = try compileTeX(url)
  guard let pdf = PDFDocument(data: data), pdf.pageCount == (key == "beamer" ? 2 : 1) else {
    fatalError(key)
  }
  print(key, pdf.pageCount)
}
print("PASS")
