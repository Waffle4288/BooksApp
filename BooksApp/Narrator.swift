import AVFoundation
import MediaPlayer
import UIKit

/// Reads a book aloud. It owns the whole sentence list, so playback carries on with the screen locked.
final class Narrator: NSObject, AVSpeechSynthesizerDelegate {
    struct Chapter { let title: String; let text: [String]; let dialogue: [Bool]; let words: [Int]; let ends: [Bool] }

    var onChange: (() -> Void)?
    private(set) var id = "", c = 0, s = 0, on = false, endOfChapter = false
    private(set) var sleepAt: Date?
    private var title = "", author = "", art: MPMediaItemArtwork?
    private var ch: [Chapter] = []
    private var sec = 0.0, started: Date?
    private var rate = 1.0, pitch = 1.0, pitch2 = 1.25, voice = "", voice2 = "", dialogue = false
    private var amb = "Off", ambV = 30.0
    private let synth = AVSpeechSynthesizer()
    private var cur: AVSpeechUtterance?
    private var sleepTimer: Timer?
    private var resumeAfterInterruption = false
    private let engine = AVAudioEngine(), player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var loaded = ""
    // Natural voices: sentences are made ahead of time and queued on their own player.
    private let voicePlayer = AVAudioPlayerNode(), stretch = AVAudioUnitTimePitch()
    private let voiceFormat = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
    private var run = 0, maker: Task<Void, Never>?, queued = 0.0, broken = false
    private(set) var preparing = false
    private var neural: Bool { voice.hasPrefix(NeuralVoice.prefix) && NeuralVoice.installed && !broken }

