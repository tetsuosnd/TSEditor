import PDFKit
import SwiftUI

final class PDFTools: ObservableObject {
  // Retain the view per editor tab, including the scroll position when the pane is hidden.
  @MainActor lazy var view = SyncView()
  @Published var query = ""
  @Published private(set) var found: [PDFSelection] = []
  @Published private(set) var index = 0
  @Published private(set) var searched = false

  struct Bookmark {
    let label: String
    let destination: PDFDestination
  }

  static func bookmarks(_ pdf: PDFDocument) -> [Bookmark] {
    var list: [Bookmark] = []
    func add(_ parent: PDFOutline, _ depth: Int) {
      guard depth < 20 else { return }
      for i in 0..<parent.numberOfChildren {
        guard let node = parent.child(at: i) else { continue }
        if let dest = node.destination ?? (node.action as? PDFActionGoTo)?.destination {
          let label = String(repeating: "　", count: depth) + (node.label ?? "見出し")
          list.append(Bookmark(label: label, destination: dest))
        }
        add(node, depth + 1)
      }
    }
    if let root = pdf.outlineRoot { add(root, 0) }
    return list
  }

  @MainActor func resetSearch() {
    found = []
    index = 0
    searched = false
    view.clearSelection()
  }

  @MainActor func search(_ pdf: PDFDocument) {
    resetSearch()
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty else { return }
    found = pdf.findString(term, withOptions: [.caseInsensitive])
    searched = true
    move(0)
  }

  @MainActor func move(_ offset: Int) {
    guard !found.isEmpty else { return }
    index = (index + offset + found.count) % found.count
    let match = found[index]
    view.setCurrentSelection(match, animate: false)
    view.go(to: match)
  }

  @MainActor func zoom(_ increase: Bool) {
    view.autoScales = false
    if increase { view.zoomIn(nil) } else { view.zoomOut(nil) }
  }

  @MainActor func display(_ pdf: PDFDocument) {
    guard view.document !== pdf else { return }
    let old = view.document
    let anchor = view.currentDestination
    let pageNumber = (anchor?.page ?? view.currentPage).flatMap { old?.index(for: $0) } ?? 0
    let fit = old == nil || view.autoScales
    let scale = view.scaleFactor
    view.displayMode = .singlePageContinuous
    view.document = pdf
    view.autoScales = fit
    if !fit { view.scaleFactor = scale }
    guard let anchor, pdf.pageCount > 0,
      let page = pdf.page(at: min(pageNumber, pdf.pageCount - 1))
    else { return }
    view.layoutSubtreeIfNeeded()
    view.go(to: PDFDestination(page: page, at: anchor.point))
  }
}

struct PDFPane: View {
  @ObservedObject var doc: Document
  let pdf: PDFDocument
  @ObservedObject var tools: PDFTools

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 5) {
        Menu {
          let bookmarks = PDFTools.bookmarks(pdf)
          if bookmarks.isEmpty {
            ForEach(0..<pdf.pageCount, id: \.self) { i in
              Button("\(i+1) ページ") {
                if let page = pdf.page(at: i) { tools.view.go(to: page) }
              }
            }
          } else {
            ForEach(bookmarks.indices, id: \.self) { i in
              Button(bookmarks[i].label) { tools.view.go(to: bookmarks[i].destination) }
            }
          }
        } label: {
          Label("PDF 目次", systemImage: "list.bullet").labelStyle(.iconOnly)
        }.menuStyle(.borderlessButton).fixedSize().help("PDF の目次・ページ移動")
        TextField("PDF 内を検索", text: $tools.query)
          .textFieldStyle(.roundedBorder).onSubmit { tools.search(pdf) }
          .onChange(of: tools.query) { tools.resetSearch() }.frame(minWidth: 54)
        if tools.searched {
          Text(tools.found.isEmpty ? "0 件" : "\(tools.index+1)/\(tools.found.count)")
            .font(.caption.monospacedDigit()).fixedSize()
        }
        Group {
          Button {
            tools.move(-1)
          } label: {
            Image(systemName: "chevron.up")
          }.help("前の一致")
          Button {
            tools.move(1)
          } label: {
            Image(systemName: "chevron.down")
          }.help("次の一致")
        }.disabled(tools.found.isEmpty)
        Divider().frame(height: 16)
        Button {
          tools.zoom(false)
        } label: {
          Image(systemName: "minus.magnifyingglass")
        }.help("縮小")
        Button {
          tools.zoom(true)
        } label: {
          Image(systemName: "plus.magnifyingglass")
        }.help("拡大")
        Button {
          tools.view.autoScales = true
        } label: {
          Image(systemName: "arrow.up.left.and.arrow.down.right")
        }.help("自動調整")
      }.controlSize(.small).buttonStyle(.borderless).padding(7)
      Divider()
      Preview(pdf: pdf, doc: doc, hit: doc.syncTarget)
    }.onChange(of: ObjectIdentifier(pdf)) { tools.resetSearch() }
  }
}
