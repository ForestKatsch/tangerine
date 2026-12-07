//
//  PagedCommentView.swift
//  Tangerine
//
//  Created by Forest Katsch on 12/5/26.
//

import SwiftUI
#if os(iOS)
    import UIKit
#endif

/// One depth level in Paged comment mode: shows the currently selected sibling at this depth
/// alongside its sibling list and active index.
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

    /// Keeps a pager's vertical height monotonic (never shrinking below `highWaterHeight`) so
    /// swiping from a taller comment to a shorter one pads cleanly below instead of jumping
    /// the outer vertical scroll position.
    nonisolated static func stabilizedHeight(
        naturalHeight: CGFloat?,
        highWaterHeight: CGFloat
    ) -> CGFloat? {
        switch naturalHeight {
        case let height?:
            return max(height, highWaterHeight)
        case nil:
            return highWaterHeight > 0 ? highWaterHeight : nil
        }
    }
}

/// Renders comments in recursive Paged mode: each sibling page contains the comment AND its own
/// recursive child pager beneath it, spanning full width edge-to-edge while keeping readable
/// content inset inside `horizontalSafeAreaInsets` and `maxContentWidth`.
struct PagedCommentTree: View {
    var roots: [Comment]
    @Binding var selection: [String: Int]
    var post: Post?
    var horizontalPadding: CGFloat = .spacingHorizontal
    var horizontalSafeAreaInsets: EdgeInsets = .init()
    var maxContentWidth: CGFloat = 740
    var allowsCommentActions: Bool = true
    var onReply: ((Comment) -> Void)?
    var onEdit: ((Comment) -> Void)?
    var onDelete: ((Comment) -> Void)?
    var onError: ((Error) -> Void)?

    var body: some View {
        if !roots.isEmpty {
            PagedCommentPager(
                parentKey: PagedCommentChain.rootKey,
                siblings: roots,
                depth: 0,
                post: post,
                horizontalPadding: horizontalPadding,
                horizontalSafeAreaInsets: horizontalSafeAreaInsets,
                maxContentWidth: maxContentWidth,
                allowsCommentActions: allowsCommentActions,
                selection: $selection,
                onReply: onReply,
                onEdit: onEdit,
                onDelete: onDelete,
                onError: onError
            )
        }
    }
}

/// Leading-aligned page indicator displayed directly above a multi-sibling pager. Renders a dot
/// for every sibling when they fit within the available width, falling back cleanly to `X / Y`
/// when there are too many siblings to fit.
struct PageDotIndicator: View {
    enum DisplayMode: Equatable, Sendable {
        case dots(count: Int)
        case counter(current: Int, total: Int)
    }

    let count: Int
    let activeIndex: Int

    @State
    private var availableWidth: CGFloat = 0

    nonisolated static let dotSize: CGFloat = 6
    nonisolated static let dotSpacing: CGFloat = 6

    nonisolated static func maxFittingDots(forWidth width: CGFloat) -> Int {
        guard width >= dotSize else { return 0 }
        return Int(floor((width + dotSpacing) / (dotSize + dotSpacing)))
    }

    nonisolated static func displayMode(
        count: Int,
        activeIndex: Int,
        availableWidth: CGFloat
    ) -> DisplayMode {
        let clampedActive = count > 0 ? min(max(activeIndex, 0), count - 1) : 0
        // Before the first geometry pass reports width, assume a conservative compact width
        // (~24 dots) so short lists never flash as a counter.
        let capacity = availableWidth > 0 ? maxFittingDots(forWidth: availableWidth) : 24
        if count <= capacity {
            return .dots(count: count)
        } else {
            return .counter(current: clampedActive + 1, total: count)
        }
    }

