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
