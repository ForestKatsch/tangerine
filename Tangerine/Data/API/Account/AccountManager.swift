//
//  AccountManager.swift
//  Tangerine
//
//  Created by Forest Katsch on 12/5/26.
//

import Foundation
import Observation
import OSLog
import Security
import SwiftSoup

private let l = Logger(category: "Account")

enum AccountError: LocalizedError, Sendable, Equatable {
    case notSignedIn
    case invalidCredentials
    case validationRequired
    case missingAuthToken
    case cannotVote
    case serverMessage(String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn:
            String(localized: "account.error.not-signed-in")
        case .invalidCredentials:
            String(localized: "account.error.invalid-credentials")
        case .validationRequired:
            String(localized: "account.error.validation-required")
        case .missingAuthToken:
            String(localized: "account.error.missing-token")
        case .cannotVote:
            String(localized: "account.error.cannot-vote")
        case let .serverMessage(message):
            message
        }
    }
}

/// Manages the user's Hacker News session cookie (persisted in Keychain — passwords are never stored)
/// and performs authenticated HN actions (voting, favoriting, replying, submitting).
@MainActor
@Observable
final class AccountManager {
    static let shared = AccountManager()

    private(set) var username: String?
    private(set) var karma: Int?

    /// Local optimistic overrides so votes, favorites, and hides feel instantaneous across views
    /// before the next server refresh completes.
    private var optimisticVotes: [String: VoteDirection] = [:]
    private var optimisticFavorites: [String: Bool] = [:]
    private(set) var hiddenPostIDs: Set<String> = []

    var isSignedIn: Bool {
        username != nil
    }

    private let keychain: KeychainStore?

    init(useKeychain: Bool = true) {
        self.keychain = useKeychain ? KeychainStore(service: "com.forestkatsch.tangerine.hn-session") : nil
        if let cookieValue = keychain?.load(account: "user-cookie"),
           let parsedUser = Self.username(fromCookieValue: cookieValue)
        {
            Self.installSessionCookie(value: cookieValue)
            self.username = parsedUser
        }
    }

    /// Returns the effective vote direction for `itemId`, preferring any local optimistic update.
    func voteDirection(itemId: String, serverDirection: VoteDirection) -> VoteDirection {
        optimisticVotes[itemId] ?? serverDirection
    }

    /// Returns the effective upvote state for `itemId`, preferring any local optimistic toggle.
    func isUpvoted(itemId: String, serverValue: Bool) -> Bool {
        voteDirection(itemId: itemId, serverDirection: serverValue ? .up : .none) == .up
    }

    /// Returns the effective favorite state for `itemId`, preferring any local optimistic toggle.
    func isFavorited(itemId: String, serverValue: Bool) -> Bool {
        optimisticFavorites[itemId] ?? serverValue
    }

    /// Returns the adjusted score reflecting any local optimistic vote delta.
    func adjustedScore(itemId: String, serverScore: Int?, serverUpvoted: Bool) -> Int? {
        guard let serverScore else { return nil }
        let serverDirection: VoteDirection = serverUpvoted ? .up : .none
        guard let local = optimisticVotes[itemId], local != serverDirection else {
            return serverScore
        }
        return serverScore + (local.rawValue - serverDirection.rawValue)
    }

    /// Signs into Hacker News with `username` and `password`. Only the resulting `user` session
    /// cookie is stored in Keychain; the password is discarded immediately.
    func signIn(username rawUsername: String, password: String) async throws {
        let trimmedUser = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUser.isEmpty, !password.isEmpty else {
            throw AccountError.invalidCredentials
        }

        Self.clearSessionCookies()

        let document = try await API.postForm(
            API.loginURL,
            fields: [
                ("acct", trimmedUser),
                ("pw", password),
                ("goto", "news")
            ]
        )

        if let cookie = Self.currentSessionCookie(),
           let authenticatedUser = Self.username(fromCookieValue: cookie.value)
        {
            keychain?.save(cookie.value, account: "user-cookie")
            self.username = authenticatedUser
            self.karma = Parse.sessionKarma(in: document)
            optimisticVotes.removeAll()
            optimisticFavorites.removeAll()
            return
        }

        let bodyText = (try? document.body()?.text()) ?? ""
        if bodyText.localizedCaseInsensitiveContains("Bad login") {
            throw AccountError.invalidCredentials
        }
        if bodyText.localizedCaseInsensitiveContains("Validation required") {
            throw AccountError.validationRequired
        }
        if !bodyText.isEmpty {
            throw AccountError.serverMessage(String(bodyText.prefix(200)))
        }
        throw AccountError.invalidCredentials
    }

    func signOut() {
        keychain?.delete(account: "user-cookie")
        Self.clearSessionCookies()
        username = nil
        karma = nil
        optimisticVotes.removeAll()
        optimisticFavorites.removeAll()
        hiddenPostIDs.removeAll()
    }

    /// Refreshes the signed-in user's karma from their profile page.
    func refreshKarma() async {
        guard let username else { return }
        if let user = try? await FetchUser(userId: username).fetch() {
            karma = user.karma
        }
    }

