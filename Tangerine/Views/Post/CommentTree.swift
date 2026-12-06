//
//  CommentTree.swift
//  Tangerine
//
//  Created by Forest Katsch on 1/20/24.
//

import Defaults
import SwiftUI

/// One visible comment in a flattened comment tree.
///
/// Flattening lets the entire thread render inside a single `LazyVStack` instead of recursively
/// nested `LazyVStack`s, which otherwise mis-estimate subtree heights and jump the scroll position.
struct CommentTreeRow: Identifiable, Hashable, Sendable {
    let comment: Comment
    let depth: Int
    /// Nesting depth of the immediately preceding visible row (0 if none).
    let previousDepth: Int
    /// Nesting depth of the immediately following visible row (0 if none).
    let nextDepth: Int
    let isCollapsed: Bool
    let hiddenDescendantCount: Int
    let isFirstRoot: Bool

    var id: Comment.ID { comment.id }
}

/// Pure `ForEach` rows for a flattened comment tree, intended to live directly inside a parent
/// `LazyVStack` so there is only one lazy container per `ScrollView`.
struct CommentTreeRows: View {
    private static let colorfulPalette: [Color] = [.red, .orange, .yellow, .green, .teal, .blue, .purple]
    private static let indentBarWidth: CGFloat = 2
    private static let barEndInset: CGFloat = 10

    @Default(.commentPalette)
    private var commentPalette

    @Environment(\.horizontalSizeClass)
    private var horizontalSizeClass

    var rows: [CommentTreeRow]
    var post: Post?
    var horizontalPadding: CGFloat = .spacingHorizontal
    var onToggleCollapse: ((Comment.ID) -> Void)?
    var onReply: ((Comment) -> Void)?
    var onEdit: ((Comment) -> Void)?
    var onDelete: ((Comment) -> Void)?
    var onError: ((Error) -> Void)?
    var onRootAppear: ((Comment.ID) -> Void)?
    var onRootDisappear: ((Comment.ID) -> Void)?

    private var indentStep: CGFloat {
        horizontalSizeClass == .compact ? 11 : 16
    }

    /// Cap visual indentation so very deep threads stay readable on narrow screens.
    private var maxVisualDepth: Int {
        horizontalSizeClass == .compact ? 6 : 10
    }

    private func barColor(for level: Int) -> Color {
        let base: Color = switch commentPalette {
        case .minimal: .gray
        case .colorful: Self.colorfulPalette[level % Self.colorfulPalette.count]
        }
        #if os(visionOS)
            return base
        #else
            return base.opacity(0.45)
        #endif
    }

