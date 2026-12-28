import Foundation

struct Notebook {
  var root: Message
  var cells: [Message]
  var index = 0
  static func string(_ value: Any?) -> String {
    (value as? String) ?? (value as? [String])?.joined() ?? ""
  }
  static func make(_ type: String) -> Message {
    var c: Message = [
      "id": String(UUID().uuidString.prefix(8)), "metadata": Message(), "cell_type": type,
      "source": "",
    ]
    if type == "code" {
      c["outputs"] = [Message]()
      c["execution_count"] = NSNull()
    }
    return c
  }
  init(data: Data?) throws {
    if let data {
      guard var json = try JSONSerialization.jsonObject(with: data) as? Message,
        json["nbformat"] as? Int == 4, let list = json["cells"] as? [Message],
        json["metadata"] is Message,
        list.allSatisfy({
          ($0["source"] is String || $0["source"] is [String]) && $0["cell_type"] is String
        })
      else { throw Issue("Jupyter Notebook 形式（nbformat 4）のファイルを選択してください。") }
      json.removeValue(forKey: "cells")
      root = json
      cells = list
    } else {
      root = [
        "nbformat": 4, "nbformat_minor": 5,
        "metadata": [
          "kernelspec": ["name": "julia", "display_name": "Julia", "language": "julia"],
          "language_info": ["name": "julia"],
        ],
      ]
      cells = [Self.make("code")]
    }
    if cells.isEmpty { cells = [Self.make("code")] }
  }
  var kernel: String {
    let meta = root["metadata"] as? Message
    let spec = meta?["kernelspec"] as? Message
    return spec?["name"] as? String ?? ""
  }
  var isJulia: Bool {
    let meta = root["metadata"] as? Message
    let spec = meta?["kernelspec"] as? Message
    let lang =
      (spec?["language"] as? String) ?? ((meta?["language_info"] as? Message)?["name"] as? String)
      ?? ""
    return lang.isEmpty
      ? kernel.isEmpty || kernel.lowercased().hasPrefix("julia") : lang.lowercased() == "julia"
  }
  var type: String { cells[index]["cell_type"] as? String ?? "raw" }
  var text: String { Self.string(cells[index]["source"]) }
  var outputs: [Message] { cells[index]["outputs"] as? [Message] ?? [] }
  mutating func setText(_ s: String) {
    if !text.utf8.elementsEqual(s.utf8) { cells[index]["source"] = s }
  }
  mutating func insert(_ type: String) {
    index += 1
    cells.insert(Self.make(type), at: index)
  }
  mutating func move(_ delta: Int) {
    guard cells.indices.contains(index + delta) else { return }
    cells.swapAt(index, index + delta)
    index += delta
  }
  mutating func delete() {
    cells.remove(at: index)
    if cells.isEmpty { cells.append(Self.make("code")) }
    index = min(index, cells.count - 1)
  }
  mutating func update(_ row: Int, outputs: [Message], count: Any) {
    cells[row]["outputs"] = outputs
    cells[row]["execution_count"] = count
  }
  func encoded() throws -> String {
    var json = root
    json["cells"] = cells
    let data = try JSONSerialization.data(
      withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    return String(decoding: data, as: UTF8.self) + "\n"
  }
}
