import SwiftUI
import DrishiAI
import DrishiAIUI
import WebKit

struct EPUBReader: View {
    @BasketState private var askingAI = false
    @Environment(BasketStore.self) private var store
    @Environment(\.basketStyle) private var style
    let article: Article
    let highlight: Highlight?
    let isFocused: Bool
    let focus: () -> Void
    let perform: (ArticleAction) -> Void
    let delete: () -> Void
    let leave: () -> Void

    @BasketState private var reader = EPUBController()
    @BasketState private var rail = true
    @BasketState private var finding = false
    @BasketState private var editingTags = false
    @BasketState private var saving = false
    @BasketState private var query = ""
    @BasketState private var appearanceOpen = false
    @BasketState private var locationOpen = false
    @AppStorage("epubFontFamily") private var font = "publisher"
    @AppStorage("epubAlignment") private var alignment = "publisher"
    @AppStorage("epubFitPage") private var fitPage = false
    @AppStorage("epubFontSize") private var fontSize = 19

    private var appearanceSettings: [String: String] {
        ["text": style.css(BasketTokens.text), "background": style.css(style.readingSurface), "size": String(fontSize),
         "font": EPUBAppearance.supportedFont(font), "alignment": alignment]
    }
    private var marks: [Highlight] {
        (store.library.highlights ?? [:]).values.filter {
            $0.article_id == article.id && $0.anchor.kind == "epub" && $0.anchor.document_revision == reader.revision
        }.sorted { $0.id < $1.id }
    }
    private var annotations: [[String: String]] {
        marks.compactMap { mark in mark.anchor.cfi.map { ["cfi": $0, "style": mark.style.rawValue, "color": mark.color] } }
    }

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack { heading; Spacer(); navigation; Spacer(); actions }
                VStack(spacing: 2) { HStack { heading; Spacer(); actions }; navigation }
            }
            .padding(.horizontal, BasketTokens.spacing).padding(.vertical, 3)
            .frame(minHeight: LibraryWindowChrome.headerHeight)
            .libraryToolbarBackground()
            Divider()
            if article.fileMetadata?.deletion_pending == true {
                BasketEmpty(title: "Deleting document…", icon: "trash")
            } else {
                HStack(spacing: 0) {
                    if rail && !isFocused && !reader.chapters.isEmpty {
                        chapters
                        Divider()
                    }
                    VStack(spacing: 0) {
                        canvas
                        if !reader.chapters.isEmpty && reader.loadError == nil {
                            Divider()
                            progressFooter
                        }
                    }
                }
                .modifier(FeedAI(presented: $askingAI, article: article, automatic: { [reader, title = article.title] in
                    if reader.selection != nil { return try reader.selectionSource() }
                    return try await reader.visiblePage(title: title)
                }, position: reader.pageKey, hasSelection: reader.selection != nil, options: [
                    AIContextOption("Current Section", icon: "book") { [reader] in
                        try await reader.sectionSource()
                    },
                    AIContextOption("Selected Text", icon: "text.cursor") { [reader] in
                        try reader.selectionSource()
                    }
                ], jump: { [reader, $askingAI] locator in
                    $askingAI.wrappedValue = false
                    reader.call("jump", locator)
                }))
            }
            if let error = reader.actionError { Text(error).foregroundStyle(.red).padding(4) }
        }
        .task(id: reader.shellReady) { if reader.shellReady { await open() } }
        .onAppear { font = EPUBAppearance.supportedFont(font) }
        .onDisappear { reader.flushPosition() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in reader.flushPosition() }
        .onChange(of: fitPage) {
            if !reader.chapters.isEmpty { reader.call("setFitPage", fitPage) }
        }
        .onChange(of: appearanceSettings) { if reader.revision != nil { reader.call("theme", appearanceSettings) } }
        .onChange(of: marks.map(\.id)) { if !reader.chapters.isEmpty { reader.call("showMarks", annotations) } }
        .onChange(of: highlight?.id) {
            if let mark = highlight, mark.anchor.document_revision == reader.revision, let cfi = mark.anchor.cfi {
                reader.call("jump", cfi)
            }
        }
        .task(id: query) {
            guard finding else { return }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            reader.call("findText", query)
        }
        .background {
            ReaderEscapeShortcut(escape: escape, turnPage: canTurnWithKeys ? { reader.call("turn", $0) } : nil)
        }
        .onExitCommand(perform: escape)
        .popover(isPresented: $editingTags) {
            LibraryTagEditor(tags: article.tags) { store.change(Mutation(articleID: article.id, tags: $0)) }
        }
    }

    private var canTurnWithKeys: Bool {
        !reader.chapters.isEmpty && reader.loadError == nil && !finding && !editingTags && !appearanceOpen && !locationOpen
    }

    private var canvas: some View {
        EPUBCanvas(reader: reader, scheme: style.scheme)
            .overlay {
                SelectionOverlay(selection: reader.selection?.rect, marks: canMark ? [.highlight, .underline] : [], mark: save) {
                    let source = try reader.selectionSource()
                    reader.call("clearSelection")
                    return source
                }
            }
            .overlay {
                if let problem = reader.loadError {
                    ContentUnavailableView {
                        Label("Couldn’t open EPUB", systemImage: "doc.richtext")
                    } description: { Text(problem) } actions: {
                        Button("Retry") { reader = EPUBController() }
                    }.background(style.color(style.readingSurface))
                } else if reader.chapters.isEmpty {
                    ProgressView("Opening EPUB…").allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if finding {
                    PDFFindPanel(placeholder: "Find in EPUB", query: $query, focusRequest: 0,
                                 status: reader.matchStatus, canNavigate: reader.matchCount > 0,
                                 submit: { reader.call("stepMatch", 1) }, step: { reader.call("stepMatch", $0) },
                                 close: closeFind).padding(8)
                }
            }
            .id(ObjectIdentifier(reader))
    }

    private var progressFooter: some View {
        HStack(spacing: 8) {
            if fitPage && reader.displayTotal > 0 {
                Text("Page \(reader.displayPage) of \(reader.displayTotal) in \(reader.chapterPages ? "chapter" : "section")")
            }
            Spacer(minLength: 2)
            if reader.totalLocations > 0 {
                Button("Location \(reader.location) of \(reader.totalLocations)") { locationOpen = true }
                    .buttonStyle(.plain).help("Go to location")
                    .popover(isPresented: $locationOpen) {
                        EPUBLocationEntry(current: reader.location, total: reader.totalLocations) { number in
                            locationOpen = false
                            reader.call("goLocation", number)
                        }
                    }
            } else if reader.locationsPending {
                Text("Preparing locations…")
            }
            Text(reader.progress, format: .percent.precision(.fractionLength(0)))
                .accessibilityLabel("Book progress")
                .accessibilityValue(reader.progress.formatted(.percent.precision(.fractionLength(0))))
        }
        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        .padding(.horizontal, 10).padding(.vertical, 4)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(article.title).font(.headline).lineLimit(1).help(article.title)
            if !article.tags.isEmpty { TagLabel(tag: article.tags.joined(separator: " · ")).lineLimit(1) }
        }
    }

    private var navigation: some View {
        HStack(spacing: 4) {
            if !isFocused {
                PDFToolbarButton(title: "Chapters", icon: "sidebar.left", active: rail) { rail.toggle() }
            }
            PDFToolbarButton(title: "Previous page", icon: "chevron.left") { reader.call("turn", -1) }
            Menu(reader.chapters.isEmpty ? "Chapters" : "Chapter \(reader.chapter + 1) of \(reader.chapters.count)") {
                ForEach(reader.chapters.indices, id: \.self) { i in
                    Button(reader.chapters[i]) { reader.call("goChapter", i) }
                }
            }.fixedSize()
            PDFToolbarButton(title: "Next page", icon: "chevron.right") { reader.call("turn", 1) }
            PDFToolbarButton(title: "Fit to Page", icon: "arrow.up.left.and.arrow.down.right",
                             active: fitPage) { fitPage.toggle() }
                .accessibilityValue(fitPage ? "On" : "Off")
            Button("Aa") { appearanceOpen.toggle() }
                .buttonStyle(ReaderToolbarButtonStyle(active: appearanceOpen))
                .accessibilityLabel("Reading appearance")
                .disabled(reader.fixedLayout)
                .help(reader.fixedLayout ? "This EPUB has a fixed layout" : "Reading appearance")
                .popover(isPresented: $appearanceOpen) {
                    EPUBAppearance(font: $font, size: $fontSize, alignment: $alignment)
                }
        }.disabled(reader.chapters.isEmpty)
    }

    private var actions: some View {
        HStack(spacing: 3) {
            PDFToolbarButton(title: "Ask AI", icon: "sparkles", active: askingAI) { askingAI.toggle() }
            PDFToolbarButton(title: "Find in EPUB", icon: "magnifyingglass", active: finding) { if finding { closeFind() } else { finding = true } }
                .keyboardShortcut("f").disabled(reader.chapters.isEmpty)
            DocumentMenu(article: article, editTags: { editingTags = true }, perform: perform, delete: delete)
            PDFToolbarButton(title: isFocused ? "Exit Focus Mode" : "Enter Focus Mode",
                             icon: isFocused ? "arrow.down.right.and.arrow.up.left" : "viewfinder", action: focus)
        }
    }

    private var chapters: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    Text("Chapters").font(.headline).padding(8)
                    ForEach(reader.chapters.indices, id: \.self) { index in
                        Button {
                            reader.call("goChapter", index)
                        } label: {
                            Text(reader.chapters[index]).multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(6)
                                .background(index == reader.chapter ? style.selection : .clear, in: .rect(cornerRadius: 5))
                                .foregroundStyle(index == reader.chapter ? style.selectionText : style.color(BasketTokens.text))
                        }.buttonStyle(.plain).id(index)
                    }
                }.padding(4)
            }.onChange(of: reader.chapter, initial: true) { proxy.scrollTo(reader.chapter) }
        }.frame(width: 165).background(style.color(style.palette.sidebar))
    }

    private func open() async {
        let scope = store.updateScope
        let controller = reader
        do {
            let (data, revision) = try await store.downloadDocument(article)
            guard scope == store.updateScope, reader === controller else { return }
            reader.revision = revision
            reader.onPosition = { [weak store, id = article.id] position in
                store?.rememberPosition(position, articleID: id, scope: scope)
            }
            let saved = store.readingPosition(for: article)
            let initial = highlight?.anchor.document_revision == revision ? highlight?.anchor.cfi : nil
            let start = initial ?? (saved?.document_revision == revision ? saved?.cfi : nil)
            let encoded = await Task.detached(priority: .userInitiated) { data.base64EncodedString() }.value
            try Task.checkCancellation()
            guard scope == store.updateScope, reader === controller else { return }
            try await controller.run("loadPublication", [encoded, start as Any? ?? NSNull(), appearanceSettings, annotations, fitPage])
        } catch {
            if !Task.isCancelled {
                let details = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
                controller.loadError = details ?? error.localizedDescription
            }
        }
    }
    private var canMark: Bool { store.canUseAPI && article.location != "trash" && !saving }
    private func save(_ mark: Highlight.Mark) {
        guard canMark, let selection = reader.selection, let revision = reader.revision else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await store.saveHighlight(article: article, mark: mark, quote: selection.quote,
                                              anchor: .init(kind: "epub", cfi: selection.cfi, document_revision: revision))
                reader.call("clearSelection")
            } catch { reader.actionError = error.localizedDescription }
        }
    }
    private func closeFind() {
        finding = false
        query = ""
        reader.call("clearFind")
    }
    private func escape() {
        if appearanceOpen { appearanceOpen = false }
        else if locationOpen { locationOpen = false }
        else if finding { closeFind() } else if reader.selection != nil { reader.call("clearSelection") } else { leave() }
    }
}

