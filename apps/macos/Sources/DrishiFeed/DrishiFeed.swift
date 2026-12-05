import AppKit
import SwiftUI

@main
struct DrishiFeed: App {
    @BasketState private var store: BasketStore
    @BasketState private var update: InstalledAppUpdate

    init() {
        do {
            guard NSRunningApplication.runningApplications(withBundleIdentifier: StorageMigration.previousID).isEmpty else {
                throw StorageMigration.MigrationError("Quit the earlier FeedBasket or Drishi Feed app before opening this version.")
            }
            try StorageMigration.migrateSupportFiles()
            try StorageMigration.migrateLibrary(in: .applicationSupportDirectory)
            if Bundle.main.bundleIdentifier == StorageMigration.preferencesID {
                try StorageMigration.migratePreferences(.standard, from: StorageMigration.previousID, to: StorageMigration.preferencesID)
            }
        } catch {
            NSAlert(error: error).runModal()
            exit(EXIT_FAILURE)
        }
        _update = BasketState(wrappedValue: InstalledAppUpdate())
        _store = BasketState(wrappedValue: BasketStore())
    }

    var body: some Scene {
        WindowGroup("Drishi Feed") {
            LibraryWindow()
                .environment(store)
                .environment(update)
                .modifier(BasketAppearance())
                .frame(minHeight: 480)
                .task(id: store.sessionRevision) { [revision = store.sessionRevision] in
                    await store.watchSavedUpdates(revision: revision)
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    update.check()
                    Task { await store.refresh() }
                }
                .task { await update.watch() }
                .task {
                    while !Task.isCancelled {
                        await store.refresh()
                        try? await Task.sleep(for: .seconds(15))
                    }
                }
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1120, height: 700)
        .windowStyle(.hiddenTitleBar)
        .commands { ArticleCommands() }

        Window("Keyboard Shortcuts", id: "keyboard-shortcuts") {
            ArticleShortcutList().modifier(BasketAppearance())
        }
        .windowResizability(.contentSize)

        Settings {
            BasketSettings().environment(store).modifier(BasketAppearance())
        }
    }
}
