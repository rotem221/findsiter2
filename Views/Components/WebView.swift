// WebView.swift
// Findsiter
//
// Wraps WKWebView for in-app display of web content (e.g. terms, privacy policy).

import SwiftUI
import WebKit

struct WebView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// A sheet that displays a URL in a WebView with a dismiss button and title.
struct WebViewSheet: View {
    let url: URL
    let title: String
    @Environment(\.dismiss) private var dismiss

    init(url: URL, title: String? = nil) {
        self.url = url
        self.title = title ?? url.host ?? "דף"
    }

    var body: some View {
        NavigationStack {
            WebView(url: url)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("סגור") {
                            dismiss()
                        }
                    }
                }
        }
    }
}
