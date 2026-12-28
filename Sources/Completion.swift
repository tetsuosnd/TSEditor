import Foundation

struct Completion {
  struct Item {
    let name: String
    let detail: String
    let insertion: String
    let cursor: Int

    init(_ name: String, _ detail: String, value: String? = nil, cursor: Int? = nil) {
      self.name = name
      self.detail = detail
      insertion = value ?? name
      self.cursor = cursor ?? insertion.utf16.count
    }

    static func snippet(_ name: String, _ detail: String, _ before: String, _ after: String) -> Item
    {
      Item(name, detail, value: before + after, cursor: before.utf16.count)
    }
  }

  let range: NSRange
  let items: [Item]
  let prefix: String

  private static func resource(_ name: String) -> [String] {
    guard
      let url = Bundle.main.url(forResource: name, withExtension: nil, subdirectory: "Completion"),
      let contents = try? String(contentsOf: url, encoding: .utf8)
    else { return [] }
    return contents.components(separatedBy: "\n").filter { !$0.isEmpty }
  }

  static let symbols = resource("julia.tsv").compactMap { line -> Item? in
    let pair = line.components(separatedBy: "\t")
    guard pair.count == 2 else { return nil }
    return Item(pair[0], pair[1], value: pair[1])
  }
  private static let julia =
    resource("base.txt")
    + "using import function end for while if elseif else begin return struct mutable module export let const do try catch finally break continue local global macro quote where abstract type public in isa baremodule primitive mean median std var norm eigen eigvals svd dot det diag plot plot! scatter scatter! histogram"
    .components(separatedBy: " ")
  private static let latex = """
    begin end documentclass usepackage title author date maketitle section subsection subsubsection paragraph subparagraph chapter part appendix tableofcontents abstract thanks caption label ref eqref pageref autoref cref cite citep citet nocite bibliography bibliographystyle addbibresource printbibliography bibitem newcommand renewcommand providecommand newenvironment DeclareMathOperator def input include includegraphics graphicspath textwidth linewidth columnwidth centering hline cline multicolumn item footnote frametitle framesubtitle pause alert only uncover
    text textbf textit texttt emph underline color textcolor href url verb mathrm mathbf mathit mathsf mathcal mathbb mathfrak mathscr boldsymbol bm operatorname left right big Big bigg Bigg langle rangle lvert rvert lVert rVert middle overline underline bar hat tilde widehat widetilde vec dot ddot overset underset overbrace underbrace frac dfrac tfrac binom sqrt sum prod int iint iiint oint lim limsup liminf limits nolimits partial nabla infty hbar ell dagger pm mp times div cdot circ bullet otimes oplus leq geq neq approx sim simeq equiv propto ll gg subset supset subseteq supseteq in notin forall exists cup cap emptyset to mapsto rightarrow leftarrow Rightarrow Leftarrow leftrightarrow Leftrightarrow longrightarrow implies iff ldots cdots vdots ddots sin cos tan arcsin arccos arctan sinh cosh tanh exp log ln det tr max min dim Re Im quad qquad nonumber notag tag displaystyle equation align
    alpha beta gamma delta epsilon varepsilon zeta eta theta vartheta iota kappa lambda mu nu xi pi varpi rho varrho sigma varsigma tau upsilon phi varphi chi psi omega Gamma Delta Theta Lambda Xi Pi Sigma Upsilon Phi Psi Omega
    """.split(whereSeparator: { $0.isWhitespace }).map { "\\" + $0 }
  private static let environments =
    "equation equation* align align* aligned gather gather* multline multline* split cases matrix pmatrix bmatrix vmatrix array figure figure* table table* tabular itemize enumerate description document abstract thebibliography frame block columns minipage center quote verbatim"
    .components(separatedBy: " ")

  private static func matches(_ pattern: String, _ text: String) -> [String] {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    let ns = text as NSString
    return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap {
      let r = $0.range(at: 1)
      return r.location == NSNotFound ? nil : ns.substring(with: r)
    }
  }

