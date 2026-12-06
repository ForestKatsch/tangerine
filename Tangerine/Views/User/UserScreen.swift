//
//  UserScreen.swift
//  Tangerine
//
//  Created by Forest Katsch on 12/5/26.
//

import Aquifer
import SwiftUI

struct UserScreen: View {
    let userId: String

    private var userFetch: Fetch<FetchUser>
    private var submissionsFetch: Fetch<FetchUserSubmissions>

    init(userId: String) {
        self.userId = userId
        self.userFetch = Fetch(FetchUser(userId: userId))
        self.submissionsFetch = Fetch(FetchUserSubmissions(userId: userId))
    }

    var body: some View {
        let userState = userFetch.wrappedValue
        let submissionsState = submissionsFetch.wrappedValue

        ScrollView {
            VStack(alignment: .leading, spacing: .spacingLarge) {
                if let user = userState.value {
                    profileHeader(user)

                    if let about = user.about {
                        VStack(alignment: .leading, spacing: .spacingSmall) {
                            Text("user.about")
                                .font(.headline)
                            HNTextView(about)
                        }
                    }

                    Divider()

                    submissionsSection(
                        submissions: submissionsState.value,
                        isLoading: submissionsState.value == nil && submissionsState.error == nil,
                        error: submissionsState.error
                    )
                } else if let error = userState.error {
                    ErrorView(error) {
                        userFetch.projectedValue.refetch()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, .spacingHuge)
                } else {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .padding(.vertical, .spacingHuge)
                }
            }
            .padding(.horizontal, .spacingHorizontal)
            .padding(.vertical)
            .frame(maxWidth: 740, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(userId)
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem {
                Menu {
                    let profileURL = API.userURL(id: userId)
                    #if !os(tvOS)
                        ShareLink(item: profileURL) {
                            Label("share.user.hnUrl", systemImage: "person.crop.circle")
                        }
                    #endif
                    #if os(macOS)
                        CopyLink(destination: profileURL, label: "copy.user.hnUrl")
                    #endif
                    OpenLink(destination: profileURL)
                    OpenLink(destination: API.userCommentsURL(id: userId), label: "user.comments.open")
                } label: {
                    Label("listing.post.more", systemImage: "ellipsis.circle")
                }
            }
        }
        .refreshable {
            async let refreshUser: Void = userFetch.projectedValue.refetch()
            async let refreshSubmissions: Void = submissionsFetch.projectedValue.refetch()
            _ = await (refreshUser, refreshSubmissions)
        }
        .id(userId)
    }

    @ViewBuilder
    private func profileHeader(_ user: HNUser) -> some View {
        VStack(alignment: .leading, spacing: .spacingMedium) {
            HStack(spacing: .spacingMedium) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(user.id)
                        .font(.title2.bold())
                    if let createdDate = user.createdDate {
                        Text("user.joined \(createdDate.formatted(date: .abbreviated, time: .omitted))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else if let createdText = user.createdText {
                        Text("user.joined \(createdText)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let karma = user.karma {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(karma.formatted())
                            .font(.headline.monospacedDigit())
                        Text("user.karma")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, .spacingMedium)
                    .padding(.vertical, .spacingSmall + 2)
                    .background(.fill.quinary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
    }

    @ViewBuilder
    private func submissionsSection(submissions: [Post]?, isLoading: Bool, error: Error?) -> some View {
        VStack(alignment: .leading, spacing: .spacingMedium) {
            Text("user.submissions")
                .font(.headline)

            if isLoading {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .padding(.vertical)
            } else if let submissions, !submissions.isEmpty {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(submissions) { post in
                        NavigationLink(value: HNDestination.post(post)) {
                            PostRow(post: post)
                                .padding(.vertical, .spacingMedium)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                }
            } else if let error {
                ErrorView(error) {
                    submissionsFetch.projectedValue.refetch()
                }
            } else {
                ContentUnavailableView("user.submissions.none", systemImage: "doc.text")
                    .padding(.vertical)
            }
        }
    }
}

#Preview {
    NavigationStack {
        UserScreen(userId: "zlsa")
    }
}
