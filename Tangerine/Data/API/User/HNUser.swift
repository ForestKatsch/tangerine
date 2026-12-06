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
