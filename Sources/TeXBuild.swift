import Foundation

/// An immutable request. Queued saves never pick up a different recipe or target.
struct TeXBuild {
  struct Makefile: Equatable {
    let file: URL
    private let contents: Data

    init?(for source: URL) throws {
      let path = source.deletingLastPathComponent().appendingPathComponent("Makefile")
      guard FileManager.default.fileExists(atPath: path.path) else { return nil }
      file = path.resolvingSymlinksInPath()
      guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
        throw Issue("Makefile が通常のファイルではありません。")
      }
      contents = try Data(contentsOf: file)
    }
  }

  struct Options: Equatable {
    var target = ""
    var output = ""

    func validate() throws {
      guard !target.hasPrefix("-"), !target.contains("="),
        target.rangeOfCharacter(from: .controlCharacters) == nil
      else { throw Issue("ターゲットには make のオプションや変数指定を使えません。") }
      guard output.isEmpty || (output as NSString).pathExtension.lowercased() == "pdf" else {
        throw Issue("出力 PDF は拡張子 .pdf を含むファイル名で指定してください。")
      }
    }
  }

  let source: URL
  let pdf: URL
  let makefile: Makefile?
  private let arguments: [String]
  var tool: String { makefile == nil ? "latexmk" : "make" }

  init(source: URL, makefile: Makefile?, options: Options = Options()) throws {
    self.source = source
    self.makefile = makefile
    let defaultPDF = source.deletingPathExtension().appendingPathExtension("pdf")
    if makefile != nil {
      try options.validate()
      let directory = source.deletingLastPathComponent()
      pdf =
        options.output.isEmpty
        ? defaultPDF
        : URL(
          fileURLWithPath: (options.output as NSString).expandingTildeInPath,
          relativeTo: directory
        ).standardizedFileURL.absoluteURL
      arguments = ["make", "-f", "Makefile"] + (options.target.isEmpty ? [] : [options.target])
    } else {
      pdf = defaultPDF
      arguments = [
        "latexmk", "-norc", "-lualatex", "-synctex=1", "-interaction=nonstopmode", "-halt-on-error",
        "-file-line-error", "-latexoption=-no-shell-escape", "./" + source.lastPathComponent,
      ]
    }
  }

  func run() throws -> Data {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    var env = Worker.environment
    let directory = source.deletingLastPathComponent()
    env["PWD"] = directory.path
    if makefile != nil {
      // Avoid inheriting another make invocation's flags, job server or extra makefiles.
      for key in ["MAKEFLAGS", "GNUMAKEFLAGS", "MFLAGS", "MAKEFILES", "MAKELEVEL", "MAKEOVERRIDES"]
      {
        env.removeValue(forKey: key)
      }
    }
    process.environment = env
    process.currentDirectoryURL = directory
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = pipe
    process.standardInput = FileHandle.nullDevice
    guard try Makefile(for: source) == makefile else {
      throw Issue("Makefile が変更されました。内容を確認して ⌘Return で組版してください。")
    }
    try process.run()
    DispatchQueue.global().asyncAfter(deadline: .now() + (makefile == nil ? 120 : 300)) {
      [weak process] in
      if let process, process.isRunning { process.terminate() }
    }
    var log = Data()
    while true {
      let part = pipe.fileHandleForReading.availableData
      if part.isEmpty { break }
      log.append(part)
      if log.count > 262144 { log = Data(log.suffix(262144)) }
    }
    process.waitUntilExit()
    let tail = String(decoding: log, as: UTF8.self)
    guard process.terminationStatus == 0 else {
      let result =
        process.terminationReason == .uncaughtSignal ? "中断" : "終了コード \(process.terminationStatus)"
      throw Issue("\(arguments.joined(separator: " "))（\(result)）\n\(tail)")
    }
    guard (try? pdf.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
      let hint = makefile == nil ? "" : "\n組版設定でターゲットと出力 PDF を確認してください。"
      throw Issue("PDF が見つかりません。\n\(pdf.path)\(hint)\n\(tail)")
    }
    return try Data(contentsOf: pdf)
  }
}
