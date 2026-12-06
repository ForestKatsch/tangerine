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
        case new
        case ask
        case show
        case jobs

        var id: Self { self }
    }

    static let baseURL = URL(string: "https://news.ycombinator.com/")!

    static func itemURL(id: String) -> URL {
        URL(string: "https://news.ycombinator.com/item?id=\(id)")!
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
