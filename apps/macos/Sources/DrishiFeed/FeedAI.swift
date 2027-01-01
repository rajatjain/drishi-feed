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
        FeedAISplit(presented: presented && chat != nil) {
            content
        } sidebar: {
            if let chat {
                AISidebar(chat: chat) { presented = false }.modifier(FeedAIStyle(sidebar: true))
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

struct FeedAISplit<Content: View, Sidebar: View>: View {
    let presented: Bool
    @ViewBuilder let content: () -> Content
    @ViewBuilder let sidebar: () -> Sidebar
    @AppStorage(AISidebarDivider.preferenceKey) private var preferredWidth = 0.0

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < 680
            let limits = AISidebarDivider.limits(for: proxy.size.width)
            let preferred = preferredWidth > 0 ? preferredWidth : min(400, proxy.size.width * 0.45)
            let width = compact ? proxy.size.width : min(limits.upperBound, max(limits.lowerBound, preferred))
            ZStack(alignment: .trailing) {
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.trailing, presented && !compact ? width : 0)
                    .accessibilityHidden(presented && compact)
                if presented {
                    sidebar()
                        .frame(width: width)
                    if !compact {
                        FeedAIDivider(width: width, available: proxy.size.width, preferredWidth: $preferredWidth)
                            .frame(width: AISidebarDivider.hitWidth, height: proxy.size.height)
                            .padding(.trailing, width - AISidebarDivider.hitWidth / 2)
                    }
                }
            }
        }
    }
}

private struct FeedAIDivider: NSViewRepresentable {
    let width: CGFloat
    let available: CGFloat
    @Binding var preferredWidth: Double

    func makeNSView(context: Context) -> AISidebarDivider { AISidebarDivider(frame: .zero) }

    func updateNSView(_ divider: AISidebarDivider, context: Context) {
        divider.dimensions = { (width, available) }
        divider.resize = { preferredWidth = $0 }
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
