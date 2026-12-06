//
//  PagedCommentView.swift
//  Tangerine
//
//  Created by Forest Katsch on 12/5/26.
//

import SwiftUI

/// One depth level in Paged comment mode: shows the currently selected sibling at this depth
/// in a real-time horizontal pager alongside its siblings.
struct PagedCommentLevel: Identifiable, Hashable, Sendable {
    let parentKey: String
    let depth: Int
    let siblings: [Comment]
    let selectedIndex: Int

    var current: Comment { siblings[selectedIndex] }
    var id: String { parentKey }
}

enum PagedCommentChain {
    static let rootKey = "__root__"

    /// Resolves the active recursive chain: first top-level comment (or selected sibling), then
    /// its first child (or selected sibling), continuing down until a leaf comment is reached.
    static func resolve(roots: [Comment], selection: [String: Int]) -> [PagedCommentLevel] {
        var levels: [PagedCommentLevel] = []
        var siblings = roots
        var parentKey = rootKey
        var depth = 0

        while !siblings.isEmpty {
            let rawIndex = selection[parentKey] ?? 0
            let clampedIndex = min(max(rawIndex, 0), siblings.count - 1)
            let level = PagedCommentLevel(
                parentKey: parentKey,
                depth: depth,
                siblings: siblings,
                selectedIndex: clampedIndex
            )
            levels.append(level)
            let current = siblings[clampedIndex]
            siblings = current.children
            parentKey = current.id
            depth += 1
        }

        return levels
    }

    /// Smoothly interpolates the visible height between adjacent sibling pages during a live
    /// horizontal swipe, clamping safely at edges during rubber-banding and falling back when
    /// off-screen siblings have not been measured yet.
    nonisolated static func interpolatedHeight(
        siblingIds: [Comment.ID],
        selectedIndex: Int,
        progress: CGFloat,
        heights: [Comment.ID: CGFloat]
    ) -> CGFloat? {
        guard !siblingIds.isEmpty else { return nil }

        let clampedProgress = min(max(progress, 0), CGFloat(siblingIds.count - 1))
        let lowerIndex = Int(floor(clampedProgress))
        let upperIndex = min(lowerIndex + 1, siblingIds.count - 1)
        let fraction = clampedProgress - CGFloat(lowerIndex)

        let lowerHeight = heights[siblingIds[lowerIndex]]
        let upperHeight = heights[siblingIds[upperIndex]]

        switch (lowerHeight, upperHeight) {
        case let (low?, high?):
            return low + (high - low) * fraction
        case let (low?, nil):
            return low
        case let (nil, high?):
            return high
        case (nil, nil):
            guard siblingIds.indices.contains(selectedIndex) else { return nil }
            return heights[siblingIds[selectedIndex]]
        }
    }
}

/// Renders a flat vertical chain of full-width, independently swipeable comment levels inside
/// a parent `LazyVStack`.
struct PagedCommentRows: View {
    var levels: [PagedCommentLevel]
    var post: Post?
    var horizontalPadding: CGFloat = .spacingHorizontal
    var onSelect: (String, Int) -> Void
    var onReply: ((Comment) -> Void)?
    var onEdit: ((Comment) -> Void)?
    var onDelete: ((Comment) -> Void)?
    var onError: ((Error) -> Void)?

    var body: some View {
        ForEach(levels) { level in
            VStack(alignment: .leading, spacing: 0) {
                if level.depth > 0 {
                    Divider()
                        .padding(.horizontal, horizontalPadding)
                }

                PagedLevelPager(
                    level: level,
                    post: post,
                    horizontalPadding: horizontalPadding,
                    onSelect: { newIndex in
                        onSelect(level.parentKey, newIndex)
                    },
                    onReply: onReply,
                    onEdit: onEdit,
                    onDelete: onDelete,
                    onError: onError
                )
            }
        }
    }
}

private struct PagedLevelPager: View {
    let level: PagedCommentLevel
    let post: Post?
    let horizontalPadding: CGFloat
    let onSelect: (Int) -> Void
    let onReply: ((Comment) -> Void)?
    let onEdit: ((Comment) -> Void)?
    let onDelete: ((Comment) -> Void)?
    let onError: ((Error) -> Void)?

