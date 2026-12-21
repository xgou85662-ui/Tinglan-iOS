import SwiftUI
import WebKit

struct Bookmark: Codable, Identifiable {
    let title: String
    let address: String
    var id: String { address }
}

@MainActor
final class Browser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let view: WKWebView
    @Published private(set) var url: URL?
    @Published private(set) var title: String?
    @Published private(set) var canBack = false
    @Published private(set) var canForward = false
    @Published private(set) var loading = false
    @Published private(set) var progress = 0.0
    @Published private(set) var home = true
    @Published var problem: String?
    @Published private(set) var bookmarks: [Bookmark] = []
    var willNavigate: (() -> Void)?
    private let bridge = CaptionBridge()
    private var observations: [NSKeyValueObservation] = []

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        let content = config.userContentController
        if let file = Bundle.main.url(forResource: "CaptionReader", withExtension: "js"),
           let js = try? String(contentsOf: file, encoding: .utf8) {
            content.addScriptMessageHandler(bridge, contentWorld: .defaultClient, name: "tinglan")
            content.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart,
                                               forMainFrameOnly: false, in: .defaultClient))
        }
        view = WKWebView(frame: .zero, configuration: config)
        super.init()
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.scrollView.contentInsetAdjustmentBehavior = .never
        if let data = UserDefaults.standard.data(forKey: "bookmarks"),
           let saved = try? JSONDecoder().decode([Bookmark].self, from: data) { bookmarks = saved }
        observe(\.url)
        observe(\.title)
        observe(\.canGoBack)
        observe(\.canGoForward)
        observe(\.isLoading)
        observe(\.estimatedProgress)
    }

    func bind(to live: LiveSession) {
        bridge.live = live
        willNavigate = { [weak live] in live?.stop() }
    }

    private func observe<T>(_ path: KeyPath<WKWebView, T>) {
        observations.append(view.observe(path, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.sync() }
        })
    }

    private func sync() {
        if url != view.url { url = view.url }
        if title != view.title { title = view.title }
        if canBack != view.canGoBack { canBack = view.canGoBack }
        if canForward != view.canGoForward { canForward = view.canGoForward }
        if loading != view.isLoading { loading = view.isLoading }
        if progress != view.estimatedProgress { progress = view.estimatedProgress }
    }

    func open(_ text: String) {
        guard let link = BrowserAddress.resolve(text) else { problem = "请输入有效的网址或关键词。"; return }
        willNavigate?()
        problem = nil
        home = false
        view.load(URLRequest(url: link))
    }

    func goHome() {
        willNavigate?()
        view.stopLoading()
        view.pauseAllMediaPlayback(completionHandler: nil)
        problem = nil
        home = true
    }

    func resume() {
        guard view.url != nil else { return }
        willNavigate?()
        home = false
    }

    var saved: Bool { bookmarks.contains { $0.address == url?.absoluteString } }

    func toggleBookmark() {
        guard let url, BrowserAddress.isWeb(url) else { return }
        if saved { remove(url.absoluteString); return }
        let label = (title?.isEmpty == false ? title : url.host) ?? "网页"
        bookmarks.insert(Bookmark(title: label, address: url.absoluteString), at: 0)
        save()
    }

    func remove(_ address: String) {
        bookmarks.removeAll { $0.address == address }
        save()
    }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(bookmarks), forKey: "bookmarks") }

    func clearData() async {
        goHome()
        let store = view.configuration.websiteDataStore
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        let media = action.targetFrame?.isMainFrame == false && ["about", "blob", "data"].contains(url.scheme)
        if BrowserAddress.isWeb(url) || url.absoluteString == "about:blank" || media {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil, let link = action.request.url, BrowserAddress.isWeb(link) {
            webView.load(action.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        problem = nil
        willNavigate?()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) { show(error) }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { show(error) }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        willNavigate?()
        problem = "页面已退出，请刷新重试。"
    }

    private func show(_ error: Error) {
        let ns = error as NSError
        if ns.code != NSURLErrorCancelled && ns.code != 102 { problem = error.localizedDescription }
    }
}

@MainActor
private final class CaptionBridge: NSObject, WKScriptMessageHandlerWithReply {
    weak var live: LiveSession?
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        guard let live, let token = live.captionToken, let body = message.body as? [String: Any] else {
            replyHandler(NSNull(), nil)
            return
        }
        if body["type"] as? String == "state" {
            replyHandler(["lang": live.language.code, "token": token], nil)
            return
        }
        if body["type"] as? String == "cue", body["token"] as? String == token,
           let text = body["text"] as? String, let key = body["key"] as? String,
           text.count <= 360, key.count <= 96 {
            live.caption(key: key, text: text)
        }
        replyHandler(NSNull(), nil)
    }
}

struct BrowserView: UIViewRepresentable {
    let browser: Browser
    func makeUIView(context: Context) -> WKWebView { browser.view }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