    // MARK: - Authenticated Actions

    /// Toggles an upvote on a post or comment. Uses `knownAuth` when available, otherwise fetches
    /// a fresh auth token from the item page first.
    func toggleUpvote(itemId: String, currentlyUpvoted: Bool, knownAuth: String?) async throws {
        let current: VoteDirection = currentlyUpvoted ? .up : .none
        let target: VoteDirection = currentlyUpvoted ? .none : .up
        try await setVote(itemId: itemId, from: current, to: target, knownAuth: knownAuth)
    }

    /// Sets the signed-in user's vote direction on an item (`.up`, `.down`, or `.none`). When
    /// switching directly between `.up` and `.down`, clears the existing vote with `how=un` first
    /// as required by Hacker News.
    func setVote(
        itemId: String,
        from current: VoteDirection,
        to target: VoteDirection,
        knownAuth: String?
    ) async throws {
        guard isSignedIn else { throw AccountError.notSignedIn }
        guard current != target else { return }

        optimisticVotes[itemId] = target

        do {
            let auth: String
            if let knownAuth, !knownAuth.isEmpty {
                auth = knownAuth
            } else {
                let page = try await API.fetchHTML(API.itemURL(id: itemId))
                auth = try Self.resolveVoteAuth(in: page, itemId: itemId)
            }

            // Clear any existing opposite vote before applying the new one.
            if current != .none {
                let unResponse = try await API.fetchHTML(API.voteURL(id: itemId, how: "un", auth: auth))
                try Self.checkActionResponse(unResponse)
            }

            switch target {
            case .up:
                let response = try await API.fetchHTML(API.voteURL(id: itemId, how: "up", auth: auth))
                try Self.checkActionResponse(response)
            case .down:
                let response = try await API.fetchHTML(API.voteURL(id: itemId, how: "down", auth: auth))
                try Self.checkActionResponse(response)
            case .none:
                break
            }
        } catch {
            // Revert optimistic state on failure.
            optimisticVotes[itemId] = current
            throw error
        }
    }

    /// Toggles favorite status on a post or comment.
    func toggleFavorite(itemId: String, currentlyFavorited: Bool, knownAuth: String?) async throws {
        guard isSignedIn else { throw AccountError.notSignedIn }

        let targetState = !currentlyFavorited
        optimisticFavorites[itemId] = targetState

        do {
            let auth: String
            if let knownAuth, !knownAuth.isEmpty {
                auth = knownAuth
            } else {
                let page = try await API.fetchHTML(API.itemURL(id: itemId))
                guard let fresh = Parse.favoriteState(in: page).auth else {
                    throw AccountError.missingAuthToken
                }
                auth = fresh
            }

            let response = try await API.fetchHTML(
                API.favoriteURL(id: itemId, auth: auth, unfavorite: !targetState)
            )
            try Self.checkActionResponse(response)
        } catch {
            optimisticFavorites[itemId] = currentlyFavorited
            throw error
        }
    }

    /// Posts a reply to a story or comment (`parentId`).
    func reply(to parentId: String, text: String, knownHmac: String? = nil) async throws {
        guard isSignedIn else { throw AccountError.notSignedIn }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let hmac: String
        if let knownHmac, !knownHmac.isEmpty {
            hmac = knownHmac
        } else {
            let replyPage = try await API.fetchHTML(API.replyURL(id: parentId))
            guard let freshHmac = Parse.replyHmac(in: replyPage) else {
                let fallbackPage = try await API.fetchHTML(API.itemURL(id: parentId))
                guard let itemHmac = Parse.replyHmac(in: fallbackPage) else {
                    throw AccountError.missingAuthToken
                }
                hmac = itemHmac
                let response = try await API.postForm(
                    API.commentPostURL,
                    fields: [
                        ("parent", parentId),
                        ("goto", "item?id=\(parentId)"),
                        ("hmac", hmac),
                        ("text", trimmed)
                    ]
                )
                try Self.checkActionResponse(response)
                return
            }
            hmac = freshHmac
        }

        let response = try await API.postForm(
            API.commentPostURL,
            fields: [
                ("parent", parentId),
                ("goto", "item?id=\(parentId)"),
                ("hmac", hmac),
                ("text", trimmed)
            ]
        )
        try Self.checkActionResponse(response)
    }

