import Foundation

struct Issue: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

struct Source {
  var original: Data?
  var text = ""
  var bom = false
  var ending = "\n"
  init(_ data: Data? = nil) throws {
    guard let data else { return }
    original = data
    bom = data.starts(with: [239, 187, 191])
    guard let raw = String(data: data.dropFirst(bom ? 3 : 0), encoding: .utf8),
      !raw.contains("\0")
    else { throw Issue("UTF-8 のテキストを選択してください。") }
    ending = raw.contains("\r\n") ? "\r\n" : "\n"
    text = raw.replacingOccurrences(of: "\r\n", with: "\n")
  }
  mutating func save(_ value: String, to url: URL, check: Bool) throws {
    if check, let original, try Data(contentsOf: url) != original {
      throw Issue("外部で変更されました。別名で保存してください。")
    }
    let data = Data(
      ((bom ? "\u{feff}" : "") + value.replacingOccurrences(of: "\n", with: ending)).utf8)
    try data.write(to: url, options: .atomic)
    original = data
    text = value
  }
  static func cursor(_ text: String, _ index: Int) -> (Int, String) {
    let left = (text as NSString).substring(to: index).components(separatedBy: "\n")
    return (left.count - 1, left.last ?? "")
  }
  static func cell(_ text: String, _ range: NSRange) -> String {
    if range.length > 0 { return (text as NSString).substring(with: range) }
    let lines = text.components(separatedBy: "\n")
    var start = cursor(text, range.location).0
    var end = start + 1
    func marker(_ i: Int) -> Bool {
      lines[i].range(of: #"^\s*#\s*%%"#, options: .regularExpression) != nil
    }
    while start > 0 && !marker(start) { start -= 1 }
    while end < lines.count && !marker(end) { end += 1 }
    return lines[start..<end].joined(separator: "\n")
  }
}

struct Template: Decodable {
  let name: String
  let text: String
  static let keys = ["japanese", "english", "beamer", "julia", "notebook", "markdown", "text"]
  static let titles = ["日本語論文", "英語論文", "Beamer", "Julia", "Julia Notebook", "Markdown", "テキスト"]
  static let all = try! JSONDecoder().decode(
    [String: Template].self,
    from: Data(contentsOf: Bundle.main.url(forResource: "Templates", withExtension: "json")!))
  static let marker = "\\begin{document}"
  var header: String {
    text.components(separatedBy: Self.marker)[0].trimmingCharacters(in: .whitespacesAndNewlines)
  }
  func fill(_ value: String?) -> String {
    guard let value, let r = text.range(of: Self.marker) else { return text }
    return value.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + text[r.lowerBound...]
  }
  static func valid(_ s: String) -> Bool {
    s.range(of: #"(?m)^\s*\\documentclass\b"#, options: .regularExpression) != nil
      && s.range(of: #"(?m)^\s*\\(begin|end)\s*\{document\}"#, options: .regularExpression) == nil
  }
  static func load() -> [String: String] {
    if let saved = UserDefaults.standard.dictionary(forKey: "headers") as? [String: String] {
      return saved
    }
    let base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      "Library/Application Support")
    for folder in ["TSEditor", "tseditor"] {
      if let data = try? Data(contentsOf: base.appendingPathComponent(folder + "/preambles.json")),
        let saved = try? JSONDecoder().decode([String: String].self, from: data)
      {
        return saved
      }
    }
    return [:]
  }
}

enum Completion {
  static let latex =
    #"begin end documentclass usepackage title author date maketitle section subsection subsubsection chapter paragraph textbf textit emph item includegraphics caption label ref eqref cite bibliography bibliographystyle newcommand renewcommand input include frac sqrt sum prod int infty partial nabla alpha beta gamma delta theta lambda mu nu pi sigma omega mathrm mathbf mathcal mathbb left right equation align footnote tableofcontents frametitle pause"#
    .split(separator: " ").map { "\\" + String($0) }
  static let julia =
    "using import function end for while if elseif else begin return struct mutable module export let const println print display length size eachindex collect range enumerate filter map reduce push! append! zeros ones similar matrix rand randn mean sum maximum minimum plot plot! scatter include"
    .split(separator: " ").map(String.init)
  static func choices(_ text: String, at offset: Int, ext: String) -> (NSRange, [String])? {
    guard ["jl", "tex"].contains(ext), offset > 0 else { return nil }
    let ns = text as NSString
    let pattern = ext == "tex" ? #"\\[a-zA-Z]*$"# : #"[\p{L}_][\p{L}\p{N}_!]*$"#
    let start = max(0, offset - 128)
    let range = ns.range(
      of: pattern, options: .regularExpression,
      range: NSRange(location: start, length: offset - start))
    guard range.location != NSNotFound, NSMaxRange(range) == offset else { return nil }
    let prefix = ns.substring(with: range)
    var names = Set(ext == "tex" ? latex : julia)
    if let re = try? NSRegularExpression(pattern: pattern.dropLast().description) {
      re.enumerateMatches(in: text, range: NSRange(location: 0, length: min(500000, ns.length))) {
        m, _, _ in
        if let m { names.insert(ns.substring(with: m.range)) }
      }
    }
    let items = names.filter { $0.hasPrefix(prefix) && $0 != prefix }.sorted()
    return items.isEmpty ? nil : (range, Array(items.prefix(25)))
  }
}
