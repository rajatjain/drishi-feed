import DrishiAI
import SwiftUI
import Testing
import WebKit
@testable import DrishiFeed

@MainActor @Test func articleContextUsesOnlySavedContent() async throws {
    _ = NSApplication.shared
    let context = ArticleAIContext()
    let config = WKWebViewConfiguration()
    config.defaultWebpagePreferences.allowsContentJavaScript = false
    config.websiteDataStore = .nonPersistent()
    let view = WKWebView(frame: .zero, configuration: config)
    context.view = view
    view.loadHTMLString("""
        <article><p>One</p><p>Two</p><button>Copy</button>
        <details id="linked-feeds">Private footer</details></article><aside>Other</aside>
        """, baseURL: nil)
    let deadline = ContinuousClock.now + .seconds(10)
    while view.isLoading && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(30)) }
    let automatic = try await context.automaticSource(title: "Example", detail: "Full article")
    #expect(automatic.label == "Example")
    #expect(automatic.preview?.article == true)
    #expect(automatic.text == "One\nTwo")
    let article = try await context.source(selection: false)
    #expect(article.text == "One\nTwo")
    _ = try await view.callAsyncJavaScript("""
        const range = document.createRange();
        range.selectNodeContents(document.querySelector('p:nth-child(2)'));
        window.getSelection().addRange(range);
        return true;
        """, arguments: [:], in: nil, contentWorld: .defaultClient)
    let selected = try await context.automaticSource(title: "Example", detail: "Full article")
    #expect(selected.text == "Two")
    #expect(selected.preview == nil)
    let selection = try await context.source(selection: true)
    #expect(selection.locator == "3")
    #expect(selection.text == "Two")
}

@MainActor @Test func articleSelectionToolbar() async throws {
    _ = NSApplication.shared
    let context = ArticleAIContext()
    let style = BasketStyle(scheme: .light, accentName: BasketTokens.defaultPalette)
    var highlighted: String?
    var asked: Source?
    let page = ReaderPage(aiContext: context, articleID: "test",
        body: "<p style='padding-top:100px;text-align:center'>Before <span>selected words</span> after</p>",
        style: style, preferences: ReadingPreferences(font: "Georgia", size: 19, textAlignment: "left", lineHeight: 1.6, width: 65),
        linkedFeeds: [], subscribe: { _ in }, highlights: [], targetHighlight: nil, canHighlight: true,
        saveHighlight: { text, _ in highlighted = text }, showImage: { _, _ in }, restartReader: RestartReaderState())
        .overlay { ArticleSelectionTools(context: context, canHighlight: true) }
        .environment(\.basketInterfaceStyle, .liquidGlass)
        .environment(\.askAboutSelection, { asked = $0 })
        .frame(width: 520, height: 260)
    let window = NSWindow(contentViewController: NSHostingController(rootView: page))
    window.isReleasedWhenClosed = false
    defer { window.close() }
    window.makeKeyAndOrderFront(nil)

    func waitFor(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !condition() && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(30)) }
        try #require(condition())
    }
    try await waitFor { context.view?.isLoading == false && context.view?.url != nil }
    let web = try #require(context.view)
    for ask in [true, false] {
        _ = try await web.callAsyncJavaScript("""
            window.getSelection().selectAllChildren(document.querySelector('span'));
            """, arguments: [:], in: nil, contentWorld: .defaultClient)
        try await waitFor { context.selectionBounds != nil }
        let rect = try #require(context.selectionBounds)
        window.contentView?.layoutSubtreeIfNeeded()
        let point = web.convert(CGPoint(x: rect.midX + (ask ? 44 : -44), y: rect.minY - 27), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let click = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            window.sendEvent(click)
        }
        try await waitFor { context.selectionBounds == nil }
        if ask {
            #expect(asked?.text == "selected words")
            #expect(asked?.locator == "7")
            #expect(highlighted == nil)
        } else {
            #expect(highlighted == "selected words")
        }
    }
}

@MainActor @Test func selectionToolbarFitsReaderWidths() {
    _ = NSApplication.shared
    for palette in BasketTokens.palettes {
        for scheme in [ColorScheme.light, .dark] {
            let style = BasketStyle(scheme: scheme, accentName: palette.id)
            for width: CGFloat in [160, 480] {
                let view = SelectionOverlay(selection: CGRect(x: 2, y: 5, width: 50, height: 16),
                                            marks: [.highlight, .underline], mark: { _ in }) {
                    Source(label: "Selection", locator: "1", text: "Test")
                }
                .environment(\.basketStyle, style)
                .environment(\.basketInterfaceStyle, width == 160 ? .classic : .liquidGlass)
                .environment(\.colorScheme, scheme)
                let host = NSHostingView(rootView: view)
                host.frame = CGRect(x: 0, y: 0, width: width, height: 180)
                host.layoutSubtreeIfNeeded()
                #expect(host.fittingSize.width <= width)
            }
        }
    }
}
