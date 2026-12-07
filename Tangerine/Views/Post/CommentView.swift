//
//  CommentView.swift
//  Tangerine
//
//  Created by Forest Katsch on 1/20/24.
//

import SwiftUI

struct CommentView: View {
    var comment: Comment
    var post: Post?
    var isCollapsed: Bool
    var hiddenDescendantCount: Int
    var depthOverflow: Int
    var onToggleCollapse: (() -> Void)?
    var onReply: (() -> Void)?
    var onEdit: (() -> Void)?
    var onDelete: (() -> Void)?
    var onError: ((Error) -> Void)?

    @State
    private var isVoting = false

    @State
    private var voteHapticCount = 0

    @State
    private var lastVoteWasActive = false

    private var account: AccountManager { AccountManager.shared }

    private var currentVote: VoteDirection {
        account.voteDirection(itemId: comment.id, serverDirection: comment.voteDirection)
    }

    private var isUpvoted: Bool { currentVote == .up }
    private var isDownvoted: Bool { currentVote == .down }

    private var canVote: Bool {
        account.isSignedIn && comment.upvoteAuth != nil
    }

    private var canDownvote: Bool {
        canVote && comment.canDownvote
    }

    init(
        _ comment: Comment,
        post: Post? = nil,
        isCollapsed: Bool = false,
        hiddenDescendantCount: Int = 0,
        depthOverflow: Int = 0,
        onToggleCollapse: (() -> Void)? = nil,
        onReply: (() -> Void)? = nil,
        onEdit: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil,
        onError: ((Error) -> Void)? = nil
    ) {
        self.comment = comment
        self.post = post
        self.isCollapsed = isCollapsed
        self.hiddenDescendantCount = hiddenDescendantCount
        self.depthOverflow = depthOverflow
        self.onToggleCollapse = onToggleCollapse
        self.onReply = onReply
        self.onEdit = onEdit
        self.onDelete = onDelete
        self.onError = onError
    }

