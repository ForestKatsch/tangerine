//
//  HNUser.swift
//  Tangerine
//
//  Created by Forest Katsch on 12/5/26.
//

import Aquifer
import Foundation
import SwiftSoup

struct HNUser: Identifiable, Hashable, Sendable {
    let id: String
    let createdDate: Date?
    let createdText: String?
    let karma: Int?
    let about: HNText?

    var hnUrl: URL {
        API.userURL(id: id)
    }

    var submissionsUrl: URL {
        API.userSubmissionsURL(id: id)
    }

    var commentsUrl: URL {
        API.userCommentsURL(id: id)
    }

    static func parse(fromUserPage document: Document, userId: String) throws -> HNUser {
        guard let main = document.first("#hnmain"),
              let rows = try? main.select("tr#bigbox table > tbody > tr"),
              !rows.isEmpty()
        else {
            throw TangerineError.generic(.cannotParseHtml, context: "user")
        }

        var foundUser: String?
        var createdDate: Date?
        var createdText: String?
        var karma: Int?
        var about: HNText?

        for row in rows {
            let cells = try row.select("> td")
            guard cells.size() >= 2 else { continue }
            let label = (try? cells.get(0).text())?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let valueCell = cells.get(1)

            switch label {
            case "user:":
                foundUser = (try? valueCell.text())?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let timestamp = try? valueCell.attr("timestamp"), let epoch = TimeInterval(timestamp) {
                    createdDate = Date(timeIntervalSince1970: epoch)
                }

            case "created:":
                let text = (try? valueCell.text())?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let text, !text.isEmpty {
                    createdText = text
                }

            case "karma:":
                if let text = try? valueCell.text() {
                    karma = Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
                }

            case "about:":
                let parsed = Parse.hnRichText(valueCell)
                if !parsed.isEmpty {
                    about = parsed
                }

            default:
                continue
            }
        }

        guard let resolvedId = foundUser, !resolvedId.isEmpty else {
            throw TangerineError.generic(.cannotParseHtml, context: "user")
        }

        return HNUser(
            id: resolvedId,
            createdDate: createdDate,
            createdText: createdText,
            karma: karma,
            about: about
        )
    }

    static var placeholder: HNUser {
        HNUser(
            id: "zlsa",
            createdDate: Date(timeIntervalSince1970: 1_273_014_226),
            createdText: "May 4, 2010",
            karma: 12_345,
            about: HNText("Designer & engineer building Tangerine.\n\nhttps://forestkatsch.com")
        )
    }
}

struct FetchUser: Query {
    let userId: String

    func fetch() async throws -> HNUser {
        let url = API.userURL(id: userId)
        return try await HNUser.parse(fromUserPage: API.fetchHTML(url), userId: userId)
    }
}

struct FetchUserSubmissions: Query {
    let userId: String

    func fetch() async throws -> [Post] {
        let url = API.userSubmissionsURL(id: userId)
        do {
            return try await Post.parse(fromListingPage: API.fetchHTML(url), url: url)
        } catch TangerineError.noMoreResults {
            return []
        }
    }
}

struct FetchUserFavorites: Query {
    let userId: String

    func fetch() async throws -> [Post] {
        let url = API.userFavoritesURL(id: userId)
        do {
            return try await Post.parse(fromListingPage: API.fetchHTML(url), url: url)
        } catch TangerineError.noMoreResults {
            return []
        }
    }
}

struct UserComment: Identifiable, Hashable, Sendable {
    let id: String
    let authorId: String?
    let postedDate: Date?
    let content: HNText?
    let storyId: String?
    let storyTitle: String?
    let parentId: String?
    let upvoteAuth: String?
    let isUpvoted: Bool

    var asPost: Post {
        Post(
            id: id,
            content: content,
            authorId: authorId,
            postedDate: postedDate,
            kind: .comment,
            parentId: parentId,
            storyId: storyId,
            storyTitle: storyTitle,
            upvoteAuth: upvoteAuth,
            isUpvoted: isUpvoted
        )
    }

    /// Parses a user's comment history from `https://news.ycombinator.com/threads?id=<userId>`.
    /// HN's threads page includes replies to the user's comments at indent > 0, so we filter to
    /// the user's own entries (matching `authorId` case-insensitively, or indent 0 as fallback).
    static func parse(fromThreadsPage document: Document, userId: String) throws -> [UserComment] {
        guard let main = document.first("#hnmain") else {
            throw TangerineError.generic(.cannotParseHtml, context: "#hnmain")
        }

        let rows = try main.select("tr.athing.comtr")
        let targetUser = userId.lowercased()

        return rows.compactMap { row -> UserComment? in
            let header = row.first("span.comhead")
            let author = header?.hnUser()
            let indent = row.attr("indent", of: "td.ind[indent]").flatMap(Int.init) ?? 0
            if let author, author.lowercased() != targetUser {
                return nil
            }
            if author == nil, indent > 0 {
                return nil
            }

            let commentId = row.id()
            guard !commentId.isEmpty else { return nil }

            let commtext = row.first("div.comment > .commtext") ?? row.first("div.comment .commtext")
            let body = commtext ?? row.first("div.comment")
            let vote = Parse.voteState(in: row, itemId: commentId)

            let storyLink = header?.first("span.onstory a")
            let storyId = extractItemID(from: storyLink)
            let storyTitle = (try? storyLink?.text()).flatMap { $0.isEmpty ? nil : $0 }
            let parentId = extractItemID(from: header?.first(#"span.navs a:containsOwn(parent)"#))

            return UserComment(
                id: commentId,
                authorId: author,
                postedDate: header?.attr("title", of: ".age").flatMap(Parse.date(fromSubline:)),
                content: body.map(Parse.hnRichText),
                storyId: storyId,
                storyTitle: storyTitle,
                parentId: parentId,
                upvoteAuth: vote.auth,
                isUpvoted: vote.isUpvoted
            )
        }
    }

    private static func extractItemID(from link: Element?) -> String? {
        guard let href = try? link?.attr("href"),
              let url = URL(string: href, relativeTo: API.baseURL),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: true)
        else {
            return nil
        }
        return components.queryItems?.first(where: { $0.name == "id" })?.value
    }
}

struct FetchUserComments: Query {
    let userId: String

    func fetch() async throws -> [UserComment] {
        let url = API.userCommentsURL(id: userId)
        return try await UserComment.parse(fromThreadsPage: API.fetchHTML(url), userId: userId)
    }
}

struct FetchUserUpvoted: Query {
    let userId: String

    func fetch() async throws -> [Post] {
        let url = API.userUpvotedURL(id: userId)
        do {
            return try await Post.parse(fromListingPage: API.fetchHTML(url), url: url)
        } catch TangerineError.noMoreResults {
            return []
        }
    }
}