    /// Submits a new story (URL and/or text) to Hacker News.
    func submitPost(title: String, url: String, text: String) async throws {
        guard isSignedIn else { throw AccountError.notSignedIn }

        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !cleanURL.isEmpty || !cleanText.isEmpty else { return }

        let submitPage = try await API.fetchHTML(API.submitURL)
        guard let fnid = submitPage.attr("value", of: #"form input[name="fnid"]"#) else {
            throw AccountError.missingAuthToken
        }
        let fnop = submitPage.attr("value", of: #"form input[name="fnop"]"#) ?? "submit-page"

        let response = try await API.postForm(
            API.submitPostURL,
            fields: [
                ("fnid", fnid),
                ("fnop", fnop),
                ("title", cleanTitle),
                ("url", cleanURL),
                ("text", cleanText)
            ]
        )
        try Self.checkActionResponse(response)
    }

    /// Hides a post from the signed-in user's feeds.
    func hide(postId: String, knownAuth: String?) async throws {
        guard isSignedIn else { throw AccountError.notSignedIn }

        hiddenPostIDs.insert(postId)
        do {
            let auth: String
            if let knownAuth, !knownAuth.isEmpty {
                auth = knownAuth
            } else {
                let page = try await API.fetchHTML(API.itemURL(id: postId))
                guard let fresh = Parse.hideAuth(in: page) else {
                    throw AccountError.missingAuthToken
                }
                auth = fresh
            }
            let response = try await API.fetchHTML(API.hideURL(id: postId, auth: auth))
            try Self.checkActionResponse(response)
        } catch {
            hiddenPostIDs.remove(postId)
            throw error
        }
    }

    /// Fetches the raw editable text and `hmac` for one of the user's own recent comments.
    func fetchEditableComment(id: String) async throws -> (text: String, hmac: String) {
        guard isSignedIn else { throw AccountError.notSignedIn }
        let page = try await API.fetchHTML(API.editURL(id: id))
        guard let hmac = page.attr("value", of: #"form input[name="hmac"]"#),
              let textarea = page.first(#"form textarea[name="text"]"#)
        else {
            throw AccountError.missingAuthToken
        }
        let text = (try? textarea.text()) ?? ""
        return (text, hmac)
    }

    /// Saves an edited comment back to Hacker News.
    func editComment(id: String, text: String, hmac: String) async throws {
        guard isSignedIn else { throw AccountError.notSignedIn }
        let response = try await API.postForm(
            API.editPostURL,
            fields: [
                ("id", id),
                ("hmac", hmac),
                ("text", text)
            ]
        )
        try Self.checkActionResponse(response)
    }

    /// Deletes one of the user's own recent comments.
    func deleteComment(id: String) async throws {
        guard isSignedIn else { throw AccountError.notSignedIn }
        let confirmPage = try await API.fetchHTML(API.deleteConfirmURL(id: id))
        guard let hmac = confirmPage.attr("value", of: #"form input[name="hmac"]"#) else {
            throw AccountError.missingAuthToken
        }
        let response = try await API.postForm(
            API.deletePostURL,
            fields: [
                ("id", id),
                ("hmac", hmac),
                ("d", "Yes")
            ]
        )
        try Self.checkActionResponse(response)
    }

    // MARK: - Helpers

    /// Extracts a vote `auth` token from an item page, distinguishing between an expired session
    /// (`missingAuthToken`) and an item that HN does not allow voting on (`cannotVote`, e.g.
    /// flagged, deleted, archived, or authored by the signed-in user).
    nonisolated static func resolveVoteAuth(in document: Document, itemId: String) throws -> String {
        if let auth = Parse.voteState(in: document, itemId: itemId).auth {
            return auth
        }
        if Parse.sessionUsername(in: document) != nil {
            throw AccountError.cannotVote
        }
        throw AccountError.missingAuthToken
    }

    nonisolated static func username(fromCookieValue value: String) -> String? {
        guard let amp = value.firstIndex(of: "&") else { return nil }
        let user = String(value[..<amp]).trimmingCharacters(in: .whitespacesAndNewlines)
        return user.isEmpty ? nil : user
    }

    private static func currentSessionCookie() -> HTTPCookie? {
        HTTPCookieStorage.shared.cookies(for: API.baseURL)?
            .first(where: { $0.name == "user" && !$0.value.isEmpty })
    }

    private static func installSessionCookie(value: String) {
        let properties: [HTTPCookiePropertyKey: Any] = [
            .domain: "news.ycombinator.com",
            .path: "/",
            .name: "user",
            .value: value,
            .secure: "TRUE"
        ]
        if let cookie = HTTPCookie(properties: properties) {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }

    private static func clearSessionCookies() {
        guard let cookies = HTTPCookieStorage.shared.cookies(for: API.baseURL) else { return }
        for cookie in cookies where cookie.name == "user" {
            HTTPCookieStorage.shared.deleteCookie(cookie)
        }
    }

    private static func checkActionResponse(_ document: Document) throws {
        // Normal HN pages wrap content in `#hnmain`. Plain-text error responses (rate limits,
        // expired auth tokens, login prompts) omit `#hnmain` and put the message directly in `<body>`.
        if document.first("#hnmain") != nil {
            return
        }

        let bodyText = (try? document.body()?.text())?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !bodyText.isEmpty else { return }

        if bodyText.localizedCaseInsensitiveContains("logged in") || bodyText.localizedCaseInsensitiveContains("login") {
            throw AccountError.notSignedIn
        }

        l.warning("HN action returned message: \(bodyText)")
        throw AccountError.serverMessage(String(bodyText.prefix(240)))
    }
}

/// Minimal Keychain wrapper for storing the HN session cookie value safely.
private struct KeychainStore: Sendable {
    let service: String

    func save(_ value: String, account: String) {
        guard let data = value.data(using: .utf8) else { return }
        delete(account: account)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData as String: data
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
