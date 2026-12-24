import SwiftUI
import WebKit

struct TrailerButton: View {
    let film: Film
    @ViewState private var showing = false
    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 8) {
                PixelGlyph("play.fill", size: 13)
                Text(film.trailer == nil ? "Find trailer" : "Trailer")
            }.font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(.black).padding(.horizontal, 12).padding(.vertical, 9)
                .background(.white, in: PixelFrame())
        }.buttonStyle(.plain)
        .sheet(isPresented: $showing) { TrailerViewer(film: film).pixelTheme() }
    }
}

struct TrailerViewer: View {
    let film: Film
    @Environment(\.dismiss) private var dismiss
    @ViewState private var search = false
    @ViewState private var generation = 0
    @ViewState private var loading = true
    @ViewState private var failed = false

    private var searching: Bool { search || film.trailer == nil }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                PixelHeading("Trailer")
                Text(film.name).lineLimit(1).foregroundStyle(.secondary)
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(12)
            ZStack {
                Color.black
                if let url = searching ? film.trailerSearch : film.trailer {
                    TrailerWebView(url: url, loading: $loading, failed: $failed)
                        .id(generation)
                }
                if loading { ProgressView().allowsHitTesting(false) }
                if failed {
                    VStack(spacing: 10) {
                        Text("Couldn’t load the trailer. Check your connection or try a search.")
                        Button("Retry") { show(searching) }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
                }
            }.frame(width: 640, height: 360)
            HStack {
                Text(searching ? "YouTube search" : "YouTube · If playback is unavailable, try search.")
                    .foregroundStyle(.secondary).font(.caption)
                Spacer()
                if searching && film.trailer != nil {
                    Button("Back to trailer") { show(false) }
                }
                Button("Find trailer") { show(true) }
            }.padding(12)
        }.frame(width: 640).background(Color(white: 0.075))
    }

    private func show(_ useSearch: Bool) {
        search = useSearch
        failed = false
        loading = true
        generation += 1
    }
}

struct TrailerWebView: NSViewRepresentable {
    let url: URL
    @Binding var loading: Bool
    @Binding var failed: Bool

    static func request(for url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 25)
        let identifier = Bundle.main.bundleIdentifier ?? "app.torrentflow.mac"
        request.setValue("https://" + identifier.lowercased() + "/", forHTTPHeaderField: "Referer")
        return request
    }
    static func allowed(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return ["youtube.com", "youtube-nocookie.com"].contains { host == $0 || host.hasSuffix("." + $0) }
            || host == "consent.google.com"
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.mediaTypesRequiringUserActionForPlayback = []
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.load(Self.request(for: url))
        return web
    }
    func updateNSView(_ web: WKWebView, context: Context) {}
    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) {
        web.navigationDelegate = nil
        web.stopLoading()
        web.pauseAllMediaPlayback(completionHandler: nil)
        web.loadHTMLString("", baseURL: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: TrailerWebView
        init(_ parent: TrailerWebView) { self.parent = parent }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let frame = action.targetFrame else { decisionHandler(.cancel); return }
            if frame.isMainFrame && !TrailerWebView.allowed(action.request.url) {
                decisionHandler(.cancel)
                if parent.loading { finish(true) }
                return
            }
            decisionHandler(.allow)
        }
        private func finish(_ failed: Bool) {
            parent.loading = false
            parent.failed = failed
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(false) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { finish(true) }
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { finish(true) }
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { finish(true) }
    }
}
