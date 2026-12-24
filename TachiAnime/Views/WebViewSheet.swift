import SwiftUI
import WebKit

struct WebViewVerificationSheet: View {
    let initialUrl: String
    let title: String
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var currentUrl: String = ""
    @State private var reloadTrigger: Int = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text("Complete any browser verification below, then tap Done to sync cookies and reload.")
                    .font(.caption)
                    .foregroundColor(TachiTheme.cyan)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(TachiTheme.card)

                SyncedWKWebView(
                    initialUrl: initialUrl,
                    reloadTrigger: reloadTrigger,
                    currentUrl: $currentUrl
                )
            }
            .background(TachiTheme.bg)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    Button {
                        reloadTrigger += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    Button("Done") {
                        syncWKCookiesToSharedStorage {
                            dismiss()
                            onDone()
                        }
                    }
                    .fontWeight(.bold)
                }
            }
        }
        .onAppear { currentUrl = initialUrl }
    }

    private func syncWKCookiesToSharedStorage(completion: @escaping () -> Void) {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            for cookie in cookies {
                HTTPCookieStorage.shared.setCookie(cookie)
            }
            DispatchQueue.main.async {
                completion()
            }
        }
    }
}

private struct SyncedWKWebView: UIViewRepresentable {
    let initialUrl: String
    let reloadTrigger: Int
    @Binding var currentUrl: String

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = NetworkClient.shared.defaultUserAgent
        webView.navigationDelegate = context.coordinator
        if let url = URL(string: initialUrl) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.lastReload != reloadTrigger {
            context.coordinator.lastReload = reloadTrigger
            uiView.reload()
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: SyncedWKWebView
        var lastReload: Int = 0

        init(parent: SyncedWKWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let urlStr = webView.url?.absoluteString {
                parent.currentUrl = urlStr
            }
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
                for cookie in cookies {
                    HTTPCookieStorage.shared.setCookie(cookie)
                }
            }
        }
    }
}
