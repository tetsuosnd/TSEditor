import Foundation

struct TeXPlace: Hashable {
  let file: URL
  let line: Int
}

struct TeXHeading {
  let place: TeXPlace
  let kind: String
  let title: String
  let indent: Int
}

struct BibRecord {
  let key: String
  let author: String
  let title: String
  let year: String

  func matches(_ query: String) -> Bool {
    let fields = [key, author, title, year].joined(separator: " ")
    return query.split(whereSeparator: \.isWhitespace).allSatisfy {
      fields.localizedStandardContains(String($0))
    }
  }

  // Locate each entry first so nested braces and quoted commas stay in their field.
  static func parse(_ text: String) -> [BibRecord] {
    let ns = text as NSString
    let starts = TeXProject.matches(
      #"(?im)^[ \t]*@(?!comment\b|preamble\b|string\b)\w+\s*[{(]\s*([^,\s{}]+)\s*,"#, text)
    let fields = try! NSRegularExpression(pattern: #"(?i)(?:^|,)\s*(author|title|year)\s*=\s*"#)
    return starts.enumerated().map { i, entry in
      let begin = NSMaxRange(entry.range)
      let end = i + 1 < starts.count ? starts[i + 1].range.location : ns.length
      let raw = ns.substring(with: .init(location: begin, length: min(end - begin, 131072)))
      let body = raw as NSString
      var values: [String: String] = [:]
      var offset = 0
      while offset < body.length,
        let match = fields.firstMatch(
          in: raw, range: .init(location: offset, length: body.length - offset))
      {
        let name = body.substring(with: match.range(at: 1)).lowercased()
        var pos = NSMaxRange(match.range)
        guard pos < body.length else { break }
        let open = body.character(at: pos)
        let quoted = open == 34
        let braced = open == 123
        if quoted || braced { pos += 1 }
        let start = pos
        var depth = 0
        while pos < body.length {
          let ch = body.character(at: pos)
          if ch == 92 {
            pos = min(body.length, pos + 2)
            continue
          }
          if depth == 0
            && ((quoted && ch == 34) || (braced && ch == 125)
              || (!quoted && !braced && [44, 125, 41].contains(ch)))
          {
            break
          }
          if ch == 123 { depth += 1 }
          if ch == 125 { depth = max(0, depth - 1) }
          pos += 1
        }
        let value = body.substring(with: .init(location: start, length: pos - start))
          .replacingOccurrences(of: "[{}]", with: "", options: .regularExpression)
          .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        values[name] = value
        offset = max(start, pos + (quoted || braced ? 1 : 0))
      }
      return BibRecord(
        key: ns.substring(with: entry.range(at: 1)), author: values["author"] ?? "",
        title: values["title"] ?? "", year: values["year"] ?? "")
    }
  }
}

struct TeXProject {
  let root: URL
  var files: [URL] = []
  var headings: [TeXHeading] = []
  var bibliography: [URL] = []
  var records: [BibRecord] = []
  var candidates: [URL] = []
  var directory: URL { root.deletingLastPathComponent() }

  static func matches(_ pattern: String, _ text: String) -> [NSTextCheckingResult] {
    let regex = try! NSRegularExpression(pattern: pattern)
    return regex.matches(in: text, range: NSRange(location: 0, length: text.utf16.count))
  }

  static func read(_ url: URL) -> String? {
    guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
      info.isRegularFile == true, let size = info.fileSize, size <= 8 * 1024 * 1024
    else { return nil }
    return try? String(contentsOf: url, encoding: .utf8)
  }

  static func clean(_ text: String) -> String {
    let raw = text.replacingOccurrences(
      of: #"(?m)(?<!\\)%.*$"#, with: "", options: .regularExpression)
    let ns = NSMutableString(string: raw)
    for match in matches(
      #"(?s)\\begin\{(verbatim\*?|lstlisting|minted|comment)\}.*?\\end\{\1\}"#, raw
    ).reversed() {
      let breaks = ns.substring(with: match.range).filter { $0 == "\n" }
      ns.replaceCharacters(in: match.range, with: breaks)
    }
    return ns as String
  }

  func path(_ url: URL) -> String {
    let base = directory.path + "/"
    return url.path.hasPrefix(base) ? String(url.path.dropFirst(base.count)) : url.lastPathComponent
  }

  private func resolve(_ name: String, ext: String, from file: URL) -> URL? {
    var part = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !part.isEmpty, !part.hasPrefix("/"), !part.contains("\\") else { return nil }
    if !part.lowercased().hasSuffix("." + ext) { part += "." + ext }
    for base in [directory, file.deletingLastPathComponent()] {
      let url = base.appendingPathComponent(part).standardizedFileURL.resolvingSymlinksInPath()
      guard url.pathComponents.starts(with: directory.pathComponents),
        url.pathExtension.lowercased() == ext
      else { continue }
      if FileManager.default.fileExists(atPath: url.path) { return url }
    }
    return nil
  }

  private static let commands =
    #"\\(input|include|bibliography|addbibresource|chapter|part|section|subsection|subsubsection|paragraph|begin|bibitem)\*?\s*(?:\[[^\]]*\]\s*)?\{((?:[^{}]|\{[^{}]*\})*)\}|\\input[ \t]+([^{}\s]+)|\\\["#

  private mutating func visit(_ file: URL, texts: [URL: String], detailed: Bool) {
    guard files.count < 128, !files.contains(file), let text = texts[file] ?? Self.read(file) else {
      return
    }
    files.append(file)
    let clean = Self.clean(text)
    let ns = clean as NSString
    var row = 1
    var offset = 0
    for token in Self.matches(Self.commands, clean) {
      let bare = token.range(at: 3).location != NSNotFound
      let command =
        bare
        ? "input"
        : token.range(at: 1).location == NSNotFound
          ? "display" : ns.substring(with: token.range(at: 1))
      let argument = command == "display" ? "" : ns.substring(with: token.range(at: bare ? 3 : 2))
      if command == "input" || command == "include" {
        if let child = resolve(argument, ext: "tex", from: file) {
          visit(child, texts: texts, detailed: detailed)
        }
        continue
      }
      guard detailed else { continue }
      if command == "bibliography" || command == "addbibresource" {
        for part in argument.split(separator: ",") {
          if let url = resolve(String(part), ext: "bib", from: file), !bibliography.contains(url),
            bibliography.count < 20
          {
            bibliography.append(url)
          }
        }
        continue
      }
      row +=
        ns.substring(with: .init(location: offset, length: token.range.location - offset)).utf8
        .filter { $0 == 10 }.count
      offset = token.range.location
      let place = TeXPlace(file: file, line: row)
      let sections = [
        "part": ("部", 0), "chapter": ("章", 0), "section": ("節", 1), "subsection": ("小節", 2),
        "subsubsection": ("項", 3), "paragraph": ("段落", 4),
      ]
      if let (kind, indent) = sections[command] {
        headings.append(TeXHeading(place: place, kind: kind, title: argument, indent: indent))
      } else if command == "bibitem" {
        records.append(BibRecord(key: argument, author: "", title: argument, year: ""))
      } else if command == "begin" || command == "display" {
        let type = argument.trimmingCharacters(in: CharacterSet(charactersIn: "*"))
        let kind: String
        switch type {
        case "figure", "wrapfigure": kind = "図"
        case "table", "longtable": kind = "表"
        case "equation", "align", "gather", "multline", "eqnarray", "flalign", "alignat",
          "displaymath", "":
          kind = "数式"
        default: continue
        }
        let begin = NSMaxRange(token.range)
        let tail = ns.substring(with: .init(location: begin, length: min(ns.length - begin, 4096)))
        let body = tail.components(
          separatedBy: command == "display" ? "\\]" : "\\end{\(argument)}")[0]
        func field(_ name: String) -> String? {
          guard
            let match = Self.matches(
              "\\\\" + name + #"\s*(?:\[[^\]]*\])?\{((?:[^{}]|\{[^{}]*\})+)\}"#, body
            ).first
          else { return nil }
          return (body as NSString).substring(with: match.range(at: 1))
        }
        let summary =
          field("caption") ?? field("label") ?? body.split(whereSeparator: \.isNewline).first.map(
            String.init) ?? type
        headings.append(
          TeXHeading(place: place, kind: kind, title: String(summary.prefix(140)), indent: 3))
      }
    }
  }

  static func scan(_ root: URL, texts: [URL: String] = [:], detailed: Bool = false) -> Self {
    // Directory enumeration may return /private/var while the document URL uses /var.
    let canonical = root.standardizedFileURL.resolvingSymlinksInPath()
    var project = Self(root: canonical)
    project.visit(canonical, texts: texts, detailed: detailed)
    if detailed {
      var seen = Set(project.records.map(\.key))
      for bib in project.bibliography {
        guard let contents = texts[bib] ?? read(bib) else { continue }
        project.records += BibRecord.parse(contents).filter { seen.insert($0.key).inserted }
      }
    }
    return project
  }

  static func discover(_ source: URL, preferred: URL? = nil) -> Self {
    let file = source.standardizedFileURL.resolvingSymlinksInPath()
    let text = read(file) ?? ""
    if let preferred {
      let project = scan(preferred)
      if project.files.contains(file) { return project }
    }
    if let hint = matches(
      #"(?im)^[ \t]*%[ \t]*!TEX[ \t]+root[ \t]*=[ \t]*([^\r\n]+)"#, String(text.prefix(4096))
    ).first {
      let path = (text as NSString).substring(with: hint.range(at: 1)).trimmingCharacters(
        in: .whitespaces)
      let root = URL(fileURLWithPath: path, relativeTo: file.deletingLastPathComponent())
        .standardizedFileURL.resolvingSymlinksInPath()
      if root.pathExtension.lowercased() == "tex"
        && file.pathComponents.starts(with: root.deletingLastPathComponent().pathComponents)
      {
        let project = scan(root)
        if project.files.contains(file) { return project }
      }
    }
    func isMain(_ text: String) -> Bool {
      clean(text).range(of: #"\\documentclass\b"#, options: .regularExpression) != nil
    }
    if isMain(text) { return scan(file) }
    var folder = file.deletingLastPathComponent()
    var found: [Self] = []
    for _ in 0..<3 {
      if folder.path == "/" || folder.path == NSHomeDirectory() { break }
      let siblings =
        (try? FileManager.default.contentsOfDirectory(
          at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey], options: .skipsHiddenFiles))
        ?? []
      let tex = siblings.filter { $0.pathExtension.lowercased() == "tex" && $0 != file }
        .sorted {
          $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
      for url in tex.prefix(64) {
        guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
          let data = read(url), isMain(data)
        else { continue }
        let project = scan(url)
        if project.files.contains(file) { found.append(project) }
      }
      folder = folder.deletingLastPathComponent()
    }
    if found.count == 1 { return found[0] }
    var project = scan(file)
    project.candidates = found.map(\.root)
    return project
  }
}

struct TeXDiagnostic: Hashable {
  let place: TeXPlace
  let message: String

  static func parse(_ log: String, project: TeXProject) -> [Self] {
    let fileError = try! NSRegularExpression(
      pattern: #"^(.+?\.tex):([0-9]+):\s*(.*)$"#, options: .caseInsensitive)
    let lineError = try! NSRegularExpression(pattern: #"^l\.([0-9]+)\s*(.*)"#)
    let stackToken = try! NSRegularExpression(
      pattern: #"\((?:"([^"]+\.tex)"|([^()\s]+\.tex))|[()]"#)
    var stack: [URL] = []
    var pending: String?
    var results: [Self] = []
    func resolve(_ path: String) -> URL? {
      let target = URL(fileURLWithPath: path, relativeTo: project.directory).standardizedFileURL
        .resolvingSymlinksInPath()
      return project.files.first { $0.path == target.path }
    }
    func append(_ file: URL, _ n: String, _ message: String) {
      guard let line = Int(n), line > 0 else { return }
      let item = Self(
        place: .init(file: file, line: line), message: message.isEmpty ? "組版エラー" : message)
      if !results.contains(item) { results.append(item) }
    }
    for line in log.components(separatedBy: .newlines) {
      let ns = line as NSString
      let range = NSRange(location: 0, length: ns.length)
      func group(_ match: NSTextCheckingResult, _ n: Int) -> String {
        ns.substring(with: match.range(at: n))
      }
      if let match = fileError.firstMatch(in: line, range: range) {
        if let target = resolve(group(match, 1)) {
          append(target, group(match, 2), group(match, 3))
        }
        pending = nil
      } else if line.hasPrefix("! ") {
        pending = String(line.dropFirst(2))
      } else if let message = pending, let match = lineError.firstMatch(in: line, range: range) {
        append(stack.last ?? project.root, group(match, 1), message)
        pending = nil
      } else if pending == nil {
        for token in stackToken.matches(in: line, range: range) {
          if group(token, 0) == ")" {
            _ = stack.popLast()
            continue
          }
          let groupIndex = token.range(at: 1).location == NSNotFound ? 2 : 1
          let source =
            token.range(at: groupIndex).location == NSNotFound
            ? nil : resolve(group(token, groupIndex))
          stack.append(source ?? stack.last ?? project.root)
        }
      }
      if results.count >= 100 { break }
    }
    return results
  }
}
