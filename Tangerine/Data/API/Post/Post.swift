//
//  Post.swift
//  Tangerine
//
//  Created by Forest Katsch on 9/14/23.
//

import Foundation
import SwiftUI

struct PollOption: Identifiable, Hashable, Sendable {
    let id: String
    let text: String
    let score: Int?
    let upvoteAuth: String?
    let isUpvoted: Bool

    init(id: String, text: String, score: Int? = nil, upvoteAuth: String? = nil, isUpvoted: Bool = false) {
        self.id = id
        self.text = text
        self.score = score
        self.upvoteAuth = upvoteAuth
        self.isUpvoted = isUpvoted
    }
}

struct Post: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case normal
        case job
        case comment

        var name: LocalizedStringKey {
            switch self {
            case .normal: "post.kind.normal"
            case .job: "post.kind.job"
            case .comment: "post.kind.comment"
            }
        }

        var systemImage: String {
            switch self {
            case .normal: "link"
            case .job: "briefcase.fill"
            case .comment: "text.bubble"
            }
        }
    }

    let id: String
    let title: String?
    let link: URL?
    let content: HNText?
    let score: Int?
    let authorId: String?
    let postedDate: Date?
    let commentCount: Int?
    let kind: Kind?
    let comments: [Comment]
    let nextCommentsURL: URL?
    let pollOptions: [PollOption]
    /// Present when this item is a comment permalink (`item?id=<commentId>`).
    let parentId: String?
    let storyId: String?
    let storyTitle: String?
    /// Authenticated action tokens parsed from signed-in HN pages.
    let upvoteAuth: String?
    let isUpvoted: Bool
    let favoriteAuth: String?
    let isFavorited: Bool
    let hideAuth: String?
    let replyHmac: String?

    var text: String? {
        content?.plainText
    }

    init(
        id: String,
        title: String? = nil,
        link: URL? = nil,
        text: String? = nil,
        content: HNText? = nil,
        score: Int? = nil,
        authorId: String? = nil,
        postedDate: Date? = nil,
        commentCount: Int? = nil,
        kind: Kind? = nil,
        comments: [Comment] = [],
        nextCommentsURL: URL? = nil,
        pollOptions: [PollOption] = [],
        parentId: String? = nil,
        storyId: String? = nil,
        storyTitle: String? = nil,
        upvoteAuth: String? = nil,
        isUpvoted: Bool = false,
        favoriteAuth: String? = nil,
        isFavorited: Bool = false,
        hideAuth: String? = nil,
        replyHmac: String? = nil
    ) {
        self.id = id
        self.title = title
        self.link = link
        if let content, !content.isEmpty {
            self.content = content
        } else if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.content = HNText(text)
        } else {
            self.content = nil
        }
        self.score = score
        self.authorId = authorId
        self.postedDate = postedDate
        self.commentCount = commentCount
        self.kind = kind
        self.comments = comments
        self.nextCommentsURL = nextCommentsURL
        self.pollOptions = pollOptions
        self.parentId = parentId
        self.storyId = storyId
        self.storyTitle = storyTitle
        self.upvoteAuth = upvoteAuth
        self.isUpvoted = isUpvoted
        self.favoriteAuth = favoriteAuth
        self.isFavorited = isFavorited
        self.hideAuth = hideAuth
        self.replyHmac = replyHmac
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (a: Post, b: Post) -> Bool {
        a.id == b.id
    }

    var hnUrl: URL {
        API.itemURL(id: id)
    }

    var likelyToContainText: Bool {
        link == nil
    }

    /// Combine a listing post (or ID-only stub) with a freshly fetched item page's full details
    /// and comments. Returns `self` unchanged if the ids differ.
    func merge(from fetched: Post) -> Post {
        guard fetched == self else {
            return self
        }

        return Post(
            id: id,
            title: fetched.title ?? title,
            link: fetched.link ?? link,
            content: fetched.content ?? content,
            score: fetched.score ?? score,
            authorId: fetched.authorId ?? authorId,
            postedDate: fetched.postedDate ?? postedDate,
            commentCount: fetched.commentCount ?? commentCount,
            kind: kind ?? fetched.kind,
            comments: fetched.comments,
            nextCommentsURL: fetched.nextCommentsURL,
            pollOptions: fetched.pollOptions.isEmpty ? pollOptions : fetched.pollOptions,
            parentId: fetched.parentId ?? parentId,
            storyId: fetched.storyId ?? storyId,
            storyTitle: fetched.storyTitle ?? storyTitle,
            upvoteAuth: fetched.upvoteAuth ?? upvoteAuth,
            isUpvoted: fetched.upvoteAuth != nil ? fetched.isUpvoted : isUpvoted,
            favoriteAuth: fetched.favoriteAuth ?? favoriteAuth,
            isFavorited: fetched.favoriteAuth != nil ? fetched.isFavorited : isFavorited,
            hideAuth: fetched.hideAuth ?? hideAuth,
            replyHmac: fetched.replyHmac ?? replyHmac
        )
    }

    static var placeholder: Post {
        let reply = Comment(id: UUID().uuidString, text: "Hello, world!", authorId: "joseph", indent: 1)
        let comment = Comment(id: UUID().uuidString, text: "First", authorId: "zlsa", indent: 0, children: [reply])

        return Post(
            id: UUID().uuidString, title: "Show HN: Tangerine for Hacker News open-source iOS app",
            link: URL(string: "https://forestkatsch.com/"), score: 128, authorId: "zlsa",
            commentCount: 32, kind: .normal, comments: [comment]
        )
    }
}
