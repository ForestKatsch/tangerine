//
//  TangerineTests.swift
//  TangerineTests
//
//  Created by Forest Katsch on 9/14/23.
//

import Foundation
import SwiftSoup
import Testing
@testable import Tangerine

/// Fixtures mirroring the shape of live Hacker News pages, trimmed to the parts the parser
/// actually reads. Notably, HN omits `<tbody>` entirely (leaving the HTML parser to imply it) and
/// dropped `class="hnuser"` from user links in favor of `<a href="user?id=...">`.
private enum HN {
    static func comment(
        id: String,
        indent: Int,
        author: String? = "alice",
        useLegacyUserClass: Bool = false,
        text: String,
        commtextClass: String? = "commtext c00"
    ) -> String {
        let userLink: String = if let author {
            if useLegacyUserClass {
                #"<a href="user?id=\#(author)" class="hnuser">\#(author)</a>"#
            } else {
                #"<a href="user?id=\#(author)">\#(author)</a>"#
            }
        } else {
            ""
        }

        let body: String = if let commtextClass {
            #"<div class="\#(commtextClass)">\#(text)</div><div class="reply"><p><a href="reply?id=\#(id)">reply</a></div>"#
        } else {
            text
        }

        return """
        <tr class="athing comtr" id="\(id)"><td><table border="0"><tr>
        <td class="ind" indent="\(indent)"><img src="s.gif" height="1" width="0"></td>
        <td valign="top" class="votelinks"><center></center></td>
        <td class="default">
        <div><span class="comhead">
        \(userLink)
        <span class="age" title="2026-09-19T18:44:12"><a href="item?id=\(id)">1 hour ago</a></span>
        </span></div><br>
        <div class="comment">\(body)</div>
        </td></tr></table></td></tr>
        """
    }

