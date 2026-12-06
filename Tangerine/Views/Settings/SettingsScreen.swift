//
//  SettingsScreen.swift
//  Tangerine
//
//  Created by Forest Katsch on 7/5/25.
//

import Defaults
import SwiftUI

struct SettingsPage: View {
    enum Id: Int, CaseIterable, Identifiable, Sendable {
        case linkPreviews
        case comment

        var id: Self { self }

        var label: LocalizedStringKey {
            switch self {
            case .linkPreviews: "link-previews.label"
            case .comment: "comment-settings.label"
            }
        }

        var systemImage: String {
            switch self {
            case .linkPreviews: "arrow.up.forward.square"
            case .comment: "bubble.left.and.text.bubble.right"
            }
        }
    }

    var page: Id

    @State
    private var horizontalSafeInsets = EdgeInsets()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: .spacingLarge) {
                switch page {
                case .linkPreviews:
                    PreviewSettings(horizontalSafeInsets: horizontalSafeInsets)
                case .comment:
                    CommentSettings(horizontalSafeInsets: horizontalSafeInsets)
                }
            }
            .padding(.vertical, .spacingMedium)
        }
        .ignoresSafeArea(.container, edges: .horizontal)
        .contentMargins(.leading, horizontalSafeInsets.leading, for: .scrollIndicators)
        .contentMargins(.trailing, horizontalSafeInsets.trailing, for: .scrollIndicators)
        .onGeometryChange(for: EdgeInsets.self) { proxy in
            EdgeInsets(
                top: 0,
                leading: proxy.safeAreaInsets.leading,
                bottom: 0,
                trailing: proxy.safeAreaInsets.trailing
            )
        } action: { newInsets in
            if horizontalSafeInsets != newInsets {
                horizontalSafeInsets = newInsets
            }
        }
        #if os(iOS)
        .background(Color(uiColor: .systemGroupedBackground))
        #endif
        .navigationTitle(page.label)
    }
}

#if os(macOS)
    struct SettingsScreen: View {
        var body: some View {
            TabView {
                ForEach(SettingsPage.Id.allCases) { page in
                    Tab(page.label, systemImage: page.systemImage) {
                        SettingsPage(page: page)
                    }
                }
            }
            .frame(minWidth: 480, idealWidth: 520, minHeight: 420)
        }
    }
#endif

/// Native-styled inset grouped card for settings controls inside a plain `ScrollView`, allowing
/// full-width live demos below it without `Form`/`List` cell interference.
private struct SettingsGroupCard<Content: View>: View {
    var horizontalSafeInsets: EdgeInsets
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        #if os(macOS)
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.separator.opacity(0.5), lineWidth: 0.5)
        }
        #endif
        .padding(.horizontal, .spacingHorizontal)
        .frame(maxWidth: 740, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(horizontalSafeInsets)
    }

    private var cardBackground: AnyShapeStyle {
        #if os(iOS)
            AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground))
        #else
            AnyShapeStyle(.fill.quinary)
        #endif
    }
}

struct CommentSettings: View {
    private static let previewComments: [Comment] = {
        let reply3 = Comment(
            id: "preview-d",
            text: "It integrates smoothly with custom scripts. The layout adapts dynamically, which is a huge workflow improvement.",
            authorId: "RenderRaven",
            indent: 3
        )
        let reply2 = Comment(
            id: "preview-c",
            text: "Totally agree. Custom layouts make complex projects more manageable. Curious about how it handles custom screens?",
            authorId: "zlsa",
            indent: 2,
            children: [reply3]
        )
        let reply1 = Comment(
            id: "preview-b",
            text: "Love how it optimizes screen space, especially on multiple monitors. The customizability is a big plus.",
            authorId: "RenderRaven",
            indent: 1,
            children: [reply2]
        )
        let altReply = Comment(
            id: "preview-b2",
            text: "Wait until you try splitting panels mid-render — swiping through sibling replies works the exact same way.",
            authorId: "tangerine",
            indent: 1
        )
        let root1 = Comment(
            id: "preview-a",
            text: "Blender's binary space partitioned UI layout is a game-changer. Streamlines the workflow tremendously. Anyone else tried it?",
            authorId: "zlsa",
            indent: 0,
            children: [reply1, altReply]
        )

        let secondChild1 = Comment(
            id: "preview-f",
            text: "And every parent stays pinned above while you swipe sideways through its replies.",
            authorId: "zlsa",
            indent: 2
        )
        let secondChild2 = Comment(
            id: "preview-g",
            text: "Zero indentation eating your screen width, even ten replies deep.",
            authorId: "RenderRaven",
            indent: 2
        )
        let secondReply = Comment(
            id: "preview-e",
            text: "Swipe sideways on any level to move straight to the next sibling without losing context.",
            authorId: "dang",
            indent: 1,
            children: [secondChild1, secondChild2]
        )
        let root2 = Comment(
            id: "preview-root2",
            text: "Keeping one active thread in focus makes long discussions much easier to follow.",
            authorId: "pg",
            indent: 0,
            children: [secondReply]
        )

        return [root1, root2]
    }()

