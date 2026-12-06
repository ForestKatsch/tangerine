//
//  ScoreView.swift
//  Tangerine
//
//  Created by Forest Katsch on 1/19/24.
//

import SwiftUI

/// A post's score pill shown in the post byline.
struct PostScoreView: View {
    var post: Post

    var body: some View {
        Label {
            Text((post.score ?? 0).formatted())
                .monospacedDigit()
        } icon: {
            Image(systemName: "arrowtriangle.up.fill")
                .imageScale(.small)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, .spacingMedium)
        .padding(.vertical, .spacingSmall)
        .background(.fill.quinary, in: Capsule())
        .fixedSize()
    }
}

#Preview {
    PostScoreView(post: .placeholder)
        .padding()
}
