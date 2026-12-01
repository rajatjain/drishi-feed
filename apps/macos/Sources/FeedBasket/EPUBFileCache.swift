import CryptoKit
import Foundation

/// Retain the most recently used uploaded EPUB for this local account between launches.
actor EPUBFileCache {
    let directory: URL

    init(directory: URL) { self.directory = directory }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func file(_ id: String) -> URL? {
        UUID(uuidString: id).map { directory.appending(path: $0.uuidString + ".epub") }
    }

    func read(id: String, revision: String) -> Data? {
        guard let url = file(id), let bytes = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return Self.digest(bytes) == revision ? bytes : nil
    }

    func store(_ bytes: Data, id: String) {
        guard !Task.isCancelled, let url = file(id) else { return }
        let files = FileManager.default
        do {
            try files.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try bytes.write(to: url, options: .atomic)
            for old in try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                where old.pathExtension == "epub" && old.lastPathComponent != url.lastPathComponent {
                try? files.removeItem(at: old)
            }
        } catch { /* Cache writes are optional. The verified download is still readable. */ }
    }

    func seed(from file: URL, id: String, revision: String) {
        guard let bytes = try? Data(contentsOf: file, options: .mappedIfSafe), Self.digest(bytes) == revision else { return }
        store(bytes, id: id)
    }

    func remove(id: String) {
        if let file = file(id) { try? FileManager.default.removeItem(at: file) }
    }

    func clear() { try? FileManager.default.removeItem(at: directory) }
}
