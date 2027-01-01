import SwiftUI
import Testing
@testable import DrishiFeed

@Test func readingModes() {
    func pick(_ minutes: Int?, tech: Bool) -> ReadingPick {
        ReadingPick(id: "article", score: 8.5, reason: "Relevant", detail: "Original", tech: tech, minutes: minutes)
    }
    #expect(ReadingMode.quick.includes(pick(5, tech: false)))
    #expect(!ReadingMode.quick.includes(pick(6, tech: true)))
    #expect(!ReadingMode.quick.includes(pick(nil, tech: true)))
    #expect(ReadingMode.tech.includes(pick(nil, tech: true)))
    #expect(!ReadingMode.tech.includes(pick(1, tech: false)))
    #expect(ReadingMode.top.includes(pick(nil, tech: false)))
}

@MainActor @Test func readingPreferencesLayout() throws {
    _ = NSApplication.shared
    let model = ForYouModel()
    let store = BasketStore()
    let pick = ReadingPick(id: "article", score: 8.5, reason: "Practical examples", detail: "Original", tech: true, minutes: 4)
    model.queue = ReadingQueue(text: "Learn Rust", status: "ready", updated: 1, picks: [pick])
    model.edit()
    #expect(model.draft == "Learn Rust")
    model.draft = "  "
    #expect(model.trimmed.isEmpty)
    #expect(model.queue?.text == "Learn Rust")
    for palette in BasketTokens.palettes {
        for scheme in [ColorScheme.light, .dark] {
            let style = BasketStyle(scheme: scheme, accentName: palette.id)
            let explanation = PickExplanation(pick: pick).frame(width: 230)
                .environment(\.basketStyle, style).environment(\.colorScheme, scheme)
            let height = NSHostingView(rootView: explanation).fittingSize.height
            #expect(height > 0 && height <= 32)
            let view = HStack(spacing: 0) {
                ForYouShelf(model: model, selection: .constant([]), leadingInset: 0).frame(width: 230)
                ReadingProfileEditor(model: model).frame(width: 350)
                PickExplanation(pick: pick).frame(width: 350)
            }.frame(height: 600).environment(store).environment(\.basketStyle, style).environment(\.colorScheme, scheme)
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: 930, height: 600)
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.width <= 930)
        }
    }
}

@MainActor @Test func readingShelfWidths() throws {
    _ = NSApplication.shared
    let store = BasketStore()
    for width: CGFloat in [230, 285, 380] {
        for configured in [false, true] {
            let model = ForYouModel()
            model.queue = ReadingQueue(text: configured ? "Science" : "", status: configured ? "running" : "inactive",
                                       updated: Date.now.timeIntervalSince1970, picks: [],
                                       progress: configured ? RankingProgress(completed: 24, total: 87, waiting: false) : nil)
            let view = ForYouShelf(model: model, selection: .constant([]), leadingInset: 0)
                .environment(store).frame(width: width, height: 440).background(.background)
            let host = NSHostingView(rootView: view)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 440),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.width <= width)
            if let path = ProcessInfo.processInfo.environment["DRISHI_SHELF_PREVIEW"] {
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let png = try #require(bitmap.representation(using: .png, properties: [:]))
                try png.write(to: URL(fileURLWithPath: path + "-\(Int(width))-\(configured).png"))
            }
        }
    }
}

@MainActor @Test func selectedPickSurvivesAutoReadAndQueueRefresh() {
    let model = ForYouModel()
    let pick = ReadingPick(id: "a", score: 9, reason: "Relevant", detail: "Original", tech: true, minutes: 4)
    var article = Article(id: pick.id, url: "https://example.org/a", title: "Example", author: "",
                          published_at: nil, created_at: 1, saved_at: nil, read: false, starred: false,
                          location: "inbox", trash_origin: nil, tags: [], feed_ids: ["feed"], excerpt: "",
                          content_status: "ready", content_error: nil, body_bytes: 0, extractor: nil,
                          word_count: nil, body_html: nil, document_type: "article", pdf: nil)
    func rows(_ selection: Set<String>) -> [String] {
        model.rankedIDs(including: selection).filter {
            $0 == article.id && article.matchesReadFilter("Unread", selection: selection)
        }
    }
    for mode in ReadingMode.allCases {
        model.mode = mode
        article.read = false
        model.queue = ReadingQueue(text: "Science", status: "ready", updated: 1, picks: [pick])
        #expect(rows([]) == [article.id])
        let selection: Set<String> = [article.id]
        model.selectedPicks = selection.compactMap(model.pick)
        article.read = true
        #expect(rows(selection) == [article.id])
        #expect(rows([]).isEmpty)
        model.queue = ReadingQueue(text: "Science", status: "ready", updated: 2, picks: [])
        #expect(rows(selection) == [article.id])
        #expect(model.pick(article.id)?.reason == pick.reason)
        #expect(rows([]).isEmpty)
        model.selectedPicks = []
        #expect(model.pick(article.id) == nil)
    }
}

@MainActor @Test func forYouUpdateHandoffKeepsSelectionBeforeQueueLoads() throws {
    let pick = ReadingPick(id: "a", score: 9, reason: "Relevant", detail: "Original", tech: true, minutes: 4)
    let snapshot = RestartSnapshot(origin: URL(fileURLWithPath: "/"), accountID: "reader", libraryID: "library",
                                   shelf: .forYou, selection: [pick.id], highlightID: nil, listTopID: pick.id,
                                   readStatus: "Unread", documentType: "All", source: "All", highlights: .init(),
                                   listLimit: 100, columns: .all, readerFocused: false,
                                   showSubscriptions: true, showSaved: true,
                                   reader: .article(id: pick.id, position: .init(scrollY: 500, anchor: nil)),
                                   readingMode: .quick, selectedPicks: [pick])
    let token = UUID()
    try RestartHandoff.save(snapshot, token: token)
    defer { RestartHandoff.discard(token) }
    #expect(RestartHandoff.take(arguments: []) == nil)
    let arguments = [RestartHandoff.argument, token.uuidString]
    let restored = try #require(RestartHandoff.take(arguments: arguments))
    #expect(RestartHandoff.take(arguments: arguments) == nil)
    #expect(restored.shelf == .forYou)
    #expect(restored.readingMode == .quick)
    #expect(restored.reader?.id == pick.id)
    let model = ForYouModel()
    #expect(model.rankedIDs(including: restored.selection) == [pick.id])
    model.selectedPicks = restored.selectedPicks ?? []
    #expect(model.pick(pick.id)?.score == pick.score)
    #expect(model.rankedIDs(including: restored.selection) == [pick.id])
    #expect(model.rankedIDs(including: []).isEmpty)
}
