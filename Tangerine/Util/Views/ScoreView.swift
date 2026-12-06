//
//  ScoreView.swift
//  Tangerine
//
//  Created by Forest Katsch on 1/19/24.
//

import SwiftUI

/// A post's score pill shown in the post byline. Interactive when signed in so the user can
/// upvote or unvote directly; displays as a clean read-only pill when signed out.
struct PostScoreView: View {
    var post: Post
    var onError: ((Error) -> Void)?

    @State
    private var isVoting = false

    @State
    private var voteHapticCount = 0

    @State
    private var lastVoteWasUp = false

    private var account: AccountManager { AccountManager.shared }

    private var isUpvoted: Bool {
        account.isUpvoted(itemId: post.id, serverValue: post.isUpvoted)
    }

    private var canVote: Bool {
        account.isSignedIn && post.upvoteAuth != nil
    }

    private var displayedScore: Int {
        account.adjustedScore(itemId: post.id, serverScore: post.score, serverUpvoted: post.isUpvoted) ?? 0
    }

    private var pillLabel: some View {
        Label {
            Text(displayedScore.formatted())
                .monospacedDigit()
        } icon: {
            Image(systemName: "arrowtriangle.up.fill")
                .imageScale(.small)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(isUpvoted ? AnyShapeStyle(.accent) : AnyShapeStyle(.secondary))
        .padding(.horizontal, .spacingMedium)
        .padding(.vertical, .spacingSmall)
        .background(
            isUpvoted ? AnyShapeStyle(.accent.opacity(0.15)) : AnyShapeStyle(.fill.quinary),
            in: Capsule()
        )
        .fixedSize()
    }

    var body: some View {
        if canVote {
            Button {
                Task { await toggleVote() }
            } label: {
                pillLabel
            }
            .buttonStyle(.plain)
            .disabled(isVoting)
            .accessibilityLabel(isUpvoted ? Text("action.unvote") : Text("action.upvote"))
            .sensoryFeedback(trigger: voteHapticCount) { _, _ in
                lastVoteWasUp
                    ? .impact(flexibility: .solid, intensity: 0.75)
                    : .impact(flexibility: .soft, intensity: 0.45)
            }
        } else {
            pillLabel
        }
    }

    private func toggleVote() async {
        let targetUp = !isUpvoted
        lastVoteWasUp = targetUp
        voteHapticCount += 1

        isVoting = true
        defer { isVoting = false }

        do {
            try await account.toggleUpvote(
                itemId: post.id,
                currentlyUpvoted: !targetUp,
                knownAuth: post.upvoteAuth
            )
        } catch {
            onError?(error)
        }
    }
}

#Preview {
    PostScoreView(post: .placeholder)
        .padding()
}
