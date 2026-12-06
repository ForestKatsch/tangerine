//
//  PostScreen.swift
//  Tangerine
//
//  Created by Forest Katsch on 9/14/23.
//

import Defaults
import SwiftUI

struct PostScreen: View {
    var post: Post
    var isLoading: Bool

    /// Why the post failed to load, if it did. Without this a failed fetch is indistinguishable
    /// from a post that genuinely has no comments — both arrive here as an empty `comments`.
    var error: Error?
    var onRetry: (() -> Void)?

    @Default(.commentDisplayMode)
    private var commentDisplayMode

    @State
    private var collapsedIds: Set<Comment.ID> = []

    @State
    private var pagedSelection: [String: Int] = [:]

    @State
    private var extraComments: [Comment] = []

    @State
    private var nextCommentsURL: URL?

    @State
    private var hasInitializedNextURL = false

    @State
    private var isLoadingMoreComments = false

    @State
    private var searchText = ""

    @State
    private var isSearching = false

    @State
    private var visibleRootIds: Set<Comment.ID> = []

    @State
    private var lastJumpedRootIndex: Int?

    @State
    private var jumpHapticCount = 0

    @State
    private var pollVoteHapticCount = 0

    @State
    private var lastPollVoteWasUp = false

    @State
    private var replyTarget: ReplyTarget?

    @State
    private var editingComment: Comment?

    @State
    private var deletingComment: Comment?

    @State
    private var isTogglingFavorite = false

    @State
    private var actionError: String?

    @State
    private var horizontalSafeInsets = EdgeInsets()

    private var account: AccountManager { AccountManager.shared }

    init(_ post: Post, isLoading: Bool = false, error: Error? = nil, onRetry: (() -> Void)? = nil) {
        self.post = post
        self.isLoading = isLoading
        self.error = error
        self.onRetry = onRetry
    }

    private var allComments: [Comment] {
        guard !extraComments.isEmpty else { return post.comments }
        let baseIds = Set(post.comments.map(\.id))
        return post.comments + extraComments.filter { !baseIds.contains($0.id) }
    }

    private var activeNextCommentsURL: URL? {
        hasInitializedNextURL ? nextCommentsURL : post.nextCommentsURL
    }

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var visibleRows: [CommentTreeRow] {
        let all = CommentTree.flatten(allComments, collapsed: collapsedIds)
        guard !trimmedSearch.isEmpty else { return all }
        let needle = trimmedSearch
        return all.filter { row in
            (row.comment.text?.localizedCaseInsensitiveContains(needle) == true)
                || (row.comment.authorId?.localizedCaseInsensitiveContains(needle) == true)
        }
    }

    private var rootCommentIds: [Comment.ID] {
        allComments.map(\.id)
    }

    private var isFavorited: Bool {
        account.isFavorited(itemId: post.id, serverValue: post.isFavorited)
    }

    private var showNextThreadButton: Bool {
        commentDisplayMode == .tree && trimmedSearch.isEmpty && rootCommentIds.count > 1
    }

