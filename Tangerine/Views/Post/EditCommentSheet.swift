//
//  EditCommentSheet.swift
//  Tangerine
//
//  Created by Forest Katsch on 12/5/26.
//

import SwiftUI

struct EditCommentSheet: View {
    let comment: Comment
    var onSaved: () -> Void

    @Environment(\.dismiss)
    private var dismiss

    @State
    private var text = ""

    @State
    private var hmac: String?

    @State
    private var isLoading = true

    @State
    private var isSaving = false

    @State
    private var errorMessage: String?

    private var canSave: Bool {
        !isLoading && !isSaving && hmac != nil && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        if let errorMessage {
                            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .padding(.horizontal)
                                .padding(.top, .spacingMedium)
                        }

                        TextEditor(text: $text)
                            .scrollContentBackground(.hidden)
                            .padding()
                    }
                }
            }
            .navigationTitle("post.comment.edit")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("action.save") {
                            Task { await save() }
                        }
                        .disabled(!canSave)
                    }
                }
            }
            .task(id: comment.id) {
                await load()
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 300)
        #endif
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let fetched = try await AccountManager.shared.fetchEditableComment(id: comment.id)
            text = fetched.text
            hmac = fetched.hmac
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func save() async {
        guard let hmac else { return }
        isSaving = true
        errorMessage = nil
        do {
            try await AccountManager.shared.editComment(id: comment.id, text: text, hmac: hmac)
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            isSaving = false
        }
    }
}
