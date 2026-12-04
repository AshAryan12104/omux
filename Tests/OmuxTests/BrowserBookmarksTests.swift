import Foundation
import Testing
@testable import Omux

@Test func bookmarkImportCountsAcceptedLinksAfterDeduplication() throws {
    let first = "https://example.com/first"
    let second = "https://example.com/second"
    let links = Array(repeating: first, count: 2_000) + [second]

    let bookmarks = try BrowserBookmark.parseHTML(bookmarkHTML(links))

    #expect(bookmarks.map(\.url.absoluteString) == [first, second])
}

@Test func bookmarkImportKeepsFirstTwoThousandAcceptedLinksInOrder() throws {
    let links = (0...2_000).map { "https://example.com/\($0)" }

    let bookmarks = try BrowserBookmark.parseHTML(bookmarkHTML(links))

    #expect(bookmarks.map(\.url.absoluteString) == Array(links.prefix(2_000)))
}

@Test func bookmarkImportDoesNotCountRejectedLinks() throws {
    let rejected = [
        "mailto:reader@example.com",
        "not-an-absolute-url",
        "https://fixture-reader@example.com/credentials"
    ]
    let accepted = ["https://example.com/first", "http://example.com/second"]
    let links = (0..<2_000).map { rejected[$0 % rejected.count] } + accepted

    let bookmarks = try BrowserBookmark.parseHTML(bookmarkHTML(links))

    #expect(bookmarks.map(\.url.absoluteString) == accepted)
}

private func bookmarkHTML(_ links: [String]) -> Data {
    let anchors = links.map { "<a href=\"\($0)\">Bookmark</a>" }.joined(separator: "\n")
    return Data("<html><body>\(anchors)</body></html>".utf8)
}
