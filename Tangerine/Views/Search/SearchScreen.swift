//
//  SearchScreen.swift
//  Tangerine
//
//  Created by Forest Katsch on 12/5/26.
//

import SwiftUI

struct SearchScreen: View {
    @State
    private var query = ""

    @State
    private var scope: SearchScope = .stories

    @State
    private var sort: SearchSort = .relevance

    @State
    private var hits: [SearchHit] = []

    @State
    private var currentPage = 0

    @State
    private var hasMore = false

    @State
    private var isLoading = false

    @State
    private var isLoadingMore = false

    @State
    private var error: Error?

    private struct SearchKey: Equatable {
        let query: String
        let scope: SearchScope
        let sort: SearchSort
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Group {
            if trimmedQuery.isEmpty {
                ContentUnavailableView(
                    "search.empty.title",
                    systemImage: "magnifyingglass",
                    description: Text("search.empty.description")
                )
            } else if isLoading, hits.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error, hits.isEmpty {
                ErrorView(error) {
                    Task { await runSearch(reset: true) }
                }
            } else if hits.isEmpty {
                ContentUnavailableView.search(text: trimmedQuery)
            } else {
                List {
                    ForEach(hits) { hit in
                        NavigationLink(value: HNDestination.post(hit.asPost)) {
                            if hit.isComment {
                                SearchCommentRow(hit: hit)
                            } else {
                                PostRow(post: hit.asPost)
                            }
                        }
                    }

                    if hasMore {
                        HStack {
                            Spacer()
                            ProgressView()
                                .controlSize(.small)
                            Spacer()
                        }
                        .padding(.vertical, .spacingMedium)
                        .listRowSeparator(.hidden)
                        .task(id: currentPage) {
                            await loadMore()
                        }
                    }
                }
                #if os(iOS)
                .listStyle(.plain)
                #endif
            }
        }
        .navigationTitle("search.label")
        .searchable(text: $query, prompt: "search.prompt")
        .toolbar {
            ToolbarItem {
                Menu {
                    Picker("search.scope.label", selection: $scope) {
                        ForEach(SearchScope.allCases) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    Picker("search.sort.label", selection: $sort) {
                        ForEach(SearchSort.allCases) { item in
                            Text(item.label).tag(item)
                        }
                    }
                } label: {
                    Label("search.filter.label", systemImage: "line.3.horizontal.decrease.circle")
                }
            }
        }
        .task(id: SearchKey(query: trimmedQuery, scope: scope, sort: sort)) {
            guard !trimmedQuery.isEmpty else {
                hits = []
                error = nil
                hasMore = false
                isLoading = false
                return
            }

            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await runSearch(reset: true)
        }
    }

    private func runSearch(reset: Bool) async {
        let q = trimmedQuery
        guard !q.isEmpty else { return }

        if reset {
            isLoading = true
            error = nil
        }

        do {
            let result = try await SearchAPI.search(query: q, scope: scope, sort: sort, page: 0)
            guard !Task.isCancelled else { return }
            hits = result.hits
            currentPage = result.page
            hasMore = result.hasMore
            isLoading = false
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error
            isLoading = false
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoadingMore, !trimmedQuery.isEmpty else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }

        do {
            let result = try await SearchAPI.search(
                query: trimmedQuery,
                scope: scope,
                sort: sort,
                page: currentPage + 1
            )
            guard !Task.isCancelled else { return }
            let existing = Set(hits.map(\.id))
            hits.append(contentsOf: result.hits.filter { !existing.contains($0.id) })
            currentPage = result.page
            hasMore = result.hasMore
        } catch {
            // Leave existing hits intact on pagination error.
        }
    }
}

private struct SearchCommentRow: View {
    let hit: SearchHit

    var body: some View {
        VStack(alignment: .leading, spacing: .spacingSmall) {
            if let storyTitle = hit.storyTitle {
                Text(storyTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let snippet = hit.commentSnippet {
                Text(snippet)
                    .font(.subheadline)
                    .lineLimit(4)
            }
            HStack(spacing: .spacingMedium) {
                if let author = hit.author {
                    Label(author, systemImage: "person.fill")
                        .imageScale(.small)
                }
                Spacer()
                if let date = hit.createdAt {
                    Text(date.formatted(.relative(presentation: .named)))
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

#Preview {
    NavigationStack {
        SearchScreen()
    }
}
