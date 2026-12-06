//
//  PostScreen.swift
//  Tangerine
//
//  Created by Forest Katsch on 9/14/23.
//

import SwiftUI

#if os(visionOS) || os(macOS)
    private let nativeTitle = true
#else
    private let nativeTitle = false
#endif

struct PostScreen: View {
    var post: Post
    var isLoading: Bool

    /// Why the post failed to load, if it did. Without this a failed fetch is indistinguishable
    /// from a post that genuinely has no comments — both arrive here as an empty `comments`.
    var error: Error?

    init(_ post: Post, isLoading: Bool = false, error: Error? = nil) {
        self.post = post
        self.isLoading = isLoading
        self.error = error
    }

    var title: LocalizedStringKey {
        if let title = post.title {
            return "\(title)"
        }

        if let commentCount = post.commentCount {
            return "\(commentCount) comments"
        }

        return "\(post.id)"
    }

    @ViewBuilder
    var titleView: some View {
        if let title = post.title {
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.leading)
                .lineLimit(3)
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
            } else {
                HStack(spacing: .spacingMedium) {
                    PostScoreView(post: post)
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
        VStack(alignment: .leading, spacing: .spacingLarge) {
            commentContext
            if !nativeTitle {
                titleView
            }
            content
            byline
            #if os(visionOS)
            .frame(minHeight: 50)
            #endif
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
            .padding(.vertical)
        } else if post.comments.isEmpty {
            // An error only replaces the comments when it actually cost us them; a failed
            // refresh that still has comments to show stays quiet.
            if let error {
                ErrorView(error)
                    .padding(.vertical)
            } else {
                ContentUnavailableView("post.comments.none", systemImage: "bubble")
                    .padding(.vertical)
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: .spacingLarge) {
                header
                    .padding(.top)
                    .padding(.horizontal, .spacingHorizontal)
                Divider()
                VStack(spacing: .spacingHuge) {
                    CommentTree(post.comments, post: post)
                    commentsFooter
                }
                .padding(.bottom)
                .padding(.horizontal, .spacingHorizontal)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators((post.commentCount ?? 0) > 5 ? .hidden : .automatic)
        .id(post.id)
        .toolbar {
            ToolbarItem {
                Menu { PostMenu(post: post) } label: {
                    Label("listing.post.more", systemImage: "square.and.arrow.up")
                }
            }
        }
        .onAppear {
            ReadManager.shared.markVisited(post)
        }
        .navigationTitle(nativeTitle ? title : "")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

#Preview {
    PostScreen(.placeholder)
}
