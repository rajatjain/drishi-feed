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
            let view = HStack(spacing: 0) {
                ForYouShelf(model: model, selection: .constant([]), articles: [], leadingInset: 0).frame(width: 230)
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
            let view = ForYouShelf(model: model, selection: .constant([]), articles: [], leadingInset: 0)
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
