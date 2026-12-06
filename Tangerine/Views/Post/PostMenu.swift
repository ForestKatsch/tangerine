//
//  PostMenu.swift
//  Tangerine
//
//  Created by Forest Katsch on 9/14/23.
//

import SwiftUI
#if os(iOS)
    import UIKit
#endif

struct PostMenu: View {
    var post: Post

    private var account: AccountManager { AccountManager.shared }

    var body: some View {
        if account.isSignedIn, post.kind != .job {
            if post.upvoteAuth != nil {
                let upvoted = account.isUpvoted(itemId: post.id, serverValue: post.isUpvoted)
                Button {
                    let targetUp = !upvoted
                    #if os(iOS)
                        let generator = UIImpactFeedbackGenerator(style: targetUp ? .medium : .soft)
                        generator.impactOccurred(intensity: targetUp ? 0.75 : 0.45)
                    #endif
                    Task {
                        try? await account.toggleUpvote(
                            itemId: post.id,
                            currentlyUpvoted: upvoted,
                            knownAuth: post.upvoteAuth
                        )
                    }
                } label: {
                    Label(
                        upvoted ? "action.unvote" : "action.upvote",
                        systemImage: upvoted ? "arrowtriangle.up.fill" : "arrowtriangle.up"
                    )
                }
            }
            Button {
                Task {
                    try? await account.hide(postId: post.id, knownAuth: post.hideAuth)
                }
            } label: {
                Label("action.hide", systemImage: "eye.slash")
            }
            Divider()
        }

        #if !os(tvOS)
            LinkActions(
                url: post.hnUrl, share: "share.post.hnUrl", copy: "copy.post.hnUrl",
                systemImage: "bubble.left.and.bubble.right"
            )
            if let link = post.link {
                Section(link.host() ?? "share.post.link") {
                    LinkActions(url: link, share: "share.post.link", copy: "copy.post.link", systemImage: "globe")
                }
            }
        #endif
    }
}

/// Share a URL and, on macOS, where the share sheet has no "Copy", copy it.
private struct LinkActions: View {
    var url: URL
    var share: LocalizedStringKey
    var copy: LocalizedStringKey
    var systemImage: String

    var body: some View {
        ShareLink(item: url) {
            Label(share, systemImage: systemImage)
        }
        #if os(macOS)
            CopyLink(destination: url, label: copy)
        #endif
    }
}

#Preview {
    PostMenu(post: .placeholder)
}