    override init() {
        super.init()
        synth.delegate = self
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.attach(voicePlayer)
        engine.attach(stretch)
        engine.connect(voicePlayer, to: stretch, format: voiceFormat)
        engine.connect(stretch, to: engine.mainMixerNode, format: voiceFormat)
        let n = NotificationCenter.default
        n.addObserver(self, selector: #selector(interrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        n.addObserver(self, selector: #selector(routeChanged(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
        n.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.loaded = ""
            if self.on, self.neural { self.speak() }
            self.ambience()
        }
        let r = MPRemoteCommandCenter.shared()
        r.playCommand.addTarget { [weak self] _ in self?.play(); return .success }
        r.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        r.togglePlayPauseCommand.addTarget { [weak self] _ in guard let self else { return .commandFailed }; self.on ? self.pause() : self.play(); return .success }
        r.skipForwardCommand.preferredIntervals = [15]
        r.skipBackwardCommand.preferredIntervals = [15]
        r.skipForwardCommand.addTarget { [weak self] _ in self?.skip(15); return .success }
        r.skipBackwardCommand.addTarget { [weak self] _ in self?.skip(-15); return .success }
        r.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let self, let e = e as? MPChangePlaybackPositionCommandEvent, self.ch.indices.contains(self.c) else { return .commandFailed }
            var left = e.positionTime * 2.8 * self.rate, i = 0
            let w = self.ch[self.c].words
            while i < w.count - 1 && left > Double(w[i]) { left -= Double(w[i]); i += 1 }
            self.seek(self.c, i, self.on)
            return .success
        }
    }

    // MARK: commands
    func load(_ m: [String: Any]) {
        halt()
        id = m["id"] as? String ?? ""; title = m["title"] as? String ?? ""; author = m["author"] as? String ?? ""
        art = nil
        if let b = m["art"] as? String, let d = Data(base64Encoded: b), let i = UIImage(data: d) { art = MPMediaItemArtwork(boundsSize: i.size) { _ in i } }
        ch = (m["ch"] as? [[String: Any]] ?? []).map {
            let x = $0["x"] as? [String] ?? []
            let d = $0["d"] as? [Int] ?? []
            let e = $0["e"] as? [Int] ?? []
            return Chapter(title: $0["t"] as? String ?? "", text: x, dialogue: x.indices.map { d.indices.contains($0) && d[$0] == 1 }, words: x.map { $0.split(separator: " ").count },
                           ends: x.indices.map { e.indices.contains($0) && e[$0] == 1 })
        }
        c = 0; s = 0
    }
    func configure(_ m: [String: Any]) {
        func num(_ k: String, _ d: Double) -> Double { (m[k] as? NSNumber)?.doubleValue ?? d }
        rate = num("rate", rate); pitch = num("pitch", pitch); pitch2 = num("pitch2", pitch2); ambV = num("ambV", ambV)
        voice = m["voice"] as? String ?? voice; voice2 = m["voice2"] as? String ?? voice2; amb = m["amb"] as? String ?? amb
        dialogue = (m["dlg"] as? NSNumber)?.boolValue ?? dialogue
        stretch.rate = Float(rate)
        stretch.pitch = Float(1200 * log2(max(0.5, min(2, pitch))))
        ambience()
    }
    func seek(_ nc: Int, _ ns: Int, _ go: Bool) {
        guard ch.indices.contains(nc) else { return }
        tally()
        c = nc; s = max(0, min(ns, ch[nc].text.count - 1))
        if go { play() } else { pause() }
    }
    func play() {
        guard !ch.isEmpty else { return }
        let a = AVAudioSession.sharedInstance()
        try? a.setCategory(.playback, mode: .spokenAudio)
        try? a.setActive(true)
        on = true; broken = false
        speak(); ambience(); changed()
    }
    func pause() { let was = on; halt(); ambience(); if was || !ch.isEmpty { changed() } }
    func stop() {
        halt(); ambience(); setSleep(0, false)
        ch = []; id = ""
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    func skip(_ d: Double) {
        guard ch.indices.contains(c) else { return }
        var w = abs(d) * 2.8 * rate, i = s
        let step = d > 0 ? 1 : -1, n = ch[c].text.count
        while w > 0, i + step >= 0, i + step < n { i += step; w -= Double(max(1, ch[c].words[i])) }
        seek(c, i, on)
    }
    func setSleep(_ min: Double, _ end: Bool) {
        sleepTimer?.invalidate(); sleepTimer = nil
        endOfChapter = end
        sleepAt = min > 0 ? Date().addingTimeInterval(min * 60) : nil
        if min > 0 { sleepTimer = Timer.scheduledTimer(withTimeInterval: min * 60, repeats: false) { [weak self] _ in self?.sleepAt = nil; self?.pause() } }
    }
    func sample(_ m: [String: Any]) {
        configure(m)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        synth.stopSpeaking(at: .immediate)
        cur = nil
        if neural {
            let id = cancelNeural(), v = voice
            preparing = true; onChange?()
            maker = Task { [weak self] in
                let x = try? await NeuralVoice.speak("Chapter one. It was a cold night, and the campfires burned low.", voice: v)
                await MainActor.run {
                    guard let self, id == self.run else { return }
                    self.preparing = false; self.onChange?()
                    guard let x, let b = self.buffer(x, pause: 0.2), self.startEngine() else { return }
                    self.voicePlayer.scheduleBuffer(b, completionCallbackType: .dataPlayedBack) { _ in
                        DispatchQueue.main.async { if id == self.run, !self.on { self.ambience() } }
                    }
                    self.voicePlayer.play()
                }
            }
            return
        }
        synth.speak(utterance("Chapter one. It was a cold night, and the campfires burned low.", false))
    }
    /// Current place, plus the seconds listened since the last call.
    func state() -> [String: Any] {
        tally()
        let x = sec
        sec = 0
        return ["id": id, "c": c, "s": s, "on": on, "sec": x, "end": endOfChapter, "slp": sleepAt != nil, "prep": preparing]
    }

    // MARK: speaking
    private func utterance(_ t: String, _ quoted: Bool) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: t), alt = quoted && dialogue
        u.rate = Float(rate <= 1 ? 0.5 * rate : min(0.7, 0.5 + 0.09 * (rate - 1)))
        u.pitchMultiplier = Float(max(0.5, min(2, alt ? pitch2 : pitch)))
        let want = alt && !voice2.isEmpty ? voice2 : voice
        u.voice = AVSpeechSynthesisVoice(identifier: want) ?? Narrator.best
        u.postUtteranceDelay = 0.08
        return u
    }
    static let english: [AVSpeechSynthesisVoice] = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
        .sorted { ($0.quality.rawValue, $1.name) > ($1.quality.rawValue, $0.name) }
    static var best: AVSpeechSynthesisVoice? { english.first { $0.language == "en-US" && $0.quality != .default } ?? AVSpeechSynthesisVoice(language: "en-US") }
    static func voices() -> [[String: String]] {
        NeuralVoice.list() + english.map { v in
            let q = v.quality == .premium ? ", Premium" : v.quality == .enhanced ? ", Enhanced" : ""
            return ["name": v.identifier, "lang": v.language, "label": "\(v.name) (\(v.language.suffix(2))\(q))"]
        }
    }
    private func speak() {
        cur = nil
        cancelNeural()
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        guard on, ch.indices.contains(c) else { return }
        // Skip separators such as "* * *", which have nothing to say.
        while on, s < ch[c].text.count, ch[c].text[s].rangeOfCharacter(from: .alphanumerics) == nil { step() }
        guard on, s < ch[c].text.count else { return }
        if neural { return speakNeural() }
        let u = utterance(ch[c].text[s], ch[c].dialogue[s])
        if ch[c].ends[s] { u.postUtteranceDelay = 0.35 }
        cur = u
        started = started ?? Date()
        synth.speak(u)
    }
    private func step() {
        s += 1
        guard s >= ch[c].text.count else { return }
        let last = c >= ch.count - 1
        if last || endOfChapter {
            if last { s = max(0, ch[c].text.count - 1) } else { c += 1; s = 0 }
            endOfChapter = false
            halt(); ambience()
        } else { c += 1; s = 0 }
    }
    func speechSynthesizer(_ x: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let self, u === self.cur, self.on else { return }
            self.step()
            if self.on { self.speak() }
            self.changed()
        }
    }
    private func halt() { tally(); on = false; started = nil; cur = nil; cancelNeural(); synth.stopSpeaking(at: .immediate) }
    private func tally() { if let b = started { sec += Date().timeIntervalSince(b); started = on ? Date() : nil } }

    private func changed() {
        guard ch.indices.contains(c) else { return }
        let r: [String: Any] = ["id": id, "c": c, "s": s, "t": Date().timeIntervalSince1970 * 1000]
        if let d = try? JSONSerialization.data(withJSONObject: r) { Store.write("kv", "resume", d) }
        let w = ch[c].words, k = 2.8 * rate
        var i: [String: Any] = [MPMediaItemPropertyTitle: title, MPMediaItemPropertyArtist: author, MPMediaItemPropertyAlbumTitle: ch[c].title,
            MPMediaItemPropertyPlaybackDuration: Double(w.reduce(0, +)) / k, MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(w.prefix(s).reduce(0, +)) / k,
            MPNowPlayingInfoPropertyPlaybackRate: on ? 1.0 : 0.0]
        if let art { i[MPMediaItemPropertyArtwork] = art }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = i
        onChange?()
    }

    // MARK: interruptions
    @objc private func interrupted(_ n: Notification) {
        guard let v = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, let t = AVAudioSession.InterruptionType(rawValue: v) else { return }
        let o = AVAudioSession.InterruptionOptions(rawValue: n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
        DispatchQueue.main.async {
            if t == .began { self.resumeAfterInterruption = self.on; if self.on { self.pause() } }
            else if self.resumeAfterInterruption, o.contains(.shouldResume) { self.play() }
        }
    }
    @objc private func routeChanged(_ n: Notification) {
        guard let v = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt, AVAudioSession.RouteChangeReason(rawValue: v) == .oldDeviceUnavailable else { return }
        DispatchQueue.main.async { if self.on { self.pause() } }
    }

    // MARK: natural voices
    @discardableResult private func cancelNeural() -> Int {
        run += 1
        maker?.cancel(); maker = nil
        queued = 0; preparing = false
        if engine.isRunning { voicePlayer.stop() }
        return run
    }
    private func startEngine() -> Bool {
        if !engine.isRunning { do { try engine.start() } catch { return false } }
        return true
    }
    private func buffer(_ x: [Float], pause: Double) -> AVAudioPCMBuffer? {
        // Trim the model's own silence, then add an even pause.
        let loud: Float = 0.004
        guard let a = x.firstIndex(where: { abs($0) > loud }), let z = x.lastIndex(where: { abs($0) > loud }) else { return nil }
        let from = max(0, a - 960), to = min(x.count, z + 1920), n = to - from + Int(pause * 24000)
        guard let b = AVAudioPCMBuffer(pcmFormat: voiceFormat, frameCapacity: AVAudioFrameCount(n)), let p = b.floatChannelData?[0] else { return nil }
        b.frameLength = AVAudioFrameCount(n)
        for i in 0..<n { p[i] = from + i < to ? x[from + i] : 0 }
        return b
    }
    /// Makes sentences from the current one onward, staying up to a minute ahead of what is playing.
    private func speakNeural() {
        let id = run, book = ch, main = voice, alt = dialogue ? otherVoice() : voice
        var i = c, j = s, first = true
        started = started ?? Date()
        preparing = true
        maker = Task { [weak self] in
            while !Task.isCancelled, i < book.count {
                if j >= book[i].text.count { i += 1; j = 0; continue }
                let t = book[i].text[j]
                if t.rangeOfCharacter(from: .alphanumerics) == nil { j += 1; continue }
                let last = j == book[i].text.count - 1
                let pause = last ? 1.0 : book[i].ends[j] ? 0.5 : 0.16
                do {
                    let x = try await NeuralVoice.speak(t.trimmingCharacters(in: .whitespacesAndNewlines), voice: book[i].dialogue[j] ? alt : main)
                    let go = first
                    let ok = await MainActor.run { () -> Bool in
                        guard let self, id == self.run else { return false }
                        self.enqueue(x, pause, id, go)
                        return true
                    }
                    if !ok { return }
                    first = false
                } catch {
                    if Task.isCancelled { return }
                    // The natural voice could not run: carry on from here with the built-in voice.
                    await MainActor.run {
                        guard let self, id == self.run else { return }
                        self.broken = true
                        if self.on { self.speak(); self.ambience(); self.changed() }
                    }
                    return
                }
                j += 1
                while !Task.isCancelled, await MainActor.run(body: { (self?.queued ?? 0) > 60 }) { try? await Task.sleep(nanoseconds: 300_000_000) }
            }
        }
    }
    private func otherVoice() -> String {
        if voice2.hasPrefix(NeuralVoice.prefix) { return voice2 }
        let n = NeuralVoice.names().map { NeuralVoice.prefix + $0 }
        return n.first { $0 != voice && $0.hasSuffix(voice.hasSuffix("Zoey") ? "Easton" : "Zoey") } ?? voice
    }
    private func enqueue(_ x: [Float], _ pause: Double, _ id: Int, _ first: Bool) {
        guard startEngine() else { return }
        guard let b = buffer(x, pause: pause) ?? buffer([0.01, 0.01], pause: 0.1) else { return }
        let len = Double(b.frameLength) / 24000
        queued += len
        voicePlayer.scheduleBuffer(b, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, id == self.run, self.on else { return }
                self.queued -= len
                self.step()
                while self.on, self.s < self.ch[self.c].text.count, self.ch[self.c].text[self.s].rangeOfCharacter(from: .alphanumerics) == nil { self.step() }
                self.changed()
            }
        }
        if first { voicePlayer.play(); preparing = false; changed() }
    }

    // MARK: background sound
    private func ambience() {
        guard on, amb != "Off" || neural else { if engine.isRunning { player.stop(); voicePlayer.stop(); engine.stop() }; loaded = ""; return }
        guard startEngine() else { return }
        guard amb != "Off" else { player.stop(); loaded = ""; return }
        player.volume = Float(ambV / 100 * (neural ? 0.35 : 0.6))
        if loaded == amb { return }
        player.stop()
        player.scheduleBuffer(noise(amb), at: nil, options: .loops)
        player.play()
        loaded = amb
    }
    private func noise(_ kind: String) -> AVAudioPCMBuffer {
        let n = 44100 * 9, fade = 22050
        var x = [Float](repeating: 0, count: n + fade)
        var a: Float = 0, b: Float = 0
        for i in x.indices {
            let w = Float.random(in: -1...1)
            switch kind {
            case "Rain": a += 0.35 * (w - a); b += 0.03 * (a - b); x[i] = (a - b) * 0.55
            case "Waves": a = (a + 0.03 * w) / 1.02; x[i] = a * 3 * (0.25 + 0.75 * pow(sin(Float.pi * Float(i % n) / Float(n)), 2))
            default: a = (a + 0.02 * w) / 1.02; x[i] = a * 3.2
            }
        }
        // Blend the tail into the start so the loop has no click.
        for i in 0..<fade { let t = Float(i) / Float(fade); x[i] = x[i] * t + x[n + i] * (1 - t) }
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        buf.frameLength = AVAudioFrameCount(n)
        for i in 0..<n { buf.floatChannelData![0][i] = max(-1, min(1, x[i])) }
        return buf
    }
}
