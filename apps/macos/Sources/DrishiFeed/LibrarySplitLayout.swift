import AppKit
import SwiftUI

/// Each divider owns the width of the pane to its left. The reader fills the remainder.
struct LibrarySplitLayout<Sidebar: View, Articles: View, Reader: View>: View {
    let collapsed: Bool
    @ViewBuilder let sidebar: () -> Sidebar
    @ViewBuilder let articles: () -> Articles
    @ViewBuilder let reader: () -> Reader

    @SceneStorage("librarySidebarWidth") private var sidebarWidth = 182.0
    @SceneStorage("libraryArticleListWidth") private var listWidth = 285.0

    private let readerMinimum: CGFloat = 350
    private let dividerWidth: CGFloat = 1

    var body: some View {
        let visibleSidebar = collapsed ? LibraryWindowChrome.railWidth : sidebarWidth
        let minimumWidth = visibleSidebar + listWidth + 2 * dividerWidth + readerMinimum
        GeometryReader { geometry in
            let spare = max(0, geometry.size.width - minimumWidth)
            HStack(spacing: 0) {
                sidebar().frame(width: visibleSidebar)
                if collapsed {
                    Divider().frame(width: dividerWidth)
                } else {
                    PaneDivider(title: "Sidebar width", width: $sidebarWidth,
                                limits: 155...min(250, sidebarWidth + spare))
                        .frame(width: dividerWidth).zIndex(1)
                }
                articles().frame(width: listWidth)
                PaneDivider(title: "Article list width", width: $listWidth,
                            limits: 230...min(380, listWidth + spare))
                    .frame(width: dividerWidth).zIndex(1)
                reader().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: max(820, minimumWidth))
    }
}

private struct PaneDivider: View {
    let title: String
    @Binding var width: Double
    let limits: ClosedRange<CGFloat>

    var body: some View {
        Handle(title: title, width: $width, limits: limits)
            .frame(width: 9)
    }

    private struct Handle: NSViewRepresentable {
        let title: String
        @Binding var width: Double
        let limits: ClosedRange<CGFloat>

        func makeNSView(context: Context) -> DividerView {
            let view = DividerView()
            view.setAccessibilityElement(true)
            view.setAccessibilityRole(.splitter)
            view.setAccessibilityOrientation(.vertical)
            return view
        }

        func updateNSView(_ view: DividerView, context: Context) {
            view.width = width
            view.resize = { width = min(limits.upperBound, max(limits.lowerBound, $0.rounded())) }
            view.setAccessibilityLabel(title)
            view.setAccessibilityValue(width)
            view.setAccessibilityMinValue(limits.lowerBound)
            view.setAccessibilityMaxValue(limits.upperBound)
        }
    }

    private final class DividerView: NSView {
        var width: CGFloat = 0
        var resize: (CGFloat) -> Void = { _ in }
        private var startX: CGFloat = 0
        private var startWidth: CGFloat = 0

        override func draw(_ dirtyRect: NSRect) {
            NSColor.separatorColor.setFill()
            NSRect(x: bounds.midX - 0.5, y: 0, width: 1, height: bounds.height).fill()
        }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .resizeLeftRight)
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            startX = event.locationInWindow.x
            startWidth = width
        }

        override func mouseDragged(with event: NSEvent) {
            resize(startWidth + event.locationInWindow.x - startX)
        }

        override func accessibilityPerformIncrement() -> Bool { resize(width + 10); return true }
        override func accessibilityPerformDecrement() -> Bool { resize(width - 10); return true }
    }
}
