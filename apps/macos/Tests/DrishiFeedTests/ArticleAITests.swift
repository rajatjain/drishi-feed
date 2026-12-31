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
    let article = try await context.source(selection: false)
    #expect(article.text == "One\nTwo")
    _ = try await view.callAsyncJavaScript("""
        const range = document.createRange();
        range.selectNodeContents(document.querySelector('p:nth-child(2)'));
        window.getSelection().addRange(range);
        return true;
        """, arguments: [:], in: nil, contentWorld: .defaultClient)
    let selection = try await context.source(selection: true)
    #expect(selection.locator == "3")
    #expect(selection.text == "Two")
}
