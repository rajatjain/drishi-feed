// Run with swift apps/macos/Tests/EPUBWorkflow.swift from the repository root.
import AppKit
import WebKit

@MainActor final class Workflow: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    // An optional app bundle path exercises the installed resources.
    let shell = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first.map {
        $0 + "/Contents/Resources/EPUB/reader.html"
    } ?? "apps/macos/Sources/DrishiFeed/EPUB/reader.html").standardizedFileURL
    let fixture = URL(fileURLWithPath: "backend/tests/data/river-guide.epub")
    let window = NSWindow(contentRect: CGRect(x: 20, y: 20, width: 720, height: 500),
                          styleMask: [.titled], backing: .buffered, defer: false)
    var view: WKWebView!
    var messages: [[String: Any]] = []
    func attach() {
        messages = []
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        // Supply layout ticks in a locked test session, where WebKit suspends animation frames.
        let errors = WKUserScript(source: """
            window.requestAnimationFrame = fn => setTimeout(() => fn(performance.now()), 16);
            window.cancelAnimationFrame = clearTimeout;
            window.addEventListener('error', e => webkit.messageHandlers.reader.postMessage({error:e.message}));
            window.addEventListener('unhandledrejection', e => webkit.messageHandlers.reader.postMessage({error:String(e.reason)}));
            console.error = (...args) => webkit.messageHandlers.reader.postMessage({error:args.join(" ")});
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        config.userContentController.addUserScript(errors)
        config.userContentController.add(self, name: "reader")
        view = WKWebView(frame: window.contentView!.bounds, configuration: config)
        view.navigationDelegate = self
        window.contentView = view
        window.center()
        window.collectionBehavior = [.moveToActiveSpace]
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeFirstResponder(view)
        view.loadFileURL(shell, allowingReadAccessTo: shell.deletingLastPathComponent())
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.targetFrame?.isMainFrame == true { return action.request.url == shell ? .allow : .cancel }
        return action.request.url?.scheme == "about" ? .allow : .cancel
    }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let data = message.body as? [String: Any] { messages.append(data) }
    }
    func js(_ code: String, _ args: [String: Any] = [:]) async throws -> Any? {
        try await view.callAsyncJavaScript(code, arguments: args, in: nil, contentWorld: .page)
    }
    func wait(_ line: Int = #line, _ check: () -> Bool) async throws {
        for _ in 0..<150 {
            if check() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        print("Reader messages", messages.suffix(5)); throw NSError(domain: "Timed out waiting at line " + String(line), code: 1)
    }
    func require(_ condition: Bool, _ message: String, line: Int = #line) throws {
        if !condition { throw NSError(domain: "EPUB workflow line \(line): \(message)", code: 1) }
    }
    func scrollWheel(pixels: Int32) {
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                            wheel1: pixels, wheel2: 0, wheel3: 0)!
        // sendEvent takes window-local coordinates for an event without a window number.
        let point = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        event.location = CGPoint(x: point.x, y: NSScreen.screens[0].frame.maxY - point.y)
        window.sendEvent(NSEvent(cgEvent: event)!)
    }
    func testLocationsAndAppearance(_ settings: [String: String]) async throws {
        try await wait { self.messages.contains { ($0["total"] as? Int ?? 0) > 1 } }
        let total = messages.last { ($0["total"] as? Int ?? 0) > 1 }!["total"] as! Int
        let middle = total / 2
        let anchor = try await js("""
            await goLocation(number);
            const cfi = new ePub.CFI(book.locations.cfiFromLocation(number - 1));
            cfi.collapse(true);
            return cfi.toString();
            """, ["number":middle]) as! String
        let visible = """
            const loc = rendition.currentLocation(), compare = (a,b) => rendition.epubcfi.compare(a,b);
            return compare(loc.start.cfi, pos) <= 0 && compare(pos, loc.end.cfi) <= 0;
            """
        try require(try await js(visible, ["pos":anchor]) as? Bool == true, "Go to location missed the requested passage")
        let top = try await js("return rendition.currentLocation().start.cfi") as! String
        var custom = settings
        custom["size"] = "23"
        custom["font"] = "Georgia"
        custom["alignment"] = "right"
        _ = try await js("await theme(settings); return true", ["settings":custom])
        try require(try await js(visible, ["pos":top]) as? Bool == true, "Font changes lost the visible passage")
        for (font, alignment) in [("Georgia", "right"), ("system", "center"), ("Palatino", "justify"),
                                  ("Charter", "left"), ("publisher", "publisher")] {
            custom["font"] = font
            custom["alignment"] = alignment
            let ok = try await js("""
                await theme(settings);
                await goChapter(1);
                const c = rendition.getContents().find(c => c.sectionIndex === 1);
                const css = c.window.getComputedStyle(c.document.querySelector("p"));
                const expected = settings.font === "system" ? "system-ui" : settings.font;
                if (expected === "publisher") return !c.document.getElementById("drishi-feed-typography").textContent.trim();
                return css.fontFamily.includes(expected) && css.textAlign === settings.alignment;
                """, ["settings":custom]) as? Bool
            try require(ok == true, "Incorrect font or alignment for " + font + " / " + alignment)
        }
        _ = try await js("await goLocation(total); return true", ["total":total])
        try await wait { self.messages.last { $0["type"] as? String == "position" }?["progress"] as? Double == 1 }
        let indexed = try await js("return book.locations.length()") as? Int
        try require(indexed == total, "Reflow changed the book's location count")
    }

    func run() async throws {
        let book = try Data(contentsOf: fixture).base64EncodedString()
        let light = ["size":"18", "background":"#ffffff", "text":"#252924"]
        let dark = ["size":"25", "background":"#252924", "text":"#ffffff"]
        attach()
        try await wait { !view.isLoading }
        // The SwiftUI reader reveals its 165-point chapter rail and progress footer on ready.
        // Resize in that same turn, before epub.js can deliver a deferred location report.
        _ = try await js("""
            await loadPublication(book, null, themeSettings, []);
            rendition.resize(innerWidth - 165, innerHeight - 24);
            return true;
            """, ["book":book,"themeSettings":light])
        try await wait { self.messages.contains { ($0["total"] as? Int ?? 0) > 0 && $0["chapter"] as? Int == 0 } }
        let section = try await js("return currentAISection()") as? [String: String]
        try require(section?["text"]?.contains("Observation") == true && section?["cfi"]?.isEmpty == false,
                    "Ask AI did not capture the open section and its location")
        let firstPageVisible = try await js("""
            const c = rendition.getContents().find(c => c.sectionIndex === 0);
            return !!c && c.window.frameElement.getBoundingClientRect().height > 0 &&
                c.document.body.innerText.includes("Observation");
            """) as? Bool
        try require(firstPageVisible == true, "The opening page disappeared when the chapter rail appeared")
        try await wait { self.messages.contains { ($0["chapters"] as? [String]) == ["Headwaters","The riverbed"] } }
        _ = try await js("await goChapter(1); await turn(1); return true")
        try await wait { (self.messages.last { $0["type"] as? String == "position" }?["progress"] as? Double ?? 0) > 0.5 }
        let position = messages.last { $0["type"] as? String == "position" }!["cfi"] as! String
        let selected = try await js("""
            const c = rendition.getContents().find(c => c.sectionIndex === rendition.currentLocation().start.index);
            const text = Array.from(c.document.querySelectorAll("p")).find(p => {
                const box = p.getBoundingClientRect();
                const frame = c.window.frameElement.getBoundingClientRect();
                const x = box.left + frame.left, y = box.top + frame.top;
                return x >= 0 && x < innerWidth && y >= 0 && y < innerHeight;
            }).firstChild;
            const r = c.document.createRange(); r.setStart(text, 0); r.setEnd(text, 11);
            const s = c.window.getSelection(); s.removeAllRanges(); s.addRange(r);
            return c.cfiFromRange(r);
            """) as! String
        if try await js("return document.hidden") as? Bool == false {
            try await wait { self.messages.contains { $0["cfi"] as? String == selected && $0["quote"] != nil } }
        }
        let marks = ["highlight","underline"].map { ["style":$0,"cfi":selected,"color":"#ffe873"] }
        attach()
        try await wait { !view.isLoading }
        _ = try await js("await loadPublication(book, pos, themeSettings, marks); return true",
                         ["book":book,"pos":position,"themeSettings":dark,"marks":marks])
        try await wait { self.messages.contains { $0["chapter"] as? Int == 1 } }
        let containsPosition = try await js("""
            const loc = rendition.currentLocation(), compare = (a,b) => rendition.epubcfi.compare(a,b);
            return compare(loc.start.cfi, pos) <= 0 && compare(pos, loc.end.cfi) <= 0;
            """, ["pos":position]) as? Bool
        try require(containsPosition == true, "Restored page must contain the saved passage after reflow")
        let quote = try await js("await jump(cfi); return rendition.getRange(cfi).toString()", ["cfi":selected]) as? String
        try require(quote == "Observation", "Could not restore selected quote")
        let count = try await js("return Object.keys(rendition.annotations._annotations).length") as? Int
        try require(count == 2, "Expected both saved annotations")
        _ = try await js("await findText('Gravel'); return true")
        try await wait { self.messages.contains { $0["count"] as? Int == 160 } }
        _ = try await js("await goChapter(1); return true")
        try await Task.sleep(for: .milliseconds(500))
        let scrollTop = "return rendition.manager.container.scrollTop"
        let beforeScroll = try await js(scrollTop) as! Double
        scrollWheel(pixels: -160)
        try await Task.sleep(for: .milliseconds(600))
        let afterScroll = try await js(scrollTop) as! Double
        try require(afterScroll > beforeScroll, "Wheel did not move: \(beforeScroll) -> \(afterScroll)")
        let passage = try await js("return rendition.currentLocation().start.cfi") as! String
        _ = try await js("await new Promise(done => { rendition.once('displayed', done); setFitPage(true); }); return true")
        try await Task.sleep(for: .milliseconds(750))
        let fitContainsPassage = try await js("""
            const loc = rendition.currentLocation(), compare = (a,b) => rendition.epubcfi.compare(a,b);
            return compare(loc.start.cfi, pos) <= 0 && compare(pos, loc.end.cfi) <= 0;
            """, ["pos":passage]) as? Bool
        try require(fitContainsPassage == true, "Fit to Page lost passage \(passage)")
        let headingIsOnPage = try await js("""
            const c = rendition.getContents().find(c => c.sectionIndex === 1);
            const heading = c.document.querySelector("h1");
            return heading.getBoundingClientRect().left >= 0 && c.window.getComputedStyle(heading).clipPath !== "none";
            """) as? Bool
        try require(headingIsOnPage == true, "An offscreen accessible heading must not add empty pages")
        let initialPage = try await js("return rendition.currentLocation().start.displayed.page") as! Int
        scrollWheel(pixels: -100)
        scrollWheel(pixels: -60)
        try await Task.sleep(for: .milliseconds(700))
        let nextPage = try await js("return rendition.currentLocation().start.displayed.page") as! Int
        try require(nextPage == initialPage + 1, "Wheel moved page \(initialPage) to \(nextPage)")
        scrollWheel(pixels: 100)
        try await Task.sleep(for: .milliseconds(500))
        let previousPage = try await js("return rendition.currentLocation().start.displayed.page") as! Int
        try require(previousPage == initialPage, "Scrolling back should return to the previous page")
        _ = try await js("await new Promise(done => { rendition.once('displayed', done); setFitPage(false); }); return true")
        try await Task.sleep(for: .milliseconds(500))
        let backToScrolling = try await js("return rendition.manager.settings.axis === 'vertical'")
        try require(backToScrolling as? Bool == true, "Could not switch back to scrolling")
        try await testLocationsAndAppearance(light)
        for fit in [false, true] {
            _ = try await js("""
                if (fit) await new Promise(done => { rendition.once('displayed', done); setFitPage(true); });
                await goChapter(1);
                await turn(-1);
                return true;
                """, ["fit":fit])
            try await wait { self.messages.last { $0["type"] as? String == "position" }?["page"] as? Int == 1 }
            _ = try await js("await turn(1); return true")
            try await wait { self.messages.last { $0["type"] as? String == "position" }?["page"] as? Int == 2 }
        }
        print("Passed EPUB fonts, alignment, reflow, book locations, progress and cross-chapter arrow navigation")
        print("Passed native wheel scrolling, Fit to Page, forward/backward gestures, and layout switching")
        print("Passed EPUB navigation, selection, reflow, saved position, highlight/underline restoration, and whole-book search")
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
Task { @MainActor in
    let workflow = Workflow()
    do { try await workflow.run(); exit(0) }
    catch {
        print("EPUB workflow failed:", error as NSError, (error as NSError).userInfo)
        print("Reader messages:", workflow.messages.suffix(6))
        print("Renderer state:", (try? await workflow.js("return [book?.isOpen, toc?.length, String(!!rendition?.manager), document.visibilityState, String(rendition?.q?.length()), document.querySelectorAll('iframe').length, document.getElementById('book').clientWidth]")) ?? "unavailable")
        exit(1)
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 75) { print("EPUB workflow timed out"); exit(1) }
app.run()
