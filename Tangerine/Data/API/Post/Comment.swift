//
//  Comment.swift
//  Tangerine
//
//  Created by Forest Katsch on 1/20/24.
//

import Foundation

struct Comment: Identifiable, Hashable, Sendable {
    let id: String
    let content: HNText?
    let score: Int?
    let authorId: String?
    let postedDate: Date?

    /// Nesting depth, taken straight from the parsed HTML (`td.ind[indent]`).
    let indent: Int
    let children: [Comment]
    let upvoteAuth: String?
    let isUpvoted: Bool
    let isDownvoted: Bool
    let canDownvote: Bool
    let canEdit: Bool
    let canDelete: Bool

    var voteDirection: VoteDirection {
        if isUpvoted { return .up }
        if isDownvoted { return .down }
        return .none
    }

    var text: String? {
        content?.plainText
    }

    init(
        id: String,
        text: String? = nil,
        content: HNText? = nil,
        score: Int? = nil,
        authorId: String? = nil,
        postedDate: Date? = nil,
        indent: Int = 0,
        children: [Comment] = [],
        upvoteAuth: String? = nil,
        isUpvoted: Bool = false,
        isDownvoted: Bool = false,
        canDownvote: Bool = false,
        canEdit: Bool = false,
        canDelete: Bool = false
    ) {
        self.id = id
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
        self.indent = indent
        self.children = children
        self.upvoteAuth = upvoteAuth
        self.isUpvoted = isUpvoted
        self.isDownvoted = isDownvoted
        self.canDownvote = canDownvote
        self.canEdit = canEdit
        self.canDelete = canDelete
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (a: Comment, b: Comment) -> Bool {
        a.id == b.id
    }

    func with(children: [Comment]) -> Comment {
        Comment(
            id: id,
            content: content,
            score: score,
            authorId: authorId,
            postedDate: postedDate,
            indent: indent,
            children: children,
            upvoteAuth: upvoteAuth,
            isUpvoted: isUpvoted,
            isDownvoted: isDownvoted,
            canDownvote: canDownvote,
            canEdit: canEdit,
            canDelete: canDelete
        )
    }

    var hnUrl: URL {
        API.itemURL(id: id)
    }

    /// Downvoted comments fade out, down to 10% at a score of -9.
    var opacity: CGFloat {
        guard let score, score < 0 else {
            return 1
        }

        return 1 - CGFloat(min(-score, 9)) / 9 * 0.9
    }
}