    var body: some View {
        let clampedActive = count > 0 ? min(max(activeIndex, 0), count - 1) : 0
        let mode = Self.displayMode(
            count: count,
            activeIndex: clampedActive,
            availableWidth: availableWidth
        )

        Group {
            switch mode {
            case let .dots(dotCount):
                HStack(spacing: Self.dotSpacing) {
                    ForEach(0 ..< dotCount, id: \.self) { index in
                        Circle()
                            .fill(
                                index == clampedActive
                                    ? Color.primary.opacity(0.75)
                                    : Color.primary.opacity(0.2)
                            )
                            .frame(width: Self.dotSize, height: Self.dotSize)
                    }
                }
                .frame(height: 14, alignment: .center)
                .animation(.snappy(duration: 0.2), value: clampedActive)

            case let .counter(current, total):
                Text("\(current) / \(total)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(height: 14, alignment: .center)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if abs(availableWidth - newWidth) > 0.5 {
                availableWidth = newWidth
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(clampedActive + 1) / \(count)"))
    }
}

private struct PagedCommentPager: View {
    let parentKey: String
    let siblings: [Comment]
    let depth: Int
    let post: Post?
    let horizontalPadding: CGFloat
    let horizontalSafeAreaInsets: EdgeInsets
    let maxContentWidth: CGFloat
    let allowsCommentActions: Bool
    @Binding var selection: [String: Int]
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
    private var highWaterHeight: CGFloat = 0

    @State
    private var pageHapticTrigger = 0

    init(
        parentKey: String,
        siblings: [Comment],
        depth: Int,
        post: Post?,
        horizontalPadding: CGFloat,
        horizontalSafeAreaInsets: EdgeInsets,
        maxContentWidth: CGFloat,
        allowsCommentActions: Bool,
        selection: Binding<[String: Int]>,
        onReply: ((Comment) -> Void)?,
        onEdit: ((Comment) -> Void)?,
        onDelete: ((Comment) -> Void)?,
        onError: ((Error) -> Void)?
    ) {
        self.parentKey = parentKey
        self.siblings = siblings
        self.depth = depth
        self.post = post
        self.horizontalPadding = horizontalPadding
        self.horizontalSafeAreaInsets = horizontalSafeAreaInsets
        self.maxContentWidth = maxContentWidth
        self.allowsCommentActions = allowsCommentActions
        _selection = selection
        self.onReply = onReply
        self.onEdit = onEdit
        self.onDelete = onDelete
        self.onError = onError

        let rawIndex = selection.wrappedValue[parentKey] ?? 0
        let initialIndex = siblings.isEmpty ? 0 : min(max(rawIndex, 0), siblings.count - 1)
        let initialId = siblings.indices.contains(initialIndex) ? siblings[initialIndex].id : nil
        _scrolledId = State(initialValue: initialId)
        _scrollProgress = State(initialValue: CGFloat(initialIndex))
    }

    private var selectedIndex: Int {
        guard !siblings.isEmpty else { return 0 }
        let raw = selection[parentKey] ?? 0
        return min(max(raw, 0), siblings.count - 1)
    }

    private var liveActiveIndex: Int {
        guard !siblings.isEmpty else { return 0 }
        let rounded = Int(scrollProgress.rounded())
        return min(max(rounded, 0), siblings.count - 1)
    }

    private var selectedCommentId: Comment.ID? {
        siblings.indices.contains(selectedIndex) ? siblings[selectedIndex].id : nil
    }

    private var naturalHeight: CGFloat? {
        PagedCommentChain.interpolatedHeight(
            siblingIds: siblings.map(\.id),
            selectedIndex: selectedIndex,
            progress: scrollProgress,
            heights: siblingHeights
        )
    }

    private var activeHeight: CGFloat? {
        PagedCommentChain.stabilizedHeight(
            naturalHeight: naturalHeight,
            highWaterHeight: highWaterHeight
        )
    }

    var body: some View {
        if siblings.count <= 1, let only = siblings.first {
            PagedCommentNode(
                comment: only,
                depth: depth,
                post: post,
                horizontalPadding: horizontalPadding,
                horizontalSafeAreaInsets: horizontalSafeAreaInsets,
                maxContentWidth: maxContentWidth,
                allowsCommentActions: allowsCommentActions,
                selection: $selection,
                onReply: onReply,
                onEdit: onEdit,
                onDelete: onDelete,
                onError: onError
            )
        } else if !siblings.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PageDotIndicator(
                    count: siblings.count,
                    activeIndex: liveActiveIndex
                )
                .padding(.horizontal, horizontalPadding)
                .frame(maxWidth: maxContentWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(horizontalSafeAreaInsets)
                .padding(.top, depth == 0 ? 4 : 2)
                .padding(.bottom, 2)

                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 0) {
                        ForEach(siblings) { sibling in
                            PagedCommentNode(
                                comment: sibling,
                                depth: depth,
                                post: post,
                                horizontalPadding: horizontalPadding,
                                horizontalSafeAreaInsets: horizontalSafeAreaInsets,
                                maxContentWidth: maxContentWidth,
                                allowsCommentActions: allowsCommentActions,
                                selection: $selection,
                                onReply: onReply,
                                onEdit: onEdit,
                                onDelete: onDelete,
                                onError: onError
                            )
                            .fixedSize(horizontal: false, vertical: true)
                            .onGeometryChange(for: CGFloat.self) { proxy in
                                proxy.size.height
                            } action: { height in
                                if height > 0, abs((siblingHeights[sibling.id] ?? 0) - height) > 0.5 {
                                    siblingHeights[sibling.id] = height
                                }
                            }
                            .frame(height: activeHeight, alignment: .top)
                            .clipped()
                            .containerRelativeFrame(.horizontal)
                            .id(sibling.id)
                        }
                    }
                    .scrollTargetLayout()
                    #if os(iOS)
                    .background {
                        EdgePopScrollViewBridge()
                    }
                    #endif
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $scrolledId)
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    let width = geometry.containerSize.width
                    guard width > 0 else { return CGFloat(selectedIndex) }
                    return (geometry.contentOffset.x + geometry.contentInsets.leading) / width
                } action: { _, newProgress in
                    if abs(scrollProgress - newProgress) > 0.001 {
                        scrollProgress = newProgress
                    }
                }
                .frame(height: activeHeight, alignment: .top)
            }
            .onChange(of: naturalHeight, initial: true) { _, newHeight in
                if let newHeight, newHeight > highWaterHeight {
                    highWaterHeight = newHeight
                }
            }
            .onChange(of: scrolledId) { _, newId in
                guard let newId,
                      let newIndex = siblings.firstIndex(where: { $0.id == newId }),
                      newIndex != selectedIndex
                else {
                    return
                }
                pageHapticTrigger += 1
                selection[parentKey] = newIndex
            }
            .onChange(of: selectedCommentId) { _, targetId in
                if let targetId, scrolledId != targetId {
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
                let target = selectedIndex + delta
                guard siblings.indices.contains(target) else { return }
                pageHapticTrigger += 1
                withAnimation(.snappy(duration: 0.24)) {
                    scrolledId = siblings[target].id
                    selection[parentKey] = target
                }
            }
            .sensoryFeedback(.selection, trigger: pageHapticTrigger)
        }
    }
}

