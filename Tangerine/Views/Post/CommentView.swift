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

    init(
        _ comment: Comment,
        post: Post? = nil,
        isCollapsed: Bool = false,
        hiddenDescendantCount: Int = 0,
        depthOverflow: Int = 0,
        onToggleCollapse: (() -> Void)? = nil
    ) {
        self.comment = comment
        self.post = post
        self.isCollapsed = isCollapsed
        self.hiddenDescendantCount = hiddenDescendantCount
        self.depthOverflow = depthOverflow
        self.onToggleCollapse = onToggleCollapse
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

            Spacer(minLength: 4)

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
    }
}

#Preview {
    CommentView(Comment(id: "hi", text: "Hello, world", authorId: "zlsa"))
        .padding()
}