    var body: some View {
        ForEach(rows) { row in
            VStack(alignment: .leading, spacing: 0) {
                if row.depth == 0, !row.isFirstRoot {
                    Rectangle()
                        .fill(.separator)
                        .frame(height: 1)
                        .padding(.horizontal, horizontalPadding)
                }

                let visualDepth = min(row.depth, maxVisualDepth)
                let prevVisualDepth = min(row.previousDepth, maxVisualDepth)
                let nextVisualDepth = min(row.nextDepth, maxVisualDepth)
                let depthOverflow = max(0, row.depth - maxVisualDepth)

                CommentView(
                    row.comment,
                    post: post,
                    isCollapsed: row.isCollapsed,
                    hiddenDescendantCount: row.hiddenDescendantCount,
                    depthOverflow: depthOverflow,
                    onToggleCollapse: onToggleCollapse.map { toggle in
                        { toggle(row.comment.id) }
                    },
                    onReply: onReply.map { reply in
                        { reply(row.comment) }
                    },
                    onEdit: onEdit.map { edit in
                        { edit(row.comment) }
                    },
                    onDelete: onDelete.map { delete in
                        { delete(row.comment) }
                    },
                    onError: onError
                )
                .padding(.vertical, row.depth == 0 ? 14 : 10)
                .padding(.leading, CGFloat(visualDepth) * indentStep)
                .overlay(alignment: .leading) {
                    if visualDepth > 0 {
                        HStack(alignment: .top, spacing: indentStep - Self.indentBarWidth) {
                            ForEach(0 ..< visualDepth, id: \.self) { level in
                                // A bar that continues from the previous row or into the next row
                                // runs flush to that edge with square corners so adjacent rows
                                // form one unbroken vertical guide line.
                                let continuesFromAbove = level < prevVisualDepth
                                let continuesBelow = level < nextVisualDepth
                                let topRadius = continuesFromAbove ? 0 : Self.indentBarWidth / 2
                                let bottomRadius = continuesBelow ? 0 : Self.indentBarWidth / 2

                                UnevenRoundedRectangle(
                                    topLeadingRadius: topRadius,
                                    bottomLeadingRadius: bottomRadius,
                                    bottomTrailingRadius: bottomRadius,
                                    topTrailingRadius: topRadius
                                )
                                .fill(barColor(for: level))
                                .frame(width: Self.indentBarWidth)
                                .padding(.top, continuesFromAbove ? 0 : Self.barEndInset)
                                .padding(.bottom, continuesBelow ? 0 : Self.barEndInset)
                            }
                        }
                        .allowsHitTesting(false)
                    }
                }
                .padding(.horizontal, horizontalPadding)
            }
            .id(row.id)
            .onAppear {
                if row.depth == 0 {
                    onRootAppear?(row.id)
                }
            }
            .onDisappear {
                if row.depth == 0 {
                    onRootDisappear?(row.id)
                }
            }
        }
    }
}

/// Standalone comment tree wrapper (used in Settings preview and Xcode Previews).
struct CommentTree: View {
    var comments: [Comment]
    var post: Post?
    var horizontalPadding: CGFloat = 0

    init(_ comments: [Comment], post: Post? = nil, horizontalPadding: CGFloat = 0) {
        self.comments = comments
        self.post = post
        self.horizontalPadding = horizontalPadding
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            CommentTreeRows(
                rows: Self.flatten(comments),
                post: post,
                horizontalPadding: horizontalPadding
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Flattens nested comments in pre-order, omitting descendants of any collapsed comment while
    /// recording how many replies were hidden under it and each row's neighbor depths so vertical
    /// indent bars connect seamlessly across consecutive rows.
    nonisolated static func flatten(_ comments: [Comment], collapsed: Set<Comment.ID> = []) -> [CommentTreeRow] {
        var flat: [(comment: Comment, depth: Int, isCollapsed: Bool, hidden: Int, isFirstRoot: Bool)] = []

        func append(_ list: [Comment], depth: Int) {
            for (index, comment) in list.enumerated() {
                let isCollapsed = collapsed.contains(comment.id)
                let hidden = isCollapsed ? descendantCount(of: comment) : 0
                flat.append((comment, depth, isCollapsed, hidden, depth == 0 && index == 0))
                if !isCollapsed, !comment.children.isEmpty {
                    append(comment.children, depth: depth + 1)
                }
            }
        }

        append(comments, depth: 0)

        return flat.indices.map { i in
            let item = flat[i]
            let prevDepth = i > 0 ? flat[i - 1].depth : 0
            let nextDepth = i + 1 < flat.count ? flat[i + 1].depth : 0
            return CommentTreeRow(
                comment: item.comment,
                depth: item.depth,
                previousDepth: prevDepth,
                nextDepth: nextDepth,
                isCollapsed: item.isCollapsed,
                hiddenDescendantCount: item.hidden,
                isFirstRoot: item.isFirstRoot
            )
        }
    }

    private nonisolated static func descendantCount(of comment: Comment) -> Int {
        comment.children.reduce(0) { count, child in
            count + 1 + descendantCount(of: child)
        }
    }
}

#Preview {
    ScrollView {
        CommentTree(Post.placeholder.comments, post: .placeholder, horizontalPadding: .spacingHorizontal)
    }
}