    @State
    private var scrolledId: Comment.ID?

    @State
    private var scrollProgress: CGFloat

    @State
    private var siblingHeights: [Comment.ID: CGFloat] = [:]

    @State
    private var pageHapticTrigger = 0

    init(
        level: PagedCommentLevel,
        post: Post?,
        horizontalPadding: CGFloat,
        onSelect: @escaping (Int) -> Void,
        onReply: ((Comment) -> Void)?,
        onEdit: ((Comment) -> Void)?,
        onDelete: ((Comment) -> Void)?,
        onError: ((Error) -> Void)?
    ) {
        self.level = level
        self.post = post
        self.horizontalPadding = horizontalPadding
        self.onSelect = onSelect
        self.onReply = onReply
        self.onEdit = onEdit
        self.onDelete = onDelete
        self.onError = onError
        _scrolledId = State(initialValue: level.current.id)
        _scrollProgress = State(initialValue: CGFloat(level.selectedIndex))
    }

    private var verticalPadding: CGFloat {
        level.depth == 0 ? 14 : 12
    }

    private var interpolatedHeight: CGFloat? {
        PagedCommentChain.interpolatedHeight(
            siblingIds: level.siblings.map(\.id),
            selectedIndex: level.selectedIndex,
            progress: scrollProgress,
            heights: siblingHeights
        )
    }

    var body: some View {
        if level.siblings.count <= 1 {
            CommentView(
                level.current,
                post: post,
                onReply: onReply.map { reply in { reply(level.current) } },
                onEdit: onEdit.map { edit in { edit(level.current) } },
                onDelete: onDelete.map { delete in { delete(level.current) } },
                onError: onError
            )
            .padding(.vertical, verticalPadding)
            .padding(.horizontal, horizontalPadding)
        } else {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 0) {
                    ForEach(Array(level.siblings.enumerated()), id: \.element.id) { index, sibling in
                        CommentView(
                            sibling,
                            post: post,
                            siblingPosition: (index: index + 1, total: level.siblings.count),
                            onReply: onReply.map { reply in { reply(sibling) } },
                            onEdit: onEdit.map { edit in { edit(sibling) } },
                            onDelete: onDelete.map { delete in { delete(sibling) } },
                            onError: onError
                        )
                        .padding(.vertical, verticalPadding)
                        .padding(.horizontal, horizontalPadding)
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.size.height
                        } action: { height in
                            if height > 0, abs((siblingHeights[sibling.id] ?? 0) - height) > 0.5 {
                                siblingHeights[sibling.id] = height
                            }
                        }
                        .frame(height: interpolatedHeight, alignment: .top)
                        .clipped()
                        .containerRelativeFrame(.horizontal)
                        .id(sibling.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $scrolledId)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                let width = geometry.containerSize.width
                guard width > 0 else { return CGFloat(level.selectedIndex) }
                return (geometry.contentOffset.x + geometry.contentInsets.leading) / width
            } action: { _, newProgress in
                if abs(scrollProgress - newProgress) > 0.001 {
                    scrollProgress = newProgress
                }
            }
            .frame(height: interpolatedHeight, alignment: .top)
            .onChange(of: scrolledId) { _, newId in
                guard let newId,
                      let newIndex = level.siblings.firstIndex(where: { $0.id == newId }),
                      newIndex != level.selectedIndex
                else {
                    return
                }
                pageHapticTrigger += 1
                withAnimation(.snappy(duration: 0.22)) {
                    onSelect(newIndex)
                }
            }
            .onChange(of: level.current.id) { _, targetId in
                if scrolledId != targetId {
                    withAnimation(.snappy(duration: 0.24)) {
                        scrolledId = targetId
                    }
                }
            }
            .accessibilityAdjustableAction { direction in
                let delta = switch direction {
                case .increment: 1
                case .decrement: -1
                @unknown default: 0
                }
                let target = level.selectedIndex + delta
                guard level.siblings.indices.contains(target) else { return }
                pageHapticTrigger += 1
                withAnimation(.snappy(duration: 0.24)) {
                    scrolledId = level.siblings[target].id
                    onSelect(target)
                }
            }
            .sensoryFeedback(.selection, trigger: pageHapticTrigger)
        }
    }
}
