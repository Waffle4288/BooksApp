import WebKit

/// Serves the app's own files on books://app/, stored books on /store/, and web requests on /net?u=
/// so book sites load without browser cross-site limits.
final class SchemeHandler: NSObject, WKURLSchemeHandler, URLSessionDataDelegate {
    private var live: [Int: WKURLSchemeTask] = [:]
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.httpAdditionalHeaders = ["User-Agent": "BooksApp/1.0 (iPhone; personal ebook reader)"]
        return URLSession(configuration: c, delegate: self, delegateQueue: .main)
    }()

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let path = parts.path
        if path == "/net" {
            guard let s = parts.queryItems?.first(where: { $0.name == "u" })?.value, let u = URL(string: s),
                  ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return send(task, url, 400, "text/plain", Data()) }
            let t = session.dataTask(with: u)
            live[t.taskIdentifier] = task
            t.resume()
            return
        }
        let seg = path.split(separator: "/").map(String.init)
        if seg.count == 2 && seg[0] == "inbox" || seg.count == 3 && seg[0] == "store" {
            let d = seg[0] == "inbox" ? Store.read("inbox", seg[1]) : Store.read(seg[1], seg[2])
            if seg[0] == "inbox" { Store.remove("inbox", seg[1]) }
            return send(task, url, d == nil ? 404 : 200, seg[0] == "inbox" ? "application/octet-stream" : "application/json", d ?? Data())
        }
        let base = Bundle.main.bundleURL.appendingPathComponent("www").standardizedFileURL
        let f = base.appendingPathComponent(path == "/" || path.isEmpty ? "index.html" : path).standardizedFileURL
        guard f.path.hasPrefix(base.path + "/"), let d = try? Data(contentsOf: f) else { return send(task, url, 404, "text/plain", Data()) }
        let types = ["html": "text/html; charset=utf-8", "js": "text/javascript; charset=utf-8", "css": "text/css; charset=utf-8", "json": "application/json", "woff2": "font/woff2"]
        send(task, url, 200, types[f.pathExtension] ?? "application/octet-stream", d)
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        guard let id = live.first(where: { $0.value === task })?.key else { return }
        live[id] = nil
        session.getAllTasks { $0.first { $0.taskIdentifier == id }?.cancel() }
    }

    private func send(_ task: WKURLSchemeTask, _ url: URL, _ code: Int, _ type: String, _ data: Data) {
        let h = ["Content-Type": type, "Content-Length": "\(data.count)", "Cache-Control": "no-store"]
        task.didReceive(HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: h)!)
        task.didReceive(data)
        task.didFinish()
    }

    func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive r: URLResponse, completionHandler done: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let task = live[t.taskIdentifier], let url = task.request.url else { return done(.cancel) }
        let http = r as? HTTPURLResponse
        var h = ["Content-Type": http?.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream", "Cache-Control": "no-store"]
        if http?.value(forHTTPHeaderField: "Content-Encoding") == nil, r.expectedContentLength > 0 { h["Content-Length"] = "\(r.expectedContentLength)" }
        task.didReceive(HTTPURLResponse(url: url, statusCode: http?.statusCode ?? 200, httpVersion: "HTTP/1.1", headerFields: h)!)
        done(.allow)
    }
    func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive data: Data) { live[t.taskIdentifier]?.didReceive(data) }
    func urlSession(_ s: URLSession, task t: URLSessionTask, didCompleteWithError e: Error?) {
        guard let task = live.removeValue(forKey: t.taskIdentifier) else { return }
        if let e { task.didFailWithError(e) } else { task.didFinish() }
    }
}