    @ViewBuilder
    var commentContext: some View {
        if post.kind == .comment, post.storyId != nil || post.parentId != nil {
            HStack(spacing: .spacingMedium) {
                if let parentId = post.parentId, parentId != post.storyId {
                    NavigationLink(value: HNDestination.post(Post(id: parentId))) {
                        Label("post.comment.parent", systemImage: "arrow.turn.left.up")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                if let storyId = post.storyId {
                    NavigationLink(value: HNDestination.post(Post(id: storyId, title: post.storyTitle))) {
                        Label(post.storyTitle ?? "post.comment.story", systemImage: "newspaper")
                            .lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder
    var titleView: some View {
        if let title = post.title {
            Text(title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    var content: some View {
        if let url = post.link {
            ProminentExternalLink(url)
        }
        if let content = post.content {
            HNTextView(content)
        } else if post.likelyToContainText && isLoading {
            HNTextView("Hi! This is just a few phony lines to make it appear as if we're currently loading some text. Don't worry though, it's a placeholder!\n\nAnd another paragraph to make it look longer :) and a link to https://google.com/ to see if that shows up in the placeholder.")
                .redacted(reason: .placeholder)
        }
        if !post.pollOptions.isEmpty {
            VStack(alignment: .leading, spacing: .spacingSmall + 2) {
                ForEach(post.pollOptions) { option in
                    pollOptionRow(option)
                }
            }
            .sensoryFeedback(trigger: pollVoteHapticCount) { _, _ in
                lastPollVoteWasUp
                    ? .impact(flexibility: .solid, intensity: 0.75)
                    : .impact(flexibility: .soft, intensity: 0.45)
            }
        }
    }

    @ViewBuilder
    private func pollOptionRow(_ option: PollOption) -> some View {
        let upvoted = account.isUpvoted(itemId: option.id, serverValue: option.isUpvoted)
        let displayedScore = account.adjustedScore(
            itemId: option.id,
            serverScore: option.score,
            serverUpvoted: option.isUpvoted
        )

        let rowContent = HStack(alignment: .firstTextBaseline, spacing: .spacingMedium) {
            if account.isSignedIn {
                Image(systemName: upvoted ? "arrowtriangle.up.fill" : "arrowtriangle.up")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(upvoted ? AnyShapeStyle(.accent) : AnyShapeStyle(.secondary))
            }
            Text(option.text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: .spacingSmall)
            if let displayedScore {
                Text(displayedScore.formatted())
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(upvoted ? AnyShapeStyle(.accent) : AnyShapeStyle(.secondary))
            }
        }
        .padding(.horizontal, .spacingMedium)
        .padding(.vertical, .spacingSmall + 3)
        .background(
            upvoted ? AnyShapeStyle(.accent.opacity(0.12)) : AnyShapeStyle(.fill.quinary),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )

        if account.isSignedIn {
            Button {
                let targetUp = !upvoted
                lastPollVoteWasUp = targetUp
                pollVoteHapticCount += 1
                Task {
                    do {
                        try await account.toggleUpvote(
                            itemId: option.id,
                            currentlyUpvoted: upvoted,
                            knownAuth: option.upvoteAuth
                        )
                    } catch {
                        actionError = error.localizedDescription
                    }
                }
            } label: {
                rowContent
            }
            .buttonStyle(.plain)
        } else {
            rowContent
        }
    }

    @ViewBuilder
    var author: some View {
        if let authorId = post.authorId {
            NavigationLink(value: HNDestination.user(authorId)) {
                Label(authorId, systemImage: "person.fill")
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    var postedDate: some View {
        if let date = post.postedDate {
            Text(date.formatted(.relative(presentation: .named)))
                .foregroundStyle(.secondary)
                .help(date.formatted())
        }
    }

    var byline: some View {
        HStack(spacing: .spacingMedium) {
            if post.kind == .job {
                Label(Post.Kind.job.name, systemImage: Post.Kind.job.systemImage)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: .spacingMedium) {
                    if post.score != nil {
                        PostScoreView(post: post) { err in
                            actionError = err.localizedDescription
                        }
                    }
                    author
                }
            }
            Spacer()
            postedDate
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity)
    }

    var header: some View {
        VStack(alignment: .leading, spacing: .spacingMedium + 4) {
            commentContext
            titleView
            content
            byline
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    var commentsFooter: some View {
        if isLoading {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding(.vertical, .spacingLarge)
        } else if allComments.isEmpty {
            if let error {
                ErrorView(error, retry: onRetry)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical)
            } else {
                ContentUnavailableView("post.comments.none", systemImage: "bubble")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical)
            }
        } else if !trimmedSearch.isEmpty, visibleRows.isEmpty {
            ContentUnavailableView.search(text: trimmedSearch)
                .frame(maxWidth: .infinity)
                .padding(.vertical)
        } else if let moreURL = activeNextCommentsURL {
            HStack {
                Spacer()
                if isLoadingMoreComments {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button("post.comments.load-more") {
                        Task { await loadMoreComments(from: moreURL) }
                    }
                    .buttonStyle(.bordered)
                }
                Spacer()
            }
            .padding(.vertical, .spacingLarge)
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    header
                        .padding(.top)
                        .padding(.horizontal, .spacingHorizontal)
                        .padding(.bottom, .spacingLarge)
                        .frame(maxWidth: 740, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .padding(horizontalSafeInsets)

                    Divider()
                        .frame(maxWidth: 740)
                        .frame(maxWidth: .infinity)
                        .padding(horizontalSafeInsets)

                    if isSearching {
                        HStack(spacing: .spacingSmall) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.secondary)
                            TextField("post.comments.search", text: $searchText)
                                .textFieldStyle(.plain)
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, .spacingMedium)
                        .padding(.vertical, .spacingSmall + 3)
                        .background(.fill.quinary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .padding(.horizontal, .spacingHorizontal)
                        .padding(.top, .spacingMedium)
                        .frame(maxWidth: 740, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .padding(horizontalSafeInsets)
                    }

                    if commentDisplayMode == .paged, trimmedSearch.isEmpty {
                        PagedCommentTree(
                            roots: allComments,
                            selection: $pagedSelection,
                            post: post,
                            horizontalPadding: .spacingHorizontal,
                            horizontalSafeAreaInsets: horizontalSafeInsets,
                            onReply: account.isSignedIn ? { comment in
                                replyTarget = ReplyTarget(comment: comment)
                            } : nil,
                            onEdit: account.isSignedIn ? { comment in
                                editingComment = comment
                            } : nil,
                            onDelete: account.isSignedIn ? { comment in
                                deletingComment = comment
                            } : nil,
                            onError: { err in
                                actionError = err.localizedDescription
                            }
                        )
                    } else {
                        CommentTreeRows(
                            rows: visibleRows,
                            post: post,
                            horizontalPadding: .spacingHorizontal,
                            onToggleCollapse: { id in
                                withAnimation(.snappy(duration: 0.2)) {
                                    if collapsedIds.contains(id) {
                                        collapsedIds.remove(id)
                                    } else {
                                        collapsedIds.insert(id)
                                    }
                                }
                            },
                            onReply: account.isSignedIn ? { comment in
                                replyTarget = ReplyTarget(comment: comment)
                            } : nil,
                            onEdit: account.isSignedIn ? { comment in
                                editingComment = comment
                            } : nil,
                            onDelete: account.isSignedIn ? { comment in
                                deletingComment = comment
                            } : nil,
                            onError: { err in
                                actionError = err.localizedDescription
                            },
                            onRootAppear: { id in
                                visibleRootIds.insert(id)
                            },
                            onRootDisappear: { id in
                                visibleRootIds.remove(id)
                            }
                        )
                        .frame(maxWidth: 740, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .padding(horizontalSafeInsets)
                    }

                    commentsFooter
                        .padding(.horizontal, .spacingHorizontal)
                        .padding(.bottom, .spacingLarge)
                        .frame(maxWidth: 740, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .padding(horizontalSafeInsets)
                }
            }
            .ignoresSafeArea(.container, edges: .horizontal)
            .contentMargins(.leading, horizontalSafeInsets.leading, for: .scrollIndicators)
            .contentMargins(.trailing, horizontalSafeInsets.trailing, for: .scrollIndicators)
            .overlay(alignment: .bottomTrailing) {
                if showNextThreadButton {
                    nextThreadButton(proxy: proxy)
                        .padding(.trailing, .spacingHorizontal + horizontalSafeInsets.trailing)
                        .padding(.bottom, .spacingMedium)
                }
            }
        }
        .onGeometryChange(for: EdgeInsets.self) { proxy in
            EdgeInsets(
                top: 0,
                leading: proxy.safeAreaInsets.leading,
                bottom: 0,
                trailing: proxy.safeAreaInsets.trailing
            )
        } action: { newInsets in
            if horizontalSafeInsets != newInsets {
                horizontalSafeInsets = newInsets
            }
        }
        .toolbar {
            if account.isSignedIn, post.kind != .job {
                ToolbarItem {
                    Button {
                        replyTarget = ReplyTarget(post: post)
                    } label: {
                        Label("post.reply.action", systemImage: "arrowshape.turn.up.left")
                    }
                }
            }

            ToolbarItem {
                Menu {
                    if !allComments.isEmpty {
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                isSearching.toggle()
                                if !isSearching {
                                    searchText = ""
                                }
                            }
                        } label: {
                            Label("post.comments.search", systemImage: "magnifyingglass")
                        }
                    }

                    if account.isSignedIn, post.kind != .job {
                        Button {
                            Task { await toggleFavorite() }
                        } label: {
                            Label(
                                isFavorited ? "action.unfavorite" : "action.favorite",
                                systemImage: isFavorited ? "star.fill" : "star"
                            )
                        }
                        .disabled(isTogglingFavorite)
                    }

                    if !allComments.isEmpty || (account.isSignedIn && post.kind != .job) {
                        Divider()
                    }

                    PostMenu(post: post)
                } label: {
                    Label("listing.post.more", systemImage: "ellipsis")
                }
            }
        }
        .sheet(item: $replyTarget) { target in
            ReplySheet(target: target) {
                onRetry?()
            }
        }
        .sheet(item: $editingComment) { comment in
            EditCommentSheet(comment: comment) {
                onRetry?()
            }
        }
        .confirmationDialog(
            "post.comment.delete.confirm",
            isPresented: Binding(
                get: { deletingComment != nil },
                set: { if !$0 { deletingComment = nil } }
            ),
            presenting: deletingComment
        ) { comment in
            Button("post.comment.delete", role: .destructive) {
                Task { await deleteComment(comment) }
            }
        }
        .alert("error.generic", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("action.ok", role: .cancel) {}
        } message: {
            if let actionError {
                Text(actionError)
            }
        }
        .onAppear {
            ReadManager.shared.markVisited(post)
        }
        .navigationTitle("")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    @ViewBuilder
    private func nextThreadButton(proxy: ScrollViewProxy) -> some View {
        let button = Button {
            jumpToNextRoot(proxy: proxy)
        } label: {
            Image(systemName: "chevron.down")
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 40)
                .contentShape(.circle)
        }
        .accessibilityLabel("post.comments.next-thread")
        .sensoryFeedback(.selection, trigger: jumpHapticCount)

        #if os(visionOS)
            button
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
        #else
            button
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
        #endif
    }

    private func jumpToNextRoot(proxy: ScrollViewProxy) {
        let roots = rootCommentIds
        guard !roots.isEmpty else { return }

        let visibleIndices = roots.indices.filter { visibleRootIds.contains(roots[$0]) }
        let nextIndex: Int
        if let minVisible = visibleIndices.min() {
            let candidate = max(minVisible, lastJumpedRootIndex ?? -1) + 1
            nextIndex = candidate < roots.count ? candidate : 0
        } else if let last = lastJumpedRootIndex {
            nextIndex = (last + 1) < roots.count ? last + 1 : 0
        } else {
            nextIndex = 0
        }

        lastJumpedRootIndex = nextIndex
        jumpHapticCount += 1
        withAnimation(.snappy(duration: 0.3)) {
            proxy.scrollTo(roots[nextIndex], anchor: .top)
        }
    }

    private func loadMoreComments(from url: URL) async {
        isLoadingMoreComments = true
        defer { isLoadingMoreComments = false }

        do {
            let page = try await Post.fetchCommentsPage(url)
            extraComments.append(contentsOf: page.comments)
            nextCommentsURL = page.nextURL
            hasInitializedNextURL = true
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func deleteComment(_ comment: Comment) async {
        do {
            try await account.deleteComment(id: comment.id)
            onRetry?()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func toggleFavorite() async {
        isTogglingFavorite = true
        defer { isTogglingFavorite = false }

        do {
            try await account.toggleFavorite(
                itemId: post.id,
                currentlyFavorited: isFavorited,
                knownAuth: post.favoriteAuth
            )
        } catch {
            actionError = error.localizedDescription
        }
    }
}

#Preview {
    NavigationStack {
        PostScreen(.placeholder)
    }
}
