import Foundation
import FluidAudio

/// AI narrators that run on the phone: Gradium's Phonon model through FluidAudio (both Apache-2.0).
/// The model ships inside the app; a build without it can download it instead.
enum NeuralVoice {
    static let prefix = "nat:"
    static let root = Store.root.appendingPathComponent("voices", isDirectory: true)
    static var supported: Bool { if #available(iOS 18, *) { return true } else { return false } }

    /// The voice pack inside the app, if this build has one.
    static let bundled: URL? = {
        let u = Bundle.main.bundleURL.appendingPathComponent("voices", isDirectory: true)
        return FileManager.default.fileExists(atPath: u.appendingPathComponent("arch.json").path) ? u : nil
    }()
    private static var pack: URL? {
        if let bundled { return bundled }
        let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        while let u = e?.nextObject() as? URL { if u.lastPathComponent == "phonon-31m-en" { return u } }
        return nil
    }
    static var installed: Bool { supported && (bundled != nil || FileManager.default.fileExists(atPath: root.appendingPathComponent("ready").path) && pack != nil) }

    static func names() -> [String] {
        guard installed, let p = pack else { return [] }
        let all = ["constants_bin", "voices"].flatMap { (try? FileManager.default.contentsOfDirectory(atPath: p.appendingPathComponent($0).path)) ?? [] }
        let v = Set(all.filter { $0.hasSuffix(".safetensors") }.map { String($0.dropLast(12)) })
        return ["en_us_", "en_gb_", "characters_"].flatMap { k in v.filter { $0.hasPrefix(k) }.sorted() }
    }
    static func list() -> [[String: String]] {
        names().map { n in
            let q = n.split(separator: "_").last.map(String.init) ?? n
            let kind = n.hasPrefix("en_us") ? "US" : n.hasPrefix("en_gb") ? "UK" : "character"
            return ["name": prefix + n, "lang": "en", "label": "\(q) (natural, \(kind))"]
        }
    }
    static func remove() { unload(); try? FileManager.default.removeItem(at: root) }

    // One loaded model, shared.
    private static let lock = NSLock()
    private static var box: Any?
    private static func unload() { lock.withLock { box = nil } }

    @available(iOS 18, *)
    private static func manager() -> PocketTtsSmallManager {
        lock.withLock {
            if let m = box as? PocketTtsSmallManager { return m }
            // From iOS 27, apps without a special entitlement may only use the Neural Engine on screen,
            // so the processor does the work there and reading carries on with the phone locked.
            let cpu: Bool
            if #available(iOS 27, *) { cpu = true } else { cpu = false }
            let m = PocketTtsSmallManager(model: .phonon31m, computeUnits: cpu ? .cpuOnly : .cpuAndNeuralEngine)
            box = m
            return m
        }
    }

    static func download(_ progress: @escaping @Sendable (Double) -> Void) async throws {
        guard #available(iOS 18, *) else { return }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var r = root, v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? r.setResourceValues(v)
        let m = manager()
        try await m.initialize(directory: root) { progress($0.fractionCompleted) }
        try Data().write(to: root.appendingPathComponent("ready"))
    }

    /// 24 kHz mono samples for one piece of text.
    static func speak(_ text: String, voice: String) async throws -> [Float] {
        guard #available(iOS 18, *) else { throw CocoaError(.featureUnsupported) }
        let m = manager()
        if await !m.isInitialized {
            if let bundled { try await m.load(from: bundled) } else { try await m.initialize(directory: root) }
        }
        return try await m.synthesizeSamples(text: text, voice: String(voice.dropFirst(prefix.count)))
    }
}
