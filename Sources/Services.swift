import Foundation

typealias Message = [String: Any]

final class Worker {
  let process = Process()
  let input = Pipe()
  private let writer = DispatchQueue(label: "TSEditor.stdin")
  static var environment: [String: String] {
    var env = ProcessInfo.processInfo.environment
    let home = NSHomeDirectory()
    env["PATH"] =
      "\(home)/bin:\(home)/.juliaup/bin:/opt/homebrew/bin:/usr/local/bin:/Library/TeX/texbin:"
      + (env["PATH"] ?? "/usr/bin:/bin")
    env["LANG"] = "en_US.UTF-8"
    return env
  }
  init(
    _ args: [String], folder: URL?, receive: @escaping (Message) -> Void,
    ended: @escaping (String) -> Void
  ) throws {
    let output = Pipe()
    let errors = Pipe()
    process.standardInput = input
    process.standardOutput = output
    process.standardError = errors
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = args
    process.environment = Self.environment
    process.currentDirectoryURL = folder ?? FileManager.default.temporaryDirectory
    try process.run()
    let drained = DispatchGroup()
    drained.enter()
    DispatchQueue.global().async {
      let err = errors.fileHandleForReading.readDataToEndOfFile()
      let tail = String(decoding: err.suffix(480), as: UTF8.self)
      drained.notify(queue: .main) {
        ended(tail.replacingOccurrences(of: "token=[^\\s]+", with: "", options: .regularExpression))
      }
    }
    DispatchQueue.global().async {
      defer { drained.leave() }
      var buffer = Data()
      while true {
        let part = output.fileHandleForReading.availableData
        if part.isEmpty { break }
        buffer.append(part)
        while let index = buffer.firstIndex(of: 10) {
          if let object = try? JSONSerialization.jsonObject(with: buffer[..<index]) as? Message {
            DispatchQueue.main.async { receive(object) }
          }
          buffer.removeSubrange(...index)
        }
      }
    }
  }
  func send(_ object: Any) {
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: .fragmentsAllowed)
    else { return }
    writer.async { [input] in try? input.fileHandleForWriting.write(contentsOf: data + Data([10])) }
  }
  func stop() {
    if process.isRunning { process.terminate() }
    try? input.fileHandleForWriting.close()
  }
  deinit { stop() }
}

func compileTeX(_ url: URL) throws -> Data {
  let process = Process()
  let pipe = Pipe()
  process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
  process.environment = Worker.environment
  process.currentDirectoryURL = url.deletingLastPathComponent()
  process.arguments = [
    "latexmk", "-norc", "-lualatex", "-synctex=1", "-interaction=nonstopmode", "-halt-on-error",
    "-file-line-error", "-latexoption=-no-shell-escape", "./" + url.lastPathComponent,
  ]
  process.standardOutput = pipe
  process.standardError = pipe
  process.standardInput = FileHandle.nullDevice
  try process.run()
  DispatchQueue.global().asyncAfter(deadline: .now() + 120) {
    if process.isRunning { process.terminate() }
  }
  let log = pipe.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  guard process.terminationStatus == 0 else {
    throw Issue(String(decoding: log.suffix(4500), as: UTF8.self))
  }
  return try Data(contentsOf: url.deletingPathExtension().appendingPathExtension("pdf"))
}

enum SyncTeX {
  struct Hit {
    let id = UUID()
    let page: Int
    let x: Double
    let y: Double
  }
  static func query(_ file: URL, _ args: [String]) throws -> [String: String] {
    let p = Process()
    let pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.currentDirectoryURL = file.deletingLastPathComponent()
    p.environment = Worker.environment
    p.arguments = ["synctex"] + args
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = pipe
    p.standardError = pipe
    try p.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { throw Issue("SyncTeX を確認し、再組版してください。") }
    var result = [String: String]()
    for s in String(decoding: data, as: UTF8.self).split(separator: "\n") {
      let pair = s.split(separator: ":", maxSplits: 1)
      if pair.count == 2, result[String(pair[0])] == nil {
        result[String(pair[0])] = String(pair[1])
      }
    }
    return result
  }
  static func forward(_ file: URL, line: Int) throws -> Hit {
    let pdf = file.deletingPathExtension().appendingPathExtension("pdf")
    let r = try query(file, ["view", "-i", "\(line):0:\(file.path)", "-o", pdf.path])
    guard let p = Int(r["Page"] ?? ""), p > 0, let x = Double(r["x"] ?? ""),
      let y = Double(r["y"] ?? ""), x.isFinite, y.isFinite
    else { throw Issue("対応する PDF の位置がありません。") }
    return Hit(page: p, x: x, y: y)
  }
  static func reverse(_ file: URL, hit: Hit) throws -> Int {
    let pdf = file.deletingPathExtension().appendingPathExtension("pdf")
    let r = try query(file, ["edit", "-o", "\(hit.page):\(hit.x):\(hit.y):\(pdf.path)"])
    guard let path = r["Input"], let line = Int(r["Line"] ?? ""), line > 0 else {
      throw Issue("対応する原稿の行がありません。")
    }
    let target = URL(fileURLWithPath: path, relativeTo: file.deletingLastPathComponent())
      .standardizedFileURL
    guard target.resolvingSymlinksInPath().path == file.resolvingSymlinksInPath().path else {
      throw Issue("別ファイルの位置です。\(target.lastPathComponent) の \(line) 行目")
    }
    // LuaTeX can attribute the last glyph of a paragraph to its terminating blank line.
    let rows = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
    if line > 1, line <= rows.count,
      rows[line - 1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      !rows[line - 2].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      return line - 1
    }
    return line
  }
}

func localJulia(_ code: String, file: URL?, process: Process) throws -> String {
  let result = Pipe()
  let input = Pipe()
  process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
  process.environment = Worker.environment
  process.currentDirectoryURL =
    file?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser
  process.arguments = [
    "julia", "--startup-file=no", "--color=no", "-e",
    #"value=Base.include_string(Main,read(stdin,String),ARGS[1]); isnothing(value) || display(value)"#,
    "--", file?.path ?? "untitled.jl",
  ]
  process.standardInput = input
  process.standardOutput = result
  process.standardError = result
  try process.run()
  DispatchQueue.global().async {
    try? input.fileHandleForWriting.write(contentsOf: Data(code.utf8))
    try? input.fileHandleForWriting.close()
  }
  let data = result.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  let text = String(decoding: data, as: UTF8.self)
  if process.terminationStatus != 0 { throw Issue(text.isEmpty ? "Julia を停止しました" : text) }
  return text
}