    @ViewBuilder
    var author: some View {
        if let authorId = comment.authorId {
            let isOp = authorId == post?.authorId

            NavigationLink(value: HNDestination.user(authorId)) {
                HStack(spacing: 4) {
                    if isOp {
                        Image(systemName: "person.fill")
                            .imageScale(.small)
                    }
                    Text(authorId)
                        .lineLimit(1)
                }
                .font(isOp ? .subheadline.bold() : .subheadline)
                .foregroundStyle(isOp ? AnyShapeStyle(.accent) : AnyShapeStyle(.secondary))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    var postedDate: some View {
        if let date = comment.postedDate {
            Text(date.formatted(.relative(presentation: .named)))
                .lineLimit(1)
                .help(date.formatted())
        }
    }

    var header: some View {
        HStack(spacing: .spacingSmall + 2) {
            author
            postedDate

            if depthOverflow > 0 {
                Text("+\(depthOverflow)")
                    .font(.caption2.monospacedDigit())
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.fill.quinary, in: Capsule())
            }

            if isCollapsed {
                let total = hiddenDescendantCount + 1
                Text("+\(total)")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.fill.tertiary, in: Capsule())
            }

            // Tapping the empty header space collapses/expands the thread quickly without
            // interfering with author links, vote buttons, or text selection in the body.
            Group {
                if let onToggleCollapse {
                    Color.clear
                        .frame(minHeight: .icon)
                        .contentShape(.rect)
                        .onTapGesture(perform: onToggleCollapse)
                } else {
                    Spacer(minLength: 4)
                }
            }

            if canVote, !isCollapsed {
                Button {
                    Task { await toggleVote(.up) }
                } label: {
                    Image(systemName: isUpvoted ? "arrowtriangle.up.fill" : "arrowtriangle.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isUpvoted ? AnyShapeStyle(.accent) : AnyShapeStyle(.secondary))
                        .frame(width: .icon, height: .icon)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(isVoting)
                .accessibilityLabel(isUpvoted ? Text("action.unvote") : Text("action.upvote"))

                if canDownvote {
                    Button {
                        Task { await toggleVote(.down) }
                    } label: {
                        Image(systemName: isDownvoted ? "arrowtriangle.down.fill" : "arrowtriangle.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isDownvoted ? AnyShapeStyle(.indigo) : AnyShapeStyle(.secondary))
                            .frame(width: .icon, height: .icon)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(isVoting)
                    .accessibilityLabel(isDownvoted ? Text("action.undown") : Text("action.downvote"))
                }
            }

            if let onToggleCollapse {
                Button(action: onToggleCollapse) {
                    Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                        .font(.caption.weight(.semibold))
                        .frame(width: .icon, height: .icon)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isCollapsed ? Text("post.comment.expand") : Text("post.comment.collapse"))
            }

            Menu {
                if account.isSignedIn {
                    let hasAccountActions = canVote
                        || onReply != nil
                        || (comment.canEdit && onEdit != nil)
                        || (comment.canDelete && onDelete != nil)

                    if canVote {
                        Button {
                            Task { await toggleVote(.up) }
                        } label: {
                            Label(
                                isUpvoted ? "action.unvote" : "action.upvote",
                                systemImage: isUpvoted ? "arrowtriangle.up.fill" : "arrowtriangle.up"
                            )
                        }
                    }
                    if canDownvote {
                        Button {
                            Task { await toggleVote(.down) }
                        } label: {
                            Label(
                                isDownvoted ? "action.undown" : "action.downvote",
                                systemImage: isDownvoted ? "arrowtriangle.down.fill" : "arrowtriangle.down"
                            )
                        }
                    }
                    if let onReply {
                        Button(action: onReply) {
                            Label("post.reply.action", systemImage: "arrowshape.turn.up.left")
                        }
                    }
                    if comment.canEdit, let onEdit {
                        Button(action: onEdit) {
                            Label("post.comment.edit", systemImage: "pencil")
                        }
                    }
                    if comment.canDelete, let onDelete {
                        Button(role: .destructive, action: onDelete) {
                            Label("post.comment.delete", systemImage: "trash")
                        }
                    }
                    if hasAccountActions {
                        Divider()
                    }
                }
                if let authorId = comment.authorId {
                    NavigationLink(value: HNDestination.user(authorId)) {
                        Label("user.view-profile", systemImage: "person.crop.circle")
                    }
                }
                #if !os(tvOS)
                    ShareLink(item: comment.hnUrl) {
                        Label("share.post.comment.hnUrl", systemImage: "bubble.left.and.bubble.right")
                    }
                #endif
                #if os(macOS)
                    CopyLink(destination: comment.hnUrl, label: "copy.post.comment.hnUrl")
                #endif
            } label: {
                Label("post.comment.more", systemImage: "ellipsis")
                    .labelStyle(.iconOnly)
                    .frame(width: .icon, height: .icon)
                    .contentShape(.rect)
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
        }
        .foregroundStyle(.secondary)
        .font(.subheadline)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: .spacingSmall + 3) {
            header
            if !isCollapsed {
                if let content = comment.content {
                    HNTextView(content)
                        .opacity(comment.opacity)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("post.comment.deleted")
                        .font(.body.italic())
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(trigger: voteHapticCount) { _, _ in
            lastVoteWasActive
                ? .impact(flexibility: .solid, intensity: 0.75)
                : .impact(flexibility: .soft, intensity: 0.45)
        }
    }

    private func toggleVote(_ direction: VoteDirection) async {
        let previous = currentVote
        let target: VoteDirection = (previous == direction) ? .none : direction
        lastVoteWasActive = target != .none
        voteHapticCount += 1

        isVoting = true
        defer { isVoting = false }

        do {
            try await account.setVote(
                itemId: comment.id,
                from: previous,
                to: target,
                knownAuth: comment.upvoteAuth
            )
        } catch {
            onError?(error)
        }
    }
}

#Preview {
    CommentView(Comment(id: "hi", text: "Hello, world", authorId: "zlsa"))
        .padding()
}
