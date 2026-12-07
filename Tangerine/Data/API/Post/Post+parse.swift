//
//  Post+parse.swift
//  Tangerine
//
//  Created by Forest Katsch on 9/14/23.
//

import Foundation
import OSLog
import SwiftSoup

private let l = Logger(category: "API+Post")

extension Post {
    static func parse(fromPostPage document: Document, postId: String) throws -> Post {
        guard let main = document.first("#hnmain") else {
            throw TangerineError.generic(.cannotParseHtml, context: "#hnmain")
        }

        guard let postContainer = main.first("> tbody table.fatitem") else {
            throw TangerineError.generic(.cannotParseHtml, context: ".fatitem")
        }

        // HN emits the comment tree on every item page, empty ones included — a post with no
        // replies still gets a bare `<table class="comment-tree"></table>`. So a missing table
        // means we were handed a page we don't understand, and that's an error: returning an empty
        // post instead would be indistinguishable from a post nobody has replied to.
        guard let commentContainer = main.first("table.comment-tree") else {
            throw TangerineError.generic(.cannotParseHtml, context: ".comment-tree")
        }

        // Rows are direct children of the table's implied `tbody`, which the HTML parser only
        // synthesizes once there's at least one row — hence matching the table, not its `tbody`,
        // above. No rows is a legitimately empty result, not a failure.
        let itemURL = API.itemURL(id: postId)
        let rows = try commentContainer.select("> tbody > tr.athing")
        let comments = tree(from: rows.compactMap(parse(commentRow:)))
        let nextCommentsURL = (commentContainer.attr("href", of: "a.morelink") ?? main.attr("href", of: "a.morelink"))
            .flatMap { URL(string: $0, relativeTo: itemURL)?.absoluteURL }

        let vote = Parse.voteState(in: postContainer, itemId: postId)
        let favorite = Parse.favoriteState(in: postContainer)
        let hideAuth = Parse.hideAuth(in: postContainer)
        let replyHmac = Parse.replyHmac(in: postContainer)

        // Comment permalink pages (`item?id=<commentId>`) have no `.titleline`; instead they put
        // `td.default span.comhead` + `div.comment` inside `.fatitem`. Checking `.titleline == nil`
        // is load-bearing because story pages ALSO contain `<span class="sitebit comhead">` (the
        // domain badge) and polls contain `<span class="comhead">` on poll options.
        if postContainer.first(".titleline") == nil,
           let comhead = postContainer.first("td.default span.comhead")
        {
            let body = postContainer.first("div.comment > .commtext")
                ?? postContainer.first("div.comment .commtext")
                ?? postContainer.first("div.comment")
            let content = body.map(Parse.hnRichText)
            let parentId = extractItemID(from: comhead.first(#"span.navs a:containsOwn(parent)"#))
            let storyLink = comhead.first("span.onstory a")
            let storyId = extractItemID(from: storyLink)
            let storyTitle = (try? storyLink?.text()).flatMap { $0.isEmpty ? nil : $0 }

            return Post(
                id: postId,
                content: content,
                authorId: comhead.hnUser(),
                postedDate: comhead.attr("title", of: ".age").flatMap(Parse.date(fromSubline:)),
                kind: .comment,
                comments: comments,
                nextCommentsURL: nextCommentsURL,
                parentId: parentId,
                storyId: storyId,
                storyTitle: storyTitle,
                upvoteAuth: vote.auth,
                isUpvoted: vote.isUpvoted,
                favoriteAuth: favorite.auth,
                isFavorited: favorite.isFavorited,
                hideAuth: hideAuth,
                replyHmac: replyHmac
            )
        }

        let titleLink = postContainer.first(".titleline > a")
        let title = (try? titleLink?.text()).flatMap { $0.isEmpty ? nil : $0 }
        var link = (try? titleLink?.attr("href")).flatMap { URL(string: $0, relativeTo: itemURL)?.absoluteURL }
        if link == itemURL {
            link = nil
        }

        let subtext = postContainer.first(".subtext")
        let score = subtext?.text(of: ".score").flatMap(Parse.int)
        let authorId = subtext?.hnUser()
        let postedDate = subtext?.attr("title", of: ".age").flatMap(Parse.date(fromSubline:))
        let commentLink = try? subtext?.select("a[href^=item]").last()
        let commentCount = (try? commentLink?.text()).flatMap(Self.parseCommentCount(from:))
        let kind: Kind = (score == nil && authorId == nil && commentCount == nil && title != nil) ? .job : .normal
        let content = postContainer.first("div.toptext").map(Parse.hnRichText)
        let pollOptions = parsePollOptions(in: postContainer)

        return Post(
            id: postId,
            title: title,
            link: link,
            content: content,
            score: score,
            authorId: authorId,
            postedDate: postedDate,
            commentCount: commentCount,
            kind: kind,
            comments: comments,
            nextCommentsURL: nextCommentsURL,
            pollOptions: pollOptions,
            upvoteAuth: vote.auth,
            isUpvoted: vote.isUpvoted,
            favoriteAuth: favorite.auth,
            isFavorited: favorite.isFavorited,
            hideAuth: hideAuth,
            replyHmac: replyHmac
        )
    }

    /// Fetches an additional page of comments (from `post.nextCommentsURL`).
    static func fetchCommentsPage(_ url: URL) async throws -> (comments: [Comment], nextURL: URL?) {
        let document = try await API.fetchHTML(url)
        guard let main = document.first("#hnmain"),
              let commentContainer = main.first("table.comment-tree")
        else {
            throw TangerineError.generic(.cannotParseHtml, context: ".comment-tree")
        }
        let rows = try commentContainer.select("> tbody > tr.athing")
        let comments = tree(from: rows.compactMap(parse(commentRow:)))
        let nextURL = (commentContainer.attr("href", of: "a.morelink") ?? main.attr("href", of: "a.morelink"))
            .flatMap { URL(string: $0, relativeTo: url)?.absoluteURL }
        return (comments, nextURL)
    }

    private static func parsePollOptions(in postContainer: Element) -> [PollOption] {
        guard let optionRows = try? postContainer.select("table tr.athing") else {
            return []
        }

        return optionRows.compactMap { row -> PollOption? in
            let optionId = row.id()
            guard !optionId.isEmpty,
                  let text = row.text(of: "td.comment")
            else {
                return nil
            }
            let nextRow = try? row.nextElementSibling()
            let score = nextRow?.text(of: ".score").flatMap(Parse.int)
            let voteInRow = Parse.voteState(in: row, itemId: optionId)
            let voteInNext = nextRow.map { Parse.voteState(in: $0, itemId: optionId) } ?? .none
            return PollOption(
                id: optionId,
                text: text,
                score: score,
                upvoteAuth: voteInRow.auth ?? voteInNext.auth,
                isUpvoted: voteInRow.isUpvoted || voteInNext.isUpvoted
            )
        }
    }

    private static func parseCommentCount(from text: String) -> Int? {
        if text.hasSuffix("discuss") {
            return 0
        }
        if text.hasSuffix("comment") || text.hasSuffix("comments") {
            return Parse.int(text)
        }
        return nil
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

    /// One comment, without its replies.
    private static func parse(commentRow row: Element) -> Comment? {
        guard let indent = row.attr("indent", of: "td.ind[indent]").flatMap({ Int($0) }) else {
            l.error("comment \(row.id()) has no indent")
            return nil
        }

        let header = row.first("span.comhead")
        // Most comments put their body in `div.comment > .commtext`, while `[deleted]` / `[dead]`
        // / `[flagged]` entries can sit directly inside `div.comment` without a `.commtext` wrapper.
        let commtext = row.first("div.comment > .commtext") ?? row.first("div.comment .commtext")
        let body = commtext ?? row.first("div.comment")
        let commentId = row.id()
        let vote = Parse.voteState(in: row, itemId: commentId)
        let canEdit = header?.first(#"a[href^="edit?"]"#) != nil
        let canDelete = header?.first(#"a[href^="delete-confirm?"]"#) != nil

        return Comment(
            id: commentId,
            content: body.map(Parse.hnRichText),
            score: commtext.flatMap(Comment.score(fromClassesOf:)),
            authorId: header?.hnUser(),
            postedDate: header?.attr("title", of: ".age").flatMap(Parse.date(fromSubline:)),
            indent: indent,
            upvoteAuth: vote.auth,
            isUpvoted: vote.isUpvoted,
            isDownvoted: vote.isDownvoted,
            canDownvote: vote.canDownvote,
            canEdit: canEdit,
            canDelete: canDelete
        )
    }

    /// HN sends comments as a flat list, each tagged with its depth. Rebuild the tree by keeping the
    /// chain of open ancestors: a comment at depth `n` is a reply to the `n`th one.
    private static func tree(from comments: [Comment]) -> [Comment] {
        var roots: [CommentNode] = []
        var branch: [CommentNode] = []

        for comment in comments {
            if comment.indent <= branch.count {
                branch.removeLast(branch.count - comment.indent)
            } else {
                l.error("comment \(comment.id) is nested deeper than its parent")
            }

            let node = CommentNode(comment)

            if let parent = branch.last {
                parent.replies.append(node)
            } else {
                roots.append(node)
            }

            branch.append(node)
        }

        return roots.map(\.frozen)
    }
}

/// Mutable scratch node used while rebuilding the comment tree, frozen into an immutable
/// ``Comment`` once its whole subtree is known.
private final class CommentNode {
    let comment: Comment
    var replies: [CommentNode] = []

    init(_ comment: Comment) {
        self.comment = comment
    }

    var frozen: Comment {
        comment.with(children: replies.map(\.frozen))
    }
}

extension Comment {
    /// HN fades out downvoted comments with a `cXX` class, `c00` (untouched) through `cdd`
    /// (faintest); read that back as a score from 0 down to -7.
    static func score(fromClassesOf element: Element) -> Int? {
        guard let classes = try? element.classNames(),
              let shade = classes.first(where: { $0.count == 3 && $0.hasPrefix("c") && $0.dropFirst().allSatisfy(\.isHexDigit) }),
              let value = Int(shade.dropFirst(), radix: 16)
        else {
            return nil
        }

        return -(min(value, 0xdd) / 0x1d)
    }
}
