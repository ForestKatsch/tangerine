//
//  PostScreen.swift
//  Tangerine
//
//  Created by Forest Katsch on 9/14/23.
//

import SwiftUI

struct PostScreen: View {
    var post: Post
    var isLoading: Bool

    /// Why the post failed to load, if it did. Without this a failed fetch is indistinguishable
    /// from a post that genuinely has no comments — both arrive here as an empty `comments`.
    var error: Error?
    var onRetry: (() -> Void)?

    @State
    private var collapsedIds: Set<Comment.ID> = []

    @State
    private var replyTarget: ReplyTarget?

    @State
    private var isTogglingFavorite = false

    @State
    private var actionError: String?

    private var account: AccountManager { AccountManager.shared }

    init(_ post: Post, isLoading: Bool = false, error: Error? = nil, onRetry: (() -> Void)? = nil) {
        self.post = post
        self.isLoading = isLoading
        self.error = error
        self.onRetry = onRetry
    }

    private var visibleRows: [CommentTreeRow] {
        CommentTree.flatten(post.comments, collapsed: collapsedIds)
    }

    private var isFavorited: Bool {
        account.isFavorited(itemId: post.id, serverValue: post.isFavorited)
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
                    HStack(alignment: .firstTextBaseline, spacing: .spacingMedium) {
                        Text(option.text)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: .spacingSmall)
                        if let score = option.score {
                            Text(score.formatted())
                                .font(.caption.monospacedDigit().weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, .spacingMedium)
                    .padding(.vertical, .spacingSmall + 2)
                    .background(.fill.quinary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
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
        } else if post.comments.isEmpty {
            // An error only replaces the comments when it actually cost us them; a failed
            // refresh that still has comments to show stays quiet.
            if let error {
                ErrorView(error, retry: onRetry)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical)
            } else {
                ContentUnavailableView("post.comments.none", systemImage: "bubble")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical)
            }
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.top)
                    .padding(.horizontal, .spacingHorizontal)
                    .padding(.bottom, .spacingLarge)

                Divider()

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
                    onError: { err in
                        actionError = err.localizedDescription
                    }
                )

                commentsFooter
                    .padding(.horizontal, .spacingHorizontal)
                    .padding(.bottom, .spacingLarge)
            }
            .frame(maxWidth: 740, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .toolbar {
            if account.isSignedIn, post.kind != .job {
                ToolbarItemGroup {
                    Button {
                        replyTarget = ReplyTarget(post: post)
                    } label: {
                        Label("post.reply.action", systemImage: "arrowshape.turn.up.left")
                    }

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
            }

            ToolbarItem {
                Menu { PostMenu(post: post) } label: {
                    Label("listing.post.more", systemImage: "square.and.arrow.up")
                }
            }
        }
        .sheet(item: $replyTarget) { target in
            ReplySheet(target: target) {
                onRetry?()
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
