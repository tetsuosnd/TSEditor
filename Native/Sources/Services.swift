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
    DispatchQueue.global().async {
      let err = errors.fileHandleForReading.readDataToEndOfFile()
      let tail = String(decoding: err.suffix(480), as: UTF8.self)
      DispatchQueue.main.async {
        ended(tail.replacingOccurrences(of: "token=[^\\s]+", with: "", options: .regularExpression))
      }
    }
    DispatchQueue.global().async {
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
    "latexmk", "-norc", "-lualatex", "-interaction=nonstopmode", "-halt-on-error",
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