    static func itemPage(
        id: String = "1",
        title: String = "Example post",
        href: String = "https://example.com/",
        author: String? = "alice",
        score: Int? = 42,
        commentsLabel: String? = "2\u{00A0}comments",
        toptext: String = "",
        commentTree: String
    ) -> String {
        let scoreHTML = score.map { #"<span class="score" id="score_\#(id)">\#($0) points</span>"# } ?? ""
        let authorHTML = author.map { #" by <a href="user?id=\#($0)">\#($0)</a>"# } ?? ""
        let commentHTML = commentsLabel.map { #" | <a href="item?id=\#(id)">\#($0)</a>"# } ?? ""

        let sitebitHTML = href.hasPrefix("http")
            ? #"<span class="sitebit comhead"> (<a href="from?site=example.com"><span class="sitestr">example.com</span></a>)</span>"#
            : ""

        return """
        <html><body><center><table id="hnmain"><tr id="bigbox"><td>
        <table class="fatitem"><tr class="athing submission" id="\(id)"><td>
        <span class="titleline"><a href="\(href)">\(title)</a>\(sitebitHTML)</span>
        </td></tr><tr><td colspan="2"></td><td class="subtext"><span class="subline">
        \(scoreHTML)\(authorHTML) <span class="age" title="2026-12-05T17:22:31"><a href="item?id=\(id)">1 hour ago</a></span>\(commentHTML)
        </span></td></tr><tr><td colspan="2"></td><td><div class="toptext">\(toptext)</div></td></tr></table>
        \(commentTree)
        </td></tr></table></center></body></html>
        """
    }

    static func commentItemPage(
        id: String,
        author: String,
        parentId: String,
        storyId: String,
        storyTitle: String,
        text: String,
        commentTree: String = #"<table border="0" class="comment-tree"></table>"#
    ) -> String {
        """
        <html><body><center><table id="hnmain"><tr id="bigbox"><td>
        <table class="fatitem"><tr class="athing" id="\(id)">
        <td class="ind"></td><td class="default">
        <div><span class="comhead">
        <a href="user?id=\(author)">\(author)</a>
        <span class="age" title="2026-12-06T01:04:39"><a href="item?id=\(id)">16 minutes ago</a></span>
        <span class="navs"> | <a href="item?id=\(parentId)">parent</a><span class="onstory"> | on: <a href="item?id=\(storyId)">\(storyTitle)</a></span></span>
        </span></div><br>
        <div class="comment"><div class="commtext c00">\(text)</div></div>
        </td></tr></table>
        \(commentTree)
        </td></tr></table></center></body></html>
        """
    }

    static func listingPage(rows: String) -> String {
        """
        <html><body><center><table id="hnmain">
        <tr id="bigbox"><td><table>\(rows)</table></td></tr>
        </table></center></body></html>
        """
    }
}

@Suite("Post Parsing")
struct PostParsingTests {
    private func parsePost(_ html: String, id: String = "1") throws -> Post {
        try Post.parse(fromPostPage: SwiftSoup.parse(html), postId: id)
    }

    @Test("Parses flat comments into a tree and reads bare user links")
    func parsesFlatCommentsIntoATree() throws {
        let tree = """
        <table border="0" class="comment-tree">
        \(HN.comment(id: "10", indent: 0, author: "alice", text: "Top level"))
        \(HN.comment(id: "11", indent: 1, author: "bob", useLegacyUserClass: true, text: "A reply"))
        \(HN.comment(id: "12", indent: 0, author: "carol", text: "Another top level"))
        </table>
        """

        let post = try parsePost(HN.itemPage(commentTree: tree))

        #expect(post.title == "Example post")
        #expect(post.link == URL(string: "https://example.com/"))
        #expect(post.authorId == "alice")
        #expect(post.score == 42)
        #expect(post.commentCount == 2)
        #expect(post.comments.count == 2)
        #expect(post.comments.first?.authorId == "alice")
        #expect(post.comments.first?.text == "Top level")
        #expect(post.comments.first?.children.count == 1)
        #expect(post.comments.first?.children.first?.authorId == "bob")
        #expect(post.comments.last?.authorId == "carol")
        #expect(post.comments.last?.children.isEmpty == true)
    }

    @Test("Empty comment tree parses as zero comments")
    func emptyCommentTreeParsesAsZeroComments() throws {
        let post = try parsePost(HN.itemPage(commentTree: #"<table border="0" class="comment-tree"></table>"#))

        #expect(post.comments.isEmpty)
        #expect(post.content == nil)
    }

    @Test("Missing comment tree throws parse error")
    func missingCommentTreeThrows() {
        #expect(throws: Error.self) {
            try parsePost(HN.itemPage(commentTree: ""))
        }
    }

    @Test("Deeply nested replies unwind to the right parent")
    func deeplyNestedRepliesUnwindToTheRightParent() throws {
        let tree = """
        <table border="0" class="comment-tree">
        \(HN.comment(id: "20", indent: 0, author: "a", text: "root"))
        \(HN.comment(id: "21", indent: 1, author: "b", text: "child"))
        \(HN.comment(id: "22", indent: 2, author: "c", text: "grandchild"))
        \(HN.comment(id: "23", indent: 1, author: "d", text: "back up one"))
        </table>
        """

        let post = try parsePost(HN.itemPage(commentTree: tree))

        #expect(post.comments.count == 1)
        let root = try #require(post.comments.first)
        #expect(root.children.count == 2)
        #expect(root.children.first?.children.first?.authorId == "c")
        #expect(root.children.last?.authorId == "d")
    }

    @Test("Deleted or flagged comments without .commtext still parse cleanly")
    func deletedCommentsParseWithoutErrorText() throws {
        let tree = """
        <table border="0" class="comment-tree">
        \(HN.comment(id: "30", indent: 0, author: nil, text: "[deleted]", commtextClass: nil))
        \(HN.comment(id: "31", indent: 0, author: "dan", text: "[flagged]", commtextClass: "commtext c5A"))
        </table>
        """

        let post = try parsePost(HN.itemPage(commentTree: tree))

        #expect(post.comments.count == 2)
        #expect(post.comments[0].authorId == nil)
        #expect(post.comments[0].text == "[deleted]")
        #expect(post.comments[1].authorId == "dan")
        #expect(post.comments[1].text == "[flagged]")
        #expect((post.comments[1].score ?? 0) < 0)
    }

    @Test("Parses Ask HN text post body and clears self-referential link")
    func parsesAskHNTextPost() throws {
        let html = HN.itemPage(
            id: "99",
            title: "Ask HN: Favorite tools?",
            href: "item?id=99",
            author: "helaoban",
            score: 51,
            commentsLabel: "30\u{00A0}comments",
            toptext: "First paragraph.<p>Second <i>italic</i> paragraph.",
            commentTree: #"<table border="0" class="comment-tree"></table>"#
        )

        let post = try parsePost(html, id: "99")

        #expect(post.title == "Ask HN: Favorite tools?")
        #expect(post.link == nil)
        #expect(post.authorId == "helaoban")
        #expect(post.commentCount == 30)
        #expect(post.content?.blocks.count == 2)
        #expect(post.text == "First paragraph.\n\nSecond italic paragraph.")
    }

    @Test("Parses comment permalink item pages")
    func parsesCommentPermalinkPage() throws {
        let html = HN.commentItemPage(
            id: "50779783",
            author: "mr_roboto",
            parentId: "50779419",
            storyId: "50779419",
            storyTitle: "The bitter lesson for agent memory",
            text: "First para.<p>Second para.",
            commentTree: """
            <table border="0" class="comment-tree">
            \(HN.comment(id: "50779854", indent: 0, author: "stavros", text: "Nice point!"))
            </table>
            """
        )

        let post = try parsePost(html, id: "50779783")

        #expect(post.kind == .comment)
        #expect(post.authorId == "mr_roboto")
        #expect(post.parentId == "50779419")
        #expect(post.storyId == "50779419")
        #expect(post.storyTitle == "The bitter lesson for agent memory")
        #expect(post.text == "First para.\n\nSecond para.")
        #expect(post.comments.count == 1)
        #expect(post.comments.first?.authorId == "stavros")
    }

    @Test("Parses listing posts with bare user links and nbsp comment counts")
    func parsesListingPage() throws {
        let html = HN.listingPage(rows: """
        <tr class="athing submission" id="50775641">
          <td class="title"><span class="titleline"><a href="https://anthropic.com/news">Joint statement</a></span></td>
        </tr>
        <tr><td colspan="2"></td><td class="subtext"><span class="subline">
          <span class="score">874 points</span> by <a href="user?id=aghuang">aghuang</a>
          <span class="age" title="2026-12-05T17:22:31"><a href="item?id=50775641">7 hours ago</a></span>
          | <a href="item?id=50775641">646&nbsp;comments</a>
        </span></td></tr>
        """)

        let posts = try Post.parse(fromListingPage: SwiftSoup.parse(html), url: API.ListingType.news.url, listingType: .news)

        #expect(posts.count == 1)
        let first = try #require(posts.first)
        #expect(first.id == "50775641")
        #expect(first.authorId == "aghuang")
        #expect(first.score == 874)
        #expect(first.commentCount == 646)
    }
}

@Suite("HN Rich Text Parsing")
struct HNTextParsingTests {
    @Test("Preserves code blocks, links, italics, quotes, and literal underscores")
    func parsesComplexHNHTML() throws {
        let html = """
        <div class="commtext c00">
          Use foo_bar_baz with <a href="https://example.com/a(b)">https://example.com/a(b)</a> and <i>emphasis</i>.
          <p>&gt; Quoted line here</p>
          <pre><code>  let a = foo_bar * 2
          let b = [1, 2]</code></pre>
          <p>See <a href="item?id=12345">this thread</a> or https://swift.org</p>
          <div class="reply"><p><a href="reply?id=1">reply</a></p></div>
        </div>
        """
        let doc = try SwiftSoup.parse(html)
        let element = try #require(doc.first("div.commtext"))
        let rich = Parse.hnRichText(element)

        #expect(rich.blocks.count == 4)

        // Paragraph 1: literal underscores preserved, link & italics attached
        if case let .paragraph(p1) = rich.blocks[0] {
            #expect(String(p1.characters).contains("foo_bar_baz"))
            let linkRuns = p1.runs.compactMap(\.link)
            #expect(linkRuns.contains(URL(string: "https://example.com/a(b)")!))
            let italicRuns = p1.runs.filter { $0.inlinePresentationIntent?.contains(.emphasized) == true }
            #expect(!italicRuns.isEmpty)
        } else {
            Issue.record("Expected paragraph block")
        }

        // Block 2: quote marker stripped cleanly
        if case let .quote(q, depth) = rich.blocks[1] {
            #expect(String(q.characters) == "Quoted line here")
            #expect(depth == 1)
        } else {
            Issue.record("Expected quote block")
        }

        // Block 3: preformatted code dedents shared leading spaces while keeping relative indent
        if case let .code(code) = rich.blocks[2] {
            let text = String(code.characters)
            #expect(text.hasPrefix("let a = foo_bar * 2"))
            #expect(text.contains("let b = [1, 2]"))
        } else {
            Issue.record("Expected code block")
        }

        // Block 4: relative HN link resolved + bare URL linkified; reply div omitted
        if case let .paragraph(p4) = rich.blocks[3] {
            let links = p4.runs.compactMap(\.link)
            #expect(links.contains(URL(string: "https://news.ycombinator.com/item?id=12345")!))
            #expect(links.contains(URL(string: "https://swift.org")!))
            #expect(!String(p4.characters).contains("reply"))
        } else {
            Issue.record("Expected paragraph block")
        }
    }

    @Test("Dedents HN 2-space code blocks, preserves relative indent, and linkifies URLs inside code")
    func dedentsAndLinkifiesCodeBlocks() throws {
        let html = """
        <div class="commtext c00">
          <pre><code>  Location: Portland
          Technologies:
            Swift, Rust
          Resume: https:&#x2F;&#x2F;example.com&#x2F;cv</code></pre>
        </div>
        """
        let doc = try SwiftSoup.parse(html)
        let rich = Parse.hnRichText(try #require(doc.first("div.commtext")))

        #expect(rich.blocks.count == 1)
        if case let .code(code) = rich.blocks[0] {
            let lines = String(code.characters).components(separatedBy: "\n")
            #expect(lines[0] == "Location: Portland")
            #expect(lines[1] == "Technologies:")
            #expect(lines[2] == "  Swift, Rust")
            #expect(code.runs.compactMap(\.link).contains(URL(string: "https://example.com/cv")!))
        } else {
            Issue.record("Expected code block")
        }
    }

    @Test("Handles italic quotes, nested quotes, extra spaces, and ignores comparison operators")
    func handlesQuoteEdgeCases() throws {
        let html = """
        <div class="commtext c00">
          <i>&gt; italic quote</i>
          <p>&gt;&gt; nested quote</p>
          <p>&gt;  double spaced</p>
          <p>&gt;= 100 is not a quote</p>
          <p>&gt;NoSpaceQuote</p>
        </div>
        """
        let doc = try SwiftSoup.parse(html)
        let rich = Parse.hnRichText(try #require(doc.first("div.commtext")))

        #expect(rich.blocks.count == 5)
        if case let .quote(q0, d0) = rich.blocks[0] {
            #expect(String(q0.characters) == "italic quote")
            #expect(d0 == 1)
        } else { Issue.record("Expected italic quote") }

        if case let .quote(q1, d1) = rich.blocks[1] {
            #expect(String(q1.characters) == "nested quote")
            #expect(d1 == 2)
        } else { Issue.record("Expected nested quote") }

        if case let .quote(q2, _) = rich.blocks[2] {
            #expect(String(q2.characters) == "double spaced")
        } else { Issue.record("Expected double-spaced quote") }

        if case let .paragraph(p3) = rich.blocks[3] {
            #expect(String(p3.characters) == ">= 100 is not a quote")
        } else { Issue.record("Expected >= 100 to stay a paragraph") }

        if case let .quote(q4, _) = rich.blocks[4] {
            #expect(String(q4.characters) == "NoSpaceQuote")
        } else { Issue.record("Expected no-space quote") }
    }
}

@Suite("Real-World Listing & Poll Edge Cases")
struct RealWorldEdgeCaseTests {
    @Test("Parses cursor-based morelink on newest and detects interleaved job posts on news")
    func parsesMorelinkAndInterleavedJob() throws {
        let html = HN.listingPage(rows: """
        <tr class="athing submission" id="101">
          <td class="title"><span class="titleline"><a href="https://yc.com/job">YC Startup Is Hiring</a><span class="sitebit comhead"> (<a href="from?site=yc.com"><span class="sitestr">yc.com</span></a>)</span></span></td>
        </tr>
        <tr><td colspan="2"></td><td class="subtext">
          <span class="age" title="2026-12-05T17:22:31"><a href="item?id=101">1 hour ago</a></span>
        </td></tr>
        <tr><td colspan="2"></td><td class="title"><a href="newest?next=50780176&amp;n=31" class="morelink" rel="next">More</a></td></tr>
        """)

        let page = try Post.parsePage(
            fromListingPage: SwiftSoup.parse(html),
            url: API.ListingType.new.url,
            listingType: .new
        )

        #expect(page.posts.count == 1)
        #expect(page.posts.first?.kind == .job)
        #expect(page.nextURL == URL(string: "https://news.ycombinator.com/newest?next=50780176&n=31"))
    }

    @Test("Parses HN poll page without misclassifying option comheads as a comment permalink")
    func parsesPollPage() throws {
        let html = """
        <html><body><center><table id="hnmain"><tr id="bigbox"><td>
        <table class="fatitem">
          <tr class="athing submission" id="126809">
            <td class="title"><span class="titleline"><a href="item?id=126809">Poll: Support polls?</a></span></td>
          </tr>
          <tr><td colspan="2"></td><td class="subtext"><span class="subline">
            <span class="score">47 points</span> by <a href="user?id=pg">pg</a>
            <span class="age" title="2008-03-01T20:34:12"><a href="item?id=126809">on March 1, 2008</a></span>
            | <a href="item?id=126809">54&nbsp;comments</a>
          </span></td></tr>
          <tr><td colspan="2"></td><td><div class="toptext"></div></td></tr>
          <tr><td colspan="2"></td><td><table>
            <tr class="athing" id="126812"><td class="comment"><div>Yes</div></td></tr>
            <tr><td colspan="2"></td><td class="default"><span class="comhead"><span class="score">179 points</span></span></td></tr>
            <tr class="athing" id="126810"><td class="comment"><div>No</div></td></tr>
            <tr><td colspan="2"></td><td class="default"><span class="comhead"><span class="score">73 points</span></span></td></tr>
          </table></td></tr>
        </table>
        <table class="comment-tree"></table>
        </td></tr></table></center></body></html>
        """

        let post = try Post.parse(fromPostPage: SwiftSoup.parse(html), postId: "126809")

        #expect(post.kind == .normal)
        #expect(post.title == "Poll: Support polls?")
        #expect(post.authorId == "pg")
        #expect(post.score == 47)
        #expect(post.pollOptions.count == 2)
        #expect(post.pollOptions[0].text == "Yes")
        #expect(post.pollOptions[0].score == 179)
        #expect(post.pollOptions[1].text == "No")
        #expect(post.pollOptions[1].score == 73)
    }
}

@Suite("Post Merge")
struct PostMergeTests {
    private let listing = Post(
        id: "1", title: "From the listing", link: URL(string: "https://example.com/"),
        score: 100, authorId: "alice", commentCount: 2, kind: .normal
    )

    @Test("Merge keeps listing metadata and adopts fetched body and refreshed counts")
    func mergeKeepsListingMetadataAndTakesFetchedBody() {
        let fetched = Post(
            id: "1", title: nil, text: "Body text", score: 125, commentCount: 5,
            comments: [Tangerine.Comment(id: "10", text: "Hi", authorId: "bob", indent: 0)]
        )

        let merged = listing.merge(from: fetched)

        #expect(merged.title == "From the listing")
        #expect(merged.score == 125)
        #expect(merged.commentCount == 5)
        #expect(merged.text == "Body text")
        #expect(merged.comments.count == 1)
    }

    @Test("Merge populates an ID-only stub from a fetched post")
    func mergePopulatesStub() {
        let stub = Post(id: "1")
        let fetched = Post(
            id: "1", title: "Fetched title", link: URL(string: "https://example.com/"),
            score: 50, authorId: "alice", commentCount: 3, kind: .normal
        )

        let merged = stub.merge(from: fetched)

        #expect(merged.title == "Fetched title")
        #expect(merged.authorId == "alice")
        #expect(merged.score == 50)
    }

    @Test("Merge ignores a different post")
    func mergeIgnoresADifferentPost() {
        let other = Post(id: "999", text: "Wrong post", comments: [])

        #expect(listing.merge(from: other).text == nil)
    }
}

@Suite("ReadManager")
struct ReadManagerTests {
    @Test("Marks and reads by post identity")
    @MainActor
    func marksAndReadsByPostIdentity() {
        let manager = ReadManager(defaults: nil)
        let post = Post(id: "1", title: "A post")
        // Equal by id, so a post rebuilt by `merge` still counts as the same one.
        let sameIdDifferentFields = Post(id: "1", title: "A post", score: 50)

        #expect(!manager.hasVisited(post))

        manager.markVisited(post)

        #expect(manager.hasVisited(post))
        #expect(manager.hasVisited(sameIdDifferentFields))
        #expect(!manager.hasVisited(Post(id: "2", title: "Another")))
    }
}

@Suite("User Parsing & Routing")
struct UserAndRoutingTests {
    @Test("Parses live HN user profile with karma, timestamp, and bare-URL bio")
    func parsesUserProfile() throws {
        let html = """
        <html><body><center><table id="hnmain"><tr id="bigbox"><td>
        <table border="0">
          <tr class="athing"><td valign="top">user:</td><td timestamp="1273014226"><a href="user?id=tosh">tosh</a></td></tr>
          <tr><td valign="top">created:</td><td><span class="age"><a href="front?day=2010-05-04&birth=tosh">May 4, 2010</a></span></td></tr>
          <tr><td valign="top">karma:</td><td>191066</td></tr>
          <tr><td valign="top">about:</td><td>https:&#x2F;&#x2F;smolenv.com (a smol agent)<p>Second line</td></tr>
        </table>
        </td></tr></table></center></body></html>
        """

        let user = try HNUser.parse(fromUserPage: SwiftSoup.parse(html), userId: "tosh")

        #expect(user.id == "tosh")
        #expect(user.karma == 191_066)
        #expect(user.createdText == "May 4, 2010")
        #expect(user.createdDate == Date(timeIntervalSince1970: 1_273_014_226))
        #expect(user.about?.blocks.count == 2)
        if case let .paragraph(first)? = user.about?.blocks.first {
            #expect(first.runs.compactMap(\.link).contains(URL(string: "https://smolenv.com")!))
        } else {
            Issue.record("Expected paragraph in user bio")
        }
    }

    @Test("Throws when user page has no user row")
    func missingUserThrows() {
        let html = "<html><body>No such user.</body></html>"
        #expect(throws: Error.self) {
            try HNUser.parse(fromUserPage: SwiftSoup.parse(html), userId: "nobody")
        }
    }

    @Test("Routes internal HN item and user URLs in-app and leaves external links alone")
    func routesInternalHNLinks() {
        #expect(API.destination(for: URL(string: "https://news.ycombinator.com/item?id=50779419")!) == .post(Post(id: "50779419")))
        #expect(API.destination(for: URL(string: "https://news.ycombinator.com/user?id=tosh")!) == .user("tosh"))
        #expect(API.destination(for: URL(string: "https://news.ycombinator.com/news")!) == nil)
        #expect(API.destination(for: URL(string: "https://example.com/item?id=1")!) == nil)
    }
}

@Suite("Comment Tree Flattening")
struct CommentTreeFlattenTests {
    private let sampleTree: [Tangerine.Comment] = [
        Tangerine.Comment(
            id: "1",
            text: "root 1",
            indent: 0,
            children: [
                Tangerine.Comment(
                    id: "1.1",
                    text: "child 1.1",
                    indent: 1,
                    children: [
                        Tangerine.Comment(id: "1.1.1", text: "grandchild", indent: 2)
                    ]
                ),
                Tangerine.Comment(id: "1.2", text: "child 1.2", indent: 1)
            ]
        ),
        Tangerine.Comment(id: "2", text: "root 2", indent: 0)
    ]

    @Test("Flattens full tree in pre-order with accurate depths")
    func flattensAllRows() {
        let rows = CommentTree.flatten(sampleTree)

        #expect(rows.map(\.id) == ["1", "1.1", "1.1.1", "1.2", "2"])
        #expect(rows.map(\.depth) == [0, 1, 2, 1, 0])
        #expect(rows.map(\.previousDepth) == [0, 0, 1, 2, 1])
        #expect(rows.map(\.nextDepth) == [1, 2, 1, 0, 0])
        #expect(rows.first?.isFirstRoot == true)
        #expect(rows.last?.isFirstRoot == false)
    }

    @Test("Collapsing a comment hides all descendants and counts them")
    func collapsesSubtree() {
        let rows = CommentTree.flatten(sampleTree, collapsed: ["1"])

        #expect(rows.map(\.id) == ["1", "2"])
        #expect(rows[0].isCollapsed == true)
        #expect(rows[0].hiddenDescendantCount == 3)
        #expect(rows[1].isCollapsed == false)
        #expect(rows[1].hiddenDescendantCount == 0)
    }

    @Test("Collapsing a mid-level comment hides only its own subtree")
    func collapsesMidLevel() {
        let rows = CommentTree.flatten(sampleTree, collapsed: ["1.1"])

        #expect(rows.map(\.id) == ["1", "1.1", "1.2", "2"])
        #expect(rows[1].isCollapsed == true)
        #expect(rows[1].hiddenDescendantCount == 1)
    }
}

@Suite("Account & Authenticated Markup")
struct AccountTests {
    @Test("Extracts username from HN user session cookie")
    func extractsUsernameFromCookie() {
        #expect(AccountManager.username(fromCookieValue: "forest&abcdef123456") == "forest")
        #expect(AccountManager.username(fromCookieValue: "zlsa&a&b") == "zlsa")
        #expect(AccountManager.username(fromCookieValue: "&token") == nil)
        #expect(AccountManager.username(fromCookieValue: "malformed") == nil)
    }

    @Test("Encodes form fields strictly for application/x-www-form-urlencoded")
    func encodesFormBody() {
        let body = API.formEncodedBody([
            ("acct", "user name"),
            ("pw", "a+b&c=d"),
            ("goto", "item?id=123")
        ])

        #expect(body == "acct=user+name&pw=a%2Bb%26c%3Dd&goto=item%3Fid%3D123")
    }

    @Test("Parses authenticated vote, favorite, and reply hmac tokens on an item page")
    func parsesAuthenticatedItemTokens() throws {
        let html = """
        <html><body><center><table id="hnmain">
        <tr><td><span class="pagetop"><a id="me" href="user?id=forest">forest</a> (<span id="karma">420</span>)</span></td></tr>
        <tr id="bigbox"><td>
        <table class="fatitem">
          <tr class="athing submission" id="100">
            <td class="votelinks"><a id="up_100" class="clicky nosee" href="vote?id=100&amp;how=up&amp;auth=tok100&amp;goto=item%3Fid%3D100"></a></td>
            <td class="title"><span class="titleline"><a href="https://example.com/">Signed-in Story</a></span></td>
          </tr>
          <tr><td colspan="2"></td><td class="subtext"><span class="subline">
            <span class="score">10 points</span> by <a href="user?id=alice">alice</a>
            <span class="age" title="2026-12-05T17:22:31"><a href="item?id=100">1 hour ago</a></span>
            | <a id="un_100" href="vote?id=100&amp;how=un&amp;auth=tok100&amp;goto=item%3Fid%3D100">unvote</a>
            | <a href="fave?id=100&amp;un=t&amp;auth=fav100">un-favorite</a>
            | <a href="item?id=100">1&nbsp;comment</a>
          </span></td></tr>
          <tr><td colspan="2"></td><td>
            <form action="comment" method="post">
              <input type="hidden" name="parent" value="100">
              <input type="hidden" name="hmac" value="hmac100">
              <textarea name="text"></textarea>
            </form>
          </td></tr>
        </table>
        <table class="comment-tree">
          <tr class="athing comtr" id="200"><td><table><tr>
            <td class="ind" indent="0"></td>
            <td class="votelinks"><a id="up_200" href="vote?id=200&amp;how=up&amp;auth=tok200&amp;goto=item%3Fid%3D100"></a></td>
            <td class="default">
              <span class="comhead"><a href="user?id=bob">bob</a> <span class="age" title="2026-12-05T17:30:00"><a>now</a></span></span>
              <div class="comment"><div class="commtext c00">Great post!</div></div>
            </td>
          </tr></table></td></tr>
        </table>
        </td></tr></table></center></body></html>
        """

        let doc = try SwiftSoup.parse(html)
        let post = try Post.parse(fromPostPage: doc, postId: "100")

        #expect(Parse.sessionKarma(in: doc) == 420)
        #expect(post.upvoteAuth == "tok100")
        #expect(post.isUpvoted == true)
        #expect(post.favoriteAuth == "fav100")
        #expect(post.isFavorited == true)
        #expect(post.replyHmac == "hmac100")

        let comment = try #require(post.comments.first)
        #expect(comment.upvoteAuth == "tok200")
        #expect(comment.isUpvoted == false)
    }

    @Test("Distinguishes unvoteable flagged items from expired sessions")
    func distinguishesFlaggedItemFromExpiredSession() throws {
        let flaggedSignedIn = """
        <html><body><table id="hnmain">
        <tr><td><span class="pagetop"><a id="me" href="user?id=forest">forest</a></span></td></tr>
        <tr id="bigbox"><td><table class="fatitem">
          <tr class="athing" id="50787903">
            <td class="votelinks"><center><img src="s.gif" height="1" width="14"></center></td>
            <td class="default"><div class="comment">[flagged]</div></td>
          </tr>
        </table></td></tr></table></body></html>
        """
        let signedInDoc = try SwiftSoup.parse(flaggedSignedIn)
        #expect(throws: AccountError.cannotVote) {
            try AccountManager.resolveVoteAuth(in: signedInDoc, itemId: "50787903")
        }

        let signedOut = """
        <html><body><table id="hnmain">
        <tr><td><span class="pagetop"><a href="login">login</a></span></td></tr>
        </table></body></html>
        """
        let signedOutDoc = try SwiftSoup.parse(signedOut)
        #expect(throws: AccountError.missingAuthToken) {
            try AccountManager.resolveVoteAuth(in: signedOutDoc, itemId: "50787903")
        }
    }

    @Test("Parses downvote availability and undown state on comments")
    func parsesCommentDownvoteState() throws {
        let html = """
        <html><body><table id="hnmain"><tr id="bigbox"><td>
        <table class="fatitem">
          <tr class="athing submission" id="100">
            <td class="title"><span class="titleline"><a href="https://example.com/">Story</a></span></td>
          </tr>
          <tr><td colspan="2"></td><td class="subtext"><span class="subline">
            <span class="score">10 points</span> by <a href="user?id=alice">alice</a>
          </span></td></tr>
        </table>
        <table class="comment-tree">
          <tr class="athing comtr" id="201"><td><table><tr>
            <td class="ind" indent="0"></td>
            <td class="votelinks"><center>
              <a id="up_201" href="vote?id=201&amp;how=up&amp;auth=tok201"></a>
              <a id="down_201" href="vote?id=201&amp;how=down&amp;auth=tok201"></a>
            </center></td>
            <td class="default">
              <span class="comhead"><a href="user?id=bob">bob</a></span>
              <div class="comment"><div class="commtext c00">Can downvote me</div></div>
            </td>
          </tr></table></td></tr>
          <tr class="athing comtr" id="202"><td><table><tr>
            <td class="ind" indent="0"></td>
            <td class="votelinks"><center>
              <a id="up_202" class="clicky nosee" href="vote?id=202&amp;how=up&amp;auth=tok202"></a>
              <a id="down_202" class="clicky nosee" href="vote?id=202&amp;how=down&amp;auth=tok202"></a>
            </center></td>
            <td class="default">
              <span class="comhead"><a href="user?id=carol">carol</a> | <a id="un_202" href="vote?id=202&amp;how=un&amp;auth=tok202">undown</a></span>
              <div class="comment"><div class="commtext c00">Already downvoted</div></div>
            </td>
          </tr></table></td></tr>
          <tr class="athing comtr" id="203"><td><table><tr>
            <td class="ind" indent="0"></td>
            <td class="votelinks"><center>
              <a id="up_203" href="vote?id=203&amp;how=up&amp;auth=tok203"></a>
            </center></td>
            <td class="default">
              <span class="comhead"><a href="user?id=dave">dave</a></span>
              <div class="comment"><div class="commtext c00">Upvote only</div></div>
            </td>
          </tr></table></td></tr>
        </table>
        </td></tr></table></body></html>
        """

        let post = try Post.parse(fromPostPage: SwiftSoup.parse(html), postId: "100")
        #expect(post.comments.count == 3)

        let c1 = post.comments[0]
        #expect(c1.upvoteAuth == "tok201")
        #expect(c1.canDownvote == true)
        #expect(c1.voteDirection == .none)

        let c2 = post.comments[1]
        #expect(c2.upvoteAuth == "tok202")
        #expect(c2.canDownvote == true)
        #expect(c2.isDownvoted == true)
        #expect(c2.isUpvoted == false)
        #expect(c2.voteDirection == .down)

        let c3 = post.comments[2]
        #expect(c3.upvoteAuth == "tok203")
        #expect(c3.canDownvote == false)
        #expect(c3.voteDirection == .none)
    }
}

@Suite("Paged Comment Chain")
struct PagedCommentChainTests {
    private let sampleTree: [Tangerine.Comment] = [
        Tangerine.Comment(
            id: "r1",
            text: "root 1",
            indent: 0,
            children: [
                Tangerine.Comment(
                    id: "r1-c1",
                    text: "r1 child 1",
                    indent: 1,
                    children: [
                        Tangerine.Comment(id: "r1-c1-g1", text: "grandchild 1", indent: 2),
                        Tangerine.Comment(id: "r1-c1-g2", text: "grandchild 2", indent: 2)
                    ]
                ),
                Tangerine.Comment(id: "r1-c2", text: "r1 child 2", indent: 1)
            ]
        ),
        Tangerine.Comment(
            id: "r2",
            text: "root 2",
            indent: 0,
            children: [
                Tangerine.Comment(id: "r2-c1", text: "r2 child 1", indent: 1)
            ]
        )
    ]

    @Test("Defaults to first top-level comment and its first child recursively")
    func defaultsToFirstChain() {
        let levels = PagedCommentChain.resolve(roots: sampleTree, selection: [:])

        #expect(levels.map(\.current.id) == ["r1", "r1-c1", "r1-c1-g1"])
        #expect(levels.map(\.depth) == [0, 1, 2])
        #expect(levels.map(\.siblings.count) == [2, 2, 2])
    }

    @Test("Switching a sibling updates descendant levels recursively and preserves per-parent memory")
    func switchesSiblingsRecursively() {
        let switchedRoot = PagedCommentChain.resolve(
            roots: sampleTree,
            selection: [PagedCommentChain.rootKey: 1]
        )
        #expect(switchedRoot.map(\.current.id) == ["r2", "r2-c1"])

        let switchedChild = PagedCommentChain.resolve(
            roots: sampleTree,
            selection: [PagedCommentChain.rootKey: 0, "r1": 1]
        )
        #expect(switchedChild.map(\.current.id) == ["r1", "r1-c2"])

        let switchedGrandchild = PagedCommentChain.resolve(
            roots: sampleTree,
            selection: [PagedCommentChain.rootKey: 0, "r1": 0, "r1-c1": 1]
        )
        #expect(switchedGrandchild.map(\.current.id) == ["r1", "r1-c1", "r1-c1-g2"])
    }

    @Test("Interpolates sibling heights smoothly during live swipes and clamps at edges")
    func interpolatesSiblingHeights() {
        let ids = ["a", "b", "c"]
        let heights: [String: CGFloat] = ["a": 100, "b": 300, "c": 200]

        #expect(PagedCommentChain.interpolatedHeight(siblingIds: ids, selectedIndex: 0, progress: 0, heights: heights) == 100)
        #expect(PagedCommentChain.interpolatedHeight(siblingIds: ids, selectedIndex: 0, progress: 0.5, heights: heights) == 200)
        #expect(PagedCommentChain.interpolatedHeight(siblingIds: ids, selectedIndex: 1, progress: 1.25, heights: heights) == 275)
        // Clamps safely during edge rubber-banding.
        #expect(PagedCommentChain.interpolatedHeight(siblingIds: ids, selectedIndex: 0, progress: -0.4, heights: heights) == 100)
        #expect(PagedCommentChain.interpolatedHeight(siblingIds: ids, selectedIndex: 2, progress: 2.6, heights: heights) == 200)
        // Falls back cleanly when the target neighbor is not yet measured.
        #expect(PagedCommentChain.interpolatedHeight(siblingIds: ids, selectedIndex: 0, progress: 0.4, heights: ["a": 100]) == 100)
        #expect(PagedCommentChain.interpolatedHeight(siblingIds: ids, selectedIndex: 2, progress: 0.0, heights: ["c": 200]) == 200)
    }

    @Test("Keeps pager height non-shrinking when moving from a tall comment to a shorter one")
    func stabilizesHeightWithHighWaterMark() {
        #expect(PagedCommentChain.stabilizedHeight(naturalHeight: 500, highWaterHeight: 0) == 500)
        // Going from 500pt to 250pt keeps 500pt so vertical scroll position does not jump.
        #expect(PagedCommentChain.stabilizedHeight(naturalHeight: 250, highWaterHeight: 500) == 500)
        // Growing taller expands cleanly beyond the previous high-water mark.
        #expect(PagedCommentChain.stabilizedHeight(naturalHeight: 720, highWaterHeight: 500) == 720)
        // Nil natural height falls back to high-water mark if already established.
        #expect(PagedCommentChain.stabilizedHeight(naturalHeight: nil, highWaterHeight: 500) == 500)
        #expect(PagedCommentChain.stabilizedHeight(naturalHeight: nil, highWaterHeight: 0) == nil)
    }

    @Test("Follows A/[B,C] and D/[E/[F,G]] recursive paging transitions")
    func followsRecursivePagingExample() {
        let tree: [Tangerine.Comment] = [
            Tangerine.Comment(
                id: "A",
                text: "A",
                indent: 0,
                children: [
                    Tangerine.Comment(id: "B", text: "B", indent: 1),
                    Tangerine.Comment(id: "C", text: "C", indent: 1)
                ]
            ),
            Tangerine.Comment(
                id: "D",
                text: "D",
                indent: 0,
                children: [
                    Tangerine.Comment(
                        id: "E",
                        text: "E",
                        indent: 1,
                        children: [
                            Tangerine.Comment(id: "F", text: "F", indent: 2),
                            Tangerine.Comment(id: "G", text: "G", indent: 2)
                        ]
                    )
                ]
            )
        ]

        // Initially: A -> B
        #expect(PagedCommentChain.resolve(roots: tree, selection: [:]).map(\.current.id) == ["A", "B"])
        // Swipe next on B: A -> C
        #expect(PagedCommentChain.resolve(roots: tree, selection: ["A": 1]).map(\.current.id) == ["A", "C"])
        // Swipe next on A: D -> E -> F
        #expect(
            PagedCommentChain.resolve(roots: tree, selection: [PagedCommentChain.rootKey: 1, "A": 1]).map(\.current.id)
                == ["D", "E", "F"]
        )
        // Swipe next on F: D -> E -> G
        #expect(
            PagedCommentChain.resolve(roots: tree, selection: [PagedCommentChain.rootKey: 1, "E": 1]).map(\.current.id)
                == ["D", "E", "G"]
        )
    }

    @Test("Shows full dot row up to available width and falls back to X/Y counter when overflowing")
    func adaptsPageIndicatorToAvailableWidth() {
        // 360pt width fits floor((360 + 6) / 12) = 30 dots at 6pt size + 6pt spacing.
        #expect(PageDotIndicator.maxFittingDots(forWidth: 360) == 30)
        #expect(PageDotIndicator.displayMode(count: 12, activeIndex: 2, availableWidth: 360) == .dots(count: 12))
        #expect(PageDotIndicator.displayMode(count: 30, activeIndex: 0, availableWidth: 360) == .dots(count: 30))
        #expect(
            PageDotIndicator.displayMode(count: 31, activeIndex: 4, availableWidth: 360)
                == .counter(current: 5, total: 31)
        )
        // Narrower width falls back earlier.
        #expect(PageDotIndicator.maxFittingDots(forWidth: 114) == 10)
        #expect(
            PageDotIndicator.displayMode(count: 11, activeIndex: 0, availableWidth: 114)
                == .counter(current: 1, total: 11)
        )
    }
}

