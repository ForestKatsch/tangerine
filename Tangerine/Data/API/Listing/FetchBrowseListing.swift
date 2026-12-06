//
//  FetchBrowseListing.swift
//  Tangerine
//
//  Created by Forest Katsch on 9/14/23.
//

import Aquifer
import Foundation
import OSLog
import SwiftSoup

private let l = Logger(category: "API+Listing")

extension API.ListingType {
    var url: URL {
        let path = self == .new ? "newest" : rawValue
        return URL(string: "https://news.ycombinator.com/\(path)")!
    }
}

/// One parsed listing page, carrying both its posts and HN's exact next-page cursor/page URL
/// (`a.morelink`), since `/news`, `/ask`, and `/show` paginate with `?p=N` while `/newest` and
/// `/jobs` paginate with `?next=<id>&n=<offset>`.
struct ListingPage: Sendable {
    let posts: [Post]
    let nextURL: URL?
}

extension Post {
    static func parsePage(fromListingPage document: Document, url: URL? = nil, listingType type: API.ListingType? = nil) throws -> ListingPage {
        guard let main = document.first("#hnmain") else {
            throw TangerineError.generic(.cannotParseHtml, context: "#hnmain")
        }

        guard let container = main.first("tbody > tr#bigbox table tbody") else {
            throw TangerineError.generic(.cannotParseHtml, context: "listing container")
        }

        guard let items = try? container.select(".athing") else {
            throw TangerineError.generic(.cannotParseHtml, context: "listing items")
        }

        let base = url ?? type?.url ?? API.baseURL
        let posts = items.map { parse(listingItem: $0, url: base, type: type) }

        if posts.isEmpty {
            throw TangerineError.noMoreResults
        }

        let nextURL = container.attr("href", of: "a.morelink")
            .flatMap { URL(string: $0, relativeTo: base)?.absoluteURL }

        return ListingPage(posts: posts, nextURL: nextURL)
    }

    static func parse(fromListingPage document: Document, url: URL? = nil, listingType type: API.ListingType? = nil) throws -> [Post] {
        try parsePage(fromListingPage: document, url: url, listingType: type).posts
    }

    /// One listing entry: a `.athing` row with the title, followed by a row whose `.subtext` holds
    /// everything else.
    private static func parse(listingItem element: Element, url: URL, type: API.ListingType?) -> Post {
        let id = element.id()
        let titleLink = element.first(".titleline > a")
        let title = (try? titleLink?.text()).flatMap { $0.isEmpty ? nil : $0 }
        var link = (try? titleLink?.attr("href")).flatMap { URL(string: $0, relativeTo: url)?.absoluteURL }
        if link == API.itemURL(id: id) {
            link = nil
        }

        var kind: Kind = type == .jobs ? .job : .normal

        guard let footer = (try? element.nextElementSibling())?.first(".subtext") else {
            l.warning("could not find sibling '.subtext' for post \(id) - most fields will be nil")
            return Post(id: id, title: title, link: link, kind: kind)
        }

        let commentLink = try? footer.select("a[href^=item]").last()
        if let href = try? commentLink?.attr("href"), URL(string: href, relativeTo: url)?.absoluteURL == link {
            link = nil
        }

        let score = footer.text(of: ".score").flatMap(Parse.int)
        let authorId = footer.hnUser()
        let commentCount = (try? commentLink?.text()).flatMap(commentCount(from:))

        // Job postings (both on `/jobs` and interleaved into `/news`) carry only an age timestamp
        // in `.subtext` — no score, author, or comments link.
        if type == .jobs || (score == nil && authorId == nil && commentCount == nil) {
            kind = .job
        }

        let voteInRow = Parse.voteState(in: element, itemId: id)
        let voteInFooter = Parse.voteState(in: footer, itemId: id)
        let hideAuth = Parse.hideAuth(in: footer)

        return Post(
            id: id,
            title: title,
            link: link,
            score: score,
            authorId: authorId,
            postedDate: footer.attr("title", of: ".age").flatMap(Parse.date(fromSubline:)),
            commentCount: commentCount,
            kind: kind,
            upvoteAuth: voteInRow.auth ?? voteInFooter.auth,
            isUpvoted: voteInRow.isUpvoted || voteInFooter.isUpvoted,
            hideAuth: hideAuth
        )
    }

    /// "discuss", "1 comment" or "12 comments".
    private static func commentCount(from text: String) -> Int? {
        if text.hasSuffix("discuss") {
            return 0
        }

        if text.hasSuffix("comment") || text.hasSuffix("comments") {
            return Parse.int(text)
        }

        return nil
    }
}

struct FetchBrowseListing: InfiniteQuery {
    typealias Page = ListingPage
    typealias PageParam = URL

    let type: API.ListingType

    var initialPageParam: URL { type.url }

    func fetch(page url: URL) async throws -> ListingPage {
        try await Post.parsePage(fromListingPage: API.fetchHTML(url), url: url, listingType: type)
    }

    func nextPageParam(after last: ListingPage, pages _: [ListingPage], params _: [URL]) -> URL? {
        last.nextURL
    }

    // HN paginates by position in a feed that keeps moving, so a post can slide off page N onto
    // page N+1 between two requests and arrive on both. `ForEach(posts, id: \.id)` renders that as
    // two rows with one identity, which SwiftUI resolves by jumping the scroll position around.
    // Keep the first occurrence of each post and drop the rest.
    func reconcile(_ value: PagedValue<ListingPage, URL>) -> PagedValue<ListingPage, URL> {
        var seen = Set<Post.ID>()
        return PagedValue(
            pages: value.pages.map { page in
                ListingPage(
                    posts: page.posts.filter { seen.insert($0.id).inserted },
                    nextURL: page.nextURL
                )
            },
            params: value.params
        )
    }
}
