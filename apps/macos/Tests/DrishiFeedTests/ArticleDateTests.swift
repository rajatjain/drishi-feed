import Foundation
import Testing
@testable import DrishiFeed

@Test func savedArticleDates() {
    func article(_ publication: Double?) -> Article {
        Article(id: "a", url: "https://example.org/a", title: "Example", author: "",
                published_at: publication, created_at: 1, saved_at: 1700000000, read: false, starred: false,
                location: "inbox", trash_origin: nil, tags: [], feed_ids: [], excerpt: "",
                content_status: "ready", content_error: nil, body_bytes: 0, extractor: nil,
                word_count: nil, body_html: nil, document_type: "article", pdf: nil)
    }
    let missing = article(nil)
    #expect(missing.displayDate() == "Saved " + Date(timeIntervalSince1970: 1700000000).formatted(date: .long, time: .omitted))
    #expect(missing.displayDate(compact: true).hasPrefix("Saved "))
    let dated = article(1600000000)
    #expect(dated.displayDate() == dated.date.formatted(date: .long, time: .omitted))
    #expect(dated.dateHelp == "Published " + dated.displayDate() + "\n" + missing.displayDate())
}
