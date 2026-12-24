import SwiftUI
import WebKit

struct TrailerButton: View {
    let film: Film
    var body: some View {
        Button { TrailerWindow.shared.open(film) } label: {
            HStack(spacing: 8) {
                PixelGlyph("play.fill", size: 13)
                Text(film.trailer == nil ? "Find trailer" : "Trailer")
            }.font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(.black).padding(.horizontal, 12).padding(.vertical, 9)
                .background(.white, in: PixelFrame())
        }.buttonStyle(.plain)
    }
}

@MainActor
final class TrailerWindow: NSObject, NSWindowDelegate {
    static let shared = TrailerWindow()
    private var window: NSWindow?

    func open(_ film: Film) {
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        window?.close()
        // A sheet would be constrained by the height of the catalog window.
        let panel = NSWindow(contentRect: .zero, styleMask: [.titled, .closable],
                             backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.fullScreenAuxiliary]
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.title = film.name + " — Trailer"
        let available = panel.contentRect(forFrameRect: visible.insetBy(dx: 12, dy: 12))
        let size = TrailerViewer.videoSize(in: available.size)
        let viewer = TrailerViewer(film: film, size: size) { [weak panel] in panel?.close() }
        let host = NSHostingView(rootView: viewer.pixelTheme())
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        panel.setFrameOrigin(NSPoint(x: visible.midX - panel.frame.width/2,
                                     y: visible.midY - panel.frame.height/2))
        panel.delegate = self
        window = panel
        panel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else { return }
        closing.contentView = nil
        window = nil
    }
}

struct TrailerViewer: View {
    let film: Film
    let size: CGSize
    let dismiss: () -> Void
    nonisolated static func videoSize(in available: CGSize) -> CGSize {
        // Reserve 48 points for the footer and keep the media area exactly 16:9.
        let unit = max(1, floor(min(80, available.width / 16, (available.height - 48) / 9)))
        return CGSize(width: 16 * unit, height: 9 * unit)
    }
    @ViewState private var search = false
    @ViewState private var generation = 0
    @ViewState private var loading = true
    @ViewState private var failed = false

    private var searching: Bool { search || film.trailer == nil }
    var body: some View {
        VStack(spacing: 0) {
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
            }.frame(width: size.width, height: size.height)
            HStack {
                PixelHeading("Trailer", unit: 1.5)
                Text(searching ? "YouTube search" : "YouTube · If playback is unavailable, try search.")
                    .foregroundStyle(.secondary).font(.caption).lineLimit(1)
                Spacer()
                if searching && film.trailer != nil {
                    Button("Back to trailer") { show(false) }
                }
                Button("Find trailer") { show(true) }
                Button("Close", action: dismiss).keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 12).frame(height: 48)
        }.frame(width: size.width).background(Color(white: 0.075))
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
        config.preferences.isElementFullscreenEnabled = false
        // Search results can navigate to a regular watch page without embed parameters.
        if url.host == "www.youtube.com" {
            let style = """
            const style = document.createElement('style');
            style.textContent = '.ytp-fullscreen-button {display:none!important}';
            document.head.appendChild(style);
            """
            config.userContentController.addUserScript(WKUserScript(source: style,
                injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        }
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
