import SwiftUI
import WebKit

/// One browser tab: a web view plus the state the toolbar shows.
final class Tab: NSObject, ObservableObject, Identifiable {
    let id = UUID()
    let webView: WKWebView

    @Published var title = ""
    @Published var url: URL?
    @Published var progress = 0.0
    @Published var isLoading = false
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var errorMessage: String?

    /// Called when a page asks for a new window (target="_blank", window.open).
    var openInNewTab: ((WKWebViewConfiguration) -> WKWebView)?
    var closeRequested: (() -> Void)?

    private var observations: [NSKeyValueObservation] = []

    init(configuration: WKWebViewConfiguration = DesktopMode.makeConfiguration()) {
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()

        webView.customUserAgent = DesktopMode.userAgent
        webView.allowsBackForwardNavigationGestures = true
        // Link previews are drawn outside this view and can show the phone site.
        webView.allowsLinkPreview = false
        webView.navigationDelegate = self
        webView.uiDelegate = self

        observations = [
            webView.observe(\.title) { [weak self] view, _ in self?.title = view.title ?? "" },
            webView.observe(\.url) { [weak self] view, _ in self?.url = view.url },
            webView.observe(\.estimatedProgress) { [weak self] view, _ in self?.progress = view.estimatedProgress },
            webView.observe(\.isLoading) { [weak self] view, _ in self?.isLoading = view.isLoading },
            webView.observe(\.canGoBack) { [weak self] view, _ in self?.canGoBack = view.canGoBack },
            webView.observe(\.canGoForward) { [weak self] view, _ in self?.canGoForward = view.canGoForward },
        ]
    }

    func load(_ url: URL) {
        errorMessage = nil
        webView.load(URLRequest(url: url))
    }
}

extension Tab: WKNavigationDelegate {
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        preferences.preferredContentMode = .desktop

        let url = navigationAction.request.url
        let scheme = url?.scheme?.lowercased() ?? ""

        if ["http", "https", "about", "data", "blob", "file"].contains(scheme) {
            // "allow + 2" is an undocumented WebKit value: load the page here and
            // do not jump into a phone app (YouTube, Maps and so on) for it.
            let stayInBrowser = WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2)
            decisionHandler(stayInBrowser ?? .allow, preferences)
            return
        }

        // Mail and phone links go to the matching iPhone app. Other app links are
        // blocked, so a site cannot switch you to its phone app.
        if let url, ["mailto", "tel", "sms", "facetime"].contains(scheme) {
            UIApplication.shared.open(url)
        }
        decisionHandler(.cancel, preferences)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        errorMessage = nil
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        // A cancelled load (tapping Stop or another link) is not an error.
        if (error as NSError).code != NSURLErrorCancelled {
            errorMessage = error.localizedDescription
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

extension Tab: WKUIDelegate {
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        openInNewTab?(configuration)
    }

    func webViewDidClose(_ webView: WKWebView) {
        closeRequested?()
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: frame.request.url?.host, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(alert) { completionHandler() }
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: frame.request.url?.host, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        present(alert) { completionHandler(false) }
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let alert = UIAlertController(title: frame.request.url?.host, message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
            completionHandler(alert?.textFields?.first?.text)
        })
        present(alert) { completionHandler(nil) }
    }

    /// WebKit requires its completion handler to run, so `fallback` covers
    /// the case where no screen is available to show the dialog.
    private func present(_ alert: UIAlertController, fallback: () -> Void) {
        var controller = webView.window?.rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        if let controller {
            controller.present(alert, animated: true)
        } else {
            fallback()
        }
    }
}