  private static func citations(_ tex: String, _ file: URL?) -> [String] {
    var keys = matches(#"\\bibitem(?:\[[^\]\n]*\])?\s*\{([^}]+)\}"#, tex)
    let refs = matches(#"\\(?:bibliography|addbibresource)(?:\[[^\]\n]*\])?\s*\{([^}]+)\}"#, tex)
    guard let root = file?.deletingLastPathComponent().resolvingSymlinksInPath() else {
      return keys
    }
    let paths = refs.flatMap { $0.split(separator: ",") }
    for entry in Set(paths).prefix(20) {
      var path = entry.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !path.isEmpty, !path.hasPrefix("/"), !path.contains(":"),
        !path.split(separator: "/").contains("..")
      else { continue }
      if !path.lowercased().hasSuffix(".bib") { path += ".bib" }
      let url = root.appendingPathComponent(path).resolvingSymlinksInPath().standardizedFileURL
      guard url.pathComponents.starts(with: root.standardizedFileURL.pathComponents),
        url.pathExtension.lowercased() == "bib",
        let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
        info.isRegularFile == true, let size = info.fileSize, size <= 8 * 1024 * 1024,
        let bib = try? String(contentsOf: url, encoding: .utf8)
      else { continue }
      keys += matches(
        #"(?im)^\s*@(?!comment\b|string\b|preamble\b)\w+\s*[\{(]\s*([^,\s}]+)\s*,"#, bib)
    }
    return keys
  }

  static func choices(
    _ text: String, at offset: Int, ext: String, file: URL? = nil,
    context: String = "", automatic: Bool = false
  ) -> Completion? {
    let ns = text as NSString
    guard ["jl", "tex"].contains(ext), offset > 0, offset <= ns.length else { return nil }
    let start = max(0, offset - 512)
    let left =
      ns.substring(with: NSRange(location: start, length: offset - start))
      .components(separatedBy: "\n").last ?? ""
    let indent = String(left.prefix { $0 == " " || $0 == "\t" })
    let next = offset < ns.length ? ns.character(at: offset) : 0
    func argument(_ name: String, _ kind: String) -> Item {
      // Move past an existing closing brace, leave the next key in a list intact.
      let suffix = next == 125 || next == 44 ? "" : "}"
      return Item(name, kind, value: name + suffix, cursor: name.utf16.count + (next == 44 ? 0 : 1))
    }
    func finish(_ prefix: String, _ candidates: [Item]) -> Completion? {
      var seen = Set<String>()
      let items = candidates.filter {
        $0.name.hasPrefix(prefix) && ($0.name != prefix || $0.insertion != prefix)
          && seen.insert($0.name).inserted
      }.sorted {
        if ($0.name == prefix) != ($1.name == prefix) { return $0.name == prefix }
        if $0.name.count != $1.name.count { return $0.name.count < $1.name.count }
        return $0.name < $1.name
      }
      guard !items.isEmpty else { return nil }
      return Completion(
        range: NSRange(location: offset - prefix.utf16.count, length: prefix.utf16.count),
        items: Array(items.prefix(50)), prefix: prefix)
    }
    func suffix(_ pattern: String) -> String? { matches(pattern, left).last }
    let source = String(text.prefix(500_000))
    if ext == "tex" {
      if automatic && left.range(of: #"(?<!\\)%"#, options: .regularExpression) != nil {
        return nil
      }
      if let prefix = suffix(
        #"\\(?:eqref|ref|pageref|autoref|[cC]ref|vref)\{(?:[^{}\n]*,\s*)?([^{}\s,]*)$"#)
      {
        let labels = matches(#"\\label\s*\{([^}\n]+)\}"#, source)
        return finish(prefix, labels.map { argument($0, "ラベル") })
      }
      if let prefix = suffix(
        #"\\(?:[a-zA-Z]*cite[a-zA-Z]*|Cite)\*?(?:\[[^\]\n]*\])*\{(?:[^{}\n]*,\s*)?([^{}\s,]*)$"#)
      {
        return finish(prefix, citations(source, file).map { argument($0, "文献") })
      }
      if let prefix = suffix(#"\\begin\{([a-zA-Z*]*)$"#) {
        return finish(
          prefix,
          environments.map { name in
            if next == 125 { return argument(name, "環境") }
            return .snippet(
              name, "環境", name + "}\n" + indent + "  ", "\n" + indent + "\\end{" + name + "}")
          })
      }
      if let prefix = suffix(#"\\end\{([a-zA-Z*]*)$"#) {
        return finish(prefix, environments.map { argument($0, "環境") })
      }
      guard let prefix = suffix(#"(\\[a-zA-Z@]*)$"#), !automatic || prefix.count >= 3 else {
        return nil
      }
      let words = matches(#"(\\[a-zA-Z@]+)"#, source)
      let brackets =
        "section subsection subsubsection chapter paragraph label ref eqref pageref autoref cref cite citep citet text textbf textit texttt emph sqrt hat vec bar tilde boxed mathrm mathbf mathbb mathcal mathfrak boldsymbol bm operatorname caption includegraphics input include usepackage documentclass title author date footnote frametitle bibliography"
      var items: [Item] = []
      if next != 123 {
        items += brackets.split(separator: " ").map {
          let name = "\\" + $0
          return .snippet(name, "{…}", name + "{", "}")
        }
        for name in ["\\frac", "\\dfrac", "\\tfrac", "\\binom", "\\overset", "\\underset"] {
          items.append(.snippet(name, "{…}{…}", name + "{", "}{}"))
        }
        for name in ["\\begin", "\\end"] { items.append(.snippet(name, "環境", name + "{", "")) }
      }
      items += (latex + words).map { Item($0, "LaTeX") }
      return finish(prefix, items)
    }

    if let prefix = suffix(#"(\\[a-zA-Z0-9_^:+!()/=<>-]+)$"#) {
      return finish(prefix, symbols)
    }
    guard let prefix = suffix(#"(@?[\p{L}_][\p{L}\p{N}_!\p{M}]*)$"#),
      !automatic || prefix.count >= 2
    else { return nil }
    if automatic
      && (left.contains("#")
        || prefix.range(of: #"^[\p{Han}\p{Hiragana}\p{Katakana}]+$"#, options: .regularExpression)
          != nil)
    {
      return nil
    }
    let names = matches(
      #"(@?[\p{L}_][\p{L}\p{N}_!\p{M}]*)"#, source + "\n" + String(context.prefix(500_000)))
    let body = "\n" + indent + "    "
    let end = "\n" + indent + "end"
    var items: [Item] = [
      .snippet("function", "関数", "function ", "()" + body + end),
      .snippet("for", "ループ", "for ", " in " + body + end),
      .snippet("while", "ループ", "while ", body + end),
      .snippet("if", "条件分岐", "if ", body + end),
      .snippet("struct", "構造体", "struct ", body + end),
      .snippet("begin", "ブロック", "begin" + body, end),
    ]
    items += names.map { Item($0, "文書内") }
    items += julia.map { Item($0, "Julia") }
    return finish(prefix, items)
  }
}
