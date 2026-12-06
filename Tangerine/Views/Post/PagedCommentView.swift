//
//  PagedCommentView.swift
//  Tangerine
//
//  Created by Forest Katsch on 12/5/26.
//

import Defaults
import SwiftUI

/// One depth level in Paged comment mode: shows the currently selected sibling at this depth
/// alongside controls and horizontal swipe gestures to page through its siblings.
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
}

/// Renders a recursive chain of paged comment levels directly inside a parent `LazyVStack`.
struct PagedCommentRows: View {
    private static let colorfulPalette: [Color] = [.red, .orange, .yellow, .green, .teal, .blue, .purple]
    private static let indentBarWidth: CGFloat = 2

    @Default(.commentPalette)
    private var commentPalette

    @Environment(\.horizontalSizeClass)
    private var horizontalSizeClass

    var levels: [PagedCommentLevel]
    var post: Post?
    var horizontalPadding: CGFloat = .spacingHorizontal
    var onSelect: (String, Int) -> Void
    var onReply: ((Comment) -> Void)?
    var onEdit: ((Comment) -> Void)?
    var onDelete: ((Comment) -> Void)?
    var onError: ((Error) -> Void)?

    private var indentStep: CGFloat {
        horizontalSizeClass == .compact ? 11 : 16
    }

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
        ForEach(levels) { level in
            let visualDepth = min(level.depth, maxVisualDepth)
            let depthOverflow = max(0, level.depth - maxVisualDepth)
            let hasNextDepth = level.depth + 1 < levels.count

            PagedLevelCard(
                level: level,
                post: post,
                depthOverflow: depthOverflow,
                onSelect: { newIndex in
                    onSelect(level.parentKey, newIndex)
                },
                onReply: onReply,
                onEdit: onEdit,
                onDelete: onDelete,
                onError: onError
            )
            .padding(.leading, CGFloat(visualDepth) * indentStep)
            .overlay(alignment: .leading) {
                if visualDepth > 0 {
                    HStack(alignment: .top, spacing: indentStep - Self.indentBarWidth) {
                        ForEach(0 ..< visualDepth, id: \.self) { idx in
                            let continuesFromAbove = idx < visualDepth - 1
                            let continuesBelow = hasNextDepth
                            let topRadius = continuesFromAbove ? 0 : Self.indentBarWidth / 2
                            let bottomRadius = continuesBelow ? 0 : Self.indentBarWidth / 2

                            UnevenRoundedRectangle(
                                topLeadingRadius: topRadius,
                                bottomLeadingRadius: bottomRadius,
                                bottomTrailingRadius: bottomRadius,
                                topTrailingRadius: topRadius
                            )
                            .fill(barColor(for: idx))
                            .frame(width: Self.indentBarWidth)
                            .padding(.top, continuesFromAbove ? 0 : 10)
                            .padding(.bottom, continuesBelow ? 0 : 10)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, horizontalPadding)
        }
    }
}

private struct PagedLevelCard: View {
    let level: PagedCommentLevel
    let post: Post?
    let depthOverflow: Int
    let onSelect: (Int) -> Void
    let onReply: ((Comment) -> Void)?
    let onEdit: ((Comment) -> Void)?
    let onDelete: ((Comment) -> Void)?
    let onError: ((Error) -> Void)?

    @State
    private var dragOffset: CGFloat = 0

    @State
    private var pageHapticTrigger = 0

    private var hasPrevious: Bool { level.selectedIndex > 0 }
    private var hasNext: Bool { level.selectedIndex + 1 < level.siblings.count }
    private var hasMultiple: Bool { level.siblings.count > 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: .spacingSmall) {
            if hasMultiple {
                HStack(spacing: .spacingSmall) {
                    Button {
                        step(-1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption.weight(.semibold))
                            .frame(width: 24, height: 24)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(!hasPrevious)
                    .foregroundStyle(hasPrevious ? .secondary : .quaternary)
                    .accessibilityLabel("comment.paged.previous")

                    Text("\(level.selectedIndex + 1) / \(level.siblings.count)")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)

                    Button {
                        step(1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .frame(width: 24, height: 24)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(!hasNext)
                    .foregroundStyle(hasNext ? .secondary : .quaternary)
                    .accessibilityLabel("comment.paged.next")

                    Spacer()
                }
                .padding(.top, 2)
            }

            CommentView(
                level.current,
                post: post,
                depthOverflow: depthOverflow,
                onReply: onReply.map { reply in { reply(level.current) } },
                onEdit: onEdit.map { edit in { edit(level.current) } },
                onDelete: onDelete.map { delete in { delete(level.current) } },
                onError: onError
            )
        }
        .padding(.vertical, 12)
        .padding(.horizontal, hasMultiple ? 12 : 0)
        .background {
            if hasMultiple {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.fill.quinary)
            }
        }
        .padding(.vertical, hasMultiple ? 4 : 0)
        .offset(x: dragOffset)
        .contentShape(.rect)
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onChanged { value in
                    guard hasMultiple,
                          abs(value.translation.width) > abs(value.translation.height) * 1.35
                    else {
                        return
                    }

                    let raw = value.translation.width
                    // Rubber-band gently when pulling past the first or last sibling.
                    if (raw > 0 && !hasPrevious) || (raw < 0 && !hasNext) {
                        dragOffset = raw * 0.2
                    } else {
                        dragOffset = raw * 0.45
                    }
                }
                .onEnded { value in
                    guard hasMultiple else { return }

                    let isHorizontal = abs(value.translation.width) > abs(value.translation.height) * 1.2
                    let threshold: CGFloat = 48
                    let predicted = value.predictedEndTranslation.width

                    if isHorizontal {
                        if (value.translation.width < -threshold || predicted < -140), hasNext {
                            step(1)
                        } else if (value.translation.width > threshold || predicted > 140), hasPrevious {
                            step(-1)
                        }
                    }

                    withAnimation(.snappy(duration: 0.22)) {
                        dragOffset = 0
                    }
                }
        )
        .sensoryFeedback(.selection, trigger: pageHapticTrigger)
    }

    private func step(_ delta: Int) {
        let target = level.selectedIndex + delta
        guard (0 ..< level.siblings.count).contains(target) else { return }
        pageHapticTrigger += 1
        withAnimation(.snappy(duration: 0.22)) {
            dragOffset = 0
            onSelect(target)
        }
    }
}
