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

        case let .quote(text):
            HStack(alignment: .top, spacing: .spacingSmall + 3) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(.tertiary)
                    .frame(width: 3)
                Text(text)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case let .code(code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.callout.monospaced())
                    .fixedSize(horizontal: true, vertical: true)
                    .padding(.horizontal, .spacingMedium)
                    .padding(.vertical, .spacingSmall + 3)
            }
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
    HNTextView("Hello, world!\n\n[0] https://google.com\n\n> Quoted paragraph here\n\n```\nlet x = 1\n    let y = 2\n```")
        .padding()
}
