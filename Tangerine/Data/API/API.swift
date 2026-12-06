//
//  API.swift
//  Tangerine
//
//  Created by Forest Katsch on 9/14/23.
//

import Foundation
import os
import SwiftSoup

private let l = Logger(category: "API")

/// Hacker News, scraped from its HTML pages.
enum API {
    /// `String`-backed so a selected listing can round-trip through `@SceneStorage`.
    enum ListingType: String, Hashable, Identifiable, CaseIterable, Sendable {
        case news
        case best
        case new
        case ask
        case show
        case jobs

        var id: Self { self }
    }

    static let baseURL = URL(string: "https://news.ycombinator.com/")!
    static let loginURL = URL(string: "https://news.ycombinator.com/login")!
    static let commentPostURL = URL(string: "https://news.ycombinator.com/comment")!
    static let submitURL = URL(string: "https://news.ycombinator.com/submit")!
    static let submitPostURL = URL(string: "https://news.ycombinator.com/r")!
    static let editPostURL = URL(string: "https://news.ycombinator.com/xedit")!
    static let deletePostURL = URL(string: "https://news.ycombinator.com/xdelete")!

    static func editURL(id: String) -> URL {
        URL(string: "https://news.ycombinator.com/edit?id=\(id)")!
    }

    static func deleteConfirmURL(id: String) -> URL {
        URL(string: "https://news.ycombinator.com/delete-confirm?id=\(id)")!
    }

    static func hideURL(id: String, auth: String) -> URL {
        var components = URLComponents(string: "https://news.ycombinator.com/hide")!
        components.queryItems = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "auth", value: auth)
        ]
        return components.url!
    }

    static func itemURL(id: String) -> URL {
        URL(string: "https://news.ycombinator.com/item?id=\(id)")!
    }

    static func replyURL(id: String) -> URL {
        URL(string: "https://news.ycombinator.com/reply?id=\(id)")!
    }

    static func userURL(id: String) -> URL {
        var components = URLComponents(string: "https://news.ycombinator.com/user")!
        components.queryItems = [URLQueryItem(name: "id", value: id)]
        return components.url!
    }

    static func userSubmissionsURL(id: String) -> URL {
        var components = URLComponents(string: "https://news.ycombinator.com/submitted")!
        components.queryItems = [URLQueryItem(name: "id", value: id)]
        return components.url!
    }

    static func userCommentsURL(id: String) -> URL {
        var components = URLComponents(string: "https://news.ycombinator.com/threads")!
        components.queryItems = [URLQueryItem(name: "id", value: id)]
        return components.url!
    }

    static func userFavoritesURL(id: String) -> URL {
        var components = URLComponents(string: "https://news.ycombinator.com/favorites")!
        components.queryItems = [URLQueryItem(name: "id", value: id)]
        return components.url!
    }

    static func userUpvotedURL(id: String) -> URL {
        var components = URLComponents(string: "https://news.ycombinator.com/upvoted")!
        components.queryItems = [URLQueryItem(name: "id", value: id)]
        return components.url!
    }

    static func voteURL(id: String, how: String, auth: String) -> URL {
        var components = URLComponents(string: "https://news.ycombinator.com/vote")!
        components.queryItems = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "how", value: how),
            URLQueryItem(name: "auth", value: auth)
        ]
        return components.url!
    }

    static func favoriteURL(id: String, auth: String, unfavorite: Bool = false) -> URL {
        var components = URLComponents(string: "https://news.ycombinator.com/fave")!
        var items = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "auth", value: auth)
        ]
        if unfavorite {
            items.append(URLQueryItem(name: "un", value: "t"))
        }
        components.queryItems = items
        return components.url!
    }

    /// Recognizes internal Hacker News links (`item?id=...` and `user?id=...`) so they can be
    /// opened natively in the navigation stack instead of bouncing out to Safari.
    static func destination(for url: URL) -> HNDestination? {
        guard let host = url.host()?.lowercased(),
              host == "news.ycombinator.com" || host == "www.news.ycombinator.com",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let id = components.queryItems?.first(where: { $0.name == "id" })?.value,
              !id.isEmpty
        else {
            return nil
        }

        switch components.path {
        case "/item":
            return .post(Post(id: id))
        case "/user":
            return .user(id)
        default:
            return nil
        }
    }

    private static let userAgent =
        "Tangerine / \(Bundle.main.appVersionLong ?? "?") (build #\(Bundle.main.appBuild ?? "?"))"

    /// Fetches and parses the HTML page at `url`.
    static func fetchHTML(_ url: URL, cachePolicy: URLRequest.CachePolicy = .reloadIgnoringCacheData) async throws -> Document {
        let html = try await String(decoding: fetch(URLRequest(url: url, cachePolicy: cachePolicy)), as: UTF8.self)

        if html.isEmpty {
            throw TangerineError.generic(.cannotConvertToUtf8)
        }

        guard let document = try? SwiftSoup.parse(html) else {
            throw TangerineError.generic(.cannotParseHtml)
        }

        return document
    }

    /// Sends an `application/x-www-form-urlencoded` POST request and returns the resulting HTML document.
    static func postForm(_ url: URL, fields: [(String, String)]) async throws -> Document {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringCacheData)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = formEncodedBody(fields).data(using: .utf8)

        let html = try await String(decoding: fetch(request), as: UTF8.self)
        guard !html.isEmpty else {
            throw TangerineError.generic(.cannotConvertToUtf8)
        }
        guard let document = try? SwiftSoup.parse(html) else {
            throw TangerineError.generic(.cannotParseHtml)
        }
        return document
    }

    /// Strict `application/x-www-form-urlencoded` encoding (escaping `&`, `=`, `+`, etc.).
    static func formEncodedBody(_ fields: [(String, String)]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        return fields
            .map { key, value in
                let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let encodedValue = value
                    .addingPercentEncoding(withAllowedCharacters: allowed)?
                    .replacingOccurrences(of: "%20", with: "+") ?? value
                return "\(encodedKey)=\(encodedValue)"
            }
            .joined(separator: "&")
    }

    /// Fetches `request`, turning any failure — including a non-2xx status — into a `TangerineError`.
    private static func fetch(_ request: URLRequest) async throws -> Data {
        var request = request
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let description = "\(request.httpMethod ?? "??") \(request.url?.absoluteString ?? "??")"
        l.trace("\(description)")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)

            guard let response = response as? HTTPURLResponse else {
                throw TangerineError.generic(.notHttpResponse)
            }

            guard (200 ... 299).contains(response.statusCode) else {
                l.trace("request unsuccessful: \(response.statusCode) \(description)")
                throw TangerineError.network(response.statusCode)
            }

            return data
        } catch {
            throw TangerineError.from(error)
        }
    }
}
