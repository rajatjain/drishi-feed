import SwiftUI

/// Only manage the per-user LaunchAgent. Codex sign-in is checked separately by AISettings.
actor WorkerAgent {
    enum Status: Equatable {
        case running, stopped, unloaded, missing
    }

    enum Failure: LocalizedError {
        case command(Int32), notRunning, missing, unknown
        var errorDescription: String? {
            switch self {
            case .command(let code): "macOS could not manage the worker (launchctl exit \(code))."
            case .notRunning: "The worker did not start. Check Login Items in System Settings."
            case .missing: "Install the worker with scripts/worker.sh install from the drishi-ai folder."
            case .unknown: "Couldn’t determine the worker’s status."
            }
        }
    }

    private let domain = "gui/\(getuid())"
    private let label: String
    private let plist: URL
    private let binary: URL
    private var service: String { domain + "/" + label }

    init(label: String = "app.drishi.ai.worker",
         plist: URL = URL.libraryDirectory.appending(path: "LaunchAgents/app.drishi.ai.worker.plist"),
         binary: URL = URL.applicationSupportDirectory.appending(path: "Drishi AI/DrishiAIWorker")) {
        self.label = label
        self.plist = plist
        self.binary = binary
    }

    @discardableResult
    private func execute(_ arguments: [String], allowMissing: Bool = false) throws -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if allowMissing && process.terminationStatus == 113 { return nil }
        guard process.terminationStatus == 0 else { throw Failure.command(process.terminationStatus) }
        return String(decoding: output, as: UTF8.self)
    }

    func status() throws -> Status {
        guard FileManager.default.fileExists(atPath: plist.path),
              FileManager.default.isExecutableFile(atPath: binary.path) else { return .missing }
        guard let output = try execute(["print", service], allowMissing: true) else { return .unloaded }
        // Nested launchd resource groups have independent state fields.
        guard let state = output.split(separator: "\n").first(where: { $0.hasPrefix("\tstate = ") }) else {
            throw Failure.unknown
        }
        return state == "\tstate = running" ? .running : .stopped
    }

    func start(restart: Bool) async throws {
        let current = try status()
        switch current {
        case .missing: throw Failure.missing
        case .unloaded:
            try execute(["bootstrap", domain, plist.path])
            try execute(["kickstart", service])
        case .stopped: try execute(["kickstart", service])
        case .running:
            guard restart else { return }
            try execute(["kickstart", "-k", service])
        }
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(250))
            if try status() == .running { return }
        }
        throw Failure.notRunning
    }
}

struct WorkerSettings: View {
    @BasketState private var agent = WorkerAgent()
    @BasketState private var status: WorkerAgent.Status?
    @BasketState private var busy = false
    @BasketState private var confirming = false
    @BasketState private var issue: String?

    private var running: Bool { status == .running }

    private var description: String {
        if busy { return running ? "Restarting…" : "Starting…" }
        switch status {
        case .running: return "Running · Starts automatically at login"
        case .unloaded, .stopped: return "Stopped · For You jobs will wait in the queue"
        case .missing: return "Not installed · " + WorkerAgent.Failure.missing.localizedDescription
        case nil: return issue == nil ? "Checking…" : "Status unavailable"
        }
    }

    var body: some View {
        GroupBox {
            HStack(spacing: 10) {
                if busy || (status == nil && issue == nil) {
                    ProgressView().controlSize(.small)
                } else {
                    BasketStatus(online: running).dot
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Drishi AI Worker").font(.headline)
                    Text(description).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let issue {
                        Text(issue).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if status != nil && status != .missing {
                    Button(running ? "Restart Worker…" : "Start Worker") {
                        if running { confirming = true }
                        else { start(restart: false) }
                    }
                    .disabled(busy)
                }
            }.padding(6)
        }
        .alert("Restart Drishi AI Worker?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Restart") { start(restart: true) }
        } message: {
            Text("This interrupts the current job for any app using the worker. Feed may take up to five minutes to retry the batch.")
        }
        .task {
            while !Task.isCancelled {
                if !busy {
                    do {
                        let value = try await agent.status()
                        if !busy {
                            if status != value || status == nil { issue = nil }
                            status = value
                        }
                    } catch {
                        if !busy { status = nil; issue = error.localizedDescription }
                    }
                }
                do { try await Task.sleep(for: .seconds(5)) }
                catch { return }
            }
        }
    }

    private func start(restart: Bool) {
        busy = true
        issue = nil
        Task {
            defer { busy = false }
            do {
                try await agent.start(restart: restart)
                status = .running
            } catch {
                status = try? await agent.status()
                issue = error.localizedDescription
            }
        }
    }
}
