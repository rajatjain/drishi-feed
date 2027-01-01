import DrishiAI
import DrishiAIUI
import SwiftUI
import WebKit

private struct AskAboutSelectionKey: EnvironmentKey {
    static let defaultValue: @MainActor (Source) -> Void = { _ in }
}

extension EnvironmentValues {
    var askAboutSelection: @MainActor (Source) -> Void {
        get { self[AskAboutSelectionKey.self] }
        set { self[AskAboutSelectionKey.self] = newValue }
    }
}

/// Keep the reader mounted while opening the side panel so its selection survives.
struct FeedAI: ViewModifier {
    @Environment(BasketStore.self) private var store
    @Binding var presented: Bool
    let article: Article
    var canSave: () -> Bool = { true }
    var pages: AIPageContext?
    let automatic: AIChat.AutomaticSource
    let position: String
    let hasSelection: Bool
    let options: [AIContextOption]
    var jump: (String) -> Void = { _ in }
    @BasketState private var chat: AIChat?

    func body(content: Content) -> some View {
        FeedAISplit(presented: presented && chat != nil) {
            content.environment(\.askAboutSelection) { source in
                session().attach(source)
                presented = true
            }
        } sidebar: {
            if let chat {
                AISidebar(chat: chat) { presented = false }.modifier(FeedAIStyle(sidebar: true))
            }
        }
        .onChange(of: presented, initial: true) {
            if presented { session().refreshContext(checkSelection: hasSelection) }
        }
        .onChange(of: position) {
            if presented { chat?.refreshContext() }
        }
        .onDisappear { chat?.stop() }
    }

    private func session() -> AIChat {
        if let chat { return chat }
        let directory = store.aiDirectory
        let session = AIChat(directory: directory ?? .temporaryDirectory,
                             key: "\(store.library.libraryID ?? "")/\(article.id)",
                             canSave: { [canSave] in directory != nil && canSave() },
                             pages: pages, options: options, automatic: automatic, jump: jump)
        chat = session
        return session
    }
}

struct FeedAIStyle: ViewModifier {
    var sidebar = false
    @Environment(\.basketStyle) private var style
    @Environment(\.usesBasketGlass) private var glass

    func body(content: Content) -> some View {
        content.aiTheme(accent: style.accent, surface: style.color(style.palette.surface), glass: glass)
            .background {
                if sidebar {
                    Color.clear.basketChrome(.sidebar, fallback: style.color(style.palette.sidebar))
                }
            }
    }
}

typealias FeedAISplit = AISidebarSplit

@MainActor @Observable final class ArticleAIContext {
    var selectionBounds: CGRect?
    var revision = 0
    @ObservationIgnored weak var view: WKWebView?

    func highlightSelection() {
        view?.callAsyncJavaScript("window.drishiHighlightSelection?.()", arguments: [:],
                                  in: nil, in: .defaultClient, completionHandler: nil)
    }

    func clearSelection() {
        view?.callAsyncJavaScript("window.getSelection().removeAllRanges()", arguments: [:],
                                  in: nil, in: .defaultClient, completionHandler: nil)
    }

    func jump(_ locator: String) {
        guard let offset = Int(locator), offset >= 0 else { return }
        view?.callAsyncJavaScript(ArticleSelection.textIndex + """
            const start = nodes.find(entry => offset < entry.end);
            if (!start) return;
            const range = document.createRange();
            range.setStart(start.node, offset - start.start);
            range.collapse(true);
            window.scrollBy(0, range.getBoundingClientRect().top - 90);
            """, arguments: ["offset": offset], in: nil, in: .defaultClient, completionHandler: nil)
    }

    func automaticSource(title: String, detail: String) async throws -> Source {
        let source = try await source(selection: false, preferSelection: true)
        if source.label == "Selected text" { return source }
        return source.titled(.init(title: title, detail: detail, symbol: "newspaper", article: true))
    }

    func source(selection: Bool, preferSelection: Bool = false) async throws -> Source {
        guard let view else { throw AIError("Open a saved article in Reader mode first.") }
        let script = """
            const article = document.querySelector('article');
            if (!article) return '';
            const footer = document.getElementById('linked-feeds');
            const range = document.createRange();
            range.selectNodeContents(article);
            if (footer && article.contains(footer)) range.setEndBefore(footer);
            const selected = window.getSelection();
            const useSelection = selection || (preferSelection && selected.rangeCount && !selected.isCollapsed);
            if (!useSelection) {
                const copy = range.cloneContents();
                copy.querySelectorAll('button, script, style, [hidden]').forEach(el => el.remove());
                copy.querySelectorAll('p, li, br, div, h1, h2, h3, h4, pre').forEach(el => el.after('\\n'));
                return { text: copy.textContent.trim(), locator: "0" };
            }
            if (!selected.rangeCount || selected.isCollapsed) return '';
            const part = selected.getRangeAt(0);
            if (!range.isPointInRange(part.startContainer, part.startOffset) ||
                !range.isPointInRange(part.endContainer, part.endOffset)) return null;
            range.setEnd(part.startContainer, part.startOffset);
            return { selected: "yes", text: selected.toString().trim(), locator: String(range.toString().length) };
            """
        let result = try await view.callAsyncJavaScript(script, arguments: ["selection": selection, "preferSelection": preferSelection],
                                                       in: nil, contentWorld: .defaultClient)
        guard let source = result as? [String: String], let text = source["text"], !text.isEmpty,
              let locator = source["locator"] else {
            throw AIError(selection ? "Select text in the saved article first." : "No saved article text is available.")
        }
        return Source(label: source["selected"] != nil ? "Selected text" : "Saved article", locator: locator, text: text)
    }
}
