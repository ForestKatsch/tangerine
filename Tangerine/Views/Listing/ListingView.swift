//
//  ListingView.swift
//  Tangerine
//
//  Created by Forest Katsch on 9/14/23.
//

import Aquifer
import SwiftUI

extension API.ListingType {
    var name: LocalizedStringKey {
        switch self {
        case .news: "listing.news"
        case .best: "listing.best"
        case .new: "listing.new"
        case .ask: "listing.ask"
        case .show: "listing.show"
        case .jobs: "listing.jobs"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .news: "listing.news.compact"
        case .ask: "listing.ask.compact"
        case .show: "listing.show.compact"
        default: name
        }
    }

    var systemImage: String {
        switch self {
        case .news: "newspaper"
        case .best: "star"
        case .new: "seal"
        case .ask: "questionmark.circle"
        case .show: "lightbulb"
        case .jobs: "briefcase"
        }
    }

    var label: some View {
        Label(title, systemImage: systemImage)
    }
}

struct ListingView: View {
    /// A binding, not a value: the picker that switches listings lives in this view's own top
    /// bar, so it writes back to whoever owns the selection.
    @Binding
    var type: API.ListingType

    /// The listings the picker offers. With only one there's nothing to pick, so no picker.
    var listings: [API.ListingType]

    @Binding
    var selection: Post?

    /// Select the first post as soon as the listing loads, so a detail column isn't empty on
    /// launch. Decided by `ListingScreen`, which can read the window's size class honestly — a
    /// split view's sidebar column reports `.compact` even in a wide window, so asking from in
    /// here would always say "collapsed".
    var selectsFirstPost: Bool

    @Environment(\.openURL)
    private var openURL

    @InfiniteFetch
    private var listing: InfiniteQueryHandle<FetchBrowseListing>

    @State
    private var swipeVoteHapticCount = 0

    @State
    private var lastSwipeVoteWasUp = false

    init(
        type: Binding<API.ListingType>,
        listings: [API.ListingType],
        selection: Binding<Post?>,
        selectsFirstPost: Bool
    ) {
        self._type = type
        self.listings = listings
        self._selection = selection
        self.selectsFirstPost = selectsFirstPost
        self._listing = InfiniteFetch(FetchBrowseListing(type: type.wrappedValue))
    }

    @ViewBuilder
    private func styledList<Content: View>(_ list: Content) -> some View {
        #if os(iOS)
            if selectsFirstPost {
                list.listStyle(.sidebar)
            } else {
                list.listStyle(.plain)
            }
        #else
            list.listStyle(.sidebar)
        #endif
    }

