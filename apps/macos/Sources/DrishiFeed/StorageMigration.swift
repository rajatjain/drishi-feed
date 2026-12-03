import Foundation

enum StorageMigration {
    static let folderName = "Drishi Feed"
    static let previousID = "app.feedbasket.reader"
    static let preferencesID = "app.drishi.feed"

    static func migrateSupportFiles() throws {
        let files = FileManager.default
        let logs = URL.libraryDirectory.appending(path: "Logs", directoryHint: .isDirectory)
        for parent in [URL.cachesDirectory, logs] {
            let old = parent.appending(path: "FeedBasket")
            let new = parent.appending(path: folderName)
            if files.fileExists(atPath: old.path), !files.fileExists(atPath: new.path) {
                try files.moveItem(at: old, to: new)
            }
        }
        let folder = logs.appending(path: folderName)
        for suffix in ["", ".1", ".2", ".3"] {
            let old = folder.appending(path: "feedbasket.log" + suffix)
            let new = folder.appending(path: "drishi-feed.log" + suffix)
            if files.fileExists(atPath: old.path), !files.fileExists(atPath: new.path) {
                try files.moveItem(at: old, to: new)
            }
        }
    }

    static func migrateLibrary(in support: URL) throws {
        let files = FileManager.default
        let old = support.appending(path: "FeedBasket", directoryHint: .isDirectory)
        let new = support.appending(path: folderName, directoryHint: .isDirectory)
        guard files.fileExists(atPath: old.path) else { return }
        let children = try files.contentsOfDirectory(at: old, includingPropertiesForKeys: [.isDirectoryKey])
        // The native backend can also keep its database and backups in the old folder.
        // Only the hex-named account directories belong to the Mac client.
        let accounts = try children.filter { url in
            let name = url.lastPathComponent
            return try name.utf8.count == 64 && name.allSatisfy(\.isHexDigit)
                && url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
        }
        if !files.fileExists(atPath: new.path), children.allSatisfy({ accounts.contains($0) || $0.lastPathComponent == ".DS_Store" }) {
            try files.moveItem(at: old, to: new)
            return
        }
        guard !accounts.isEmpty else { return }
        for account in accounts where files.fileExists(atPath: new.appending(path: account.lastPathComponent).path) {
            throw MigrationError("Both libraries contain the same account folder. Resolve the duplicate before opening Drishi Feed.")
        }
        try files.createDirectory(at: new, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for account in accounts {
            try files.moveItem(at: account, to: new.appending(path: account.lastPathComponent))
        }
    }

    static func migratePreferences(_ defaults: UserDefaults, from old: String, to new: String) throws {
        guard let previous = defaults.persistentDomain(forName: old), !previous.isEmpty else { return }
        let merged = previous.merging(defaults.persistentDomain(forName: new) ?? [:]) { _, current in current }
        defaults.setPersistentDomain(merged, forName: new)
        guard defaults.synchronize(), let saved = defaults.persistentDomain(forName: new),
              NSDictionary(dictionary: saved).isEqual(to: merged) else {
            throw MigrationError("Could not verify the new preferences. Your original settings are still available.")
        }
        defaults.removePersistentDomain(forName: old)
        _ = defaults.synchronize()
    }

    struct MigrationError: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
}
