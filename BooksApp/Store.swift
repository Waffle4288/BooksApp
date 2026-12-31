import Foundation

/// Plain files in Application Support: settings, book text and background pictures.
enum Store {
    static let root: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Books", isDirectory: true)
        for d in ["kv", "txt", "img", "inbox"] {
            try? FileManager.default.createDirectory(at: u.appendingPathComponent(d), withIntermediateDirectories: true)
        }
        return u
    }()

    static func url(_ kind: String, _ key: String) -> URL? {
        guard ["kv", "txt", "img", "inbox"].contains(kind), !key.isEmpty, !key.contains("/"), !key.hasPrefix(".") else { return nil }
        return root.appendingPathComponent(kind).appendingPathComponent(key)
    }
    static func write(_ kind: String, _ key: String, _ data: Data) {
        if let u = url(kind, key) { try? data.write(to: u, options: .atomic) }
    }
    static func read(_ kind: String, _ key: String) -> Data? { url(kind, key).flatMap { try? Data(contentsOf: $0) } }
    static func remove(_ kind: String, _ key: String) { if let u = url(kind, key) { try? FileManager.default.removeItem(at: u) } }
}