@Suite("Search & User Comments")
struct SearchAndUserCommentsTests {
    @Test("Decodes Algolia story and comment hits")
    func decodesAlgoliaResponse() throws {
        let json = """
        {
          "hits": [
            {
              "objectID": "123",
              "title": "Swift 6 Released",
              "url": "https://swift.org",
              "author": "alice",
              "points": 500,
              "num_comments": 120,
              "created_at_i": 1700000000,
              "_tags": ["story"]
            },
            {
              "objectID": "456",
              "author": "bob",
              "comment_text": "Great release!<p>Love <i>Swift Testing</i>.",
              "story_id": 123,
              "story_title": "Swift 6 Released",
              "created_at_i": 1700000100,
              "_tags": ["comment"]
            }
          ],
          "page": 0,
          "nbPages": 5
        }
        """

        let page = try SearchAPI.decode(Data(json.utf8))

        #expect(page.hasMore == true)
        #expect(page.hits.count == 2)
        #expect(page.hits[0].isComment == false)
        #expect(page.hits[0].asPost.title == "Swift 6 Released")
        #expect(page.hits[0].asPost.score == 500)
        #expect(page.hits[1].isComment == true)
        #expect(page.hits[1].storyTitle == "Swift 6 Released")
        #expect(page.hits[1].commentSnippet == "Great release!\n\nLove Swift Testing.")
    }

