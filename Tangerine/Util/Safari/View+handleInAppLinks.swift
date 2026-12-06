//
//  View+handleInAppLinks.swift
//  Tangerine
//
//  Created by Forest Katsch on 7/7/25.
//

import Defaults
import SwiftUI

/// In-app Hacker News navigation targets pushed onto the detail `NavigationStack`.
enum HNDestination: Hashable, Sendable {
    case post(Post)
    case user(String)
}

/// Callable environment action for pushing an ``HNDestination`` onto the active detail stack.
/// Wrapped in a struct rather than a bare closure so `@Entry` doesn't warn about non-comparable
/// closures invalidating dependent views.
struct HNNavigationAction: Sendable {
    private let handler: @MainActor @Sendable (HNDestination) -> Void

    init(_ handler: @escaping @MainActor @Sendable (HNDestination) -> Void) {
        self.handler = handler
    }

    @MainActor
    func callAsFunction(_ destination: HNDestination) {
        handler(destination)
    }
}

extension EnvironmentValues {
    @Entry var navigateToHN: HNNavigationAction?
}

#if os(iOS)
    import SafariServices

    /// A link waiting to be shown. `Identifiable` so the presentation binding doesn't have to
    /// force-unwrap a URL back out of separate state.
    private struct InAppLink: Identifiable {
        let url: URL
        var id: URL { url }
    }

    /// Safari's own browser, for reading a page rather than embedding one.
    ///
    /// Worth the UIKit wrapper over SwiftUI's `WebView`: this is the only way to get Reader,
    /// AutoFill, Fraudulent Website Warning, content blockers and cookies shared with Safari, none
    /// of which `WKWebView` can reach — its `websiteDataStore` is app-private by design.
    private struct SFSafariView: UIViewControllerRepresentable {
        let url: URL

        /// Safari's Done button notifies its delegate rather than dismissing anything itself, so
        /// the presenting view has to clear the binding.
        var onFinish: () -> Void = {}

        func makeCoordinator() -> Coordinator {
            Coordinator(onFinish: onFinish)
        }

        func makeUIViewController(context: UIViewControllerRepresentableContext<Self>) -> SFSafariViewController {
            let configuration = SFSafariViewController.Configuration()
            configuration.entersReaderIfAvailable = Defaults[.openInReaderMode]
            let viewController = SFSafariViewController(url: url, configuration: configuration)
            viewController.delegate = context.coordinator
            return viewController
        }

        func updateUIViewController(_: SFSafariViewController, context: UIViewControllerRepresentableContext<Self>) {
            context.coordinator.onFinish = onFinish
        }

        final class Coordinator: NSObject, SFSafariViewControllerDelegate {
            var onFinish: () -> Void

            init(onFinish: @escaping () -> Void) {
                self.onFinish = onFinish
            }

            func safariViewControllerDidFinish(_: SFSafariViewController) {
                onFinish()
            }
        }
    }
#endif

/// Monitors the `openURL` environment action: routes Hacker News item and user links natively
/// in-app on all platforms, and opens external HTTP(S) URLs in `SFSafariViewController` on iOS.
private struct InAppLinksModifier: ViewModifier {
    @Environment(\.navigateToHN)
    private var navigateToHN

    #if os(iOS)
        @State
        private var link: InAppLink?
    #endif

    func body(content: Content) -> some View {
        let routed = content
            .environment(\.openURL, OpenURLAction { url in
                if let destination = API.destination(for: url), let navigateToHN {
                    navigateToHN(destination)
                    return .handled
                }

                #if os(iOS)
                    if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                        link = InAppLink(url: url)
                        return .handled
                    }
                #endif

                return .systemAction
            })

        #if os(iOS)
            // Full screen rather than a sheet: Apple's guidance is to present this modally in
            // the default style, and specifically not to use a page or form sheet "to display
            // content from websites".
            routed.fullScreenCover(item: $link) { link in
                SFSafariView(url: link.url) { self.link = nil }
                    .ignoresSafeArea()
            }
        #else
            routed
        #endif
    }
}

extension View {
    /// Route Hacker News item/user links in-app and, on iOS, present external HTTP(S) links in
    /// Safari over the whole window.
    func handleInAppLinks() -> some View {
        modifier(InAppLinksModifier())
    }
}
