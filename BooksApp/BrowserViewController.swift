import UIKit
import WebKit

/// An ordinary browser for book sites that need a person: a check, a sign-in or a download button.
/// Books downloaded here are handed to the library.
final class BrowserViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    private let url: URL, done: (String, Data) -> Void
    private var web: WKWebView!, file: URL?

    init(url: URL, done: @escaping (String, Data) -> Void) { self.url = url; self.done = done; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        web = WKWebView(frame: view.bounds)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        view.addSubview(web)
        title = url.host
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "chevron.backward"), primaryAction: UIAction { [weak self] _ in self?.web.goBack() })
        web.load(URLRequest(url: url))
    }
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if a.targetFrame == nil { w.load(a.request) }
        return nil
    }
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler d: @escaping (WKNavigationActionPolicy) -> Void) { d(a.shouldPerformDownload ? .download : .allow) }
    func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse, decisionHandler d: @escaping (WKNavigationResponsePolicy) -> Void) {
        let t = r.response.mimeType ?? "", ext = r.response.url?.pathExtension.lowercased() ?? ""
        let book = t.contains("epub") || t == "application/pdf" || (["epub", "pdf", "txt"].contains(ext) && !t.contains("html"))
        d(r.isForMainFrame && (book || !r.canShowMIMEType) ? .download : .allow)
    }
    func webView(_ w: WKWebView, navigationAction a: WKNavigationAction, didBecome d: WKDownload) { d.delegate = self }
    func webView(_ w: WKWebView, navigationResponse r: WKNavigationResponse, didBecome d: WKDownload) { d.delegate = self; title = "Downloading…" }

    func download(_ d: WKDownload, decideDestinationUsing r: URLResponse, suggestedFilename n: String, completionHandler c: @escaping (URL?) -> Void) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        file = dir.appendingPathComponent(n)
        c(file)
    }
    func downloadDidFinish(_ d: WKDownload) {
        guard let f = file, let data = try? Data(contentsOf: f) else { return }
        try? FileManager.default.removeItem(at: f.deletingLastPathComponent())
        dismiss(animated: true)
        done(f.lastPathComponent, data)
    }
    func download(_ d: WKDownload, didFailWithError e: Error, resumeData: Data?) { title = "Download failed" }
}
