//
//  Parse.swift
//  Tangerine
//
//  Created by Forest Katsch on 9/14/23.
//

import Foundation
import SwiftSoup

/// Direction of the signed-in user's vote on an HN item.
enum VoteDirection: Int, Hashable, Sendable {
    case down = -1
    case none = 0
    case up = 1
}

/// Parsed voting controls and current state for a single HN item.
struct VoteState: Hashable, Sendable {
    static let none = VoteState(auth: nil, direction: .none, canDownvote: false)

    let auth: String?
    let direction: VoteDirection
    let canDownvote: Bool

    var isUpvoted: Bool { direction == .up }
    var isDownvoted: Bool { direction == .down }
}

extension Element {
    /// The first element matching `query`.
    func first(_ query: String) -> Element? {
        try? select(query).first()
    }

    /// The trimmed text of every element matching `query`, or `nil` if nothing matches or it's empty.
    func text(of query: String) -> String? {
        guard let matched = try? select(query), !matched.isEmpty(),
              let value = try? matched.text()
        else {
            return nil
        }

        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Attribute `key` of the first element matching `query`, or `nil` if missing or empty.
    func attr(_ key: String, of query: String) -> String? {
        guard let value = try? first(query)?.attr(key), !value.isEmpty else {
            return nil
        }
        return value
    }

    /// Extracts an HN username from a user link. HN dropped `class="hnuser"` in favor of bare
    /// `<a href="user?id=...">` links, so match either form.
    func hnUser() -> String? {
        guard let element = first(#"a[href^="user?id="], .hnuser"#),
              let text = try? element.text()
        else {
            return nil
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Structured rich text parsed from HN HTML (comments, post bodies, and user bios).
///
/// Built directly from the HTML AST rather than round-tripping through Markdown, so literal
/// underscores, brackets, code indentation, and links with special characters are preserved
/// faithfully and paragraphs are never silently dropped.
struct HNText: Hashable, Sendable {
    enum Block: Hashable, Sendable {
        case paragraph(AttributedString)
        case quote(AttributedString, depth: Int = 1)
        case code(AttributedString)

        var plainText: String {
            switch self {
            case let .paragraph(text):
                String(text.characters)
            case let .quote(text, depth):
                String(repeating: ">", count: max(depth, 1)) + " " + String(text.characters)
            case let .code(code):
                String(code.characters)
            }
        }
    }

    let blocks: [Block]

    var isEmpty: Bool { blocks.isEmpty }

    var plainText: String {
        blocks.map(\.plainText).joined(separator: "\n\n")
    }

    init(blocks: [Block]) {
        self.blocks = blocks
    }

    /// Builds rich text from plain text (for previews, placeholders, and tests).
    init(_ plainText: String) {
        let parts = plainText
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        self.blocks = parts.map { part in
            if part.hasPrefix("```") {
                let raw = String(part.dropFirst(3)).trimmingCharacters(in: .newlines)
                return .code(Parse.linkifyBareURLs(in: AttributedString(Parse.dedent(raw))))
            }
            let attributed = Parse.linkifyBareURLs(in: AttributedString(part))
            if let (quoteBody, depth) = Parse.parseQuote(attributed) {
                return .quote(quoteBody, depth: depth)
            }
            return .paragraph(attributed)
        }
    }
}

enum Parse {
    static func int(_ string: String) -> Int? {
        Int(string.trimmingCharacters(in: .whitespacesAndNewlines.union(.letters)))
    }

    private static let isoDateStrategy = Date.ISO8601FormatStyle(
        dateSeparator: .dash,
        dateTimeSeparator: .standard,
        timeSeparator: .colon,
        timeZone: .gmt
    )

    /// Parses the timestamp in an `.age` element's `title`: an ISO date, then an optional space
    /// and a Unix timestamp.
    static func date(fromSubline string: String) -> Date? {
        let isoPart = string.split(separator: " ").first.map(String.init) ?? string
        return try? isoDateStrategy.parse(isoPart)
    }

    /// Reads the signed-in user's username from the top bar (`<a id="me" href="user?id=...">`).
    static func sessionUsername(in document: Document) -> String? {
        document.text(of: "a#me")
    }

    /// Reads the signed-in user's karma from the top bar (`<span id="karma">123</span>`).
    static func sessionKarma(in document: Document) -> Int? {
        document.text(of: "span#karma").flatMap { Int($0) }
    }

    /// Extracts the vote `auth` token, current vote direction, and whether downvoting is available
    /// for `itemId` from a listing row, `.fatitem`, or comment row.
    static func voteState(in element: Element, itemId: String) -> VoteState {
        let upLink = element.first("a#up_\(itemId)")
        let downLink = element.first("a#down_\(itemId)")
        let unLink = element.first("a#un_\(itemId)")

        let auth = queryParam("auth", from: upLink)
            ?? queryParam("auth", from: downLink)
            ?? queryParam("auth", from: unLink)

        let unText = (try? unLink?.text())?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        let direction: VoteDirection
        if unLink != nil {
            direction = (unText == "undown") ? .down : .up
        } else if upLink?.hasClass("nosee") == true {
            direction = .up
        } else {
            direction = .none
        }

        let canDownvote = (downLink != nil) || (direction == .down)
        return VoteState(auth: auth, direction: direction, canDownvote: canDownvote)
    }

    /// Extracts the favorite `auth` token and current favorite status from an item's subtext/header.
    static func favoriteState(in element: Element) -> (auth: String?, isFavorited: Bool) {
        guard let faveLink = element.first(#"a[href^="fave?"]"#) else {
            return (nil, false)
        }
        let auth = queryParam("auth", from: faveLink)
        let isUn = queryParam("un", from: faveLink) == "t"
        let textIsUn = (try? faveLink.text())?.localizedCaseInsensitiveContains("un-favorite") == true
        return (auth, isUn || textIsUn)
    }

    /// Extracts the hidden `hmac` token from an HN reply/comment form.
    static func replyHmac(in element: Element) -> String? {
        element.attr("value", of: #"form[action="comment"] input[name="hmac"]"#)
    }

    /// Extracts the `auth` token from a `hide?id=...&auth=...` link when signed in.
    static func hideAuth(in element: Element) -> String? {
        queryParam("auth", from: element.first(#"a[href^="hide?"]"#))
    }

    private static func queryParam(_ name: String, from link: Element?) -> String? {
        guard let href = try? link?.attr("href"),
              let url = URL(string: href, relativeTo: API.baseURL),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let value = components.queryItems?.first(where: { $0.name == name })?.value,
              !value.isEmpty
        else {
            return nil
        }
        return value
    }

    /// Parses an HN HTML text container (`div.commtext`, `div.toptext`, `div.comment`, or a user's
    /// `about` cell) directly into structured blocks.
    static func hnRichText(_ element: Element) -> HNText {
        var blocks: [HNText.Block] = []
        var current = AttributedString()

        func flushCurrent() {
            let trimmed = trimWhitespace(current)
            current = AttributedString()
            guard !trimmed.characters.isEmpty else { return }

            if let (quoteBody, depth) = parseQuote(trimmed) {
                blocks.append(.quote(quoteBody, depth: depth))
            } else {
                blocks.append(.paragraph(trimmed))
            }
        }

        func walk(_ node: Node, intent: InlinePresentationIntent = [], link: URL? = nil) {
            if let textNode = node as? TextNode {
                let raw = textNode.getWholeText()
                guard !raw.isEmpty else { return }
                let collapsed = collapseHTMLWhitespace(raw)
                guard !collapsed.isEmpty else { return }
                current.append(makeRun(collapsed, intent: intent, link: link))
                return
            }

            guard let child = node as? Element else { return }
            let tag = child.tagName().lowercased()

            switch tag {
            case "div" where child.hasClass("reply"):
                return

            case "p":
                flushCurrent()
                for grandchild in child.getChildNodes() {
                    walk(grandchild, intent: intent, link: link)
                }
                flushCurrent()

            case "pre":
                flushCurrent()
                let code = extractPreformattedText(child)
                if !code.isEmpty {
                    let dedented = dedent(code)
                    blocks.append(.code(linkifyBareURLs(in: AttributedString(dedented))))
                }

            case "br":
                current.append(AttributedString("\n"))

            case "a":
                let href = (try? child.attr("href")).flatMap { raw -> URL? in
                    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return nil }
                    return URL(string: trimmed, relativeTo: API.baseURL)?.absoluteURL
                }
                for grandchild in child.getChildNodes() {
                    walk(grandchild, intent: intent, link: href ?? link)
                }

            case "i", "em":
                var nextIntent = intent
                nextIntent.insert(.emphasized)
                for grandchild in child.getChildNodes() {
                    walk(grandchild, intent: nextIntent, link: link)
                }

            case "b", "strong":
                var nextIntent = intent
                nextIntent.insert(.stronglyEmphasized)
                for grandchild in child.getChildNodes() {
                    walk(grandchild, intent: nextIntent, link: link)
                }

            case "code":
                var nextIntent = intent
                nextIntent.insert(.code)
                for grandchild in child.getChildNodes() {
                    walk(grandchild, intent: nextIntent, link: link)
                }

            default:
                for grandchild in child.getChildNodes() {
                    walk(grandchild, intent: intent, link: link)
                }
            }
        }

        for node in element.getChildNodes() {
            walk(node)
        }
        flushCurrent()

        return HNText(blocks: blocks)
    }

    /// Plain-text convenience wrapper around ``hnRichText(_:)``.
    static func hnText(_ element: Element) -> String {
        hnRichText(element).plainText
    }

    /// Detects bare `http`/`https` URLs in text that doesn't already carry a `.link` attribute
    /// (such as HN user `about` bios and `<pre><code>` blocks).
    static func linkifyBareURLs(in text: AttributedString) -> AttributedString {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return text
        }

        var result = text
        let string = String(result.characters)
        let matches = detector.matches(in: string, range: NSRange(string.startIndex..., in: string))

        for match in matches {
            guard let url = match.url,
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let stringRange = Range(match.range, in: string),
                  let attrRange = Range(stringRange, in: result)
            else {
                continue
            }

            // Don't overwrite an explicit <a href=...> link.
            if result[attrRange].link == nil {
                result[attrRange].link = url
            }
        }

        return result
    }

    /// Strips the common leading indentation shared by all non-empty lines of a `<pre><code>`
    /// block (typically HN's 2-space code-block trigger) while preserving relative indentation.
    static func dedent(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        let minIndent = lines
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { line in line.prefix(while: { $0 == " " || $0 == "\t" }).count }
            .min() ?? 0

        guard minIndent > 0 else { return text }

        return lines
            .map { line in
                line.count >= minIndent ? String(line.dropFirst(minIndent)) : ""
            }
            .joined(separator: "\n")
    }

    /// Recognizes HN quote paragraphs (`> quote`, `>quote`, `>> nested`, `<i>> italic quote</i>`)
    /// while leaving comparison operators (`>= 10`, `><`) and bare `>` untouched.
    static func parseQuote(_ input: AttributedString) -> (AttributedString, Int)? {
        let chars = input.characters
        guard chars.first == ">" else { return nil }

        let second = chars.index(after: chars.startIndex)
        if second < chars.endIndex {
            let nextChar = chars[second]
            if nextChar == "=" || nextChar == "<" {
                return nil
            }
        }

        var idx = chars.startIndex
        var depth = 0
        while idx < chars.endIndex {
            if chars[idx] == ">" {
                depth += 1
                idx = chars.index(after: idx)
            } else if chars[idx] == " " {
                // Allow spaces between nested `> >` markers and after the final `>`.
                let afterSpaces = chars[idx...].firstIndex(where: { $0 != " " }) ?? chars.endIndex
                if afterSpaces < chars.endIndex, chars[afterSpaces] == ">" {
                    idx = afterSpaces
                } else {
                    idx = afterSpaces
                    break
                }
            } else {
                break
            }
        }

        guard depth > 0, idx < chars.endIndex else { return nil }
        let body = trimWhitespace(AttributedString(input[idx..<chars.endIndex]))
        guard !body.characters.isEmpty else { return nil }
        return (body, depth)
    }

    private static func makeRun(_ string: String, intent: InlinePresentationIntent, link: URL?) -> AttributedString {
        var run = AttributedString(string)
        if !intent.isEmpty {
            run.inlinePresentationIntent = intent
        }
        if let link {
            run.link = link
            return run
        }
        return linkifyBareURLs(in: run)
    }

    /// Collapses HTML runs of newlines/tabs/multiple spaces into a single space, matching browser
    /// text rendering outside `<pre>`.
    private static func collapseHTMLWhitespace(_ string: String) -> String {
        var result = ""
        result.reserveCapacity(string.count)
        var lastWasSpace = false

        for scalar in string.unicodeScalars {
            if scalar == "\n" || scalar == "\r" || scalar == "\t" || scalar == " " {
                if !lastWasSpace {
                    result.append(" ")
                    lastWasSpace = true
                }
            } else {
                result.unicodeScalars.append(scalar)
                lastWasSpace = false
            }
        }
        return result
    }

    /// Extracts text verbatim inside `<pre>` (preserving indentation and line breaks), trimming
    /// only leading/trailing blank lines.
    private static func extractPreformattedText(_ element: Element) -> String {
        var buffer = ""
        func appendWhole(_ node: Node) {
            if let text = node as? TextNode {
                buffer += text.getWholeText()
            } else if let el = node as? Element {
                if el.tagName().lowercased() == "br" {
                    buffer += "\n"
                } else {
                    for child in el.getChildNodes() {
                        appendWhole(child)
                    }
                }
            }
        }
        appendWhole(element)

        let lines = buffer.components(separatedBy: .newlines)
        var start = lines.startIndex
        var end = lines.endIndex
        while start < end, lines[start].trimmingCharacters(in: .whitespaces).isEmpty {
            start += 1
        }
        while end > start, lines[end - 1].trimmingCharacters(in: .whitespaces).isEmpty {
            end -= 1
        }
        return lines[start..<end].joined(separator: "\n")
    }

    private static func trimWhitespace(_ input: AttributedString) -> AttributedString {
        var start = input.startIndex
        var end = input.endIndex

        while start < end, input.characters[start].isWhitespace {
            start = input.characters.index(after: start)
        }
        while end > start {
            let prev = input.characters.index(before: end)
            if input.characters[prev].isWhitespace {
                end = prev
            } else {
                break
            }
        }

        return AttributedString(input[start..<end])
    }
}