    var horizontalSafeInsets: EdgeInsets = .init()

    @Default(.commentPalette)
    var commentPalette

    @Default(.commentDisplayMode)
    var commentDisplayMode

    @State
    private var previewSelection: [String: Int] = [:]

    var body: some View {
        SettingsGroupCard(horizontalSafeInsets: horizontalSafeInsets) {
            LabeledContent("comment-mode.label") {
                Picker("comment-mode.label", selection: $commentDisplayMode) {
                    ForEach(CommentDisplayMode.allCases) { mode in
                        Label(mode.label, systemImage: mode.systemImage)
                            .tag(mode)
                    }
                }
                .labelsHidden()
            }
            .padding(.horizontal, .spacingHorizontal)
            .padding(.vertical, 12)

            if commentDisplayMode == .tree {
                Divider()
                    .padding(.leading, .spacingHorizontal)

                LabeledContent("comment-palette.label") {
                    Picker("comment-palette.label", selection: $commentPalette) {
                        ForEach(CommentPalette.allCases) { palette in
                            Text(palette.label)
                                .tag(palette)
                        }
                    }
                    .labelsHidden()
                }
                .padding(.horizontal, .spacingHorizontal)
                .padding(.vertical, 12)
            }
        }

        switch commentDisplayMode {
        case .tree:
            CommentTree(
                Array(Self.previewComments.prefix(1)),
                horizontalPadding: .spacingHorizontal
            )
            .allowsHitTesting(false)
            .frame(maxWidth: 740, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(horizontalSafeInsets)
        case .paged:
            PagedCommentTree(
                roots: Self.previewComments,
                selection: $previewSelection,
                horizontalPadding: .spacingHorizontal,
                horizontalSafeAreaInsets: horizontalSafeInsets,
                allowsCommentActions: false
            )
        }
    }
}

struct PreviewSettings: View {
    var horizontalSafeInsets: EdgeInsets = .init()

    @Default(.linkPreviewMode)
    var linkPreviewMode

    @Default(.openInReaderMode)
    var openInReaderMode

    var body: some View {
        SettingsGroupCard(horizontalSafeInsets: horizontalSafeInsets) {
            LabeledContent("link-preview-mode.label") {
                Picker("link-preview-mode.label", selection: $linkPreviewMode) {
                    ForEach(LinkPreviewMode.allCases) { mode in
                        Text(mode.label)
                            .tag(mode)
                    }
                }
                .labelsHidden()
            }
            .padding(.horizontal, .spacingHorizontal)
            .padding(.vertical, 12)
        }

        #if os(iOS)
        VStack(alignment: .leading, spacing: .spacingSmall) {
            SettingsGroupCard(horizontalSafeInsets: horizontalSafeInsets) {
                Toggle("safari.reader-mode.label", isOn: $openInReaderMode)
                    .padding(.horizontal, .spacingHorizontal)
                    .padding(.vertical, 12)
            }

            Text("safari.reader-mode.footer")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, .spacingHorizontal * 2)
                .frame(maxWidth: 740, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(horizontalSafeInsets)
        }
        #endif

        ProminentExternalLink(URL(string: "https://spacex.com/")!)
            .allowsHitTesting(false)
            .padding(.horizontal, .spacingHorizontal)
            .frame(maxWidth: 740, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(horizontalSafeInsets)
    }
}
