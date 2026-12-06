//
//  SubmitPostSheet.swift
//  Tangerine
//
//  Created by Forest Katsch on 12/5/26.
//

import SwiftUI

struct SubmitPostSheet: View {
    var onSubmitted: () -> Void = {}

    @Environment(\.dismiss)
    private var dismiss

    @State
    private var title = ""

    @State
    private var url = ""

    @State
    private var text = ""

    @State
    private var isSubmitting = false

    @State
    private var errorMessage: String?

    private var canSubmit: Bool {
        let hasTitle = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasBody = !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return !isSubmitting && hasTitle && hasBody
    }

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }

                Section("submit.details") {
                    TextField("submit.title.placeholder", text: $title)
                    TextField("submit.url.placeholder", text: $url)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        #endif
                }

                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 140)
                } header: {
                    Text("submit.text.label")
                } footer: {
                    Text("submit.footer")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("submit.title")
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
                        Button("submit.send") {
                            Task { await submit() }
                        }
                        .disabled(!canSubmit)
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 420)
        #endif
    }

    private func submit() async {
        isSubmitting = true
        errorMessage = nil

        do {
            try await AccountManager.shared.submitPost(title: title, url: url, text: text)
            onSubmitted()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            isSubmitting = false
        }
    }
}

#Preview {
    SubmitPostSheet()
}
