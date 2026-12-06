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

    var body: some View {
        Form {
            switch page {
            case .linkPreviews:
                PreviewSettings()
            case .comment:
                CommentSettings()
            }
        }
        .formStyle(.grouped)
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
            .frame(minWidth: 480, idealWidth: 520, minHeight: 380)
        }
    }
#endif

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

    @Default(.commentPalette)
    var commentPalette

    @Default(.commentDisplayMode)
    var commentDisplayMode

    @State
    private var previewSelection: [String: Int] = [:]

    var body: some View {
        Section {
            Picker("comment-mode.label", selection: $commentDisplayMode) {
                ForEach(CommentDisplayMode.allCases) { mode in
                    Label(mode.label, systemImage: mode.systemImage)
                        .tag(mode)
                }
            }
            if commentDisplayMode == .tree {
                Picker("comment-palette.label", selection: $commentPalette) {
                    ForEach(CommentPalette.allCases) { palette in
                        Text(palette.label)
                            .tag(palette)
                    }
                }
            }
        }

        Section {
            commentPreview
                .foregroundStyle(.primary)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
        }
        #if os(iOS) || os(visionOS)
        .listSectionMargins(.horizontal, 0)
        #endif
    }

    @ViewBuilder
    private var commentPreview: some View {
        switch commentDisplayMode {
        case .tree:
            CommentTree(
                Array(Self.previewComments.prefix(1)),
                horizontalPadding: .spacingHorizontal
            )
            .allowsHitTesting(false)
        case .paged:
            PagedCommentTree(
                roots: Self.previewComments,
                selection: $previewSelection,
                horizontalPadding: .spacingHorizontal,
                allowsCommentActions: false
            )
        }
    }
}

struct PreviewSettings: View {
    @Default(.linkPreviewMode)
    var linkPreviewMode

    @Default(.openInReaderMode)
    var openInReaderMode

    var body: some View {
        Section {
            Picker("link-preview-mode.label", selection: $linkPreviewMode) {
                ForEach(LinkPreviewMode.allCases) { mode in
                    Text(mode.label)
                        .tag(mode)
                }
            }
        }
        #if os(iOS)
        Section {
            Toggle("safari.reader-mode.label", isOn: $openInReaderMode)
        } footer: {
            Text("safari.reader-mode.footer")
        }
        #endif

        Section {
            ProminentExternalLink(URL(string: "https://spacex.com/")!)
                .allowsHitTesting(false)
                .padding(.horizontal, .spacingHorizontal)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
        }
        #if os(iOS) || os(visionOS)
        .listSectionMargins(.horizontal, 0)
        #endif
    }
}