@MainActor @Observable
private final class EPUBController: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    struct Selection { let cfi, quote: String; let rect: CGRect }
    weak var webView: WKWebView?
    var revision: String?
    var shellReady = false
    var chapters: [String] = []
    var chapter = 0
    var progress = 0.0
    var location = 0
    var totalLocations = 0
    var pageKey = ""
    var displayPage = 0
    var displayTotal = 0
    var chapterPages = true
    var locationsPending = true
    var fixedLayout = false
    var selection: Selection?
    var matchCount = 0
    var matchStatus = ""
    var loadError: String?
    var actionError: String?
    var onPosition: ((ReadingPosition) -> Void)?

    private var pendingPosition: ReadingPosition?
    private var positionTask: Task<Void, Never>?

    private func queuePosition(_ position: ReadingPosition) {
        pendingPosition = position
        positionTask?.cancel()
        positionTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(750)) } catch { return }
            self?.flushPosition()
        }
    }

    func flushPosition() {
        positionTask?.cancel()
        positionTask = nil
        if let pendingPosition { onPosition?(pendingPosition) }
        pendingPosition = nil
    }

    func selectionSource() throws -> Source {
        guard let selection else { throw AIError("Select text in the book first.") }
        return Source(label: "Selected text", locator: selection.cfi, text: selection.quote)
    }

    func visiblePage(title: String) async throws -> Source {
        let number = chapter + 1
        let paged = chapterPages && displayPage > 0 && displayTotal > 0
        let location = paged ? "Ch. \(number) · p. \(displayPage)" : "Ch. \(number) · \(Int(progress * 100))%"
        let detail = paged ? "Chapter \(number) · Page \(displayPage) of \(displayTotal)" : "Chapter \(number) · Visible page"
        return try await AIPageContext.epubPage(in: webView, title: title, location: location, detail: detail)
    }

    func sectionSource() async throws -> Source {
        guard let webView, let section = try await webView.callAsyncJavaScript(
            "return currentAISection()", arguments: [:], in: nil, contentWorld: .page
        ) as? [String: String], let text = section["text"], !text.isEmpty, let cfi = section["cfi"] else {
            throw AIError("Open a section with readable text first.")
        }
        return Source(label: "Book section", locator: cfi, text: text)
    }

    func run(_ function: String, _ arguments: [Any]) async throws {
        guard let webView else { throw CancellationError() }
        _ = try await webView.callAsyncJavaScript("await window[name](...args); return null", arguments: ["name":function, "args":arguments], in: nil, contentWorld: .page)
    }
    func call(_ function: String, _ arguments: Any...) {
        Task {
            do { try await run(function, arguments); actionError = nil }
            catch { actionError = error.localizedDescription }
        }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let data = message.body as? [String: Any] else { return }
        switch data["type"] as? String {
        case "ready":
            chapters = data["chapters"] as? [String] ?? []
            fixedLayout = data["fixedLayout"] as? Bool ?? false
        case "position":
            guard let revision, let cfi = data["cfi"] as? String, let page = data["page"] as? Int,
                  let value = data["progress"] as? Double, value.isFinite else { return }
            progress = min(1, max(0, value))
            chapter = data["chapter"] as? Int ?? 0
            location = data["location"] as? Int ?? 0
            totalLocations = data["total"] as? Int ?? 0
            locationsPending = data["locationsPending"] as? Bool ?? false
            displayPage = data["displayPage"] as? Int ?? 0
            displayTotal = data["displayTotal"] as? Int ?? 0
            chapterPages = data["chapterPages"] as? Bool ?? true
            pageKey = "\(cfi)-\(displayPage)-\(displayTotal)"
            queuePosition(.init(cfi: cfi, page: page, offset: progress, document_revision: revision,
                              updated_at: Int(Date().timeIntervalSince1970 * 1000)))
        case "selection":
            if let cfi = data["cfi"] as? String, let quote = data["quote"] as? String, !quote.isEmpty,
               let x = data["x"] as? Double, let y = data["y"] as? Double,
               let w = data["width"] as? Double, let h = data["height"] as? Double {
                selection = Selection(cfi: cfi, quote: quote, rect: CGRect(x: x, y: y, width: w, height: h))
            } else { selection = nil }
        case "matches":
            matchCount = data["count"] as? Int ?? 0
            matchStatus = matchCount == 0 ? "No matches" : "\(data["index"] as? Int ?? 1) of \(matchCount)"
        case "error": loadError = data["message"] as? String
        default: break
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { shellReady = true }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { loadError = "The book reader closed unexpectedly." }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        let url = action.request.url
        let shell = action.targetFrame?.isMainFrame == true && url == EPUBCanvas.shell
        let chapter = action.targetFrame?.isMainFrame == false && url?.scheme == "about"
        return shell || chapter ? .allow : .cancel
    }
}

private struct EPUBCanvas: NSViewRepresentable {
    let reader: EPUBController
    let scheme: ColorScheme
    static var shell: URL {
        let bundle = Bundle.main.url(forResource: "reader", withExtension: "html", subdirectory: "EPUB")
        return bundle ?? Bundle.module.url(forResource: "reader", withExtension: "html", subdirectory: "EPUB")!
    }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(reader, name: "reader")
        let view = WKWebView(frame: .zero, configuration: config)
        reader.webView = view
        view.navigationDelegate = reader
        view.loadFileURL(Self.shell, allowingReadAccessTo: Self.shell.deletingLastPathComponent())
        return view
    }
    func updateNSView(_ nsView: WKWebView, context: Context) {
        nsView.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
    }
    static func dismantleNSView(_ view: WKWebView, coordinator: ()) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "reader")
        view.navigationDelegate = nil
        view.stopLoading()
    }
}
