import DrishiAI
import DrishiAIUI
import SwiftUI
import WebKit

/// Keep the reader mounted while opening the side panel so its selection survives.
struct FeedAI: ViewModifier {
    @Environment(BasketStore.self) private var store
    @Binding var presented: Bool
    let article: Article
    var canSave: () -> Bool = { true }
    var pages: AIPageContext?
    let options: [AIContextOption]
    var jump: (String) -> Void = { _ in }
    @BasketState private var chat: AIChat?

    func body(content: Content) -> some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < 680
            let width = compact ? proxy.size.width : min(400, proxy.size.width * 0.45)
            ZStack(alignment: .trailing) {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.trailing, presented && !compact ? width : 0)
                    .accessibilityHidden(presented && compact)
                if presented, let chat {
                    AISidebar(chat: chat) { presented = false }
                        .frame(width: width)
                        .background(.background)
                }
            }
        }
        .onChange(of: presented, initial: true) {
            guard presented, chat == nil else { return }
            let directory = store.aiDirectory
            chat = AIChat(directory: directory ?? .temporaryDirectory,
                          key: "\(store.library.libraryID ?? "")/\(article.id)",
                          canSave: { [canSave] in directory != nil && canSave() },
                          pages: pages, options: options, jump: jump)
        }
        .onDisappear { chat?.stop() }
    }
}

@MainActor final class ArticleAIContext {
    weak var view: WKWebView?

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

    func source(selection: Bool) async throws -> Source {
        guard let view else { throw AIError("Open a saved article in Reader mode first.") }
        let script = """
            const article = document.querySelector('article');
            if (!article) return '';
            const footer = document.getElementById('linked-feeds');
            const range = document.createRange();
            range.selectNodeContents(article);
            if (footer && article.contains(footer)) range.setEndBefore(footer);
            if (!selection) {
                const copy = range.cloneContents();
                copy.querySelectorAll('button, script, style, [hidden]').forEach(el => el.remove());
                copy.querySelectorAll('p, li, br, div, h1, h2, h3, h4, pre').forEach(el => el.after('\\n'));
                return { text: copy.textContent.trim(), locator: "0" };
            }
            const selected = window.getSelection();
            if (!selected.rangeCount || selected.isCollapsed) return '';
            const part = selected.getRangeAt(0);
            if (!range.isPointInRange(part.startContainer, part.startOffset) ||
                !range.isPointInRange(part.endContainer, part.endOffset)) return null;
            range.setEnd(part.startContainer, part.startOffset);
            return { text: selected.toString().trim(), locator: String(range.toString().length) };
            """
        let result = try await view.callAsyncJavaScript(script, arguments: ["selection": selection],
                                                       in: nil, contentWorld: .defaultClient)
        guard let source = result as? [String: String], let text = source["text"], !text.isEmpty,
              let locator = source["locator"] else {
            throw AIError(selection ? "Select text in the saved article first." : "No saved article text is available.")
        }
        return Source(label: selection ? "Selected text" : "Saved article", locator: locator, text: text)
    }
}