    @Test("Parses a user's own comments from threads?id=... and filters out replies from others")
    func parsesUserThreadsPage() throws {
        let html = """
        <html><body><center><table id="hnmain"><tr id="bigbox"><td>
          <tr class="athing comtr" id="501"><td><table><tr>
            <td class="ind" indent="0"></td>
            <td class="default">
              <span class="comhead">
                <a href="user?id=tosh">tosh</a>
                <span class="age" title="2026-12-03T18:42:54"><a href="item?id=501">2 days ago</a></span>
                <span class="navs"> | <a href="item?id=500">parent</a><span class="onstory"> | on: <a href="item?id=499">Cool Story</a></span></span>
              </span>
              <div class="comment"><div class="commtext c00">My comment text</div></div>
            </td>
          </tr></table></td></tr>
          <tr class="athing comtr" id="502"><td><table><tr>
            <td class="ind" indent="1"></td>
            <td class="default">
              <span class="comhead">
                <a href="user?id=someone_else">someone_else</a>
                <span class="age" title="2026-12-03T19:00:00"><a href="item?id=502">2 days ago</a></span>
              </span>
              <div class="comment"><div class="commtext c00">A reply from someone else</div></div>
            </td>
          </tr></table></td></tr>
        </td></tr></table></center></body></html>
        """

        let comments = try UserComment.parse(fromThreadsPage: SwiftSoup.parse(html), userId: "tosh")

        #expect(comments.count == 1)
        let first = try #require(comments.first)
        #expect(first.id == "501")
        #expect(first.authorId == "tosh")
        #expect(first.storyId == "499")
        #expect(first.storyTitle == "Cool Story")
        #expect(first.parentId == "500")
        #expect(first.content?.plainText == "My comment text")
    }
}
