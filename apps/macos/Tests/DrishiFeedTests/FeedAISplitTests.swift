import DrishiAIUI
import SwiftUI
import PDFKit
import Testing
@testable import DrishiFeed

@MainActor @Test func sidebarResizesAndKeepsWidthAcrossCompactMode() async throws {
    _ = NSApplication.shared
    let suite = UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    let controller = PDFReaderController()
    let document = PDFDocument()
    for _ in 0..<3 {
        let page = PDFPage()
        page.setBounds(CGRect(x: 0, y: 0, width: 6000, height: 4000), for: .mediaBox)
        document.insert(page, at: document.pageCount)
    }
    controller.open(document, revision: "test", position: nil, highlight: nil, marks: [], resume: nil) { _ in }
    let split = FeedAISplit(presented: true) {
        PDFCanvas(reader: controller, canMark: false) { _ in }
    } sidebar: { Color.gray }
    let host = NSHostingView(rootView: split.defaultAppStorage(prefs))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    window.contentView = host
    func find(_ view: NSView) -> AISidebarDivider? {
        if let divider = view as? AISidebarDivider { return divider }
        for child in view.subviews {
            if let divider = find(child) { return divider }
        }
        return nil
    }
    func waitForWidth(_ width: CGFloat?) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        repeat {
            host.layoutSubtreeIfNeeded()
            if let divider = find(host), let width {
                let rect = divider.convert(divider.bounds, to: host)
                if abs(host.bounds.width - rect.midX - width) < 1 && rect.height == 600 { return }
            } else if width == nil && find(host) == nil { return }
            try await Task.sleep(for: .milliseconds(20))
        } while ContinuousClock.now < deadline
        Issue.record("Unexpected AI sidebar width or divider height")
    }
    try await waitForWidth(400)
    let pdf = try #require(controller.view)
    let page = try #require(document.page(at: 1))
    controller.go(to: 2)
    controller.fit(.page)
    func verifyFit(_ width: CGFloat) async throws {
        let deadline = ContinuousClock.now + .seconds(1)
        repeat {
            host.layoutSubtreeIfNeeded()
            let rect = pdf.convert(page.bounds(for: pdf.displayBox), from: page)
            if abs(rect.width - (width - 24)) < 2 && pdf.bounds.contains(rect) && pdf.currentPage === page { return }
            try await Task.sleep(for: .milliseconds(20))
        } while ContinuousClock.now < deadline
        let rect = pdf.convert(page.bounds(for: pdf.displayBox), from: page)
        Issue.record("Fit Page failed at width \(width), view \(pdf.bounds), page \(rect)")
    }
    try await verifyFit(600)
    let divider = try #require(find(host))
    let center = divider.convert(NSPoint(x: divider.bounds.midX, y: 300), to: nil)
    let parent = try #require(host.superview)
    #expect(host.hitTest(parent.convert(center, from: nil)) === divider)
    func mouse(_ type: NSEvent.EventType, delta: CGFloat) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: center.x + delta, y: center.y),
            modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 1, clickCount: 1, pressure: 1))
    }
    divider.mouseDown(with: try mouse(.leftMouseDown, delta: 0))
    for delta: CGFloat in [-50, -150, -250, -450] {
        divider.mouseDragged(with: try mouse(.leftMouseDragged, delta: delta))
        let width = min(700, 400 - delta)
        try await waitForWidth(width)
        try await verifyFit(1000 - width)
    }
    divider.mouseDragged(with: try mouse(.leftMouseDragged, delta: 0))
    divider.mouseUp(with: try mouse(.leftMouseUp, delta: 0))
    try await waitForWidth(400)
    try await verifyFit(600)
    controller.actualSize()
    #expect(divider.accessibilityPerformIncrement())
    try await waitForWidth(410)
    #expect(pdf.scaleFactor == 1)
    #expect(prefs.double(forKey: AISidebarDivider.preferenceKey) == 410)
    window.setContentSize(NSSize(width: 550, height: 600))
    try await waitForWidth(nil)
    window.setContentSize(NSSize(width: 1000, height: 600))
    try await waitForWidth(410)
    let restored = try #require(find(host))
    restored.resize(0)
    try await waitForWidth(400)
}
