//
//  ErrorView.swift
//  Tangerine
//
//  Created by Forest Katsch on 1/20/24.
//

import SwiftUI

struct ErrorView: View {
    var error: Error?
    var retry: (() -> Void)?

    init(_ error: Error? = nil, retry: (() -> Void)? = nil) {
        self.error = error
        self.retry = retry
    }

    var body: some View {
        if let error = error as? TangerineError {
            ContentUnavailableView {
                Label(error.name, systemImage: error.systemImage)
            } description: {
                if let detail = error.detail {
                    Text(detail)
                }
            } actions: {
                if let retry {
                    Button("error.retry", action: retry)
                        .buttonStyle(.bordered)
                }
            }
        } else {
            ContentUnavailableView {
                Label("error.generic", systemImage: "exclamationmark.triangle")
            } description: {
                if let error {
                    Text(error.localizedDescription)
                }
            } actions: {
                if let retry {
                    Button("error.retry", action: retry)
                        .buttonStyle(.bordered)
                }
            }
        }
    }
}

#Preview {
    ErrorView(TangerineError.network(503)) {}
}
