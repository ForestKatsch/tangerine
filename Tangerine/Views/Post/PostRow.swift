//
//  PostRow.swift
//  Tangerine
//
//  Created by Forest Katsch on 9/14/23.
//

import SwiftUI

struct PostRow: View {
    var post: Post

    /// An icon and a short value, like the score or comment count.
    private func stat(_ systemImage: String, _ value: String, imageScale: Image.Scale = .medium) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .imageScale(imageScale)
            Text(value)
                .monospacedDigit()
                .lineLimit(1)
        }
    }

    @ViewBuilder
    var score: some View {
        let account = AccountManager.shared
        if let score = account.adjustedScore(itemId: post.id, serverScore: post.score, serverUpvoted: post.isUpvoted) {
            let upvoted = account.isUpvoted(itemId: post.id, serverValue: post.isUpvoted)
            stat(upvoted ? "arrowtriangle.up.fill" : "arrowtriangle.up", Formatter.format(intToAbbreviation: score))
                .foregroundStyle(upvoted ? AnyShapeStyle(.accent) : AnyShapeStyle(.secondary))
        }
    }

    @ViewBuilder
    var author: some View {
        if let authorId = post.authorId {
            stat("person.fill", authorId, imageScale: .small)
        }
    }

    @ViewBuilder
    var commentCount: some View {
        if let commentCount = post.commentCount {
            stat("text.bubble", Formatter.format(intToAbbreviation: commentCount))
        }
    }

    @ViewBuilder
    var postedDate: some View {
        if let date = post.postedDate {
            Text(date.formatted(.relative(presentation: .named)))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    var host: some View {
        if let url = post.link {
            Text(Formatter.format(urlHost: url))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    var info: some View {
        if post.kind != .normal {
            HStack {
                if let kind = post.kind {
                    Image(systemName: kind.systemImage)
                }
                Spacer()
                postedDate
            }
        } else {
            HStack(spacing: .spacingSmall) {
                host
                Spacer(minLength: .spacingSmall)
                postedDate
            }
            HStack(spacing: .spacingMedium) {
                score
                author
                Spacer(minLength: .spacingSmall)
                commentCount
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: .spacingSmall) {
            Text(post.title ?? "")
                .font(.headline.weight(.medium))
                .lineLimit(3)
            info
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        // Dim visited posts via opacity rather than a conditional `.foregroundStyle`: a
        // conditional modifier changes identity, and an explicit foreground style prevents the
        // list from recoloring text when selected.
        .opacity(ReadManager.shared.hasVisited(post) ? 0.65 : 1)
        .contextMenu {
            PostMenu(post: post)
        }
    }
}

#Preview {
    List {
        PostRow(post: .placeholder)
    }
    .listStyle(.plain)
}
