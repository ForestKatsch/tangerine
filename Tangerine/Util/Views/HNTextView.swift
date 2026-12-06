//
//  HNTextView.swift
//  Tangerine
//
//  Created by Forest Katsch on 1/20/24.
//

import SwiftUI

/// Renders structured HN rich text produced by ``Parse/hnRichText(_:)``.
struct HNTextView: View {
    var content: HNText

    init(_ content: HNText) {
        self.content = content
    }

    init(_ text: String) {
        self.content = HNText(text)
    }

    @ViewBuilder
    private func blockView(_ block: HNText.Block) -> some View {
        switch block {
        case let .paragraph(text):
            Text(text)
                .fixedSize(horizontal: false, vertical: true)

        case let .quote(text, depth):
            let barCount = min(max(depth, 1), 3)
            let leadingInset = CGFloat(barCount) * 3 + CGFloat(barCount - 1) * 3 + 8
            Text(text)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, leadingInset)
                .overlay(alignment: .leading) {
                    HStack(spacing: 3) {
                        ForEach(0 ..< barCount, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(.tertiary)
                                .frame(width: 3)
                        }
                    }
                    .padding(.vertical, 2)
                    .allowsHitTesting(false)
                }

        case let .code(code):
            Text(code)
                .font(.callout.monospaced())
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, .spacingMedium)
                .padding(.vertical, .spacingSmall + 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.fill.quinary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    var body: some View {
        if !content.isEmpty {
            VStack(alignment: .leading, spacing: .spacingMedium) {
                ForEach(Array(content.blocks.enumerated()), id: \.offset) { _, block in
                    blockView(block)
                }
                #if !os(tvOS)
                .textSelection(.enabled)
                #endif
            }
            .multilineTextAlignment(.leading)
            .font(.body)
            .lineSpacing(3)
        }
    }
}

#Preview {
    HNTextView("Hello, world!\n\n[0] https://google.com\n\n> Quoted paragraph here\n\n>> Nested quote\n\n```\n  let x = 1\n    let y = \"a very long line that should wrap naturally inside the code block instead of clipping off the edge\"\n  https://swift.org\n```")
        .padding()
}
