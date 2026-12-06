//
//  SearchAPI.swift
//  Tangerine
//
//  Created by Forest Katsch on 12/5/26.
//

import Foundation
import SwiftSoup
import SwiftUI

enum SearchScope: String, CaseIterable, Identifiable, Sendable {
    case stories
    case comments
    case all

    var id: Self { self }

    var label: LocalizedStringKey {
        switch self {
        case .stories: "search.scope.stories"
        case .comments: "search.scope.comments"
        case .all: "search.scope.all"
        }
    }

    var algoliaTag: String? {
        switch self {
        case .stories: "story"
        case .comments: "comment"
        case .all: "(story,comment)"
        }
    }
}

enum SearchSort: String, CaseIterable, Identifiable, Sendable {
    case relevance
    case date

    var id: Self { self }

    var label: LocalizedStringKey {
        switch self {
        case .relevance: "search.sort.relevance"
        case .date: "search.sort.date"
        }
    }

    var endpointPath: String {
        switch self {
        case .relevance: "search"
        case .date: "search_by_date"
        }
    }
}

struct SearchHit: Identifiable, Hashable, Sendable {
    let id: String
    let isComment: Bool
    let title: String?
    let url: URL?
    let author: String?
    let points: Int?
    let commentCount: Int?
    let createdAt: Date?
    let storyId: String?
    let storyTitle: String?
    let commentSnippet: String?

    var asPost: Post {
        if isComment {
            return Post(
                id: id,
                text: commentSnippet,
                authorId: author,
                postedDate: createdAt,
                kind: .comment,
                storyId: storyId,
                storyTitle: storyTitle
            )
        }
        return Post(
            id: id,
            title: title,
            link: url,
            score: points,
            authorId: author,
            postedDate: createdAt,
            commentCount: commentCount,
            kind: .normal
        )
    }
}

struct SearchPage: Sendable {
    let hits: [SearchHit]
    let page: Int
    let totalPages: Int

    var hasMore: Bool {
        page + 1 < totalPages
    }
}

enum SearchAPI {
    private struct AlgoliaResponse: Decodable {
        struct Hit: Decodable {
            let objectID: String
            let title: String?
            let url: String?
            let author: String?
            let points: Int?
            let num_comments: Int?
            let created_at_i: TimeInterval?
            let comment_text: String?
            let story_id: Int?
            let story_title: String?
            let _tags: [String]?
        }

        let hits: [Hit]
        let page: Int
        let nbPages: Int
    }

    static func searchURL(query: String, scope: SearchScope, sort: SearchSort, page: Int = 0) -> URL? {
        var components = URLComponents(string: "https://hn.algolia.com/api/v1/\(sort.endpointPath)")
        var items = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "hitsPerPage", value: "25")
        ]
        if let tag = scope.algoliaTag {
            items.append(URLQueryItem(name: "tags", value: tag))
        }
        components?.queryItems = items
        return components?.url
    }

    static func decode(_ data: Data) throws -> SearchPage {
        let decoded = try JSONDecoder().decode(AlgoliaResponse.self, from: data)
        let hits: [SearchHit] = decoded.hits.map { raw in
            let isComment = raw._tags?.contains("comment") == true || raw.comment_text != nil
            let snippet: String? = raw.comment_text.flatMap { html -> String? in
                guard let doc = try? SwiftSoup.parseBodyFragment(html),
                      let body = doc.body()
                else {
                    return html
                }
                let parsed = Parse.hnRichText(body).plainText
                return parsed.isEmpty ? nil : parsed
            }
            return SearchHit(
                id: raw.objectID,
                isComment: isComment,
                title: raw.title,
                url: raw.url.flatMap(URL.init(string:)),
                author: raw.author,
                points: raw.points,
                commentCount: raw.num_comments,
                createdAt: raw.created_at_i.map { Date(timeIntervalSince1970: $0) },
                storyId: raw.story_id.map(String.init),
                storyTitle: raw.story_title,
                commentSnippet: snippet
            )
        }
        return SearchPage(hits: hits, page: decoded.page, totalPages: decoded.nbPages)
    }

    static func search(query: String, scope: SearchScope, sort: SearchSort, page: Int = 0) async throws -> SearchPage {
        guard let url = searchURL(query: query, scope: scope, sort: sort, page: page) else {
            throw TangerineError.generic(.cannotCreateUrl)
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse else {
            throw TangerineError.generic(.notHttpResponse)
        }
        guard (200 ... 299).contains(http.statusCode) else {
            throw TangerineError.network(http.statusCode)
        }
        return try decode(data)
    }
}
