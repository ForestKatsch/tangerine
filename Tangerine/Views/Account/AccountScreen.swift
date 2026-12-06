//
//  AccountScreen.swift
//  Tangerine
//
//  Created by Forest Katsch on 1/21/24.
//

import Aquifer
import Defaults
import SwiftUI

enum AccountActivityFeed: String, Hashable, Identifiable, Sendable {
    case submissions
    case comments
    case favorites
    case upvoted

    var id: Self { self }

    var label: LocalizedStringKey {
        switch self {
        case .submissions: "user.submissions"
        case .comments: "user.comments"
        case .favorites: "account.favorites"
        case .upvoted: "account.upvoted"
        }
    }

    var systemImage: String {
        switch self {
        case .submissions: "doc.text"
        case .comments: "text.bubble"
        case .favorites: "star"
        case .upvoted: "arrowtriangle.up"
        }
    }

    var emptyMessage: LocalizedStringKey {
        switch self {
        case .submissions: "user.submissions.none"
        case .comments: "user.comments.none"
        case .favorites: "account.favorites.none"
        case .upvoted: "account.upvoted.none"
        }
    }
}

struct AccountScreen: View {
    @Environment(\.appQueryClient)
    private var queryClient

    @State
    private var username = ""

    @State
    private var password = ""

    @State
    private var isSigningIn = false

    @State
    private var signInError: String?

    @State
    private var showSignOutConfirm = false

    @State
    private var showSubmitSheet = false

    private var account: AccountManager { AccountManager.shared }

    var body: some View {
        Form {
            if let signedInUser = account.username {
                signedInSections(username: signedInUser)
            } else {
                signInSection
            }

            Section("settings.label") {
                ForEach(SettingsPage.Id.allCases) { page in
                    NavigationLink(value: page) {
                        Label(page.label, systemImage: page.systemImage)
                    }
                }
            }

            if account.isSignedIn {
                Section {
                    Button("account.sign-out", role: .destructive) {
                        showSignOutConfirm = true
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("account.label")
        .navigationDestination(for: SettingsPage.Id.self) { page in
            SettingsPage(page: page)
        }
        .navigationDestination(for: AccountActivityFeed.self) { feed in
            if let signedInUser = account.username {
                AccountPostListScreen(feed: feed, userId: signedInUser)
            }
        }
        .sheet(isPresented: $showSubmitSheet) {
            SubmitPostSheet {
                Task {
                    await queryClient?.invalidate(FetchBrowseListing.self)
                    await queryClient?.invalidate(FetchUserSubmissions.self)
                }
            }
        }
        .confirmationDialog("account.sign-out.confirm", isPresented: $showSignOutConfirm) {
            Button("account.sign-out", role: .destructive) {
                account.signOut()
                Task { await queryClient?.removeAll() }
            }
        }
        .task(id: account.username) {
            if account.isSignedIn {
                await account.refreshKarma()
            }
        }
    }

    @ViewBuilder
    private var signInSection: some View {
        Section {
            TextField("account.username", text: $username)
                .textContentType(.username)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif

            SecureField("account.password", text: $password)
                .textContentType(.password)
                .onSubmit {
                    Task { await signIn() }
                }

            if let signInError {
                Label(signInError, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            Button {
                Task { await signIn() }
            } label: {
                HStack {
                    Text("account.sign-in")
                    if isSigningIn {
                        Spacer()
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
            .disabled(isSigningIn || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
        } header: {
            Text("account.sign-in.header")
        } footer: {
            Text("account.sign-in.footer")
        }
    }

    @ViewBuilder
    private func signedInSections(username: String) -> some View {
        Section {
            NavigationLink(value: HNDestination.user(username)) {
                HStack(spacing: .spacingMedium) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(username)
                            .font(.headline)
                        if let karma = account.karma {
                            Text("account.karma.value \(karma.formatted())")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("account.signed-in.subtitle")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }

        Section("account.activity") {
            Button {
                showSubmitSheet = true
            } label: {
                Label("submit.new-post", systemImage: "square.and.pencil")
            }

            ForEach([AccountActivityFeed.submissions, .comments, .favorites, .upvoted]) { feed in
                NavigationLink(value: feed) {
                    Label(feed.label, systemImage: feed.systemImage)
                }
            }
        }
    }

    private func signIn() async {
        isSigningIn = true
        signInError = nil
        defer { isSigningIn = false }

        do {
            try await account.signIn(username: username, password: password)
            password = ""
            await queryClient?.invalidate(FetchBrowseListing.self)
            await queryClient?.invalidate(FetchPost.self)
        } catch {
            signInError = error.localizedDescription
        }
    }
}

/// Displays a signed-in user's submissions, favorites, or upvoted posts.
private struct AccountPostListScreen: View {
    let feed: AccountActivityFeed
    let userId: String

    var body: some View {
        switch feed {
        case .submissions:
            AccountFeedListView(
                title: feed.label,
                emptyMessage: feed.emptyMessage,
                emptyImage: feed.systemImage,
                query: FetchUserSubmissions(userId: userId)
            )
        case .comments:
            AccountCommentsListView(userId: userId)
        case .favorites:
            AccountFeedListView(
                title: feed.label,
                emptyMessage: feed.emptyMessage,
                emptyImage: feed.systemImage,
                query: FetchUserFavorites(userId: userId)
            )
        case .upvoted:
            AccountFeedListView(
                title: feed.label,
                emptyMessage: feed.emptyMessage,
                emptyImage: feed.systemImage,
                query: FetchUserUpvoted(userId: userId)
            )
        }
    }
}

private struct AccountFeedListView<Q: Query>: View where Q.Value == [Post] {
    let title: LocalizedStringKey
    let emptyMessage: LocalizedStringKey
    let emptyImage: String
    private var fetch: Fetch<Q>

    init(title: LocalizedStringKey, emptyMessage: LocalizedStringKey, emptyImage: String, query: Q) {
        self.title = title
        self.emptyMessage = emptyMessage
        self.emptyImage = emptyImage
        self.fetch = Fetch(query)
    }

    var body: some View {
        let state = fetch.wrappedValue

        Group {
            if let posts = state.value {
                if posts.isEmpty {
                    ContentUnavailableView(emptyMessage, systemImage: emptyImage)
                } else {
                    List(posts) { post in
                        NavigationLink(value: HNDestination.post(post)) {
                            PostRow(post: post)
                        }
                    }
                    #if os(iOS)
                    .listStyle(.plain)
                    #endif
                }
            } else if let error = state.error {
                ErrorView(error) {
                    fetch.projectedValue.refetch()
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(title)
        .refreshable {
            await fetch.projectedValue.refetch()
        }
    }
}

private struct AccountCommentsListView: View {
    private var fetch: Fetch<FetchUserComments>

    init(userId: String) {
        self.fetch = Fetch(FetchUserComments(userId: userId))
    }

    var body: some View {
        let state = fetch.wrappedValue

        Group {
            if let comments = state.value {
                if comments.isEmpty {
                    ContentUnavailableView("user.comments.none", systemImage: "text.bubble")
                } else {
                    List(comments) { comment in
                        UserCommentRow(comment: comment)
                    }
                    #if os(iOS)
                    .listStyle(.plain)
                    #endif
                }
            } else if let error = state.error {
                ErrorView(error) {
                    fetch.projectedValue.refetch()
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("user.comments")
        .refreshable {
            await fetch.projectedValue.refetch()
        }
    }
}

#Preview {
    NavigationStack {
        AccountScreen()
    }
}
