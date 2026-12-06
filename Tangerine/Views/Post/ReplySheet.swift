//
//  ReplySheet.swift
//  Tangerine
//
//  Created by Forest Katsch on 12/5/26.
//

import SwiftUI

struct ReplyTarget: Identifiable, Sendable {
    let id: String
    let title: String
    let authorId: String?
    let previewText: String?
    let knownHmac: String?

    init(post: Post) {
        self.id = post.id
        self.title = post.title ?? String(localized: "post.reply.title")
        self.authorId = post.authorId
        self.previewText = post.text
        self.knownHmac = post.replyHmac
    }

    init(comment: Comment) {
        self.id = comment.id
        self.title = comment.authorId.map { String(localized: "post.reply.to \($0)") }
            ?? String(localized: "post.reply.title")
        self.authorId = comment.authorId
        self.previewText = comment.text
        self.knownHmac = nil
    }
}

struct ReplySheet: View {
    let target: ReplyTarget
    var onPosted: () -> Void

    @Environment(\.dismiss)
    private var dismiss

    @State
    private var text = ""

    @State
    private var isSubmitting = false

    @State
    private var errorMessage: String?

    @FocusState
    private var isEditorFocused: Bool

    private var canSubmit: Bool {
        !isSubmitting && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                if let preview = target.previewText, !preview.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        if let authorId = target.authorId {
                            Text(authorId)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text(preview)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(.fill.quinary)
                    Divider()
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal)
                        .padding(.top, .spacingMedium)
                }

                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("post.reply.placeholder")
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }

                    TextEditor(text: $text)
                        .focused($isEditorFocused)
                        .scrollContentBackground(.hidden)
                }
                .padding()
            }
            .navigationTitle(target.title)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        dismiss()
                    }
                    .disabled(isSubmitting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSubmitting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button("post.reply.send") {
                            Task { await submit() }
                        }
                        .disabled(!canSubmit)
                    }
                }
            }
            .onAppear {
                isEditorFocused = true
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 320)
        #endif
    }

    private func submit() async {
        isSubmitting = true
        errorMessage = nil

        do {
            try await AccountManager.shared.reply(
                to: target.id,
                text: text,
                knownHmac: target.knownHmac
            )
            onPosted()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            isSubmitting = false
        }
    }
}
