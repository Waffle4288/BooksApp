import UIKit
import WebKit

final class WebViewController: UIViewController, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    private var web: WKWebView!
    private let narrator = Narrator(), files = SchemeHandler()
    private var dark = true, ready = false, waiting: [String] = []
    override var preferredStatusBarStyle: UIStatusBarStyle { dark ? .lightContent : .darkContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        // Version 1.2 downloaded the voices; they are part of the app now, so free that space.
        if NeuralVoice.bundled != nil { NeuralVoice.remove() }
        let c = WKWebViewConfiguration()
        c.setURLSchemeHandler(files, forURLScheme: "books")
        c.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "n")
        web = WKWebView(frame: view.bounds, configuration: c)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        web.scrollView.showsVerticalScrollIndicator = false
        web.navigationDelegate = self
        view.addSubview(web)
        narrator.onChange = { [weak self] in self?.web.evaluateJavaScript("window.nat&&nat();0", completionHandler: nil) }
        start()
    }

    private func start() {
        ready = false
        func raw(_ k: String) -> String { Store.read("kv", k).flatMap { d in (try? JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed)) == nil ? nil : String(data: d, encoding: .utf8) } ?? "null" }
        let v = (try? JSONSerialization.data(withJSONObject: Narrator.voices())).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let js = "window.__KV={set:\(raw("set")),lib:\(raw("lib")),log:\(raw("log")),tip:\(raw("tip")),resume:\(raw("resume")),voices:\(v),nat:\(NeuralVoice.supported ? NeuralVoice.bundled != nil ? 3 : NeuralVoice.installed ? 2 : 1 : 0)};"
        let u = web.configuration.userContentController
        u.removeAllUserScripts()
        u.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web.load(URLRequest(url: URL(string: "books://app/index.html")!))
    }

    private var lastPercent = -1
    private func report(_ p: Int) {
        guard p != lastPercent else { return }
        lastPercent = p
        web.evaluateJavaScript("natP(\(p));0", completionHandler: nil)
    }

    /// A book opened from Files or another app's share menu.
    func receive(name: String, data: Data) {
        let n = name.hasPrefix(".") ? "book" + name : name
        Store.write("inbox", n, data)
        if ready { openInPage(n) } else { waiting.append(n) }
    }
    private func openInPage(_ n: String) { web.callAsyncJavaScript("window.natOpen(n)", arguments: ["n": n], in: nil, in: .page, completionHandler: nil) }

    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage, replyHandler reply: @escaping (Any?, String?) -> Void) {
        guard let b = m.body as? [String: Any], let op = b["op"] as? String else { return reply(nil, "bad message") }
        func str(_ k: String) -> String { b[k] as? String ?? "" }
        func num(_ k: String) -> Double { (b[k] as? NSNumber)?.doubleValue ?? 0 }
        func yes(_ k: String) -> Bool { (b[k] as? NSNumber)?.boolValue ?? false }
        var out: Any = true
        switch op {
        case "kv": Store.write("kv", str("k"), Data(str("v").utf8))
        case "put": Store.write(str("s"), str("k"), Data(str("v").utf8))
        case "del": Store.remove(str("s"), str("k"))
        case "load": narrator.load(b)
        case "seek": narrator.configure(b); narrator.seek(Int(num("c")), Int(num("s")), yes("on"))
        case "conf": narrator.configure(b)
        case "pause": narrator.pause()
        case "stop": narrator.stop()
        case "sleep": narrator.setSleep(num("min"), yes("end"))
        case "sample": narrator.sample(b)
        case "natGet":
            Task { [weak self] in
                do {
                    let post: @Sendable (Int) -> Void = { p in DispatchQueue.main.async { self?.report(p) } }
                    try await NeuralVoice.download { post(Int($0 * 100)) }
                    await MainActor.run {
                        let v = (try? JSONSerialization.data(withJSONObject: Narrator.voices())).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
                        self?.web.evaluateJavaScript("natDone(\(v));0", completionHandler: nil)
                    }
                } catch {
                    await MainActor.run { self?.web.evaluateJavaScript("natDone(null);0", completionHandler: nil) }
                }
            }
        case "natDel":
            narrator.pause()
            NeuralVoice.remove()
        case "state": out = narrator.state()
        case "copy": UIPasteboard.general.string = str("t")
        case "browse":
            if let u = URL(string: str("u")), ["http", "https"].contains(u.scheme?.lowercased() ?? "") {
                let v = BrowserViewController(url: u) { [weak self] n, d in self?.receive(name: n, data: d) }
                present(UINavigationController(rootViewController: v), animated: true)
            }
        case "awake": UIApplication.shared.isIdleTimerDisabled = yes("on")
        case "chrome":
            dark = yes("dark")
            setNeedsStatusBarAppearanceUpdate()
        case "ready":
            ready = true
            waiting.forEach(openInPage)
            waiting = []
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { SimTest.run(self.web) }
        default: return reply(nil, "unknown")
        }
        reply(out, nil)
    }

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler d: @escaping (WKNavigationActionPolicy) -> Void) {
        d(["books", "about", "blob"].contains(a.request.url?.scheme ?? "") ? .allow : .cancel)
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { start() }
}