/// One comment paired with its recursive child pager underneath so swiping this comment's
/// enclosing pager moves the comment and all of its currently active replies together.
private struct PagedCommentNode: View {
    let comment: Comment
    let depth: Int
    let post: Post?
    let horizontalPadding: CGFloat
    let horizontalSafeAreaInsets: EdgeInsets
    let maxContentWidth: CGFloat
    let allowsCommentActions: Bool
    @Binding var selection: [String: Int]
    let onReply: ((Comment) -> Void)?
    let onEdit: ((Comment) -> Void)?
    let onDelete: ((Comment) -> Void)?
    let onError: ((Error) -> Void)?

    private var verticalPadding: CGFloat {
        depth == 0 ? 14 : 12
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CommentView(
                comment,
                post: post,
                onReply: onReply.map { reply in { reply(comment) } },
                onEdit: onEdit.map { edit in { edit(comment) } },
                onDelete: onDelete.map { delete in { delete(comment) } },
                onError: onError
            )
            .allowsHitTesting(allowsCommentActions)
            .padding(.vertical, verticalPadding)
            .padding(.horizontal, horizontalPadding)
            .frame(maxWidth: maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(horizontalSafeAreaInsets)

            if !comment.children.isEmpty {
                if comment.children.count == 1 {
                    Rectangle()
                        .fill(.separator)
                        .frame(height: 1)
                        .padding(.horizontal, horizontalPadding)
                        .frame(maxWidth: maxContentWidth)
                        .frame(maxWidth: .infinity)
                        .padding(horizontalSafeAreaInsets)
                }

                PagedCommentPager(
                    parentKey: comment.id,
                    siblings: comment.children,
                    depth: depth + 1,
                    post: post,
                    horizontalPadding: horizontalPadding,
                    horizontalSafeAreaInsets: horizontalSafeAreaInsets,
                    maxContentWidth: maxContentWidth,
                    allowsCommentActions: allowsCommentActions,
                    selection: $selection,
                    onReply: onReply,
                    onEdit: onEdit,
                    onDelete: onDelete,
                    onError: onError
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if os(iOS)
/// Ensures `UINavigationController`'s left-edge swipe-back gesture takes priority over horizontal
/// paging `ScrollView`s when a swipe starts at the screen edge, while keeping mid-screen horizontal
/// paging immediate with zero delay.
private struct EdgePopScrollViewBridge: UIViewRepresentable {
    func makeUIView(context: Context) -> BridgeView {
        BridgeView()
    }

    func updateUIView(_ uiView: BridgeView, context: Context) {
        uiView.wireIfNeeded()
    }

    final class BridgeView: UIView {
        private weak var wiredScrollView: UIScrollView?
        private weak var wiredPopGesture: UIGestureRecognizer?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isHidden = true
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            wireIfNeeded()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            wireIfNeeded()
        }

        func wireIfNeeded() {
            guard window != nil else { return }

            var view: UIView? = superview
            var scrollView: UIScrollView?
            while let current = view {
                if let found = current as? UIScrollView {
                    scrollView = found
                    break
                }
                view = current.superview
            }
            guard let scrollView else { return }

            var responder: UIResponder? = scrollView.next
            var popGesture: UIGestureRecognizer?
            while let current = responder {
                if let nav = current as? UINavigationController,
                   let gesture = nav.interactivePopGestureRecognizer
                {
                    popGesture = gesture
                    break
                }
                responder = current.next
            }
            guard let popGesture else { return }

            if wiredScrollView === scrollView && wiredPopGesture === popGesture {
                return
            }

            scrollView.panGestureRecognizer.require(toFail: popGesture)
            wiredScrollView = scrollView
            wiredPopGesture = popGesture
        }
    }
}
#endif
