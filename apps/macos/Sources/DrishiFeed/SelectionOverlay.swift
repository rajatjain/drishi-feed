import DrishiAI
import SwiftUI

struct SelectionOverlay: View {
    @Environment(\.askAboutSelection) private var ask
    @Environment(\.basketStyle) private var style
    @BasketState private var failure: String?

    let selection: CGRect?
    var matches: [CGRect] = []
    let marks: [Highlight.Mark]
    let mark: (Highlight.Mark) -> Void
    let source: @MainActor () async throws -> Source
    @BasketState private var toolbarSize = CGSize(width: 160, height: 38)

    private func action(_ title: String, icon: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 8).frame(height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
    }

    private var toolbar: some View {
        HStack(spacing: 3) {
            ForEach(marks, id: \.self) { tool in
                action(tool.label, icon: tool.icon) { mark(tool) }
                Divider().frame(height: 15)
            }
            action("Ask AI", icon: "sparkles") {
                Task {
                    do { ask(try await source()) }
                    catch { failure = error.localizedDescription }
                }
            }
        }
        .padding(4)
        .fixedSize()
        .basketChrome(.floating, fallback: style.color(style.palette.surface), radius: 14)
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(style.color(BasketTokens.line)).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
    }

    var body: some View {
        GeometryReader { geometry in
            ForEach(Array(matches.enumerated()), id: \.offset) { _, rect in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.blue.opacity(0.10))
                    .overlay { RoundedRectangle(cornerRadius: 2).strokeBorder(Color.blue.opacity(0.65)) }
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            if let selection, geometry.size.width >= 140,
               geometry.size.height >= toolbarSize.height + 16 {
                let halfWidth = toolbarSize.width / 2
                let halfHeight = toolbarSize.height / 2
                let above = selection.minY - halfHeight - 8
                let below = selection.maxY + halfHeight + 8
                ViewThatFits(in: .horizontal) {
                    toolbar.labelStyle(.titleAndIcon)
                    toolbar.labelStyle(.iconOnly)
                }
                    .padding(.horizontal, 8)
                    .onGeometryChange(for: CGSize.self, of: \.size) { toolbarSize = $0 }
                    .position(x: min(max(selection.midX, halfWidth), geometry.size.width - halfWidth),
                              y: min(above >= halfHeight + 8 ? above : below, geometry.size.height - halfHeight - 8))
            }
        }
        .clipped()
        .alert("Couldn’t attach selection", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
    }
}
