import Foundation
import SwiftUI
import Testing
@testable import DrishiFeed

@Test func workerMissing() async throws {
    let absent = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let agent = WorkerAgent(plist: absent, binary: absent)
    let status = try await agent.status()
    #expect(status == .missing)
    await #expect(throws: WorkerAgent.Failure.self) { try await agent.start(restart: false) }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["DRISHI_TEST_LAUNCH_AGENT"] == "1"))
func workerLifecycle() async throws {
    let name = "app.drishi.test." + UUID().uuidString
    let file = URL.temporaryDirectory.appending(path: name + ".plist")
    let target = "gui/\(getuid())/" + name
    let plist: [String: Any] = ["Label": name, "ProgramArguments": ["/bin/sleep", "120"]]
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: file)
    defer {
        let cleanup = Process()
        cleanup.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        cleanup.arguments = ["bootout", target]
        if (try? cleanup.run()) != nil { cleanup.waitUntilExit() }
        try? FileManager.default.removeItem(at: file)
    }
    func pid() throws -> String {
        let pipe = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["print", target]
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return try #require(String(decoding: data, as: UTF8.self).split(separator: "\n")
            .first(where: { $0.hasPrefix("\tpid = ") }).map(String.init))
    }
    let agent = WorkerAgent(label: name, plist: file, binary: URL(fileURLWithPath: "/bin/sleep"))
    let before = try await agent.status()
    #expect(before == .unloaded)
    try await agent.start(restart: false)
    let original = try pid()
    try await agent.start(restart: false)
    #expect(try pid() == original)
    try await agent.start(restart: true)
    #expect(try pid() != original)
    let after = try await agent.status()
    #expect(after == .running)
}


@MainActor @Test func workerPanelFitsSettings() throws {
    _ = NSApplication.shared
    for palette in BasketTokens.palettes {
        for scheme in [ColorScheme.light, .dark] {
            let style = BasketStyle(scheme: scheme, accentName: palette.id)
            let panel = WorkerSettings().environment(\.basketStyle, style).environment(\.colorScheme, scheme)
            let host = NSHostingView(rootView: panel)
            host.frame = NSRect(x: 0, y: 0, width: 480, height: 85)
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.width <= 480)
        }
    }
}
