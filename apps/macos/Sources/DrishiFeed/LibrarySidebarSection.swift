import SwiftUI

enum LibraryWindowChrome {
    static let railWidth: CGFloat = 40
    static let headerHeight: CGFloat = 33.5
    // Native traffic lights occupy the leading end of the unified header.
    static let controlsWidth: CGFloat = 108
}

enum LibrarySidebarSection: String, CaseIterable {
    case forYou = "For You"
    case subscriptions = "Subscriptions"
    case readLater = "Read Later"
    case documents = "Documents"
    case library = "Library"

    static let libraryShelves: [Shelf] = [.highlights, .starred, .archive, .trash]

    init(shelf: Shelf) {
        switch shelf {
        case .forYou: self = .forYou
        case .rss, .feed, .category: self = .subscriptions
        case .saved, .tag: self = .readLater
        case .pdfs: self = .documents
        case .highlights, .starred, .archive, .trash: self = .library
        }
    }

    var destination: Shelf? {
        switch self {
        case .forYou: .forYou
        case .subscriptions: .rss
        case .readLater: .saved
        case .documents: .pdfs
        case .library: nil
        }
    }

    var icon: String {
        switch self {
        case .forYou: "sparkles"
        case .subscriptions: "antenna.radiowaves.left.and.right"
        case .readLater: "bookmark"
        case .documents: "doc.richtext"
        case .library: "books.vertical"
        }
    }
}

extension Shelf {
    var libraryIcon: String {
        switch self {
        case .highlights: "highlighter"
        case .starred: "star"
        case .archive: "archivebox"
        case .trash: "trash"
        default: LibrarySidebarSection(shelf: self).icon
        }
    }
}