    @ViewBuilder
    var content: some View {
        let account = AccountManager.shared
        let posts = listing.pages
            .flatMap(\.posts)
            .filter { !account.hiddenPostIDs.contains($0.id) }

        if posts.isEmpty {
            CenteredScrollView {
                if let error = listing.error {
                    ErrorView(error) {
                        listing.refetch()
                    }
                } else {
                    ProgressView()
                }
            }
            .refreshable { await listing.refetch() }
        } else {
            styledList(
                List(selection: $selection) {
                    ForEach(posts, id: \.id) { post in
                        PostRow(post: post)
                            .tag(post)
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                if account.isSignedIn, post.kind != .job, post.upvoteAuth != nil {
                                    let upvoted = account.isUpvoted(itemId: post.id, serverValue: post.isUpvoted)
                                    Button {
                                        let targetUp = !upvoted
                                        lastSwipeVoteWasUp = targetUp
                                        swipeVoteHapticCount += 1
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
                                    .tint(.accent)
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if account.isSignedIn, post.kind != .job {
                                    Button(role: .destructive) {
                                        Task {
                                            try? await account.hide(postId: post.id, knownAuth: post.hideAuth)
                                        }
                                    } label: {
                                        Label("action.hide", systemImage: "eye.slash")
                                    }
                                }
                                if let link = post.link {
                                    Button {
                                        openURL(link)
                                    } label: {
                                        Label("open.inBrowser", systemImage: "safari")
                                    }
                                    .tint(.blue)
                                }
                            }
                    }
                    if listing.hasNextPage || listing.error != nil {
                        InfiniteEnd(
                            error: listing.error,
                            pageCount: listing.pages.count,
                            next: { await listing.fetchNextPage() },
                            retry: { Task { await listing.fetchNextPage() } }
                        )
                    }
                }
            )
            .sensoryFeedback(trigger: swipeVoteHapticCount) { _, _ in
                lastSwipeVoteWasUp
                    ? .impact(flexibility: .solid, intensity: 0.75)
                    : .impact(flexibility: .soft, intensity: 0.45)
            }
            .refreshable { await listing.refetch() }
            .onChange(of: posts.count, initial: true) {
                if selectsFirstPost, selection == nil, let first = posts.first {
                    selection = first
                }
            }
        }
    }

    var body: some View {
        content
            .navigationTitle(type.title)
            .toolbar {
                if listings.count > 1 {
                    Menu {
                        Picker("listing.pick", selection: $type) {
                            ForEach(listings) { type in
                                Label(type.name, systemImage: type.systemImage).tag(type)
                            }
                        }
                    } label: {
                        type.label
                    }
                }
            }
    }
}

/// Loads a post's full body and comments via Aquifer, showing the listing post immediately while
/// the detail loads and merging in the fetched comments when they arrive. Pull-to-refresh refetches.
struct PostDetail: View {
    private let post: Post

    // Plain `Fetch` member rather than the `@Fetch` attribute, so it can be built from `post` in
    // `init`; SwiftUI still drives it as a DynamicProperty.
    private var fetch: Fetch<FetchPost>

    init(post: Post) {
        self.post = post
        self.fetch = Fetch(FetchPost(postId: post.id))
    }

    var body: some View {
        let state = fetch.wrappedValue
        // Only a value fetched for *this* post says anything about its comments. Anything else —
        // nothing loaded yet, or a value left over from the post we just navigated away from —
        // means we're still waiting. `merge` silently drops a mismatched post, so without this
        // filter the screen renders the comment-less listing post and announces "No comments".
        let loaded = state.value.flatMap { $0 == post ? $0 : nil }
        PostScreen(
            post.merge(from: loaded ?? post),
            // Don't gate this on `isFetching`: a load is several actor hops away from setting it,
            // and a superseded one clears it without ever producing a value. Every one of those
            // gaps used to render as a confident "No comments". No value and no error means
            // loading, full stop.
            isLoading: loaded == nil && state.error == nil,
            error: state.error,
            onRetry: { fetch.projectedValue.refetch() }
        )
        .unredacted()
        .id(post.id)
        .refreshable { await fetch.projectedValue.refetch() }
    }
}

/// Vertically centers its content inside a full-height scroll view — used for the listing's empty
/// and error states.
struct CenteredScrollView<Content: View>: View {
    @ViewBuilder
    var content: () -> Content

    var body: some View {
        GeometryReader { geom in
            ScrollView {
                content()
                    .frame(maxWidth: .infinity, minHeight: geom.size.height)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The listing's last row: triggers the next page via `.task` and shows a spinner or the
/// pagination error.
struct InfiniteEnd: View {
    var error: Error?
    var pageCount: Int
    var next: () async -> Void
    var retry: () -> Void

    private var isTerminalEnd: Bool {
        if case .noMoreResults = error as? TangerineError {
            return true
        }
        return false
    }

    var body: some View {
        HStack {
            Spacer()
            if let error {
                if isTerminalEnd {
                    Text("error.noMoreResults")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ErrorView(error, retry: retry)
                }
            } else {
                ProgressView()
                    .controlSize(.small)
                    .task(id: pageCount) {
                        await next()
                    }
            }
            Spacer()
        }
        .padding(.vertical, .spacingMedium)
        .listRowSeparator(.hidden)
    }
}
