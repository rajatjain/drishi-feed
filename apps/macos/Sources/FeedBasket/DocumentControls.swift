import SwiftUI

struct DocumentMenu: View {
    @Environment(BasketStore.self) private var store
    let article: Article
    let editTags: () -> Void
    let perform: (ArticleAction) -> Void
    let delete: () -> Void

    var body: some View {
        if article.location != "trash", article.fileMetadata?.deletion_pending != true {
            PDFToolbarButton(title: "Edit tags", icon: "tag") {
                editTags()
            }
            Menu {
                Button(ArticleAction.star.title(for: article)) { perform(.star) }
                if ArticleAction.archive.allows(article) {
                    Button("Archive") { perform(.archive) }
                } else {
                    Button("Restore to Documents") { store.change(Mutation(articleID: article.id, action: "restore")) }
                }
                Button("Move to Trash", role: .destructive) { perform(.trash) }
                if article.fileMetadata?.source == "link", let url = article.original {
                    Button("Open original") { NSWorkspace.shared.open(url) }
                }
            } label: {
                Label("Document actions", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                    .font(.system(size: 15, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 30, height: 28)
            .help("Document actions")
        }
        if article.location == "trash" && article.fileMetadata?.deletion_pending != true {
            Button("Restore") { store.change(Mutation(articleID: article.id, action: "restore")) }
                .buttonStyle(BasketButton())
            Button("Delete Permanently…", role: .destructive, action: delete)
                .buttonStyle(BasketButton()).disabled(!store.canUseAPI)
        }
    }
}

extension BasketStore {
    func downloadDocument(_ article: Article) async throws -> (Data, String) {
        let scope = updateScope
        let cache = article.document_type == "epub" && article.fileMetadata?.source == "upload" &&
            article.fileMetadata?.deletion_pending == false && authenticated ? epubFileCache : nil
        if let revision = article.fileMetadata?.document_revision,
           let bytes = await cache?.read(id: article.id, revision: revision) {
            try Task.checkCancellation()
            guard scope == updateScope else { throw CancellationError() }
            return (bytes, revision)
        }
        try Task.checkCancellation()
        guard scope == updateScope else { throw CancellationError() }
        let url = try await documentURL(for: article)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue(article.isPDF ? "application/pdf" : "application/epub+zip", forHTTPHeaderField: "Accept")
        let (location, response) = try await URLSession.shared.download(for: request)
        defer { try? FileManager.default.removeItem(at: location) }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw APIError(status: 0, detail: "The document could not be downloaded.")
        }
        let data = try Data(contentsOf: location, options: .mappedIfSafe)
        if !article.isPDF && data.count > 104_857_600 { throw APIError(status: 0, detail: "EPUB files can be up to 100 MiB.") }
        let revision = await Task.detached(priority: .utility) {
            EPUBFileCache.digest(data)
        }.value
        try Task.checkCancellation()
        if let expected = article.fileMetadata?.document_revision, expected != revision {
            throw APIError(status: 0, detail: "The downloaded document doesn’t match the saved file.")
        }
        guard scope == updateScope else { throw CancellationError() }
        if article.fileMetadata?.document_revision == revision, library.articles[article.id]?.fileMetadata?.deletion_pending == false {
            await cache?.store(data, id: article.id)
        }
        return (data, revision)
    }
}
